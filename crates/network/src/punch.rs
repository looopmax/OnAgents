//! STUN Binding discovery (RFC 5389) and UDP hole punching for Host-to-Host QUIC.
//! A punched path only proves packet reachability. Every QUIC connection on a
//! punched socket still pins the peer certificate and checks space membership.
use futures_util::{stream::FuturesUnordered, StreamExt};
use std::collections::{BTreeMap, BTreeSet};
use std::io;
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};
use std::sync::Arc;
use std::time::Duration;

const MAGIC: u32 = 0x2112_a442;
const MAGIC_BYTES: [u8; 4] = [0x21, 0x12, 0xa4, 0x42];
const BINDING_REQUEST: u16 = 0x0001;
const BINDING_SUCCESS: u16 = 0x0101;
const ATTR_XOR_MAPPED: u16 = 0x0020;
const MAX_DATAGRAM: usize = 512;
const MAX_CANDIDATES: usize = 1024;
const TARGET_BATCH: usize = 16;
const LEARNED_BATCH: usize = 8;
const ROUND_INTERVAL: Duration = Duration::from_millis(120);

/// Desktop Host defaults for public IPv4 mapping discovery.
pub const DEFAULT_STUN_SERVERS: &[&str] = &[
    "stun.cloudflare.com:3478",
    "stun3.l.google.com:19302",
    "stun.miwifi.com:3478",
];

pub fn new_txid() -> io::Result<[u8; 12]> {
    let mut id = [0u8; 12];
    getrandom::getrandom(&mut id).map_err(|_| io::Error::other("无法生成 STUN 事务标识。"))?;
    Ok(id)
}

fn header(kind: u16, length: u16, txid: &[u8; 12]) -> [u8; 20] {
    let mut out = [0u8; 20];
    out[..2].copy_from_slice(&kind.to_be_bytes());
    out[2..4].copy_from_slice(&length.to_be_bytes());
    out[4..8].copy_from_slice(&MAGIC_BYTES);
    out[8..20].copy_from_slice(txid);
    out
}

fn valid_header(packet: &[u8], kind: u16) -> bool {
    packet.len() >= 20
        && u16::from_be_bytes([packet[0], packet[1]]) == kind
        && packet[4..8] == MAGIC_BYTES
        && usize::from(u16::from_be_bytes([packet[2], packet[3]])) == packet.len() - 20
}

pub fn binding_request(txid: &[u8; 12]) -> [u8; 20] {
    header(BINDING_REQUEST, 0, txid)
}

fn txid_of(packet: &[u8]) -> Option<[u8; 12]> {
    packet.get(8..20)?.try_into().ok()
}

pub fn is_binding_request(packet: &[u8]) -> bool {
    valid_header(packet, BINDING_REQUEST)
}

/// XOR-MAPPED-ADDRESS for IPv4 only (8-byte attribute value, 32-byte frame).
pub fn binding_response(mapped: SocketAddrV4, txid: &[u8; 12]) -> Vec<u8> {
    let mut out = header(BINDING_SUCCESS, 12, txid).to_vec();
    let port = mapped.port() ^ (MAGIC >> 16) as u16;
    let addr = u32::from(*mapped.ip()) ^ MAGIC;
    out.extend_from_slice(&ATTR_XOR_MAPPED.to_be_bytes());
    out.extend_from_slice(&8u16.to_be_bytes());
    out.push(0);
    out.push(0x01);
    out.extend_from_slice(&port.to_be_bytes());
    out.extend_from_slice(&addr.to_be_bytes());
    out
}

