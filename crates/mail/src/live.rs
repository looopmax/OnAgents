//! Ephemeral signed, encrypted mail. The relay only sees an opaque channel and
//! sealed frames. There is no durable mailbox, sequence cursor or server ACK.
//! Desktop and embedded Harnesses use the same receipt and liveness protocol.
use crate::{
    envelope::{seal_for, RelayKeyPair},
    Route,
};
use onagents_core::wire::AccountDirectory;
use prost::Message;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

const PROBE: &str = "live-probe";
const READY: &str = "live-ready";
const RECEIVED: &str = "live-receipt";
const INVALID: &str = "设备实时通道尚未就绪。";
const PROBE_SECONDS: u64 = 6;
const READY_SECONDS: u64 = 15;
pub const MAX_SEALED: usize = crate::envelope::MAX_PLAINTEXT + 61;

pub fn topic(owner: &str) -> String {
    let mut hash = Sha256::new();
    hash.update(b"OnAgents transient account channel v1\0");
    hash.update(owner.as_bytes());
    format!("realtime:oa-{:x}", hash.finalize())
}

#[derive(Message)]
struct Packet {
    #[prost(string, tag = "1")]
    from: String,
    #[prost(string, tag = "2")]
    id: String,
    #[prost(string, tag = "3")]
    kind: String,
    #[prost(bytes, tag = "4")]
    proof: Vec<u8>,
}

pub mod nearby;

pub struct Delivery<'a> {
    pub peer: &'a str,
    pub id: &'a str,
    pub kind: &'a str,
    pub body: &'a [u8],
    pub expires: u64,
}

pub struct Received {
    pub from: String,
    pub id: String,
    pub kind: String,
    pub body: Vec<u8>,
}

pub enum Input {
    ProbeReply(Vec<u8>),
    PeerReady(String),
    Receipt {
        from: String,
        id: String,
        kind: String,
    },
    Message(Received),
}

#[derive(Default)]
pub struct Presence(BTreeMap<String, Contact>);

struct Contact {
    key: String,
    pin: String,
    nonce: Option<String>,
    accepts_tasks: bool,
    until: u64,
}

pub struct Channel<'a> {
    pub owner: &'a str,
    pub directory: &'a AccountDirectory,
    pub keys: &'a BTreeMap<String, String>,
    pub local: &'a RelayKeyPair,
    pub now: u64,
    pub accepts_tasks: bool,
}

fn valid_id(id: &str) -> bool {
    id.len() == 32
        && id
            .bytes()
            .all(|c| c.is_ascii_digit() || (b'a'..=b'f').contains(&c))
}

fn data_kind(kind: &str) -> bool {
    (1..=48).contains(&kind.len())
        && !kind.starts_with("live-")
        && kind
            .bytes()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
}

