//! Real TLS over loopback. Only tests can supply this throwaway trust root or
//! a private destination; the production entry point checks every DNS answer.
use super::*;
use rustls::{pki_types::PrivatePkcs8KeyDer, ServerConfig, ServerConnection, StreamOwned};
use std::{
    io::{Read, Write},
    net::TcpListener,
    sync::Arc,
};

async fn page(status: &str, headers: &str, body: &str) -> Result<Output, String> {
    let name = "test-content.example";
    let key = rcgen::generate_simple_self_signed(vec![name.to_string()]).unwrap();
    let cert = key.cert.der().clone();
    let trust = reqwest::Certificate::from_der(&cert).unwrap();
    let builder = Client::builder().add_root_certificate(trust);
    let signing = PrivatePkcs8KeyDer::from(key.signing_key.serialize_der());
    let server = ServerConfig::builder_with_provider(Arc::new(
        rustls::crypto::aws_lc_rs::default_provider(),
    ))
    .with_safe_default_protocol_versions()
    .unwrap()
    .with_no_client_auth()
    .with_single_cert(vec![cert], signing.into())
    .unwrap();
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let response = format!(
        "HTTP/1.1 {status}\r\nConnection: close\r\n{headers}\r\nContent-Length: {}\r\n\r\n{body}",
        body.len()
    );
    let worker = std::thread::spawn(move || {
        let (socket, _) = listener.accept().unwrap();
        socket
            .set_read_timeout(Some(Duration::from_secs(5)))
            .unwrap();
        socket
            .set_write_timeout(Some(Duration::from_secs(5)))
            .unwrap();
        let conn = ServerConnection::new(Arc::new(server)).unwrap();
        let mut tls = StreamOwned::new(conn, socket);
        let mut request = Vec::new();
        while !request.windows(4).any(|s| s == b"\r\n\r\n") {
            let mut buf = [0u8; 1024];
            let n = tls.read(&mut buf).unwrap();
            assert!(n > 0 && request.len() < 4096);
            request.extend_from_slice(&buf[..n]);
        }
        let request = String::from_utf8(request).unwrap().to_ascii_lowercase();
        assert!(request.starts_with("get /only http/1.1\r\n"));
        for secret in ["cookie:", "authorization:", "referer:"] {
            assert!(!request.contains(secret));
        }
        let _ = tls.write_all(response.as_bytes());
        let _ = tls.flush();
    });
    let url = Url::parse(&format!("https://{name}:{}/only", addr.port())).unwrap();
    let result = get(url, &[addr], builder).await;
    worker.join().unwrap();
    result
}

#[tokio::test]
async fn pinned_tls_get_is_an_inert_preview() {
    let out=page("200 OK","Content-Type: text/html","<head>private</head><h1>hello</h1><script>send()</script><a href='/run'>world</a><img src='/img'>").await.unwrap();
    assert_eq!(out.media_type, "text/plain");
    assert_eq!(out.bytes, b"hello world");
    for (status, headers) in [
        ("302 Found", "Content-Type: text/plain\r\nLocation: /only"),
        (
            "200 OK",
            "Content-Type: text/plain\r\nContent-Disposition: attachment",
        ),
        ("200 OK", "Content-Type: application/octet-stream"),
    ] {
        assert_eq!(
            page(status, headers, "not a preview")
                .await
                .err()
                .as_deref(),
            Some(UNSUPPORTED)
        );
    }
    assert_eq!(
        page(
            "200 OK",
            "Content-Type: text/plain",
            &"x".repeat(TEXT_MAX + 1)
        )
        .await
        .err()
        .as_deref(),
        Some(UNSUPPORTED)
    );
}
