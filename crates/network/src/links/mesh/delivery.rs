//! One direct stream per recipient and at most four concurrently. A slow
//! recipient cannot monopolize the queue or block the membership stream.
use super::*;
use onagents_cluster::wire::receipt::Outcome;

const CONCURRENCY: usize = 4;
const WAITING: usize = 16;

impl Links {
    fn denied(&self) -> Response {
        Response {
            version: PROTOCOL,
            space_id: self.book.space_id.clone(),
            ..Default::default()
        }
    }
    fn authenticated(&self, q: &Query) -> bool {
        self.participating()
            && q.session.strong_count() > 0
            && q.request.version == PROTOCOL
            && q.request.space_id == self.book.space_id
            && q.identity.as_ref().is_some_and(|cert| {
                self.mesh
                    .routes
                    .route(&fingerprint(cert))
                    .is_some_and(|route| &route.certificate == cert)
            })
    }
    pub(in crate::links) fn drain_server(&mut self) {
        for _ in 0..WAITING {
            let Some(q) = self
                .server
                .as_mut()
                .and_then(|s| s.requests.try_recv().ok())
            else {
                break;
            };
            self.accept_query(q);
        }
        let mut punched_queries = Vec::new();
        for lane in self.punch_endpoints.values_mut() {
            while punched_queries.len() < WAITING {
                match lane.server.requests.try_recv() {
                    Ok(q) => punched_queries.push(q),
                    Err(_) => break,
                }
            }
            if punched_queries.len() >= WAITING {
                break;
            }
        }
        for q in punched_queries {
            #[cfg(test)]
            {
                self.punched_received += 1;
            }
            self.accept_query(q);
        }
    }

    fn accept_query(&mut self, q: Query) {
        if q.answer.is_closed() {
            return;
        }
        if matches!(q.request.action, Some(Action::Exchange(_))) {
            if self.authenticated(&q) && self.mesh.waiting.len() < WAITING {
                self.mesh.waiting.push((Instant::now(), q));
            } else {
                let _ = q.answer.send(self.denied());
            }
        } else {
            let response =
                self.membership(q.session, q.identity.as_deref(), q.request, *q.remote.ip());
            let _ = q.answer.send(response);
        }
    }

    fn deliver(&mut self, q: &Query) -> Result<Response, String> {
        if !self.authenticated(q) {
            return Err(INVALID.into());
        }
        let Some(Action::Exchange(packet)) = &q.request.action else {
            return Err(INVALID.into());
        };
        let sender = fingerprint(q.identity.as_deref().ok_or(INVALID)?);
        let mut state = self.mailbox.clone();
        let receipt = state.receive(
            self.catalog.as_ref().ok_or(INVALID)?,
            &self.mesh.routes,
            &sender,
            packet,
            now(),
        )?;
        self.save_observed(None, state)?;
        Ok(Response {
            status: Status::Receipt.into(),
            receipt: Some(receipt),
            ..self.denied()
        })
    }

    fn respond(&mut self, checked: Instant) {
        for (at, q) in std::mem::take(&mut self.mesh.waiting) {
            if q.answer.is_closed() {
                continue;
            }
            if at > checked {
                self.mesh.waiting.push((at, q));
                continue;
            }
            let response = self.deliver(&q).unwrap_or_else(|_| self.denied());
            let _ = q.answer.send(response);
        }
    }

    fn receive_receipt(&mut self, a: Answer) -> Result<(), String> {
        let response = a.response;
        if response.version != PROTOCOL
            || response.space_id != self.book.space_id
            || response.status() != Status::Receipt
            || response.roster.is_some()
            || a.packet
                .header
                .as_ref()
                .and_then(|h| h.target.as_ref())
                .is_none_or(|target| target.host_id != a.peer)
        {
            return Err(INVALID.into());
        }
        let receipt = response.receipt.ok_or(INVALID)?;
        let mut state = self.mailbox.clone();
        state.acknowledge(&self.mesh.routes, &a.packet, &receipt, now())?;
        self.save(state)?;
        if receipt.outcome() == Outcome::Full {
            return Err("对方收件额度已满，稍后自动重试。".into());
        }
        self.mesh.notice.clear();
        self.mesh
            .attempts
            .insert(receipt.id, (Instant::now() + Duration::from_secs(2), 0));
        Ok(())
    }

    fn backoff(&mut self, id: &str) {
        let attempt = self
            .mesh
            .attempts
            .entry(id.into())
            .or_insert((Instant::now(), 0));
        attempt.1 = (attempt.1 + 1).min(4);
        attempt.0 = Instant::now() + Duration::from_secs(1 << attempt.1);
    }

