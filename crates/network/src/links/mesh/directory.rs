//! A manager learns the return IP from QUIC, never from a peer-supplied
//! address. The published endpoint is restricted to the LAN Host port.
use super::*;

impl Links {
    pub(in crate::links) fn needs_listener(&self) -> bool {
        !self.book.paused
            && match self.book.role() {
                HostRole::Manager => self.offer.is_some() || self.book.cached().next().is_some(),
                HostRole::Participant => self.participating(),
                _ => false,
            }
    }

    pub(in crate::links) fn listen_address(&self) -> Result<SocketAddrV4, String> {
        self.listen_address_for(self.endpoint())
    }

    fn listen_address_for(&self, endpoint: &str) -> Result<SocketAddrV4, String> {
        if let Some(addr) = self.bind {
            return Ok(addr);
        }
        if self.book.role() != HostRole::Participant {
            return route();
        }
        // Select the interface used to reach this specific manager.
        let remote = self.remote(endpoint)?;
        let sock = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).map_err(|_| NO_ROUTE)?;
        sock.connect(remote).map_err(|_| NO_ROUTE)?;
        match sock.local_addr() {
            Ok(SocketAddr::V4(a)) if allowed(*a.ip(), false) => {
                Ok(SocketAddrV4::new(*a.ip(), PORT))
            }
            _ => Err(NO_ROUTE.into()),
        }
    }

    /// Prepare a participant's listener before changing durable publication
    /// state or interrupting a working connection. Reuse the existing socket
    /// for the same interface. New peers require a fresh roster.
    pub(in crate::links) fn prepare_listener(
        &self,
        endpoint: &str,
    ) -> Result<Option<Server>, String> {
        let addr = self.listen_address_for(endpoint)?;
        if let Some(server) = &self.server {
            let bound = self.remote(&server.address()?)?;
            if bound == addr || (addr.port() == 0 && bound.ip() == addr.ip()) {
                return Ok(None);
            }
        }
        let manager = self.book.binding(&self.book.manager_id).ok_or(INVALID)?;
        let config = self
            .key
            .listener(std::iter::once(manager.certificate.as_slice()), false)?;
        Server::bind(addr, config).map(Some)
    }

    pub(in crate::links) fn agent_port(&self) -> Result<u32, String> {
        if !self.participating() {
            return Ok(0);
        }
        let addr = self.server.as_ref().ok_or(NO_ROUTE)?.address()?;
        Ok(self.remote(&addr)?.port().into())
    }

    pub(in crate::links) fn reported_route(
        &self,
        ip: Ipv4Addr,
        cert: &[u8],
        port: u32,
        agents: Vec<Advert>,
    ) -> Result<Option<Route>, String> {
        if port == 0 && agents.is_empty() {
            return Ok(None);
        }
        if agents.is_empty() || !valid_adverts(&agents) {
            return Err(INVALID.into());
        }
        let addr = SocketAddrV4::new(ip, u16::try_from(port).map_err(|_| INVALID)?);
        let endpoint = addr.to_string();
        // Public/punched routes are accepted only when the reported socket
        // matches the live punched mapping for this exact certificate. LAN
        // routes still go through strict private/link-local validation.
        let punched = self
            .punch_endpoints
            .get(&fingerprint(cert))
            .is_some_and(|(peer_addr, _)| *peer_addr == addr);
        if !punched {
            self.remote(&endpoint).map_err(|_| INVALID)?;
        }
        Ok(Some(Route {
            certificate: cert.to_vec(),
            endpoint,
            agents,
        }))
    }

    pub(in crate::links) fn roster(&self, with_routes: bool) -> Roster {
        let mut roster = self.book.roster(&self.profile, |id| self.fresh(id));
        roster.delivery_version = DELIVERY_VERSION;
        if !with_routes {
            return roster;
        }
        for row in &mut roster.entries {
            row.admission = self.book.admission(&row.host_id).unwrap_or_default();
            if row.host_id == self.book.local_id {
                if self.participating() {
                    row.route =
                        self.server
                            .as_ref()
                            .and_then(|s| s.address().ok())
                            .map(|endpoint| Route {
                                endpoint,
                                certificate: self.key.cert.clone(),
                                agents: self.adverts(),
                            });
                }
            } else if row.online {
                row.route = self.live.get(&row.host_id).and_then(|r| r.route.clone());
            }
        }
        roster
    }

    pub(in crate::links) fn validate_routes(
        &self,
        book: &Book,
        roster: &Roster,
    ) -> Result<Routes, String> {
        if roster
            .entries
            .iter()
            .all(|r| r.admission.is_empty() && r.route.is_none())
        {
            // v0.5 manager or a presence-only session.
            return Ok(Routes::default());
        }
        if roster.delivery_version != DELIVERY_VERSION || !self.participating() {
            return Err(INVALID.into());
        }
        let routes = Routes::verified(book, roster)?;
        for (id, r) in routes.live() {
            let punched = self
                .punch_endpoints
                .get(id)
                .is_some_and(|(peer_addr, _)| peer_addr.to_string() == r.endpoint);
            if !punched {
                self.remote(&r.endpoint).map_err(|_| INVALID)?;
            }
            if !tls::valid_cert(&r.certificate)
                || (id == &book.manager_id
                    && r.endpoint != book.endpoint
                    && !self.punch_endpoints.contains_key(id))
            {
                return Err(INVALID.into());
            }
        }
        Ok(routes)
    }

    pub(in crate::links) fn install_routes(&mut self, routes: Routes) -> Result<(), String> {
        if routes == self.mesh.routes {
            return Ok(());
        }
        // Tear down in-flight streams for all changed or retired routes.
        self.mesh.flights.retain(|id, _| {
            routes.route(id).is_some() && routes.route(id) == self.mesh.routes.route(id)
        });
        self.mesh.routes = routes;
        if self.book.role() == HostRole::Participant {
            self.configure()?;
        }
        Ok(())
    }

    pub(in crate::links) fn verify_manager_routes(&mut self) {
        if !self.participating() {
            return;
        }
        let roster = self.roster(true);
        if let Err(error) = Routes::verified(&self.book, &roster).and_then(|routes| {
            if routes != self.mesh.routes {
                self.commit_directory(self.book.clone(), Some(&routes))?;
            }
            self.install_routes(routes)
        }) {
            self.reset_routes();
            self.mesh.notice = error;
            return;
        }
        self.mesh.verified = Some(Instant::now());
    }
}
