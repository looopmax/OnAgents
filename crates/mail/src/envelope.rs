//! End-to-end encryption for relay envelopes between devices of one account.
//! Per-message ephemeral X25519 ECDH + SHA-256 KDF + AES-256-GCM, authenticated
//! with domain AAD. Realtime gets only opaque ciphertext over a WebSocket.

use aes_gcm::{aead::AeadInPlace, Aes256Gcm, KeyInit};
use base64::Engine;
use sha2::{Digest, Sha256};
use std::collections::{HashSet, VecDeque};
use std::path::Path;
use x25519_dalek::{PublicKey, StaticSecret};
use zeroize::Zeroizing;

const VERSION: u8 = 1;
const DOMAIN: &[u8] = b"onagents-relay-e2e-v1";
const HEADER_LEN: usize = 1 + 32 + 12;
const TAG_LEN: usize = 16;
pub const MAX_PLAINTEXT: usize = 180_000;

const B64: base64::engine::general_purpose::GeneralPurpose =
    base64::engine::general_purpose::STANDARD;

pub struct RelayKeyPair {
    private: StaticSecret,
    public: [u8; 32],
}

impl RelayKeyPair {
    pub fn generate() -> Result<Self, String> {
        let mut private = Zeroizing::new([0u8; 32]);
        getrandom::getrandom(private.as_mut()).map_err(|_| "无法生成中继密钥。".to_string())?;
        Self::from_private_bytes(private.as_ref())
    }

    pub fn from_private_bytes(private: &[u8]) -> Result<Self, String> {
        let scalar: [u8; 32] = private.try_into().map_err(|_| "中继私钥长度无效。")?;
        if scalar == [0; 32] {
            return Err("中继私钥无效。".into());
        }
        let private = StaticSecret::from(scalar);
        let public = PublicKey::from(&private).to_bytes();
        Ok(Self { private, public })
    }

    pub fn public_key_bytes(&self) -> [u8; 32] {
        self.public
    }

    pub fn public_key_b64(&self) -> String {
        B64.encode(self.public)
    }

    pub fn load_or_create(path: &Path) -> Result<Self, String> {
        crate::keys::load_or_create(
            onagents_credentials::Kind::Relay,
            path,
            || {
                let pair = Self::generate()?;
                let encoded = Zeroizing::new(B64.encode(pair.private.as_bytes()));
                Ok(Zeroizing::new(
                    format!(r#"{{"private_b64":"{}"}}"#, encoded.as_str()).into_bytes(),
                ))
            },
            |raw| {
                #[derive(serde::Deserialize)]
                struct StoredKey<'a> {
                    private_b64: &'a str,
                }
                let stored: StoredKey<'_> =
                    serde_json::from_slice(raw).map_err(|_| "中继密钥文件格式无效。")?;
                let bytes = Zeroizing::new(
                    B64.decode(stored.private_b64)
                        .map_err(|_| "中继私钥编码无效。")?,
                );
                Self::from_private_bytes(&bytes)
            },
        )
    }

    fn key_for(&self, peer_public: &[u8], ephemeral: bool) -> Result<Aes256Gcm, String> {
        let peer: [u8; 32] = peer_public.try_into().map_err(|_| "中继公钥长度无效。")?;
        let secret = self.private.diffie_hellman(&PublicKey::from(peer));
        if !secret.was_contributory() {
            return Err("无法完成 X25519 密钥协商。".into());
        }
        let (sender, receiver) = if ephemeral {
            (self.public, peer)
        } else {
            (peer, self.public)
        };
        let key = Zeroizing::new(derive_key(secret.as_bytes(), &sender, &receiver));
        Aes256Gcm::new_from_slice(key.as_ref()).map_err(|_| "无法初始化加密密钥。".into())
    }

    /// Open an envelope produced by `seal_for` addressed to this keypair.
    pub fn open(&self, envelope: &[u8]) -> Result<Vec<u8>, String> {
        if !(HEADER_LEN + TAG_LEN..=HEADER_LEN + TAG_LEN + MAX_PLAINTEXT).contains(&envelope.len())
            || envelope[0] != VERSION
        {
            return Err("加密信封格式或版本无效。".into());
        }
        let eph_pub = &envelope[1..33];
        let nonce_bytes: [u8; 12] = envelope[33..45]
            .try_into()
            .map_err(|_| "加密信封 nonce 无效。".to_string())?;
        let key = self.key_for(eph_pub, false)?;
        let mut buf = envelope[HEADER_LEN..].to_vec();
        key.decrypt_in_place(&nonce_bytes.into(), DOMAIN, &mut buf)
            .map_err(|_| "信封解密或完整性校验失败。")?;
        Ok(buf)
    }
}

