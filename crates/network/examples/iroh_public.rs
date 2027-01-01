//! Explicit n0 discovery smoke test with ephemeral keys and synthetic frames.
//! cargo run --locked -p onagents-network --example iroh_public
use onagents_network::transport::Transport;
use std::{
    collections::BTreeMap,
    thread::sleep,
    time::{Duration, Instant},
};

fn main() -> Result<(), String> {
    if cfg!(feature = "test-loopback") {
        return Err("disable test-loopback for public discovery".into());
    }
    let dir = tempfile::tempdir().map_err(|e| e.to_string())?;
    let a = Transport::open(&dir.path().join("a"))?;
    let b = Transport::open_mobile(&dir.path().join("b"))?;
    let start = Instant::now();
    a.set_peers(BTreeMap::from([("b".into(), b.endpoint_id())]));
    let mut next = start;
    let mut attempts = 0;
    while start.elapsed() < Duration::from_secs(60) {
        if Instant::now() >= next {
            b.set_peers(BTreeMap::from([("a".into(), a.endpoint_id())]));
            if a.bound() && b.bound() && a.send("b", b"synthetic-probe") {
                attempts += 1;
            }
            next = Instant::now() + Duration::from_secs(5);
        }
        if let Some((pin, frame)) = b.receive() {
            assert_eq!(pin, "a");
            assert_eq!(frame, b"synthetic-probe");
            assert!(b.send("a", b"synthetic-reply"));
        }
        if let Some((pin, frame)) = a.receive() {
            assert_eq!(pin, "b");
            assert_eq!(frame, b"synthetic-reply");
            a.set_peers(BTreeMap::new());
            assert!(!a.send("b", b"revoked"));
            println!(
                "n0 discovery and synthetic round trip OK, attempts={attempts}, elapsed_ms={}",
                start.elapsed().as_millis()
            );
            return Ok(());
        }
        sleep(Duration::from_millis(25));
    }
    Err(format!(
        "no reply in 60s, bound={}/{}, attempts={attempts}",
        a.bound(),
        b.bound()
    ))
}
