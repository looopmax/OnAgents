//! A fresh same-account directory can suggest an address for the manager
//! we already trust. Only an authenticated roster commits the change.
use super::*;

const HINT_COOLDOWN: Duration = Duration::from_secs(12);

fn usable_on_subnet(peer: Ipv4Addr, local: Ipv4Addr, mask: Ipv4Addr) -> bool {
    let bits = u32::from(mask);
    let prefix = bits.leading_ones();
    if !(8..=30).contains(&prefix)
        || prefix != bits.count_ones()
        || !allowed(peer, false)
        || !allowed(local, false)
        || peer == local
    {
        return false;
    }
    let network = u32::from(local) & bits;
    let destination = u32::from(peer);
    destination & bits == network && destination != network && destination != network | !bits
}

fn on_lan(remote: SocketAddrV4, interfaces: &[if_addrs::Interface]) -> bool {
    if remote.port() != PORT
        || interfaces
            .iter()
            .any(|i| i.ip() == std::net::IpAddr::V4(*remote.ip()))
    {
        return false;
    }
    // Ask the OS which local address would actually be used. UDP connect
    // here selects a route without sending data.
    let Ok(sock) = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)) else {
        return false;
    };
    if sock.connect(remote).is_err() {
        return false;
    }
    let Ok(SocketAddr::V4(local)) = sock.local_addr() else {
        return false;
    };
    interfaces.iter().any(|i| {
        matches!(&i.addr, if_addrs::IfAddr::V4(a) if i.is_oper_up() && !i.is_loopback()
            && a.ip == *local.ip() && usable_on_subnet(*remote.ip(),a.ip,a.netmask))
    })
}

impl Links {
    /// Preflight the listener before dropping any usable sockets. The probe
    /// itself uses the original space, pinned key and membership, just as
    /// the local "update address" action does.
    pub(super) fn begin_probe(&mut self, address: String) -> Result<(), String> {
        if self.needs_listener() {
            if let Some(server) = self.prepare_listener(&address)? {
                self.server = Some(server);
            }
        }
        self.reset_connection();
        self.route_probe = Some(RouteProbe {
            endpoint: address,
            deadline: Instant::now() + ONLINE,
        });
        Ok(())
    }

    pub(crate) fn needs_lan_hint(&self) -> bool {
        self.book.role() == HostRole::Participant
            && !self.book.paused
            && self.retirement.is_none()
            && self.joining.is_none()
            && self.route_probe.is_none()
            && !self.client.busy()
            && self.last_sync.is_none()
            && (self.failures > 0 || (self.needs_listener() && self.server.is_none()))
            && !self.punch_endpoints.contains_key(&self.book.manager_id)
            && self
                .last_hint
                .is_none_or(|(time, _)| time.elapsed() >= HINT_COOLDOWN)
    }

    pub(crate) fn suggest_manager_addresses(
        &mut self,
        manager: &str,
        space: &str,
        endpoints: &[String],
    ) {
        if !self.needs_lan_hint() || manager != self.book.manager_id || space != self.book.space_id
        {
            return;
        }
        let round = self.last_hint.map_or(0, |(_, n)| n.wrapping_add(1));
        self.last_hint = Some((Instant::now(), round));
        let Ok(interfaces) = if_addrs::get_if_addrs() else {
            return;
        };
        let mut candidates = Vec::new();
        for text in endpoints.iter().take(16) {
            let Ok(addr) = self.remote(text) else {
                continue;
            };
            if addr.to_string() == self.book.endpoint || candidates.contains(&addr) {
                continue;
            }
            if on_lan(addr, &interfaces)
                || (cfg!(test)
                    && self.bind.is_some_and(|b| b.ip().is_loopback())
                    && addr.ip().is_loopback())
            {
                candidates.push(addr);
            }
        }
        if candidates.is_empty() {
            return;
        }
        // One address at a time, alternating with the previously saved route.
        let candidate = candidates[round % candidates.len()];
        if self.begin_probe(candidate.to_string()).is_ok() {
            self.change += 1;
            self.notice.clear();
            self.reconfigure();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn suggestions_must_be_direct_unicast_addresses_on_the_current_private_subnet() {
        let address = |s: &str| s.parse::<Ipv4Addr>().unwrap();
        let ok = |ip, mask| usable_on_subnet(address(ip), address("192.168.8.1"), address(mask));
        assert!(ok("192.168.8.42", "255.255.255.0"));
        for invalid in [
            "192.168.8.0",
            "192.168.8.1",
            "192.168.8.255",
            "192.168.7.12",
            "127.0.0.1",
            "203.0.113.1",
            "10.1.0.2",
        ] {
            assert!(!ok(invalid, "255.255.255.0"));
        }
        assert!(!ok("192.168.8.42", "0.0.0.0"));
        assert!(!ok("192.168.8.42", "255.0.255.0"));
    }
}
