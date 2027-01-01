//! Verify a locally running Coordinator Binding service using the Host client.
use std::{net::SocketAddrV4, time::Duration};

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let socket = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let port = std::env::var("STUN_PORT").unwrap_or_else(|_| "3478".into());
    let endpoint = SocketAddrV4::new(std::net::Ipv4Addr::LOCALHOST, port.parse().unwrap());
    let observed = onagents_network::punch::discover_stun(
        &socket,
        &[endpoint.to_string()],
        Duration::from_secs(2),
    )
    .await;
    assert_eq!(observed.len(), 1);
    assert_eq!(
        std::net::SocketAddr::V4(observed[0]),
        socket.local_addr().unwrap()
    );
    println!("Binding verified on {}", observed[0]);
}
