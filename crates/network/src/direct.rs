//! Direct physical-interface connectivity for public IP discovery and UDP
//! punching. Bypasses HTTP proxies and TUN fake-IP routes so the IP reported by
//! the coordinator `net.whoami` action matches the egress IP of our UDP socket.

use serde::Deserialize;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::str::FromStr;
use std::time::Duration;

#[derive(Deserialize)]
struct DohResponse {
    #[serde(default, rename = "Answer")]
    answer: Vec<DohAnswer>,
}

#[derive(Deserialize)]
struct DohAnswer {
    #[serde(rename = "type")]
    kind: u32,
    data: String,
}

#[derive(Deserialize)]
struct WhoamiResponse {
    #[serde(default)]
    ok: bool,
    #[serde(default)]
    public_ip: String,
}

/// True for addresses that can be a real public IPv4 destination or egress.
pub fn routable_public_v4(ip: Ipv4Addr) -> bool {
    let octets = ip.octets();
    !ip.is_private()
        && !ip.is_loopback()
        && !ip.is_link_local()
        && !ip.is_unspecified()
        && !ip.is_multicast()
        && !ip.is_broadcast()
        && !(octets[0] == 198 && (octets[1] == 18 || octets[1] == 19))
        && !(octets[0] == 100 && (octets[1] & 0xc0) == 64)
        && !(octets[0] == 192 && octets[1] == 0 && octets[2] == 2)
        && !(octets[0] == 198 && octets[1] == 51 && octets[2] == 100)
        && !(octets[0] == 203 && octets[1] == 0 && octets[2] == 113)
}

fn candidate_from_egress(v4: Ipv4Addr) -> bool {
    // For our own NAT egress, CGNAT 100.64/10 is still usable in candidate
    // exchange even though it is not globally routable on its own.
    !v4.is_private()
        && !v4.is_loopback()
        && !v4.is_link_local()
        && !v4.is_unspecified()
        && !(v4.octets()[0] == 198 && (v4.octets()[1] == 18 || v4.octets()[1] == 19))
}

/// First private IPv4 interface that is up, non-loopback and not a TUN fake-IP
/// adapter (198.18.0.0/15 is excluded by `is_private()` already).
pub fn physical_interface() -> Option<(String, Ipv4Addr)> {
    let addrs = if_addrs::get_if_addrs().ok()?;
    let mut fallback: Option<(String, Ipv4Addr)> = None;
    for iface in addrs {
        if !iface.is_oper_up() || iface.name == "lo" || iface.name.starts_with("lo0") {
            continue;
        }
        let IpAddr::V4(v4) = iface.ip() else { continue };
        if !v4.is_private() || v4.is_link_local() {
            continue;
        }
        let is_tunnel = iface.name.starts_with("utun")
            || iface.name.starts_with("tun")
            || iface.name.starts_with("tap")
            || iface.name.starts_with("wg");
        if !is_tunnel {
            return Some((iface.name, v4));
        }
        if fallback.is_none() {
            fallback = Some((iface.name, v4));
        }
    }
    fallback
}

fn interface_index(name: &str) -> Option<std::num::NonZeroU32> {
    let cstr = std::ffi::CString::new(name).ok()?;
    // SAFETY: if_nametoindex is a thread-safe read-only libc lookup; CString is NUL-terminated.
    let idx = unsafe { libc::if_nametoindex(cstr.as_ptr()) };
    std::num::NonZeroU32::new(idx)
}

fn bind_udp_socket(port: u16, bind_iface: bool) -> std::io::Result<std::net::UdpSocket> {
    let socket = socket2::Socket::new(
        socket2::Domain::IPV4,
        socket2::Type::DGRAM,
        Some(socket2::Protocol::UDP),
    )?;
    socket.bind(&SocketAddr::from((Ipv4Addr::UNSPECIFIED, port)).into())?;
    if bind_iface {
        if let Some((name, _)) = physical_interface() {
            let sock_ref = socket2::SockRef::from(&socket);
            let bound_by_index = match interface_index(&name) {
                Some(idx) => sock_ref.bind_device_by_index_v4(Some(idx)).is_ok(),
                None => false,
            };
            if !bound_by_index {
                #[cfg(any(target_os = "linux", target_os = "android"))]
                let _ = sock_ref.bind_device(Some(name.as_bytes()));
            }
        }
    }
    socket.set_nonblocking(true)?;
    Ok(socket.into())
}

/// Bind a UDP socket for NAT punching, pinned to the physical interface when
/// available so outbound datagrams are not swallowed by a proxy TUN.
pub fn bind_punch_udp(port: u16) -> std::io::Result<std::net::UdpSocket> {
    match bind_udp_socket(port, true) {
        Ok(s) => Ok(s),
        Err(_) => bind_udp_socket(port, false),
    }
}

