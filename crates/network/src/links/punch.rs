//! Bind a UDP socket obtained from NAT hole punching to the existing QUIC
//! mTLS transport. Hole punching only proves reachability; trust still comes
//! exclusively from the verified space routes and pinned leaf certificates.
use super::*;
use crate::punch::server_endpoint_on;

/// Keep the socket and its accept task in the same map entry. Forgetting
/// a failed or replaced mapping also closes the old listener.
pub(super) struct Lane {
    pub(super) remote: SocketAddrV4,
    pub(super) server: Server,
    pub(super) since: Instant,
}

impl Links {
    fn install_punch(
        &mut self,
        id: String,
        remote: SocketAddrV4,
        socket: UdpSocket,
        config: quinn::ServerConfig,
    ) -> Result<(), String> {
        if self.retirement.is_some()
            || self.book.retired(&id)
            || self.book.paused
            || (self.route_probe.is_some() && id == self.book.manager_id)
        {
            return Err(STALE.into());
        }
        let server = Server::from_endpoint(server_endpoint_on(socket, config)?, true)?;
        self.punch_endpoints.insert(
            id,
            Lane {
                remote,
                server,
                since: Instant::now(),
            },
        );
        Ok(())
    }

    /// Reuse one punched UDP socket for both incoming and outgoing QUIC
    /// connections with `peer_cert`. The peer must already hold a verified
    /// route in this space with the exact same leaf certificate.
    pub fn attach_punched_socket(
        &mut self,
        socket: UdpSocket,
        peer_addr: SocketAddrV4,
        peer_cert: &[u8],
    ) -> Result<(), String> {
        let id = fingerprint(peer_cert);
        let trusted = self.participating()
            && peer_addr.port() != 0
            && tls::valid_cert(peer_cert)
            && self
                .mesh
                .routes
                .route(&id)
                .is_some_and(|route| route.certificate == peer_cert);
        if !trusted {
            return Err("对端证书不在已验证的空间路由中，拒绝绑定打洞连接。".into());
        }
        self.install_punch(id, peer_addr, socket, self.server_config()?)
    }

    pub fn attach_punched_by_id(
        &mut self,
        socket: UdpSocket,
        peer_addr: SocketAddrV4,
        peer_id: &str,
    ) -> Result<(), String> {
        let cert = self
            .mesh
            .routes
            .route(peer_id)
            .filter(|route| fingerprint(&route.certificate) == peer_id)
            .map(|route| route.certificate.clone())
            .ok_or_else(|| "对端不在当前已验证的空间路由中。".to_owned())?;
        self.attach_punched_socket(socket, peer_addr, &cert)
    }

    pub fn punched_peer_ids(&self) -> Vec<String> {
        self.punch_endpoints.keys().cloned().collect()
    }

    pub(crate) fn active_punch_peers(&self) -> std::collections::BTreeSet<String> {
        // Keeping a UDP listener open does not prove that its NAT mapping
        // survived a network change. Allow a new offer after the handshake
        // grace period without tearing down the listener before replacement.
        self.punch_endpoints
            .iter()
            .filter(|(id, lane)| {
                if lane.since.elapsed() < ONLINE || !self.book.contains(id) {
                    return true;
                }
                match self.book.role() {
                    HostRole::Manager => self.live.get(*id).is_some_and(Report::fresh),
                    HostRole::Participant if **id == self.book.manager_id => {
                        self.last_sync.is_some_and(|at| at.elapsed() < ONLINE)
                    }
                    // Participant-to-participant routes have no direct heartbeat.
                    // Their own delivery failures invalidate the lane.
                    _ => true,
                }
            })
            .map(|(id, _)| id.clone())
            .collect()
    }

    pub fn route_peer_ids(&self) -> std::collections::BTreeSet<String> {
        self.mesh.routes.live().map(|(id, _)| id.clone()).collect()
    }