impl Channel<'_> {
    fn peer(&self, id: &str) -> Option<(&str, &str)> {
        let roster = self.directory;
        if self.owner.is_empty()
            || !roster.ready
            || roster.local_device_id.is_empty()
            || roster.local_device_id == id
        {
            return None;
        }
        let peer = roster.devices.iter().find(|d| d.id == id)?;
        Some((self.keys.get(id)?, &peer.host_id))
    }

    fn seal(
        &self,
        item: Delivery<'_>,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Vec<u8>, String> {
        let (key, _) = self.peer(item.peer).ok_or(INVALID)?;
        let route = Route {
            owner: self.owner,
            from: &self.directory.local_device_id,
            to: item.peer,
            kind: &format!("live/1/{}", item.kind),
            envelope: item.id,
        };
        let proof = sign(route, item.body, item.expires)?;
        let packet = Packet {
            from: route.from.to_owned(),
            id: item.id.to_owned(),
            kind: item.kind.to_owned(),
            proof,
        };
        seal_for(key, &packet.encode_to_vec())
    }

    /// Probe a device with no task data first. A catalog heartbeat, a channel
    /// join or a WebSocket write alone never authorizes sending a queued body.
    pub fn outgoing(
        &self,
        presence: &mut Presence,
        item: Delivery<'_>,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Option<Vec<u8>>, String> {
        self.prepare(presence, item, false, sign)
    }

    /// Both endpoints must explicitly enable standalone task sharing.
    pub fn outgoing_task(
        &self,
        presence: &mut Presence,
        item: Delivery<'_>,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Option<Vec<u8>>, String> {
        if !self.accepts_tasks {
            return Ok(None);
        }
        self.prepare(presence, item, true, sign)
    }

    fn prepare(
        &self,
        presence: &mut Presence,
        item: Delivery<'_>,
        task: bool,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Option<Vec<u8>>, String> {
        if !valid_id(item.id)
            || !data_kind(item.kind)
            || item.expires <= self.now
            || item.expires > self.now.saturating_add(360)
        {
            return Err(INVALID.into());
        }
        let (key, pin) = self.peer(item.peer).ok_or(INVALID)?;
        presence.0.retain(|_, c| c.until > self.now);
        if let Some(c) = presence
            .0
            .get(item.peer)
            .filter(|c| c.pin == pin && c.key == key)
        {
            return if c.nonce.is_none() && (!task || c.accepts_tasks) {
                self.seal(item, sign).map(Some)
            } else {
                Ok(None)
            };
        }
        self.probe(presence, item.peer, sign).map(Some)
    }

    fn probe(
        &self,
        presence: &mut Presence,
        peer: &str,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Vec<u8>, String> {
        let (key, pin) = self.peer(peer).ok_or(INVALID)?;
        let mut random = [0; 16];
        getrandom::getrandom(&mut random).map_err(|_| INVALID)?;
        let nonce = format!("{:032x}", u128::from_be_bytes(random));
        let until = self.now.saturating_add(PROBE_SECONDS);
        let packet = self.seal(
            Delivery {
                peer,
                id: &nonce,
                kind: PROBE,
                body: key.as_bytes(),
                expires: until,
            },
            sign,
        )?;
        presence.0.insert(
            peer.into(),
            Contact {
                key: key.into(),
                pin: pin.into(),
                nonce: Some(nonce),
                accepts_tasks: false,
                until,
            },
        );
        Ok(packet)
    }

    pub fn incoming(
        &self,
        presence: &mut Presence,
        sealed: &[u8],
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Option<Input> {
        self.incoming_from(presence, sealed, None, sign)
    }

    /// On a pinned pipe the verified packet author must also match its TLS peer.
    pub fn incoming_from(
        &self,
        presence: &mut Presence,
        sealed: &[u8],
        expected_pin: Option<&str>,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Option<Input> {
        if !self.directory.ready || sealed.len() > MAX_SEALED {
            return None;
        }
        let plaintext = self.local.open(sealed).ok()?;
        let Packet {
            from,
            id,
            kind,
            proof,
        } = Packet::decode(plaintext.as_slice()).ok()?;
        if !valid_id(&id) || kind.len() > 48 {
            return None;
        }
        let (key, pin) = self.peer(&from)?;
        if expected_pin.is_some_and(|expected| expected != pin) {
            return None;
        }
        let body = Route {
            owner: self.owner,
            from: &from,
            to: &self.directory.local_device_id,
            kind: &format!("live/1/{kind}"),
            envelope: &id,
        }
        .verify(pin, &proof, self.now)?;
        match kind.as_str() {
            PROBE if body == self.local.public_key_b64().as_bytes() => self
                .seal(
                    Delivery {
                        peer: &from,
                        id: &id,
                        kind: READY,
                        body: &[body.as_slice(), &[u8::from(self.accepts_tasks)]].concat(),
                        expires: self.now.saturating_add(PROBE_SECONDS),
                    },
                    sign,
                )
                .ok()
                .map(Input::ProbeReply),
            READY => {
                let contact = presence.0.get_mut(&from)?;
                if contact.until <= self.now
                    || contact.nonce.as_ref() != Some(&id)
                    || contact.pin != pin
                    || contact.key != key
                    || body.len() != key.len() + 1
                    || !body.starts_with(key.as_bytes())
                {
                    return None;
                }
                contact.until = self.now.saturating_add(READY_SECONDS);
                contact.nonce = None;
                contact.accepts_tasks = body.last() == Some(&1);
                Some(Input::PeerReady(from))
            }
            RECEIVED => {
                let kind = String::from_utf8(body).ok()?;
                data_kind(&kind).then_some(Input::Receipt { from, id, kind })
            }
            _ if data_kind(&kind) => Some(Input::Message(Received {
                from,
                id,
                kind,
                body,
            })),
            _ => None,
        }
    }

    /// Call only after the destination has committed the message locally.
    pub fn receipt(
        &self,
        item: &Received,
        sign: impl FnOnce(Route<'_>, &[u8], u64) -> Result<Vec<u8>, String>,
    ) -> Result<Vec<u8>, String> {
        self.seal(
            Delivery {
                peer: &item.from,
                id: &item.id,
                kind: RECEIVED,
                body: item.kind.as_bytes(),
                expires: self.now.saturating_add(45),
            },
            sign,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Identity;
    use onagents_core::wire::AccountDevice;

    #[test]
    fn probes_are_bound_to_the_current_peer_and_only_the_recipient_confirms() {
        let dir = tempfile::tempdir().unwrap();
        let alice = Identity::load_or_create(&dir.path().join("a")).unwrap();
        let bob = Identity::load_or_create(&dir.path().join("b")).unwrap();
        let sign_a = |r: Route<'_>, b: &[u8], e| alice.sign(r, b, e);
        let sign_b = |r: Route<'_>, b: &[u8], e| bob.sign(r, b, e);
        let local_a = RelayKeyPair::generate().unwrap();
        let local_b = RelayKeyPair::generate().unwrap();
        let keys = BTreeMap::from([
            ("a".into(), local_a.public_key_b64()),
            ("b".into(), local_b.public_key_b64()),
        ]);
        let directory = |me: &str, other: &str, identity: &Identity| AccountDirectory {
            ready: true,
            local_device_id: me.into(),
            devices: vec![AccountDevice {
                id: other.into(),
                host_id: identity.fingerprint(),
                ..Default::default()
            }],
            ..Default::default()
        };
        let mut pa = Presence::default();
        let mut pb = Presence::default();
        let mut a = Channel {
            owner: "account",
            directory: &directory("a", "b", &bob),
            keys: &keys,
            local: &local_a,
            accepts_tasks: true,
            now: 1000,
        };
        let mut b = Channel {
            owner: "account",
            directory: &directory("b", "a", &alice),
            keys: &keys,
            local: &local_b,
            accepts_tasks: false,
            now: 1000,
        };
        let item = || Delivery {
            peer: "b",
            id: "91ee0000000000000000000000000000",
            kind: "agent-chat-v1",
            body: b"private task",
            expires: 1250,
        };
        // Two roster entries can have the same display label. Service
        // rotation, reconnection, key substitution and forged probes must
        // never inherit delivery rights from another socket.
        let service = nearby::announce(&bob.fingerprint()).unwrap();
        let open = || {
            let mut client = nearby::Path::default();
            let mut host = nearby::Path::default();
            let first = client.dial(&a, "b", sign_a).unwrap();
            let Input::ProbeReply(challenge) = host.accept(&b, &first, sign_b).unwrap() else {
                panic!()
            };
            assert!(host.peer(&b).is_none());
            let Input::ProbeReply(proof) = client.accept(&a, &challenge, sign_a).unwrap() else {
                panic!()
            };
            assert!(client.peer(&a).is_none());
            let Input::ProbeReply(confirmed) = host.accept(&b, &proof, sign_b).unwrap() else {
                panic!()
            };
            assert_eq!(host.peer(&b), Some("a"));
            assert!(matches!(
                client.accept(&a, &confirmed, sign_a),
                Ok(Input::PeerReady(_))
            ));
            assert_eq!(client.peer(&a), Some("b"));
            let mut fresh = nearby::Path::default();
            fresh.dial(&a, "b", sign_a).unwrap();
            assert!(fresh.accept(&a, &confirmed, sign_a).is_err());
            (client, host)
        };
        let (mut client, mut host) = open();
        let mut roster = a.directory.clone();
        roster.devices[0].platform = "macOS".into();
        let mut duplicate = roster.devices[0].clone();
        duplicate.id = "other".into();
        duplicate.host_id = alice.fingerprint();
        roster.devices.push(duplicate);
        assert_eq!(nearby::candidate(&roster, &service).unwrap().id, "b");
        assert!(nearby::candidate(&roster, "伪造").is_none());
        let direct = a
            .outgoing(client.presence(), item(), sign_a)
            .unwrap()
            .unwrap();
        assert!(matches!(
            host.accept(&b, &direct, sign_b),
            Ok(Input::Message(_))
        ));
        assert!(nearby::Path::default().accept(&b, &direct, sign_b).is_err());
        let mut rotated = roster.clone();
        rotated.devices[0].host_id = alice.fingerprint();
        assert!(client
            .peer(&Channel {
                directory: &rotated,
                ..a
            })
            .is_none());
        assert!(nearby::candidate(&rotated, &service).is_none());
        assert!(nearby::Path::default()
            .accept(
                &Channel {
                    owner: "other",
                    ..b
                },
                &direct,
                sign_b
            )
            .is_err());
        let mut impostor = nearby::Path::default();
        let bad = impostor.dial(&a, "b", sign_b).unwrap();
        assert!(nearby::Path::default().accept(&b, &bad, sign_b).is_err());
        let probe = a.outgoing(&mut pa, item(), sign_a).unwrap().unwrap();
        assert!(a.outgoing(&mut pa, item(), sign_a).unwrap().is_none());
        let inner = local_b.open(&probe).unwrap();
        assert!(!inner.windows(item().body.len()).any(|w| w == item().body));
        assert!(a.incoming(&mut pa, &probe, sign_a).is_none());
        let Some(Input::ProbeReply(reply)) = b.incoming(&mut pb, &probe, sign_b) else {
            panic!()
        };
        assert!(matches!(a.incoming(&mut pa,&reply,sign_a),Some(Input::PeerReady(p)) if p=="b"));
        assert!(a.incoming(&mut pa, &reply, sign_a).is_none());
        assert!(a.outgoing_task(&mut pa, item(), sign_a).unwrap().is_none());
        let packet = a.outgoing(&mut pa, item(), sign_a).unwrap().unwrap();
        b.owner = "different";
        assert!(b.incoming(&mut pb, &packet, sign_b).is_none());
        b.owner = "account";
        assert!(b
            .incoming(
                &mut pb,
                &a.outgoing(&mut pa, item(), sign_b).unwrap().unwrap(),
                sign_b
            )
            .is_none());
        let Some(Input::Message(message)) = b.incoming(&mut pb, &packet, sign_b) else {
            panic!()
        };
        assert_eq!(message.body, item().body);
        let receipt = b.receipt(&message, sign_b).unwrap();
        assert!(
            matches!(a.incoming(&mut pa,&receipt,sign_a),Some(Input::Receipt { from,id,kind }) if from=="b" && id==item().id && kind==item().kind)
        );
        a.now += 16;
        assert!(!matches!(
            b.incoming(
                &mut pb,
                &a.outgoing(&mut pa, item(), sign_a).unwrap().unwrap(),
                sign_b
            ),
            Some(Input::Message(_))
        ));
        assert!(a.incoming(&mut pa, &reply, sign_a).is_none());
        b.now = 1281;
        assert!(b.incoming(&mut pb, &packet, sign_b).is_none());
        assert_ne!(topic("a"), topic("b"));
        assert!(!topic("account").contains("account"));
    }
}
