//! Optional Host transport. Discovery is untrusted and never grants membership.
pub mod account;
pub mod direct;
pub use onagents_mail::{directory, envelope, live};
pub mod links;
pub mod punch;
pub mod realtime;
pub mod sync;
use onagents_core::wire::{DeviceProfile, DiscoveryView, NearbyDevice};
use serde::{Deserialize, Serialize};
use socket2::{Domain, Socket, Type};
use std::{
    collections::BTreeMap,
    io,
    net::{Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket},
    time::{Duration, Instant},
};

const GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 76, 65);
const PORT: u16 = 47718;
const LIFETIME: Duration = Duration::from_secs(120);
const INTERVAL: Duration = Duration::from_secs(3);
const FORGET: Duration = Duration::from_secs(12);
const MAX_PEERS: usize = 16;
const MAGIC: &str = "onagents.nearby/1";

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Beacon {
    protocol: String,
    token: String,
    name: String,
    platform: String,
}

impl Beacon {
    fn parse(bytes: &[u8], own: &str) -> Option<NearbyDevice> {
        if bytes.len() > 320 {
            return None;
        }
        let b: Self = serde_json::from_slice(bytes).ok()?;
        if b.protocol != MAGIC
            || b.token == own
            || b.token.len() != 32
            || !b.token.bytes().all(|c| c.is_ascii_hexdigit())
            || !onagents_core::device::valid_profile(&b.name, &b.platform)
        {
            return None;
        }
        Some(NearbyDevice {
            name: b.name,
            platform: b.platform,
            token: b.token,
        })
    }
}

pub struct Discovery {
    pub id: String,
    socket: UdpSocket,
    #[cfg(target_os = "macos")]
    sender: UdpSocket,
    destination: SocketAddrV4,
    token: String,
    message: Vec<u8>,
    started: Instant,
    last_sent: Instant,
    peers: BTreeMap<String, (Instant, NearbyDevice)>,
    loopback: bool,
}