pub fn parse_mapped_response(packet: &[u8], txid: &[u8; 12]) -> Option<SocketAddrV4> {
    if !valid_header(packet, BINDING_SUCCESS) || packet.get(8..20) != Some(txid.as_slice()) {
        return None;
    }
    let mut offset = 20usize;
    while offset + 4 <= packet.len() {
        let attr = u16::from_be_bytes([packet[offset], packet[offset + 1]]);
        let len = usize::from(u16::from_be_bytes([packet[offset + 2], packet[offset + 3]]));
        let start = offset + 4;
        if start + len > packet.len() {
            return None;
        }
        if attr == ATTR_XOR_MAPPED {
            if len < 8 || packet[start] != 0 || packet[start + 1] != 0x01 {
                return None;
            }
            let port =
                u16::from_be_bytes([packet[start + 2], packet[start + 3]]) ^ (MAGIC >> 16) as u16;
            let ip = u32::from_be_bytes([
                packet[start + 4],
                packet[start + 5],
                packet[start + 6],
                packet[start + 7],
            ]) ^ MAGIC;
            let mapped = SocketAddrV4::new(Ipv4Addr::from(ip), port);
            return (mapped.port() != 0).then_some(mapped);
        }
        offset = start + ((len + 3) & !3);
    }
    None
}

/// Local non-loopback IPv4 interface candidates on the socket's port.
pub fn local_ipv4_candidates(port: u16) -> Vec<SocketAddrV4> {
    let mut set = BTreeSet::new();
    if let Ok(addrs) = if_addrs::get_if_addrs() {
        for iface in addrs {
            if let std::net::IpAddr::V4(ip) = iface.ip() {
                let octets = ip.octets();
                let is_fake_benchmark = octets[0] == 198 && (octets[1] == 18 || octets[1] == 19);
                if !ip.is_loopback()
                    && !ip.is_unspecified()
                    && !is_fake_benchmark
                    && iface.is_oper_up()
                {
                    set.insert(SocketAddrV4::new(ip, port));
                }
            }
        }
    }
    set.into_iter().take(16).collect()
}

// Only known public names can use external DNS. Never disclose private
// deployment names or replace explicitly configured local endpoints.
fn public_stun(name: &str) -> bool {
    matches!(
        name,
        "stun.cloudflare.com"
            | "stun.l.google.com"
            | "stun1.l.google.com"
            | "stun2.l.google.com"
            | "stun3.l.google.com"
            | "stun4.l.google.com"
            | "stun.qq.com"
            | "stun.miwifi.com"
            | "stun.aliyun.com"
            | "stun.stunprotocol.org"
            | "stun.voip.blackberry.com"
    )
}

async fn resolve_stun(server: &str) -> io::Result<Vec<SocketAddr>> {
    let system: Vec<_> = tokio::net::lookup_host(server).await?.collect();
    let Some((host, port)) = server.rsplit_once(':') else {
        return Ok(system);
    };
    let fake_ip = system.iter().any(|addr| match addr.ip() {
        std::net::IpAddr::V4(ip) => matches!(ip.octets(), [198, 18 | 19, ..]),
        _ => false,
    });
    if !public_stun(host) || !fake_ip {
        return Ok(system);
    }
    let port = port.parse::<u16>().map_err(io::Error::other)?;
    Ok(crate::direct::resolve_doh(host)
        .await
        .into_iter()
        .take(2)
        .map(|ip| SocketAddr::from((ip, port)))
        .collect())
}

/// Probe public STUN servers and return this socket's server-reflexive IPv4
/// mappings. Failure to reach STUN returns an empty list so local candidates
/// can still be tried.
pub async fn discover_stun(
    socket: &tokio::net::UdpSocket,
    stun_servers: &[String],
    budget: Duration,
) -> Vec<SocketAddrV4> {
    let lookups = stun_servers
        .iter()
        .take(8)
        .map(|server| resolve_stun(server));
    discover_with_lookups(socket, lookups, budget).await
}