fn derive_key(shared: &[u8], eph_pub: &[u8], recipient_pub: &[u8]) -> [u8; 32] {
    let mut h = Sha256::new();
    h.update(DOMAIN);
    h.update(shared);
    h.update(eph_pub);
    h.update(recipient_pub);
    let out = h.finalize();
    let mut key = [0u8; 32];
    key.copy_from_slice(&out);
    key
}

/// Seal `plaintext` for the recipient whose X25519 public key is base64-encoded.
pub fn seal_for(recipient_public_b64: &str, plaintext: &[u8]) -> Result<Vec<u8>, String> {
    if plaintext.len() > MAX_PLAINTEXT {
        return Err("信封明文超过大小上限。".into());
    }
    let recipient_pub = B64
        .decode(recipient_public_b64.trim())
        .map_err(|_| "收件方公钥 base64 无效。".to_string())?;
    if recipient_pub.len() != 32 {
        return Err("收件方公钥长度无效。".into());
    }
    let eph = RelayKeyPair::generate()?;
    let key = eph.key_for(&recipient_pub, true)?;
    let mut nonce = [0u8; 12];
    getrandom::getrandom(&mut nonce).map_err(|_| "无法生成信封随机数。")?;
    let mut body = plaintext.to_vec();
    key.encrypt_in_place(&nonce.into(), DOMAIN, &mut body)
        .map_err(|_| "信封加密失败。")?;

    let mut out = Vec::with_capacity(HEADER_LEN + body.len());
    out.push(VERSION);
    out.extend_from_slice(&eph.public);
    out.extend_from_slice(&nonce);
    out.extend_from_slice(&body);
    Ok(out)
}

/// In-memory deduplicator for `(from_device_id, envelope_id)` pairs so replayed
/// envelopes within their TTL are processed at most once per Host process.
#[derive(Default)]
pub struct EnvelopeReplayGuard {
    seen: HashSet<(String, String)>,
    order: VecDeque<(String, String)>,
}

impl EnvelopeReplayGuard {
    pub fn accept(&mut self, from_device: &str, envelope_id: &str) -> bool {
        let key = (from_device.to_string(), envelope_id.to_string());
        if self.seen.contains(&key) {
            return false;
        }
        if self.order.len() >= 4096 {
            if let Some(old) = self.order.pop_front() {
                self.seen.remove(&old);
            }
        }
        self.seen.insert(key.clone());
        self.order.push_back(key);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encrypt_decrypt_roundtrip_and_tamper_rejection() {
        let a = RelayKeyPair::generate().unwrap();
        let b = RelayKeyPair::generate().unwrap();
        let c = RelayKeyPair::generate().unwrap();
        let msg = "你好，跨内网加密信封".as_bytes();
        let sealed = seal_for(&b.public_key_b64(), msg).unwrap();
        assert!(!sealed.windows(msg.len()).any(|w| w == msg));
        assert_eq!(b.open(&sealed).unwrap(), msg);
        assert!(a.open(&sealed).is_err());
        let mut tampered = sealed.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 1;
        assert!(b.open(&tampered).is_err());

        let _ = c;
    }

    #[test]
    fn persistence_0600_and_replay_guard() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("relay-key.json");
        let a = RelayKeyPair::load_or_create(&path).unwrap();
        let b = RelayKeyPair::load_or_create(&path).unwrap();
        assert_eq!(a.public_key_bytes(), b.public_key_bytes());
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(
                std::fs::metadata(&path).unwrap().permissions().mode() & 0o777,
                0o600
            );
        }
        let mut guard = EnvelopeReplayGuard::default();
        assert!(guard.accept("dev1", "e1"));
        assert!(!guard.accept("dev1", "e1"));
        assert!(guard.accept("dev2", "e1"));
    }
}