fn host_of(supabase_url: &str) -> Option<(String, u16, bool)> {
    if let Some(rest) = supabase_url.trim().strip_prefix("https://") {
        let authority = rest.split('/').next().unwrap_or("");
        if authority.is_empty() || authority.starts_with('[') {
            return None;
        }
        if let Some((h, p)) = authority.rsplit_once(':') {
            let port = p.parse::<u16>().ok()?;
            return Some((h.to_string(), port, false));
        }
        return Some((authority.to_string(), 443, false));
    }
    if let Some(rest) = supabase_url.trim().strip_prefix("http://") {
        let authority = rest.split('/').next().unwrap_or("");
        let (h, port) = authority
            .rsplit_once(':')
            .and_then(|(h, p)| p.parse::<u16>().ok().map(|port| (h, port)))
            .unwrap_or((authority, 80));
        if matches!(h, "127.0.0.1" | "localhost") {
            return Some((h.to_string(), port, true));
        }
    }
    None
}

pub(crate) async fn resolve_doh(host: &str) -> Vec<Ipv4Addr> {
    // DoH over the normal route returns real A records of the target even when
    // local system DNS is fake-IP. Only the whoami request itself must bypass TUN.
    // Reuse the TLS connection across candidate gathering rounds.
    static CLIENT: std::sync::OnceLock<reqwest::Client> = std::sync::OnceLock::new();
    if CLIENT.get().is_none() {
        let Ok(client) = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(5))
            .build()
        else {
            return Vec::new();
        };
        let _ = CLIENT.set(client);
    }
    let client = CLIENT.get().expect("DoH client initialized");
    for base in [
        "https://dns.alidns.com/resolve",
        "https://223.5.5.5/resolve",
    ] {
        let url = format!("{}?name={}&type=A", base, host);
        let Ok(resp) = client.get(&url).send().await else {
            continue;
        };
        if !resp.status().is_success() {
            continue;
        }
        let Ok(parsed) = resp.json::<DohResponse>().await else {
            continue;
        };
        let mut out = Vec::new();
        for a in parsed.answer {
            if a.kind != 1 {
                continue;
            }
            if let Ok(ip) = Ipv4Addr::from_str(a.data.trim()) {
                if routable_public_v4(ip) && !out.contains(&ip) {
                    out.push(ip);
                }
            }
        }
        if !out.is_empty() {
            return out;
        }
    }
    Vec::new()
}

async fn fetch_whoami_with(
    supabase_url: &str,
    anon_key: &str,
    access_token: &str,
    iface: Option<&str>,
    fixed_host_ip: Option<Ipv4Addr>,
) -> Result<Ipv4Addr, String> {
    let (host, port, loopback) = host_of(supabase_url).ok_or("无效的 Supabase 地址。")?;
    if access_token.trim().is_empty() {
        return Err("缺少访问令牌。".into());
    }
    let mut builder = reqwest::Client::builder()
        .no_proxy()
        .timeout(Duration::from_secs(10));
    if loopback {
        if let Some(ip) = fixed_host_ip {
            builder = builder.resolve(&host, SocketAddr::new(ip.into(), port));
        }
    } else {
        if let Some(name) = iface {
            builder = builder.interface(name);
        }
        let real_ip = match fixed_host_ip {
            Some(ip) => Some(ip),
            None => resolve_doh(&host).await.into_iter().next(),
        };
        let Some(real_ip) = real_ip else {
            return Err("无法通过 DoH 解析 Supabase 真实 IP（绕过代理 fake-IP 失败）。".into());
        };
        builder = builder.resolve(&host, SocketAddr::new(real_ip.into(), port));
    }
    let http = builder
        .build()
        .map_err(|_| "无法初始化直连 HTTP 客户端。".to_string())?;
    let url = format!(
        "{}/functions/v1/coordinator",
        supabase_url.trim().trim_end_matches('/')
    );
    let resp = http
        .post(&url)
        .header("apikey", anon_key)
        .header("Authorization", format!("Bearer {access_token}"))
        .json(&serde_json::json!({ "action": "net.whoami" }))
        .send()
        .await
        .map_err(|e| format!("直连 whoami 请求失败：{e}"))?;
    if !resp.status().is_success() {
        return Err(format!("whoami 返回 HTTP {}。", resp.status().as_u16()));
    }
    let body: WhoamiResponse = resp
        .json()
        .await
        .map_err(|_| "whoami 响应格式无效。".to_string())?;
    let ip = Ipv4Addr::from_str(body.public_ip.trim()).map_err(|_| "whoami 未返回有效 IPv4。")?;
    if !body.ok || !candidate_from_egress(ip) {
        return Err("whoami 返回非公网 IPv4。".into());
    }
    Ok(ip)
}

