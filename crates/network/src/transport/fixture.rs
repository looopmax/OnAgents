//! Test-only rendezvous for independent processes in a private temporary folder.
//! Only endpoint ports are exchanged. Peer authentication is unchanged.
use iroh::{Endpoint, EndpointAddr, EndpointId};
use std::{fs, path::PathBuf};

fn dir() -> Option<PathBuf> {
    std::env::var_os("OA_IROH_TEST_DIR").map(PathBuf::from)
}
pub(super) fn publish(ep: &Endpoint) {
    if let Some(d) = dir() {
        let port = ep
            .bound_sockets()
            .into_iter()
            .find(|a| a.is_ipv4())
            .unwrap()
            .port();
        fs::write(d.join(ep.id().to_string()), port.to_string()).unwrap();
    }
}
pub(super) fn resolve(id: EndpointId) -> EndpointAddr {
    let addr = EndpointAddr::new(id);
    let port = dir()
        .and_then(|d| fs::read_to_string(d.join(id.to_string())).ok())
        .and_then(|s| s.parse::<u16>().ok());
    match port {
        Some(p) => addr.with_ip_addr(([127, 0, 0, 1], p).into()),
        None => addr,
    }
}
pub(crate) fn drop_receipt(id: &str) -> bool {
    let Some(d) = dir() else { return false };
    if fs::remove_file(d.join("drop-receipt")).is_ok() {
        fs::write(d.join("dropped-id"), id).unwrap();
        return true;
    }
    if fs::read_to_string(d.join("dropped-id")).as_deref().ok() == Some(id) {
        fs::write(d.join("retried-receipt"), []).unwrap();
    }
    false
}
pub(super) fn copies(frame: &[u8]) -> usize {
    let Some(d) = dir() else { return 1 };
    if d.join("partition").exists() {
        return 0;
    }
    let mut nonce = [0; 16];
    getrandom::getrandom(&mut nonce).unwrap();
    let name = format!("sealed-{:032x}", u128::from_le_bytes(nonce));
    let path = d.join(name);
    fs::write(&path, frame).unwrap();
    fs::rename(&path, path.with_extension("bin")).unwrap();
    if fs::rename(d.join("duplicate"), d.join("duplicated")).is_ok() {
        2
    } else {
        1
    }
}
