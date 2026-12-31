//! A Bonjour name is only a hint. Two independent probes borrow the live
//! channel's encryption, directory pins and signed receipts. The server holds
//! the first response until it sees its own challenge returned on this socket.
//! A WebSocket presence contact can never unlock a direct connection.
use super::*;
use onagents_core::wire::AccountDevice;

pub const SERVICE: &str = "_onagents._tcp";
const PREFIX: &str = "oa1-";

pub fn announce(pin: &str) -> Result<String, String> {
    let mut bytes = [0u8; 8];
    getrandom::getrandom(&mut bytes).map_err(|_| INVALID)?;
    Ok(label(&format!("{:016x}", u64::from_be_bytes(bytes)), pin))
}

fn label(salt: &str, pin: &str) -> String {
    let token = format!(
        "{:x}",
        Sha256::digest(format!("OnAgents nearby v1/{salt}/{pin}"))
    );
    format!("{PREFIX}{salt}-{}", &token[..24])
}

pub fn candidate<'a>(roster: &'a AccountDirectory, name: &str) -> Option<&'a AccountDevice> {
    let raw = name.strip_prefix(PREFIX)?;
    let salt = raw.get(..16)?;
    if !roster.ready || raw.len() != 41 || !salt.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let mut peers = roster.devices.iter().filter(|p| {
        p.platform.eq_ignore_ascii_case("macos")
            && p.host_id.len() == 64
            && label(salt, &p.host_id) == name
    });
    let one = peers.next()?;
    peers.next().is_none().then_some(one)
}

#[derive(Default)]
pub struct Path {
    peer: String,
    key: String,
    pin: String,
    proof: Presence,
    deferred: Option<Vec<u8>>,
    ready: bool,
    until: u64,
}

impl Path {
    pub fn is_ready(&self) -> bool {
        self.ready
    }
    pub fn valid(&self, c: &Channel<'_>) -> bool {
        c.now < self.until && c.peer(&self.peer) == Some((&self.key, &self.pin))
    }

    pub fn peer(&self, c: &Channel<'_>) -> Option<&str> {
        (self.ready && self.valid(c)).then_some(&self.peer)
    }

    pub fn dial(
        &mut self,
        c: &Channel<'_>,
        peer: &str,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Vec<u8>, String> {
        let (key, pin) = c.peer(peer).ok_or(INVALID)?;
        *self = Self {
            peer: peer.into(),
            key: key.into(),
            pin: pin.into(),
            until: c.now + PROBE_SECONDS,
            ..Default::default()
        };
        c.probe(&mut self.proof, peer, sign)
    }

    /// No application message or receipt is exposed until both fresh probes
    /// have completed. On an invalid frame the adapter must drop this socket.
    pub fn accept(
        &mut self,
        c: &Channel<'_>,
        bytes: &[u8],
        sign: impl Fn(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Input, String> {
        if bytes.is_empty() || bytes.len() > MAX_SEALED {
            return Err(INVALID.into());
        }
        let raw = c.local.open(bytes).map_err(|_| INVALID)?;
        let Packet { from, kind, .. } = Packet::decode(raw.as_slice()).map_err(|_| INVALID)?;
        if !self.peer.is_empty() && (self.peer != from || !self.valid(c)) {
            return Err(INVALID.into());
        }
        if !self.ready && kind != PROBE && kind != READY {
            return Err(INVALID.into());
        }
        let input = c.incoming(&mut self.proof, bytes, &sign).ok_or(INVALID)?;
        if self.peer.is_empty() {
            let Input::ProbeReply(held) = input else {
                return Err(INVALID.into());
            };
            let probe = self.dial(c, &from, sign)?;
            self.deferred = Some(held);
            return Ok(Input::ProbeReply(probe));
        }
        if matches!(input, Input::PeerReady(_)) {
            self.ready = true;
            self.until = c.now + 120;
            if let Some(held) = self.deferred.take() {
                return Ok(Input::ProbeReply(held));
            }
        } else if !self.ready && (self.deferred.is_some() || !matches!(input, Input::ProbeReply(_)))
        {
            return Err(INVALID.into());
        }
        if self.ready {
            self.until = c.now + 120
        }
        Ok(input)
    }

    pub fn presence(&mut self) -> &mut Presence {
        &mut self.proof
    }
}
