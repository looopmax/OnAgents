use super::*;

/// No owner, file path, local receipt, member, command or mutable arguments
/// exist on this wire. The symmetric route comes from the signed carrier.
#[derive(Clone, PartialEq, Message)]
pub(super) struct Frame {
    #[prost(string, tag = "1")]
    request: String,
    #[prost(uint32, tag = "2")]
    deadline: u32,
    #[prost(string, tag = "3")]
    id: String,
    #[prost(uint32, tag = "4")]
    revision: u32,
    #[prost(message, optional, tag = "5")]
    reply: Option<AttachmentReply>,
}

pub(super) struct Pending {
    pub(super) expires: u32,
    request: String,
    expected: Option<AttachmentCard>,
    result: Option<AttachmentReply>,
}

pub(super) struct Transit {
    route: Route,
    frame: Frame,
    next: u32,
}

impl Transit {
    pub(super) fn references(&self, id: &str) -> bool {
        self.frame
            .reply
            .as_ref()
            .is_some_and(|r| r.cards.iter().any(|c| c.id == id))
    }
    pub(super) fn valid(&self, at: u32, offers: &BTreeMap<String, Offer>) -> bool {
        self.frame.deadline > at
            && self.frame.reply.as_ref().is_none_or(|r| {
                r.cards.iter().all(|card| {
                    offers
                        .get(&card.id)
                        .is_some_and(|o| o.route == self.route && o.card == *card)
                })
            })
    }
}

impl Exchange {
    fn enqueue(&mut self, conn: &Connection, route: Route, frame: Frame) -> Result<(), String> {
        if self.outgoing.len() >= LIMIT * 2 {
            return Err("附件请求较多，请稍后再试。".into());
        }
        let token: String = conn
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        self.outgoing.insert(
            token,
            Transit {
                route,
                frame,
                next: 0,
            },
        );
        Ok(())
    }

    pub(super) fn deliveries(
        &mut self,
        owner: &str,
        dir: &AccountDirectory,
        at: u32,
    ) -> Vec<remote::DispatchItem> {
        self.expire(at);
        let mut items = Vec::new();
        // Disconnecting requires fresh user intent; do not put an earlier
        // plaintext answer back on the wire after a reconnect.
        self.outgoing.retain(|_, p| p.route.online(owner, dir));
        self.pending.retain(|r, _| r.online(owner, dir));
        self.index.retain(|r, _| r.online(owner, dir));
        for (id, packet) in self
            .outgoing
            .iter_mut()
            .filter(|(_, p)| p.next <= at)
            .take(4)
        {
            packet.next = at + 2;
            items.push(remote::DispatchItem {
                id: id.clone(),
                peer: packet.route.peer.clone(),
                kind: ATTACHMENT_KIND.into(),
                expires: packet.frame.deadline,
                body: packet.frame.encode_to_vec(),
            });
        }
        items
    }

    pub(crate) fn acknowledge(&mut self, owner: &str, peer: &str, id: &str) -> bool {
        if self
            .outgoing
            .get(id)
            .is_some_and(|p| p.route.owner == owner && p.route.peer == peer)
        {
            self.outgoing.remove(id);
            return true;
        }
        false
    }

    pub(crate) fn wake(&mut self, owner: &str, peer: &str) {
        for packet in self
            .outgoing
            .values_mut()
            .filter(|p| p.route.owner == owner && p.route.peer == peer)
        {
            packet.next = 0;
        }
    }

    pub(super) fn drop_peer(&mut self, route: &Route) {
        self.outgoing.retain(|_, p| !p.route.same_peer(route));
        self.pending.retain(|r, _| !r.same_peer(route));
        self.index.retain(|r, _| !r.same_peer(route));
    }

    pub(super) fn cancel(&mut self, route: &Route, request: &str) {
        self.pending
            .retain(|r, p| !r.same_peer(route) || p.request != request);
        self.outgoing.retain(|_, p| {
            p.frame.reply.is_some() || !p.route.same_peer(route) || p.frame.request != request
        });
    }