    /// Attach a punched socket to an unrevoked account peer before space routes
    /// exist. Peer trust still comes exclusively from mTLS certificate pinning
    /// and the pairing ticket/roster checks; this only installs the transport.
    pub fn attach_punched_for_account(
        &mut self,
        socket: UdpSocket,
        peer_addr: SocketAddrV4,
        peer_id: &str,
    ) -> Result<(), String> {
        if self.book.retired(peer_id)
            || self.book.requires_manual_pairing() && !self.book.contains(peer_id)
        {
            return Err(STALE.into());
        }
        if peer_addr.port() == 0
            || peer_id.len() != 64
            || !peer_id.bytes().all(|b| b.is_ascii_hexdigit())
        {
            return Err(INVALID.into());
        }
        // A peer may have changed its address while our own socket still
        // appears open. Ignore overlapping attempts from the same round, but
        // let a later negotiation replace the old listener on this side too.
        if self
            .punch_endpoints
            .get(peer_id)
            .is_some_and(|lane| lane.since.elapsed() < ONLINE)
            || self
                .joining
                .as_ref()
                .is_some_and(|j| j.owner.id() == peer_id)
        {
            return Ok(());
        }
        if self.participating() {
            if let Some(cert) = self
                .mesh
                .routes
                .route(peer_id)
                .filter(|route| fingerprint(&route.certificate) == peer_id)
                .map(|route| route.certificate.clone())
            {
                return self.attach_punched_socket(socket, peer_addr, &cert);
            }
        }
        let config = self
            .server_config()
            .or_else(|_| self.key.listener(std::iter::empty(), true))?;
        self.install_punch(peer_id.to_owned(), peer_addr, socket, config)
    }

    /// Join a Supabase-authenticated invitation over an established punched
    /// UDP socket instead of dialing the invitation's LAN endpoint. The strict
    /// LAN `JoinSpace` control action is unchanged; only this method relaxes
    /// the endpoint IP check, and `Claim` still requires the exact ticket and
    /// manager certificate pin over mTLS-verified QUIC.
    pub(crate) fn join_space_via_punched(
        &mut self,
        code: &str,
        peer_remote: SocketAddrV4,
        socket: UdpSocket,
    ) -> Result<(), String> {
        self.expire();
        if self.retirement.is_some()
            || self.offer.is_some()
            || self.joining.is_some()
            || self.book.requires_manual_pairing()
            || self.book.role() != HostRole::Standalone
            || self.book.paused
            || peer_remote.port() == 0
        {
            return Err(STALE.into());
        }
        let inv = self.decode_inner(code, true)?;
        let server_config = self
            .key
            .listener(std::iter::once(inv.manager_certificate.as_slice()), false)?;
        let owner_id = fingerprint(&inv.manager_certificate);
        self.install_punch(owner_id, peer_remote, socket, server_config)?;
        let seconds = inv
            .expires_at
            .saturating_sub(now_secs())
            .clamp(1, WINDOW.as_secs());
        self.joining = Some(Joining {
            owner: Binding {
                certificate: inv.manager_certificate,
                membership_id: fingerprint(&inv.ticket),
            },
            space: inv.space_id,
            endpoint: inv.endpoint,
            retired_manager_id: inv.retired_manager_id,
            punch_remote: Some(peer_remote),
            ticket: Some(inv.ticket),
            deadline: Instant::now() + Duration::from_secs(seconds),
        });
        self.next = Instant::now();
        self.change += 1;
        self.notice.clear();
        Ok(())
    }

    #[cfg(feature = "test-loopback")]
    pub fn bind_ephemeral_loopback_for_test(&mut self) {
        self.bind = Some(SocketAddrV4::new(Ipv4Addr::LOCALHOST, 0));
    }

    #[cfg(test)]
    pub fn set_test_bind(&mut self, addr: SocketAddrV4) {
        self.bind = Some(addr);
    }
}