async fn discover_with_lookups<F, A>(
    socket: &tokio::net::UdpSocket,
    lookups: impl IntoIterator<Item = F>,
    budget: Duration,
) -> Vec<SocketAddrV4>
where
    F: std::future::Future<Output = io::Result<A>>,
    A: IntoIterator<Item = SocketAddr>,
{
    let started = tokio::time::Instant::now();
    let deadline = started + budget;
    // Leave at least half the budget for replies even for the last lookup.
    let resolve_by = started + budget / 2;
    let mut lookups: FuturesUnordered<_> = lookups
        .into_iter()
        .map(|lookup| tokio::time::timeout_at(resolve_by, lookup))
        .collect();
    let mut seen = BTreeSet::new();
    let mut pending = BTreeMap::new();
    let mut mapped = Vec::new();
    let mut buf = [0u8; MAX_DATAGRAM];
    // Drive DNS and UDP together. A stalled resolver must not prevent a
    // successful server from being probed or its reply from being consumed.
    while (!lookups.is_empty() || !pending.is_empty()) && tokio::time::Instant::now() < deadline {
        tokio::select! {
            biased;
            _ = tokio::time::sleep_until(deadline) => break,
            resolved = lookups.next(), if !lookups.is_empty() => {
                let Some(Ok(Ok(addrs))) = resolved else { continue };
                for addr in addrs {
                    let SocketAddr::V4(target) = addr else { continue };
                    if target.port() == 0 || !seen.insert(target) {
                        continue;
                    }
                    let Ok(id) = new_txid() else { continue };
                    let request = binding_request(&id);
                    match tokio::time::timeout_at(deadline, socket.send_to(&request, target)).await {
                        Ok(Ok(_)) => { pending.insert(target, id); }
                        Ok(Err(_)) => continue,
                        Err(_) => return mapped,
                    }
                }
            }
            received = socket.recv_from(&mut buf), if !pending.is_empty() => {
                let Ok((len, SocketAddr::V4(from))) = received else { continue };
                let Some(id) = pending.get(&from) else { continue };
                if let Some(addr) = parse_mapped_response(&buf[..len], id) {
                    pending.remove(&from);
                    if !mapped.contains(&addr) {
                        mapped.push(addr);
                    }
                }
            }
        }
    }
    mapped
}

// Retransmit the same challenge to each destination, never across peers.
// A received request alone is insufficient to confirm a learned endpoint.
async fn send_probe(
    socket: &tokio::net::UdpSocket,
    probes: &mut BTreeMap<SocketAddrV4, [u8; 12]>,
    target: SocketAddrV4,
) -> io::Result<()> {
    let id = match probes.get(&target) {
        Some(id) => *id,
        None => new_txid()?,
    };
    socket.send_to(&binding_request(&id), target).await?;
    probes.insert(target, id);
    Ok(())
}

#[derive(Debug)]
pub struct PunchedSocket {
    pub socket: std::net::UdpSocket,
    pub peer: SocketAddrV4,
    pub confirmed: Vec<SocketAddrV4>,
}