impl Discovery {
    pub fn open(id: String, device: &DeviceProfile) -> io::Result<Self> {
        // UDP connect resolves the outbound interface locally without sending.
        let route = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))?;
        route.connect((GROUP, PORT))?;
        let SocketAddr::V4(address) = route.local_addr()? else {
            return Err(io::ErrorKind::AddrNotAvailable.into());
        };
        if !address.ip().is_private() && !address.ip().is_link_local() {
            return Err(io::ErrorKind::AddrNotAvailable.into());
        }
        Self::bind(id, device, *address.ip(), PORT)
    }

    fn bind(
        id: String,
        device: &DeviceProfile,
        interface: Ipv4Addr,
        port: u16,
    ) -> io::Result<Self> {
        let mut bytes = [0u8; 16];
        getrandom::getrandom(&mut bytes).map_err(|_| io::Error::other("无法生成发现标识。"))?;
        let token = format!("{:032x}", u128::from_be_bytes(bytes));
        let message = serde_json::to_vec(&Beacon {
            protocol: MAGIC.into(),
            token: token.clone(),
            name: device.name.clone(),
            platform: device.platform.clone(),
        })?;
        if Beacon::parse(&message, "").is_none() {
            return Err(io::ErrorKind::InvalidData.into());
        }
        let socket = Socket::new(Domain::IPV4, Type::DGRAM, None)?;
        socket.set_reuse_address(true)?;
        #[cfg(target_os = "macos")]
        socket.set_reuse_port(true)?;
        #[cfg(not(target_os = "macos"))]
        {
            socket.set_multicast_ttl_v4(1)?;
            socket.set_multicast_loop_v4(true)?;
            socket.set_multicast_if_v4(&interface)?;
        }
        #[cfg(target_os = "linux")]
        socket.set_multicast_all_v4(false)?;
        // Bind only to the group, not to unsolicited unicast datagrams.
        socket.bind(&SocketAddrV4::new(GROUP, port).into())?;
        socket.join_multicast_v4(&GROUP, &interface)?;
        socket.set_nonblocking(true)?;
        let socket: UdpSocket = socket.into();
        let destination = SocketAddrV4::new(GROUP, socket.local_addr()?.port());

        // macOS cannot send from a socket bound to the multicast group address
        // (send_to returns EADDRNOTAVAIL). Keep the receive socket group-bound
        // and use a separate socket bound to this interface's unicast address.
        #[cfg(target_os = "macos")]
        let sender = {
            let tx = Socket::new(Domain::IPV4, Type::DGRAM, None)?;
            tx.set_reuse_address(true)?;
            tx.set_reuse_port(true)?;
            tx.set_nonblocking(true)?;
            tx.set_multicast_ttl_v4(1)?;
            tx.set_multicast_loop_v4(true)?;
            tx.set_multicast_if_v4(&interface)?;
            tx.bind(&SocketAddrV4::new(interface, destination.port()).into())?;
            UdpSocket::from(tx)
        };
        let started = Instant::now();
        let discovery = Self {
            id,
            socket,
            #[cfg(target_os = "macos")]
            sender,
            destination,
            token,
            message,
            started,
            last_sent: started,
            peers: BTreeMap::new(),
            loopback: interface.is_loopback(),
        };
        discovery.advertise()?;
        Ok(discovery)
    }

    fn advertise(&self) -> io::Result<usize> {
        #[cfg(target_os = "macos")]
        let tx = &self.sender;
        #[cfg(not(target_os = "macos"))]
        let tx = &self.socket;
        tx.send_to(&self.message, self.destination)
    }

    fn receive(&mut self, now: Instant) {
        let mut buffer = [0u8; 321];
        // Keep peer traffic from starving the single-writer task loop.
        for _ in 0..16 {
            let Ok((len, SocketAddr::V4(sender))) = self.socket.recv_from(&mut buffer) else {
                break;
            };
            let ip = sender.ip();
            if sender.port() != self.destination.port()
                || !(ip.is_private() || ip.is_link_local() || (self.loopback && ip.is_loopback()))
            {
                continue;
            }
            let Some(peer) = Beacon::parse(&buffer[..len], &self.token) else {
                continue;
            };
            if self.peers.len() < MAX_PEERS || self.peers.contains_key(&peer.token) {
                self.peers.insert(peer.token.clone(), (now, peer));
            }
        }
    }

    pub fn tick(&mut self) -> bool {
        let now = Instant::now();
        if now.duration_since(self.started) >= LIFETIME {
            return false;
        }
        if now.duration_since(self.last_sent) >= INTERVAL {
            if self.advertise().is_err() {
                return false;
            }
            self.last_sent = now;
        }
        self.peers
            .retain(|_, (seen, _)| now.duration_since(*seen) < FORGET);
        self.receive(now);
        true
    }

    pub fn view(&self) -> DiscoveryView {
        DiscoveryView {
            activity_id: self.id.clone(),
            seconds_left: LIFETIME
                .as_secs()
                .saturating_sub(self.started.elapsed().as_secs()) as u32,
            nearby: self.peers.values().map(|(_, p)| p.clone()).collect(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn profile(name: &str) -> DeviceProfile {
        DeviceProfile {
            id: "fixed-private-profile".into(),
            name: name.into(),
            platform: "Linux".into(),
            architecture: "private-architecture".into(),
            revision: 8,
        }
    }
    #[test]
    fn beacons_are_untrusted_bounded_and_cannot_carry_commands() {
        let token = "a".repeat(32);
        let mut b = serde_json::json!({"protocol":MAGIC,"name":"书房电脑","platform":"Linux","token":token});
        let parse = |b: &serde_json::Value| Beacon::parse(&serde_json::to_vec(b).unwrap(), "");
        assert!(parse(&b).is_some());
        assert!(Beacon::parse(&serde_json::to_vec(&b).unwrap(), &token).is_none());
        b["command"] = "START".into();
        assert!(parse(&b).is_none());
        b.as_object_mut().unwrap().remove("command");
        for invalid in ["", "名字\n换行", " \u{202e}已配对", &"a".repeat(33)] {
            b["name"] = invalid.into();
            assert!(parse(&b).is_none());
        }
        assert!(Beacon::parse(&[0; 321], "").is_none());
    }

    // Explicit integration test. No veth, external interface or peer required.
    #[test]
    #[ignore = "requires IPv4 multicast on the loopback interface"]
    fn discovery_loopback_only() {
        let mut a =
            Discovery::bind("one".into(), &profile("书房电脑"), Ipv4Addr::LOCALHOST, 0).unwrap();
        let mut b = Discovery::bind(
            "two".into(),
            &profile("随身电脑"),
            Ipv4Addr::LOCALHOST,
            a.destination.port(),
        )
        .unwrap();
        a.last_sent -= INTERVAL;
        assert!(a.tick() && b.tick());
        assert_ne!(a.token, b.token);
        assert_eq!(a.view().nearby[0].name, "随身电脑");
        assert_eq!(b.view().nearby[0].name, "书房电脑");
        assert!(!String::from_utf8_lossy(&a.message).contains("private"));
        for (seen, _) in a.peers.values_mut() {
            *seen -= FORGET;
        }
        assert!(a.tick() && a.peers.is_empty());
        a.started -= LIFETIME;
        assert!(!a.tick());
    }
}
