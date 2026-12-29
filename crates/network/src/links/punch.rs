//! Bind a UDP socket obtained from NAT hole punching to the existing QUIC
//! mTLS transport. Hole punching only proves reachability; trust still comes
//! exclusively from the verified space routes and pinned leaf certificates.
use super::*;
use crate::punch::server_endpoint_on;

impl Links {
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
        let endpoint = server_endpoint_on(socket, self.server_config()?)?;
        let server = Server::from_endpoint(endpoint.clone(), true)?;
        self.punch_servers.push(server);
        self.punch_endpoints.insert(id, (peer_addr, endpoint));
        Ok(())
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
        if peer_addr.port() == 0
            || peer_id.len() != 64
            || !peer_id.bytes().all(|b| b.is_ascii_hexdigit())
        {
            return Err(INVALID.into());
        }
        if self.punch_endpoints.contains_key(peer_id) {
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
        let endpoint = server_endpoint_on(socket, config)?;
        let server = Server::from_endpoint(endpoint.clone(), true)?;
        self.punch_servers.push(server);
        self.punch_endpoints
            .insert(peer_id.to_owned(), (peer_addr, endpoint));
        Ok(())
    }

    /// Join a Supabase-authenticated invitation over an established punched
    /// UDP socket instead of dialing the invitation's LAN endpoint. The strict
    /// LAN `JoinSpace` control action is unchanged; only this method relaxes
    /// the endpoint IP check, and `Claim` still requires the exact ticket and
    /// manager certificate pin over mTLS-verified QUIC.
    pub fn join_space_via_punched(
        &mut self,
        code: &str,
        peer_remote: SocketAddrV4,
        socket: UdpSocket,
    ) -> Result<(), String> {
        self.expire();
        if self.retirement.is_some()
            || self.offer.is_some()
            || self.joining.is_some()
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
        let endpoint = server_endpoint_on(socket, server_config)?;
        let server = Server::from_endpoint(endpoint.clone(), true)?;
        self.punch_servers.push(server);
        let owner_id = fingerprint(&inv.manager_certificate);
        self.punch_endpoints
            .insert(owner_id, (peer_remote, endpoint));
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
            punch_remote: Some(peer_remote),
            ticket: Some(inv.ticket),
            deadline: Instant::now() + Duration::from_secs(seconds),
        });
        self.next = Instant::now();
        self.change += 1;
        self.notice.clear();
        Ok(())
    }

    #[cfg(test)]
    pub fn set_test_bind(&mut self, addr: SocketAddrV4) {
        self.bind = Some(addr);
    }
}
