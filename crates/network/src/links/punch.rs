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

    #[cfg(test)]
    pub fn set_test_bind(&mut self, addr: SocketAddrV4) {
        self.bind = Some(addr);
    }
}