    pub(super) fn start(
        &mut self,
        conn: &Connection,
        route: Route,
        op: &AttachmentCommand,
        id: &str,
        at: u32,
    ) -> Result<AttachmentReply, String> {
        if self.pending.len() >= LIMIT || self.pending.contains_key(&route) {
            return Err("请等待当前附件请求结束。".into());
        }
        let expected = if op.action() == AttachmentOpen {
            let Some(card) = self.index.get(&route).and_then(|v| {
                v.iter()
                    .find(|c| c.id == op.id && c.revision == op.revision)
            }) else {
                return Ok(result(AttachmentExpired));
            };
            Some(card.clone())
        } else {
            None
        };
        let deadline = at + WINDOW;
        self.enqueue(
            conn,
            route.clone(),
            Frame {
                request: id.into(),
                deadline,
                id: op.id.clone(),
                revision: op.revision,
                reply: None,
            },
        )?;
        self.pending.insert(
            route,
            Pending {
                request: id.into(),
                expires: deadline,
                expected,
                result: None,
            },
        );
        Ok(AttachmentReply {
            request_id: id.into(),
            ..result(AttachmentPending)
        })
    }

    pub(super) fn poll(&mut self, route: &Route, id: &str, at: u32) -> AttachmentReply {
        let Some(pending) = self.pending.get_mut(route).filter(|p| p.request == id) else {
            return result(AttachmentExpired);
        };
        let Some(mut response) = pending.result.take() else {
            return AttachmentReply {
                request_id: id.into(),
                ..result(AttachmentPending)
            };
        };
        // The lease only becomes shorter while the answer is in flight.
        response.lease_seconds = response
            .lease_seconds
            .min(pending.expires.saturating_sub(at));
        if pending.expected.is_none() && response.state() == AttachmentReady {
            self.index.insert(route.clone(), response.cards.clone());
        }
        self.cancel(route, id);
        response.request_id = id.into();
        response
    }

    fn accept(&mut self, route: &Route, frame: &Frame, answer: AttachmentReply, at: u32) {
        let Some(query) = self
            .pending
            .get_mut(route)
            .filter(|p| p.request == frame.request && p.result.is_none())
        else {
            return;
        };
        if !answer.request_id.is_empty()
            || answer.cards.len() > LIMIT
            || frame.deadline > query.expires
        {
            return;
        }
        let empty =
            answer.cards.is_empty() && answer.content.is_empty() && answer.lease_seconds == 0;
        let valid = match answer.state() {
            AttachmentDenied | AttachmentExpired => empty,
            AttachmentReady if (1..=LEASE).contains(&answer.lease_seconds) => {
                let mut ids = HashSet::new();
                let listed = answer
                    .cards
                    .iter()
                    .all(|c| valid_card(c, at) && ids.insert(&c.id) && frame.deadline <= c.expires);
                listed
                    && match &query.expected {
                        Some(card) => {
                            answer.cards.as_slice() == std::slice::from_ref(card)
                                && matches_body(card, &answer.content)
                        }
                        None => answer.content.is_empty(),
                    }
            }
            _ => false,
        };
        if !valid {
            return;
        }
        query.expires = frame.deadline.min(at + LEASE);
        query.result = Some(answer);
        self.outgoing.retain(|_, v| {
            v.route != *route || v.frame.reply.is_some() || v.frame.request != frame.request
        });
    }

    pub(super) fn receive(
        &mut self,
        conn: &Connection,
        route: Route,
        mut frame: Frame,
        source_host: bool,
        at: u32,
    ) -> Result<(), String> {
        if !hex(&frame.request, 32) || frame.deadline <= at || frame.deadline > at + WINDOW {
            return Ok(());
        }
        if let Some(reply) = frame.reply.take() {
            if frame.id.is_empty() && frame.revision == 0 {
                self.accept(&route, &frame, reply, at);
            }
            return Ok(());
        }
        if !source_host
            || self.outgoing.values().any(|p| {
                p.route == route && p.frame.reply.is_some() && p.frame.request == frame.request
            })
        {
            return Ok(());
        }
        let response = if frame.id.is_empty() && frame.revision == 0 {
            self.listing(&route)
        } else if hex(&frame.id, 32) && frame.revision > 0 {
            if let Some(offer) = self
                .offers
                .get(&frame.id)
                .filter(|o| o.route == route && o.card.revision == frame.revision)
            {
                AttachmentReply {
                    cards: vec![offer.card.clone()],
                    content: offer.preview.bytes.clone(),
                    lease_seconds: LEASE.min(offer.card.expires.saturating_sub(at)),
                    ..result(AttachmentReady)
                }
            } else {
                result(AttachmentDenied)
            }
        } else {
            return Ok(());
        };
        let until = frame.deadline.min(at + LEASE);
        let deadline = response.cards.iter().fold(until, |n, c| n.min(c.expires));
        if deadline > at && self.outgoing.len() < LIMIT * 2 {
            self.enqueue(
                conn,
                route,
                Frame {
                    request: frame.request,
                    deadline,
                    reply: Some(response),
                    ..Default::default()
                },
            )?;
        }
        Ok(())
    }
}