    async fn collect(&mut self) {
        let mut done = Vec::new();
        for (peer, flight) in &mut self.mesh.flights {
            if let Some(result) = flight.client.poll().await {
                done.push((peer.clone(), result));
            }
        }
        for (peer, result) in done {
            let Some(f) = self.mesh.flights.remove(&peer) else {
                continue;
            };
            if self.mailbox.packet(&f.id).as_ref() != Some(&f.packet) {
                continue;
            }
            match result {
                Ok(response) => self.mesh.answers.push(Answer {
                    at: Instant::now(),
                    peer,
                    packet: f.packet,
                    response,
                }),
                Err(_) => {
                    // Do not tear down a newer mapping if an older flight
                    // failed after a change of network. Keep the exact packet
                    // (and id) in the existing durable retry queue.
                    if f.client.is_shared()
                        && self
                            .punch_endpoints
                            .get(&peer)
                            .is_some_and(|lane| f.client.uses_endpoint(&lane.server.endpoint))
                    {
                        self.punch_endpoints.remove(&peer);
                    }
                    self.backoff(&f.id);
                }
            }
        }
    }

    fn start_flight(&mut self, peer: &str, id: &str) -> Result<(), String> {
        let route = self.mesh.routes.route(peer).ok_or(INVALID)?;
        let packet = self.mailbox.packet(id).ok_or(INVALID)?;
        let punched = if fingerprint(&route.certificate) == peer {
            self.punch_endpoints.get(peer)
        } else {
            None
        };
        let mut client = if let Some(lane) = punched {
            Client::with_endpoint(lane.server.endpoint.clone())
        } else {
            Client::default()
        };
        let remote = match punched {
            Some(lane) => lane.remote,
            None => self.remote(&route.endpoint)?,
        };
        client.request(
            remote,
            &route.certificate,
            self.key.client(&route.certificate, true)?,
            Request {
                version: PROTOCOL,
                space_id: self.book.space_id.clone(),
                action: Some(Action::Exchange(packet.clone())),
            },
        )?;
        self.mesh.flights.insert(
            peer.into(),
            Flight {
                client,
                packet,
                id: id.into(),
            },
        );
        Ok(())
    }

    fn dispatch(&mut self) {
        let mut pending: Vec<_> = self
            .mailbox
            .pending(&self.mesh.routes, now())
            .map(|(id, peer)| {
                (
                    self.mesh.attempts.get(id).map(|(at, _)| *at),
                    id.clone(),
                    peer.to_owned(),
                )
            })
            .collect();
        pending.sort();
        let time = Instant::now();
        for (after, id, peer) in pending {
            if self.mesh.flights.len() >= CONCURRENCY {
                break;
            }
            if after.is_some_and(|t| time < t)
                || self.mesh.flights.contains_key(&peer)
                || self.mesh.answers.iter().any(|a| a.peer == peer)
            {
                continue;
            }
            if self.start_flight(&peer, &id).is_err() {
                self.backoff(&id);
            }
        }
        self.mesh
            .attempts
            .retain(|id, _| self.mailbox.packet(id).is_some());
    }

    pub(in crate::links) async fn drive_mesh(&mut self) {
        if !self.participating() {
            return;
        }
        self.collect().await;
        let manager = self.book.role() == HostRole::Manager;
        if let Some(at) = self.mesh.verified {
            let checked = if manager { Instant::now() } else { at };
            self.respond(checked);
            for answer in std::mem::take(&mut self.mesh.answers) {
                if answer.at > checked {
                    self.mesh.answers.push(answer);
                    continue;
                }
                if let Some(id) = answer.packet.header.as_ref().map(|h| h.id()) {
                    if self.mailbox.packet(&id).as_ref() != Some(&answer.packet) {
                        continue;
                    }
                    if let Err(reason) = self.receive_receipt(answer) {
                        self.backoff(&id);
                        if reason != INVALID {
                            self.mesh.notice = reason;
                        }
                    }
                }
            }
            if self.verified() {
                self.dispatch();
            }
        }
        // Expedite the next membership heartbeat for protected operations.
        // No payload, recipient or task id is sent to the manager.
        if !manager
            && (!self.mesh.waiting.is_empty()
                || !self.mesh.answers.is_empty()
                || self
                    .mesh
                    .barrier
                    .is_some_and(|t| self.mesh.verified.is_some_and(|v| v < t)))
        {
            self.next = Instant::now();
        }
    }
}