/// Exchange STUN Binding probes with a peer over the supplied UDP socket until
/// a bidirectional reply round-trip completes, then hand the SAME socket back
/// for QUIC to bind. Both peers must run this concurrently once they have
/// exchanged candidate lists.
pub async fn punch_udp(
    socket: tokio::net::UdpSocket,
    peer_candidates: &[SocketAddrV4],
    budget: Duration,
) -> io::Result<PunchedSocket> {
    let SocketAddr::V4(local) = socket.local_addr()? else {
        return Err(io::Error::new(
            io::ErrorKind::Unsupported,
            "仅支持 IPv4 打洞。",
        ));
    };
    let mut probes = BTreeMap::new();
    let mut targets = Vec::new();
    for candidate in peer_candidates.iter().take(MAX_CANDIDATES) {
        let candidate = SocketAddrV4::new(*candidate.ip(), candidate.port());
        if candidate.port() != 0 && candidate != local && !targets.contains(&candidate) {
            targets.push(candidate);
        }
    }
    if targets.is_empty() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "没有可打洞的对端候选地址。",
        ));
    }

    let started = std::time::Instant::now();
    let deadline = started + budget;
    let mut confirmed: Vec<SocketAddrV4> = Vec::new();
    let mut first_confirmed: Option<std::time::Instant> = None;
    let mut learned: Vec<SocketAddrV4> = Vec::new();
    let mut target_cursor = 0usize;
    let mut denied_sends = 0usize;
    let mut sends = 0usize;
    let mut learned_cursor = 0usize;
    let mut last_send = std::time::Instant::now() - Duration::from_millis(200);
    let mut buf = [0u8; MAX_DATAGRAM];

    while std::time::Instant::now() < deadline {
        if !confirmed.is_empty()
            && first_confirmed.is_some_and(|at| at.elapsed() >= Duration::from_millis(100))
        {
            break;
        }
        if last_send.elapsed() >= ROUND_INTERVAL {
            // Pace probing to at most 24 packets per 120ms (<=200 pkt/s) while
            // prioritizing peer-reflexive `learned` sources every round and
            // advancing a contiguous target slice so every static target is
            // reached within ceil(targets.len() / TARGET_BATCH) rounds.
            let mut batch: Vec<SocketAddrV4> = Vec::new();
            if !learned.is_empty() {
                let count = LEARNED_BATCH.min(learned.len());
                for i in 0..count {
                    let addr = learned[(learned_cursor + i) % learned.len()];
                    if !batch.contains(&addr) {
                        batch.push(addr);
                    }
                }
                learned_cursor = (learned_cursor + count) % learned.len();
            }
            if !targets.is_empty() {
                let count = TARGET_BATCH.min(targets.len());
                for i in 0..count {
                    let addr = targets[(target_cursor + i) % targets.len()];
                    if !batch.contains(&addr) {
                        batch.push(addr);
                    }
                }
                target_cursor = (target_cursor + count) % targets.len();
            }
            for target in &batch {
                sends += 1;
                if send_probe(&socket, &mut probes, *target)
                    .await
                    .is_err_and(|e| e.kind() == io::ErrorKind::PermissionDenied)
                {
                    denied_sends += 1;
                }
            }
            last_send = std::time::Instant::now();
        }
        let slice = Duration::from_millis(40);
        if let Ok(Ok((len, from))) = tokio::time::timeout(slice, socket.recv_from(&mut buf)).await {
            let packet = &buf[..len];
            if let SocketAddr::V4(sender) = from {
                if sender.port() != 0 && sender != local {
                    if probes
                        .get(&sender)
                        .is_some_and(|id| parse_mapped_response(packet, id).is_some())
                    {
                        if !confirmed.contains(&sender) {
                            confirmed.push(sender);
                            if first_confirmed.is_none() {
                                first_confirmed = Some(std::time::Instant::now());
                            }
                        }
                    } else if is_binding_request(packet) {
                        if !learned.contains(&sender) {
                            if learned.len() >= MAX_CANDIDATES {
                                let retired = learned.remove(0);
                                if !targets.contains(&retired) {
                                    probes.remove(&retired);
                                }
                            }
                            learned.push(sender);
                        }
                        let _ = send_probe(&socket, &mut probes, sender).await;
                        if let Some(their_txid) = txid_of(packet) {
                            let _ = socket
                                .send_to(
                                    &binding_response(sender, &their_txid),
                                    SocketAddr::V4(sender),
                                )
                                .await;
                        }
                    }
                }
            }
        }
    }

    if let Some(peer) = confirmed.first().copied() {
        let socket = socket.into_std()?;
        socket.set_nonblocking(true)?;
        Ok(PunchedSocket {
            socket,
            peer,
            confirmed,
        })
    } else if sends > 0 && sends == denied_sends {
        Err(io::ErrorKind::PermissionDenied.into())
    } else {
        Err(io::Error::new(
            io::ErrorKind::TimedOut,
            "NAT 打洞未收到对端响应，可能是对称型 NAT 或运营商严格限制。",
        ))
    }
}

pub fn client_endpoint_on(socket: std::net::UdpSocket) -> Result<quinn::Endpoint, String> {
    socket
        .set_nonblocking(true)
        .map_err(|_| "无法配置打洞网络套接字。".to_owned())?;
    quinn::Endpoint::new(
        quinn::EndpointConfig::default(),
        None,
        socket,
        Arc::new(quinn::TokioRuntime),
    )
    .map_err(|_| "无法在打洞套接字上启动 QUIC 客户端。".to_owned())
}

