//! Explicit public STUN smoke test. No account, keys or mapped IPs are logged.
//! cargo run -p onagents-network --example stun_public -- stun.cloudflare.com:3478
use onagents_network::{direct, punch};
use std::time::{Duration, Instant};
use tokio::net::UdpSocket;

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let mut servers: Vec<_> = std::env::args().skip(1).collect();
    let combined = servers.first().is_some_and(|arg| arg == "--combined");
    if combined {
        servers.remove(0);
        assert!(servers.len() <= 8);
    }
    assert!(!servers.is_empty(), "provide host:port arguments");
    println!("server,round,collection_ms,mappings,public,port_preserved");
    for round in 1..=3 {
        if combined {
            let socket = UdpSocket::from_std(direct::bind_punch_udp(0).unwrap()).unwrap();
            let start = Instant::now();
            let result = punch::discover_stun(&socket, &servers, Duration::from_secs(2)).await;
            let port = socket.local_addr().unwrap().port();
            println!(
                "combined,{round},{},{},{},{}",
                start.elapsed().as_millis(),
                result.len(),
                result.iter().any(|a| direct::routable_public_v4(*a.ip())),
                result.iter().any(|a| a.port() == port)
            );
            continue;
        }
        let mut jobs = tokio::task::JoinSet::new();
        for server in &servers {
            let server = server.clone();
            jobs.spawn(async move {
                let socket = UdpSocket::from_std(direct::bind_punch_udp(0).unwrap()).unwrap();
                let start = Instant::now();
                let result = punch::discover_stun(
                    &socket,
                    std::slice::from_ref(&server),
                    Duration::from_secs(2),
                )
                .await;
                let port = socket.local_addr().unwrap().port();
                println!(
                    "{server},{round},{},{},{},{}",
                    start.elapsed().as_millis(),
                    result.len(),
                    result.iter().any(|a| direct::routable_public_v4(*a.ip())),
                    result.iter().any(|a| a.port() == port)
                );
            });
        }
        while let Some(done) = jobs.join_next().await {
            done.unwrap();
        }
    }
}
