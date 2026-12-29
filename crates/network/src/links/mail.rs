//! Signed account conversations inside the encrypted relay. The cloud mailbox
//! authenticates an account. Verify the actual sender against the pre-existing
//! Host certificate fingerprint, including the complete account route.
use super::{tls, Links};
use onagents_cluster::{fingerprint, MAX_CERT};
use prost::Message;
use rustls::pki_types::CertificateDer;

#[derive(Clone, Copy)]
pub struct Route<'a> {
    pub owner: &'a str,
    pub from: &'a str,
    pub to: &'a str,
    pub kind: &'a str,
    pub envelope: &'a str,
}

#[derive(Message)]
struct Proof {
    #[prost(bytes, tag = "1")]
    certificate: Vec<u8>,
    #[prost(bytes, tag = "2")]
    signature: Vec<u8>,
    #[prost(bytes, tag = "3")]
    payload: Vec<u8>,
    #[prost(uint64, tag = "4")]
    expires: u64,
}

impl Route<'_> {
    // Domain separation from TLS and other protocols. Length prefixes make
    // the signed input unambiguous independently of the wire serialization.
    fn statement(&self, body: &[u8], expires: u64) -> Vec<u8> {
        let mut bytes = b"OnAgents authenticated account mail v1\0".to_vec();
        bytes.extend(expires.to_be_bytes());
        for field in [self.owner, self.from, self.to, self.kind, self.envelope] {
            bytes.extend((field.len() as u64).to_be_bytes());
            bytes.extend(field.as_bytes());
        }
        bytes.extend(body);
        bytes
    }

    fn sign(self, key: &tls::Key, payload: &[u8], expires: u64) -> Result<Vec<u8>, String> {
        let signature = key.sign_account_mail(&self.statement(payload, expires))?;
        Ok(Proof {
            certificate: key.cert.clone(),
            signature,
            payload: payload.to_owned(),
            expires,
        }
        .encode_to_vec())
    }

    /// Only the already authenticated catalog supplies the expected pin.
    /// Invalid, stale, or misrouted mail cannot reserve an inference.
    pub fn verify(self, expected_host: &str, sealed: &[u8], now: u64) -> Option<Vec<u8>> {
        if sealed.len() > crate::envelope::MAX_PLAINTEXT {
            return None;
        }
        let proof = Proof::decode(sealed).ok()?;
        if proof.expires.saturating_add(30) < now
            || proof.expires > now.saturating_add(360)
            || proof.certificate.len() > MAX_CERT
            || fingerprint(&proof.certificate) != expected_host
        {
            return None;
        }
        let cert = CertificateDer::from(proof.certificate.as_slice());
        let leaf = webpki::EndEntityCert::try_from(&cert).ok()?;
        leaf.verify_signature(
            webpki::aws_lc_rs::ECDSA_P256_SHA256,
            &self.statement(&proof.payload, proof.expires),
            &proof.signature,
        )
        .ok()?;
        Some(proof.payload)
    }
}

impl Links {
    pub fn sign_account_mail(
        &self,
        route: Route<'_>,
        payload: &[u8],
        expires: u64,
    ) -> Result<Vec<u8>, String> {
        route.sign(&self.key, payload, expires)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn binds_account_and_both_devices_to_one_delivery() {
        let (key, book) = tls::Key::from_registration(tls::generate().unwrap()).unwrap();
        let pin = &book.local_id;
        let route = Route {
            owner: "user",
            from: "alice",
            to: "bob",
            kind: "agent-chat-v1",
            envelope: "id",
        };
        let proof = route.sign(&key, b"hello", 1234).unwrap();
        assert_eq!(route.verify(pin, &proof, 1000), Some(b"hello".to_vec()));
        for other in [
            Route {
                owner: "other",
                ..route
            },
            Route {
                from: "other",
                ..route
            },
            Route {
                to: "other",
                ..route
            },
            Route {
                kind: "msg",
                ..route
            },
            Route {
                envelope: "other",
                ..route
            },
        ] {
            assert!(other.verify(pin, &proof, 1000).is_none());
        }
        assert!(route.verify("other", &proof, 1000).is_none());
        assert!(route.verify(pin, &proof, 1300).is_none());
        let mut changed = Proof::decode(proof.as_slice()).unwrap();
        changed.payload.push(33);
        assert!(route.verify(pin, &changed.encode_to_vec(), 1000).is_none());
    }
}