pub fn server_endpoint_on(
    socket: std::net::UdpSocket,
    config: quinn::ServerConfig,
) -> Result<quinn::Endpoint, String> {
    socket
        .set_nonblocking(true)
        .map_err(|_| "无法配置打洞网络套接字。".to_owned())?;
    quinn::Endpoint::new(
        quinn::EndpointConfig::default(),
        Some(config),
        socket,
        Arc::new(quinn::TokioRuntime),
    )
    .map_err(|_| "无法在打洞套接字上启动 QUIC 监听。".to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn public_fallback_keeps_private_endpoints_local() {
        assert!(!public_stun("stun.cloudflare.com.internal"));
        assert!(!public_stun("custom.internal"));
        for endpoint in ["127.0.0.1:3478", "198.18.0.4:3478", "192.168.0.2:3478"] {
            assert_eq!(
                resolve_stun(endpoint).await.unwrap(),
                vec![endpoint.parse::<SocketAddr>().unwrap()]
            );
        }
    }

    #[test]
    fn stun_binding_roundtrip_and_strict_validation() {
        let txid = [7u8; 12];
        let req = binding_request(&txid);
        assert!(is_binding_request(&req));
        assert_eq!(req.len(), 20);

        let mapped: SocketAddrV4 = "203.0.113.7:54321".parse().unwrap();
        let resp = binding_response(mapped, &txid);
        assert!(!is_binding_request(&resp));
        assert_eq!(parse_mapped_response(&resp, &txid), Some(mapped));

        assert_eq!(parse_mapped_response(&resp, &[8u8; 12]), None);
        let mut bad_magic = resp.clone();
        bad_magic[4] ^= 0xff;
        assert_eq!(parse_mapped_response(&bad_magic, &txid), None);
        assert_eq!(parse_mapped_response(&resp[..30], &txid), None);
        assert_eq!(parse_mapped_response(&req, &txid), None);

        let mut zero_port = resp.clone();
        let raw: [u8; 2] = ((MAGIC >> 16) as u16).to_be_bytes();
        zero_port[26] = raw[0];
        zero_port[27] = raw[1];
        assert_eq!(parse_mapped_response(&zero_port, &txid), None);

        let mut bad_len = resp.clone();
        bad_len[2] = 0;
        bad_len[3] = 10;
        assert_eq!(parse_mapped_response(&bad_len, &txid), None);
    }

    #[tokio::test]
    async fn discover_stun_reads_mapped_from_mock_server() {
        let server = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let server_addr = server.local_addr().unwrap();
        let expected: SocketAddrV4 = "198.51.100.42:40000".parse().unwrap();
        let handle = tokio::spawn(async move {
            let mut buf = [0u8; 512];
            if let Ok(Ok((len, peer))) =
                tokio::time::timeout(Duration::from_secs(2), server.recv_from(&mut buf)).await
            {
                if is_binding_request(&buf[..len]) {
                    if let Some(txid) = txid_of(&buf[..len]) {
                        let _ = server
                            .send_to(&binding_response(expected, &txid), peer)
                            .await;
                    }
                }
            }
        });
        let client = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let found = discover_stun(
            &client,
            &[server_addr.to_string()],
            Duration::from_millis(600),
        )
        .await;
        handle.await.unwrap();
        assert_eq!(found, vec![expected]);
    }

    async fn localhost() -> tokio::net::UdpSocket {
        tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap()
    }

    async fn receive_probe(socket: &tokio::net::UdpSocket) -> (SocketAddr, [u8; 12]) {
        let mut request = [0u8; MAX_DATAGRAM];
        let (len, client) =
            tokio::time::timeout(Duration::from_secs(2), socket.recv_from(&mut request))
                .await
                .unwrap()
                .unwrap();
        assert!(is_binding_request(&request[..len]));
        (client, txid_of(&request[..len]).unwrap())
    }

    #[tokio::test]
    async fn discover_keeps_valid_mapping_while_another_lookup_stalls() {
        let server = localhost().await;
        let client = localhost().await;
        let addr = server.local_addr().unwrap();
        let mapped = "198.51.100.22:40700".parse().unwrap();
        // Deterministic, offline DNS outcomes: stalled, failed, then valid.
        let lookups = (0..3).map(|n| async move {
            match n {
                0 => std::future::pending().await,
                1 => Err(io::ErrorKind::NotFound.into()),
                _ => Ok([addr, addr]),
            }
        });
        let (found, ()) = tokio::join!(
            discover_with_lookups(&client, lookups, Duration::from_millis(600)),
            async {
                let (peer, id) = receive_probe(&server).await;
                server
                    .send_to(&binding_response(mapped, &id), peer)
                    .await
                    .unwrap();
            }
        );
        assert_eq!(found, vec![mapped]);
    }

    #[tokio::test]
    async fn discover_matches_each_transaction_to_its_exact_udp_endpoint() {
        let a = localhost().await;
        let b = localhost().await;
        let unrelated = localhost().await;
        let client = localhost().await;
        let servers = [
            a.local_addr().unwrap().to_string(),
            b.local_addr().unwrap().to_string(),
        ];
        let wrong = "198.51.100.99:50000".parse().unwrap();
        let original = "198.51.100.1:50001".parse().unwrap();
        let other = "198.51.100.2:50002".parse().unwrap();
        let (mut found, ()) = tokio::join!(
            discover_stun(&client, &servers, Duration::from_secs(1)),
            async {
                let (peer, first) = receive_probe(&a).await;
                let (_, second) = receive_probe(&b).await;
                assert_ne!(first, second);
                unrelated
                    .send_to(&binding_response(wrong, &first), peer)
                    .await
                    .unwrap();
                a.send_to(&binding_response(wrong, &second), peer)
                    .await
                    .unwrap();
                b.send_to(&binding_response(wrong, &first), peer)
                    .await
                    .unwrap();
                a.send_to(&binding_response(original, &first), peer)
                    .await
                    .unwrap();
                a.send_to(&binding_response(wrong, &first), peer)
                    .await
                    .unwrap();
                b.send_to(&binding_response(other, &second), peer)
                    .await
                    .unwrap();
            }
        );
        found.sort();
        assert_eq!(found, vec![original, other]);
    }

    #[tokio::test]
    async fn punch_does_not_confirm_a_different_sender_with_a_replayed_id() {
        let a = localhost().await;
        let b = localhost().await;
        let own = localhost().await;
        let SocketAddr::V4(target) = a.local_addr().unwrap() else {
            unreachable!()
        };
        let SocketAddr::V4(decoy) = b.local_addr().unwrap() else {
            unreachable!()
        };
        let targets = [target, decoy];
        let (result, ()) = tokio::join!(punch_udp(own, &targets, Duration::from_secs(1)), async {
            let (peer, first) = receive_probe(&a).await;
            let (_, second) = receive_probe(&b).await;
            assert_ne!(first, second);
            let SocketAddr::V4(mapped) = peer else {
                unreachable!()
            };
            let response = binding_response(mapped, &first);
            b.send_to(&response, peer).await.unwrap();
            a.send_to(&response, peer).await.unwrap();
        });
        assert_eq!(result.unwrap().confirmed, vec![target]);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn udp_punch_connects_and_keeps_socket_usable() {
        let a = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let b = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let SocketAddr::V4(a_addr) = a.local_addr().unwrap() else {
            unreachable!()
        };
        let SocketAddr::V4(b_addr) = b.local_addr().unwrap() else {
            unreachable!()
        };
        let decoy: SocketAddrV4 = "127.0.0.1:1".parse().unwrap();
        let a_cands = [b_addr, decoy];
        let b_cands = [a_addr, decoy];
        let (ra, rb) = tokio::join!(
            punch_udp(a, &a_cands, Duration::from_secs(3)),
            punch_udp(b, &b_cands, Duration::from_secs(3)),
        );
        let ra = ra.unwrap();
        let rb = rb.unwrap();
        assert_eq!(ra.peer, b_addr);
        assert_eq!(rb.peer, a_addr);
        ra.socket
            .send_to(b"punched-hello", SocketAddr::V4(ra.peer))
            .unwrap();
        let mut buf = [0u8; 64];
        let deadline = std::time::Instant::now() + Duration::from_secs(2);
        let mut got = false;
        while std::time::Instant::now() < deadline {
            match rb.socket.recv_from(&mut buf) {
                Ok((n, from)) if &buf[..n] == b"punched-hello" => {
                    assert_eq!(from, SocketAddr::V4(rb.peer));
                    got = true;
                    break;
                }
                Ok(_) => continue,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                    tokio::time::sleep(Duration::from_millis(20)).await;
                }
                Err(e) => panic!("unexpected recv error: {e}"),
            }
        }
        assert!(got, "punched sockets did not deliver datagram");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn learned_peer_reflexive_address_survives_full_candidate_list() {
        let a = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let b = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let SocketAddr::V4(a_addr) = a.local_addr().unwrap() else {
            unreachable!()
        };
        let SocketAddr::V4(b_addr) = b.local_addr().unwrap() else {
            unreachable!()
        };
        // A is given MAX_CANDIDATES wrong candidate ports for B; B knows A's
        // real address. Once B probes A, A must prioritize B's learned source
        // address instead of starving it behind the static candidate cursor.
        let mut a_cands: Vec<SocketAddrV4> = (0..1024u16)
            .map(|i| SocketAddrV4::new(Ipv4Addr::LOCALHOST, 40000 + i))
            .collect();
        a_cands.retain(|addr| *addr != b_addr);
        let b_cands = vec![a_addr];
        let (ra, rb) = tokio::join!(
            punch_udp(a, &a_cands, Duration::from_secs(3)),
            punch_udp(b, &b_cands, Duration::from_secs(3)),
        );
        let ra = ra.unwrap();
        let rb = rb.unwrap();
        assert_eq!(ra.peer, b_addr);
        assert_eq!(rb.peer, a_addr);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn round_robin_window_reaches_shifted_port_beyond_first_batches() {
        let a = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let b = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let SocketAddr::V4(a_addr) = a.local_addr().unwrap() else {
            unreachable!()
        };
        let SocketAddr::V4(b_addr) = b.local_addr().unwrap() else {
            unreachable!()
        };
        // Advertise a base port shifted by -5 from B's actual listening port and
        // bury the +/-5 window behind 120 decoy ports so B's real port is only
        // reached once the round-robin cursor advances past many batches.
        let base_port = b_addr.port() - 5;
        let mut a_cands: Vec<SocketAddrV4> = (0..120u16)
            .map(|i| SocketAddrV4::new(Ipv4Addr::LOCALHOST, 20000 + i * 2))
            .filter(|addr| *addr != b_addr)
            .collect();
        a_cands.push(SocketAddrV4::new(Ipv4Addr::LOCALHOST, base_port));
        for delta in 1..=5u16 {
            a_cands.push(SocketAddrV4::new(Ipv4Addr::LOCALHOST, base_port - delta));
            a_cands.push(SocketAddrV4::new(Ipv4Addr::LOCALHOST, base_port + delta));
        }
        assert_eq!(a_cands.last().copied(), Some(b_addr));
        let b_cands = [a_addr];
        let started = std::time::Instant::now();
        let (ra, rb) = tokio::join!(
            punch_udp(a, &a_cands, Duration::from_secs(5)),
            punch_udp(b, &b_cands, Duration::from_secs(5)),
        );
        let ra = ra.unwrap();
        let rb = rb.unwrap();
        assert_eq!(ra.peer, b_addr);
        assert_eq!(rb.peer, a_addr);
        assert!(started.elapsed() < Duration::from_secs(4));
    }

    #[tokio::test]
    async fn udp_punch_times_out_without_peer_and_rejects_empty() {
        let holder = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let SocketAddr::V4(silent) = holder.local_addr().unwrap() else {
            unreachable!()
        };
        let own = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let err = punch_udp(own, &[], Duration::from_millis(200))
            .await
            .unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidInput);
        let own = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let err = punch_udp(own, &[silent], Duration::from_millis(300))
            .await
            .unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::TimedOut);
    }
}