/// Fetch this device's real public IPv4 via the single Supabase Edge Function,
/// connecting directly over the physical interface rather than a proxy.
pub async fn fetch_public_ip_direct(
    supabase_url: &str,
    anon_key: &str,
    access_token: &str,
) -> Result<Ipv4Addr, String> {
    let iface = physical_interface().map(|(name, _)| name);
    fetch_whoami_with(supabase_url, anon_key, access_token, iface.as_deref(), None).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    #[test]
    fn public_v4_filter_rejects_private_and_fake_ip() {
        assert!(routable_public_v4(Ipv4Addr::new(117, 143, 105, 63)));
        for bad in [
            "192.168.1.1",
            "10.0.0.1",
            "127.0.0.1",
            "198.18.0.36",
            "169.254.1.1",
            "0.0.0.0",
            "203.0.113.1",
        ] {
            assert!(!routable_public_v4(bad.parse().unwrap()), "{bad}");
        }
    }

    #[test]
    fn url_host_parsing() {
        assert_eq!(
            host_of("https://abc.supabase.co"),
            Some(("abc.supabase.co".into(), 443, false))
        );
        assert_eq!(
            host_of("https://abc.supabase.co/"),
            Some(("abc.supabase.co".into(), 443, false))
        );
        assert_eq!(
            host_of("http://127.0.0.1:54321"),
            Some(("127.0.0.1".into(), 54321, true))
        );
        assert_eq!(host_of("http://evil.example.com"), None);
    }

    #[tokio::test]
    async fn whoami_loopback_client_parses_response_and_validates_ip() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let bodies = [
            r#"{"ok":true,"public_ip":"117.143.105.63"}"#,
            r#"{"ok":true,"public_ip":"198.18.0.44"}"#,
            r#"{"ok":true,"public_ip":"192.168.1.5"}"#,
        ];
        let server = tokio::spawn(async move {
            for body in bodies {
                let (mut sock, _) = listener.accept().await.unwrap();
                let mut buf = vec![0u8; 4096];
                let mut read = 0;
                loop {
                    let n = sock.read(&mut buf[read..]).await.unwrap();
                    assert!(n > 0);
                    read += n;
                    if let Some(idx) = buf[..read].windows(4).position(|w| w == b"\r\n\r\n") {
                        let headers = String::from_utf8_lossy(&buf[..idx]).to_lowercase();
                        let mut len = 0usize;
                        for line in headers.lines() {
                            if let Some(rest) = line.strip_prefix("content-length:") {
                                len = rest.trim().parse().unwrap_or(0);
                            }
                        }
                        if read >= idx + 4 + len {
                            break;
                        }
                    }
                }
                assert!(String::from_utf8_lossy(&buf[..read]).contains("net.whoami"));
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                sock.write_all(resp.as_bytes()).await.unwrap();
                sock.shutdown().await.unwrap();
            }
        });
        let client = async {
            for (expected_ip, expected_ok) in [
                ("117.143.105.63", true),
                ("198.18.0.44", false),
                ("192.168.1.5", false),
            ] {
                let result = fetch_whoami_with(
                    &format!("http://127.0.0.1:{port}"),
                    "anon",
                    "token",
                    None,
                    Some(Ipv4Addr::LOCALHOST),
                )
                .await;
                assert_eq!(result.is_ok(), expected_ok, "{expected_ip}: {result:?}");
                if let Ok(ip) = result {
                    assert_eq!(ip.to_string(), expected_ip);
                }
            }
        };
        tokio::time::timeout(Duration::from_secs(8), client)
            .await
            .expect("client timed out");
        tokio::time::timeout(Duration::from_secs(2), server)
            .await
            .unwrap()
            .unwrap();
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    #[ignore = "live Supabase E2E; requires ONAGENTS_LIVE_SESSION pointing to session json"]
    async fn live_direct_whoami_reports_real_broadband_ip() {
        let path = std::env::var("ONAGENTS_LIVE_SESSION").expect("ONAGENTS_LIVE_SESSION");
        let session_path = std::path::PathBuf::from(path);
        let mut session = crate::account::SessionFile::load(&session_path).unwrap();
        let client =
            crate::account::SupabaseClient::new(&session.supabase_url, &session.anon_key).unwrap();
        let ip = client.public_ip_direct(&mut session, &session_path).await;
        match ip {
            Ok(v4) => println!("LIVE_DIRECT_WHOAMI_IP={v4}"),
            Err(e) => panic!("direct whoami failed: {e}"),
        }
    }

    #[test]
    fn physical_udp_socket_binds_nonblocking() {
        let s = bind_punch_udp(0).unwrap();
        assert!(s.local_addr().unwrap().port() > 0);
    }
}
