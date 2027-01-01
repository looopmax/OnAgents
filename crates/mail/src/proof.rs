//! Signed account conversations inside the encrypted relay. The cloud mailbox
//! authenticates an account. Verify the actual sender against the pre-existing
//! Host certificate fingerprint, including the complete account route.
use onagents_cluster::{fingerprint, MAX_CERT};
use p256::{
    ecdsa::{
        signature::{Signer, Verifier},
        DerSignature, SigningKey, VerifyingKey,
    },
    pkcs8::{DecodePublicKey, EncodePrivateKey},
};
use prost::Message;
use std::{path::Path, str::FromStr, time::Duration};
use x509_cert::{
    builder::{Builder, CertificateBuilder, Profile},
    der::{Decode, Encode},
    name::Name,
    serial_number::SerialNumber,
    spki::SubjectPublicKeyInfoOwned,
    time::Validity,
    Certificate,
};
use zeroize::Zeroizing;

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

    pub fn sign_with(
        self,
        cert: &[u8],
        payload: &[u8],
        expires: u64,
        sign: impl FnOnce(&[u8]) -> Result<Vec<u8>, String>,
    ) -> Result<Vec<u8>, String> {
        let signature = sign(&self.statement(payload, expires))?;
        Ok(Proof {
            certificate: cert.to_owned(),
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
        let verifier = verifier(&proof.certificate)?;
        let signature = DerSignature::from_bytes(&proof.signature).ok()?;
        verifier
            .verify(&self.statement(&proof.payload, proof.expires), &signature)
            .ok()?;
        Some(proof.payload)
    }
}

fn verifier(der: &[u8]) -> Option<VerifyingKey> {
    // The trusted directory pins the entire leaf. Read its SPKI, including
    // the algorithm and curve, and verify only the signed account statement.
    let key = Certificate::from_der(der)
        .ok()?
        .tbs_certificate
        .subject_public_key_info;
    VerifyingKey::from_public_key_der(&key.to_der().ok()?).ok()
}

/// A controller's durable P-256 identity. Only an ephemeral account TLS
/// key may leave this module, never the underlying signing key.
pub struct Identity {
    key: SigningKey,
    cert: Vec<u8>,
}

const BAD_KEY: &str = "设备签名身份无效。";
impl Identity {
    pub fn load_or_create(path: &Path) -> Result<Self, String> {
        crate::keys::load_or_create(
            onagents_credentials::Kind::Signing,
            path,
            || {
                let mut secret = Zeroizing::new([0u8; 32]);
                getrandom::getrandom(secret.as_mut()).map_err(|_| BAD_KEY)?;
                let key = SigningKey::from_slice(secret.as_ref()).map_err(|_| BAD_KEY)?;
                let spki = SubjectPublicKeyInfoOwned::from_key(*key.verifying_key())
                    .map_err(|_| BAD_KEY)?;
                let valid = Validity::from_now(Duration::from_secs(10 * 365 * 86400))
                    .map_err(|_| BAD_KEY)?;
                let name = Name::from_str("CN=OnAgents").map_err(|_| BAD_KEY)?;
                let cert = CertificateBuilder::new(
                    Profile::Root,
                    SerialNumber::from(1u32),
                    valid,
                    name,
                    spki,
                    &key,
                )
                .map_err(|_| BAD_KEY)?
                .build::<DerSignature>()
                .map_err(|_| BAD_KEY)?
                .to_der()
                .map_err(|_| BAD_KEY)?;
                let mut value = Zeroizing::new(Vec::with_capacity(32 + cert.len()));
                value.extend_from_slice(secret.as_ref());
                value.extend_from_slice(&cert);
                Ok(value)
            },
            |contents| {
                if !(33..=32 + MAX_CERT).contains(&contents.len()) {
                    return Err(BAD_KEY.into());
                }
                let key = SigningKey::from_slice(&contents[..32]).map_err(|_| BAD_KEY)?;
                let cert = contents[32..].to_vec();
                if verifier(&cert).as_ref() != Some(key.verifying_key()) {
                    return Err(BAD_KEY.into());
                }
                Ok(Self { key, cert })
            },
        )
    }
    pub fn certificate(&self) -> &[u8] {
        &self.cert
    }

    /// WebPKI verifies the leaf against the one pinned trust anchor. Only the
    /// original controller CA profile can delegate, never a desktop leaf.
    pub fn is_controller_root(der: &[u8]) -> bool {
        use x509_cert::ext::pkix::BasicConstraints;
        let Ok(root) = Certificate::from_der(der) else {
            return false;
        };
        let tbs = root.tbs_certificate;
        tbs.issuer == tbs.subject
            && Name::from_str("CN=OnAgents").is_ok_and(|name| name == tbs.subject)
            && tbs
                .get::<BasicConstraints>()
                .ok()
                .flatten()
                .is_some_and(|(_, bc)| bc.ca)
    }

    /// Issue a leaf for one foreground controller instance. Do not replace
    /// the registered certificate or expose a general-purpose signing API.
    pub fn account_tls_leaf(&self) -> Result<(Vec<u8>, Zeroizing<Vec<u8>>), String> {
        use std::time::SystemTime;
        use x509_cert::{
            der::asn1::Ia5String,
            ext::pkix::{name::GeneralName, SubjectAltName},
        };
        if !Self::is_controller_root(&self.cert) {
            return Err(BAD_KEY.into());
        }
        let mut secret = Zeroizing::new([0u8; 32]);
        getrandom::getrandom(secret.as_mut()).map_err(|_| BAD_KEY)?;
        let leaf = SigningKey::from_slice(secret.as_ref()).map_err(|_| BAD_KEY)?;
        let spki =
            SubjectPublicKeyInfoOwned::from_key(*leaf.verifying_key()).map_err(|_| BAD_KEY)?;
        let mut serial = [0u8; 16];
        getrandom::getrandom(&mut serial).map_err(|_| BAD_KEY)?;
        let profile = Profile::Leaf {
            issuer: Name::from_str("CN=OnAgents").map_err(|_| BAD_KEY)?,
            enable_key_agreement: false,
            enable_key_encipherment: false,
        };
        let mut validity =
            Validity::from_now(Duration::from_secs(30 * 86400)).map_err(|_| BAD_KEY)?;
        validity.not_before = (SystemTime::now() - Duration::from_secs(300))
            .try_into()
            .map_err(|_| BAD_KEY)?;
        let mut builder = CertificateBuilder::new(
            profile,
            SerialNumber::new(&serial).map_err(|_| BAD_KEY)?,
            validity,
            Name::from_str("CN=OnAgents Account").map_err(|_| BAD_KEY)?,
            spki,
            &self.key,
        )
        .map_err(|_| BAD_KEY)?;
        let dns = Ia5String::new("host.onagents.invalid").map_err(|_| BAD_KEY)?;
        builder
            .add_extension(&SubjectAltName(vec![GeneralName::DnsName(dns)]))
            .map_err(|_| BAD_KEY)?;
        let cert = builder
            .build::<DerSignature>()
            .map_err(|_| BAD_KEY)?
            .to_der()
            .map_err(|_| BAD_KEY)?;
        let key = leaf.to_pkcs8_der().map_err(|_| BAD_KEY)?;
        Ok((cert, key.to_bytes()))
    }

    pub fn fingerprint(&self) -> String {
        fingerprint(&self.cert)
    }
    pub fn sign(&self, route: Route<'_>, body: &[u8], expires: u64) -> Result<Vec<u8>, String> {
        route.sign_with(&self.cert, body, expires, |statement| {
            let signature: DerSignature = self.key.try_sign(statement).map_err(|_| BAD_KEY)?;
            Ok(signature.as_bytes().to_vec())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn binds_account_and_both_devices_to_one_delivery() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("identity");
        let key = Identity::load_or_create(&path).unwrap();
        let pin = &key.fingerprint();
        assert_eq!(*pin, Identity::load_or_create(&path).unwrap().fingerprint());
        let route = Route {
            owner: "user",
            from: "alice",
            to: "bob",
            kind: "agent-chat-v1",
            envelope: "id",
        };
        let proof = key.sign(route, b"hello", 1234).unwrap();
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
