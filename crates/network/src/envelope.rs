//! End-to-end encryption for relay envelopes between devices of one account.
//! Per-message ephemeral X25519 ECDH + SHA-256 KDF + AES-256-GCM, authenticated
//! with domain AAD. The coordinator Edge Function and Postgres only see base64
//! ciphertext in `payload_b64`.

use aws_lc_rs::aead::{Aad, LessSafeKey, Nonce, UnboundKey, AES_256_GCM};
use aws_lc_rs::agreement::{self, UnparsedPublicKey};
use base64::Engine;
use sha2::{Digest, Sha256};
use std::collections::{HashSet, VecDeque};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;

const VERSION: u8 = 1;
const DOMAIN: &[u8] = b"onagents-relay-e2e-v1";
const HEADER_LEN: usize = 1 + 32 + 12;
const TAG_LEN: usize = 16;
pub const MAX_PLAINTEXT: usize = 180_000;

const B64: base64::engine::general_purpose::GeneralPurpose =
    base64::engine::general_purpose::STANDARD;

pub struct RelayKeyPair {
    private: [u8; 32],
    public: [u8; 32],
}

impl RelayKeyPair {
    pub fn generate() -> Result<Self, String> {
        let mut private = [0u8; 32];
        getrandom::getrandom(&mut private).map_err(|_| "无法生成中继密钥。".to_string())?;
        Self::from_private_bytes(&private)
    }

    pub fn from_private_bytes(private: &[u8]) -> Result<Self, String> {
        if private.len() != 32 {
            return Err("中继私钥长度无效。".into());
        }
        let mut scalar = [0u8; 32];
        scalar.copy_from_slice(private);
        let key = agreement::PrivateKey::from_private_key(&agreement::X25519, &scalar)
            .map_err(|_| "中继私钥无效。".to_string())?;
        let public_key = key
            .compute_public_key()
            .map_err(|_| "无法计算中继公钥。".to_string())?;
        let raw = public_key.as_ref();
        if raw.len() != 32 {
            return Err("中继公钥长度无效。".into());
        }
        let mut public = [0u8; 32];
        public.copy_from_slice(raw);
        Ok(Self {
            private: scalar,
            public,
        })
    }

    pub fn public_key_bytes(&self) -> [u8; 32] {
        self.public
    }

    pub fn public_key_b64(&self) -> String {
        B64.encode(self.public)
    }

    pub fn load_or_create(path: &Path) -> Result<Self, String> {
        if let Ok(meta) = fs::symlink_metadata(path) {
            if !meta.file_type().is_file() {
                return Err("中继密钥路径不是普通文件。".into());
            }
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                if meta.permissions().mode() & 0o077 != 0 {
                    return Err("中继密钥权限必须为 0600。".into());
                }
            }
            #[derive(serde::Deserialize)]
            struct StoredKey {
                private_b64: String,
            }
            let raw = fs::read(path).map_err(|_| "无法读取中继密钥。".to_string())?;
            let stored: StoredKey =
                serde_json::from_slice(&raw).map_err(|_| "中继密钥文件格式无效。".to_string())?;
            let bytes = B64
                .decode(stored.private_b64)
                .map_err(|_| "中继私钥编码无效。".to_string())?;
            return Self::from_private_bytes(&bytes);
        }

        let pair = Self::generate()?;
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|_| "无法创建中继密钥目录。".to_string())?;
        }
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let tmp = path.with_extension(format!("tmp-{stamp}"));
        let mut opts = OpenOptions::new();
        opts.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            opts.mode(0o600);
        }
        let mut file = opts
            .open(&tmp)
            .map_err(|_| "无法写入中继密钥临时文件。".to_string())?;
        let content = serde_json::to_vec(&serde_json::json!({
            "private_b64": B64.encode(pair.private),
        }))
        .map_err(|_| "序列化中继密钥失败。".to_string())?;
        file.write_all(&content)
            .and_then(|_| file.sync_all())
            .map_err(|_| "写入中继密钥失败。".to_string())?;
        fs::rename(&tmp, path).map_err(|_| "保存中继密钥失败。".to_string())?;
        Ok(pair)
    }

    fn secret_with(&self, peer_public: &[u8]) -> Result<Vec<u8>, String> {
        let private = agreement::PrivateKey::from_private_key(&agreement::X25519, &self.private)
            .map_err(|_| "中继私钥无效。".to_string())?;
        let unparsed = UnparsedPublicKey::new(&agreement::X25519, peer_public);
        agreement::agree(
            &private,
            unparsed,
            "无法完成 X25519 密钥协商。".to_string(),
            |s| Ok(s.to_vec()),
        )
    }

    /// Open an envelope produced by `seal_for` addressed to this keypair.
    pub fn open(&self, envelope: &[u8]) -> Result<Vec<u8>, String> {
        if envelope.len() < HEADER_LEN + TAG_LEN || envelope[0] != VERSION {
            return Err("加密信封格式或版本无效。".into());
        }
        let eph_pub = &envelope[1..33];
        let nonce_bytes: [u8; 12] = envelope[33..45]
            .try_into()
            .map_err(|_| "加密信封 nonce 无效。".to_string())?;
        let shared = self.secret_with(eph_pub)?;
        let key = derive_key(&shared, eph_pub, &self.public);
        let mut buf = envelope[HEADER_LEN..].to_vec();
        let opened = open_gcm(&key, nonce_bytes, &mut buf)?;
        if opened.len() > MAX_PLAINTEXT {
            return Err("信封明文过大。".into());
        }
        Ok(opened.to_vec())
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

fn open_gcm<'a>(
    key: &[u8; 32],
    nonce: [u8; 12],
    buf: &'a mut [u8],
) -> Result<&'a mut [u8], String> {
    let unbound =
        UnboundKey::new(&AES_256_GCM, key).map_err(|_| "无法初始化加密密钥。".to_string())?;
    let aead = LessSafeKey::new(unbound);
    aead.open_in_place(Nonce::assume_unique_for_key(nonce), Aad::from(DOMAIN), buf)
        .map_err(|_| "信封解密或完整性校验失败。".to_string())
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
    let private = agreement::PrivateKey::from_private_key(&agreement::X25519, &eph.private)
        .map_err(|_| "临时私钥无效。".to_string())?;
    let shared = agreement::agree(
        &private,
        UnparsedPublicKey::new(&agreement::X25519, recipient_pub.as_slice()),
        "无法完成 X25519 密钥协商。".to_string(),
        |s| Ok(s.to_vec()),
    )?;
    let key_bytes = derive_key(&shared, &eph.public, &recipient_pub);

    let mut nonce = [0u8; 12];
    getrandom::getrandom(&mut nonce).map_err(|_| "无法生成信封随机数。".to_string())?;
    let unbound = UnboundKey::new(&AES_256_GCM, &key_bytes)
        .map_err(|_| "无法初始化加密密钥。".to_string())?;
    let aead = LessSafeKey::new(unbound);
    let mut body = plaintext.to_vec();
    aead.seal_in_place_append_tag(
        Nonce::assume_unique_for_key(nonce),
        Aad::from(DOMAIN),
        &mut body,
    )
    .map_err(|_| "信封加密失败。".to_string())?;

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
                fs::metadata(&path).unwrap().permissions().mode() & 0o777,
                0o600
            );
        }
        let mut guard = EnvelopeReplayGuard::default();
        assert!(guard.accept("dev1", "e1"));
        assert!(!guard.accept("dev1", "e1"));
        assert!(guard.accept("dev2", "e1"));
    }
}
