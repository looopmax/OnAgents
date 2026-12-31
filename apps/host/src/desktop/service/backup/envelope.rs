//! Random 256-bit recovery codes, standard HKDF-SHA256 key separation and
//! AES-256-GCM envelope encryption. Only the wrapped data key leaves the device.
use ring::{
    aead, hkdf,
    rand::{SecureRandom, SystemRandom},
};
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

const MAGIC: &[u8; 8] = b"OABAK01\n";
const INVALID: &str = "备份损坏，或恢复码不正确。";
pub(super) const MAX: usize = 8 * 1024 * 1024 + 128;
pub(super) type Secret = Zeroizing<Vec<u8>>;
pub(super) fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}
pub(super) fn unhex(s: &str, n: usize) -> Result<Vec<u8>, String> {
    if s.len() != n * 2 || !s.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(INVALID.into());
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).map_err(|_| INVALID.into()))
        .collect()
}
fn random<const N: usize>() -> Result<[u8; N], String> {
    let mut b = [0; N];
    SystemRandom::new()
        .fill(&mut b)
        .map_err(|_| "系统随机源暂不可用。")?;
    Ok(b)
}
pub(super) fn checksum(file: &[u8]) -> String {
    hex(&Sha256::digest(file))
}
pub(super) struct Keys {
    wrap: Secret,
    pub(super) proof: Zeroizing<String>,
}
impl Keys {
    pub(super) fn new(code: &str, id: &str) -> Result<Self, String> {
        let input = Zeroizing::new(unhex(code, 32)?);
        let salt = hkdf::Salt::new(hkdf::HKDF_SHA256, id.as_bytes());
        let prk = salt.extract(&input);
        let derive = |label: &[u8]| -> Result<Secret, String> {
            let info = [label];
            let mut out = Zeroizing::new(vec![0; 32]);
            prk.expand(&info, hkdf::HKDF_SHA256)
                .map_err(|_| INVALID)?
                .fill(&mut out)
                .map_err(|_| INVALID)?;
            Ok(out)
        };
        Ok(Self {
            wrap: derive(b"OnAgents archive key wrapping v1")?,
            proof: Zeroizing::new(hex(&derive(b"OnAgents archive access v1")?)),
        })
    }
    pub(super) fn wrap(&self, key: &[u8], aad: &[u8]) -> Result<String, String> {
        Ok(hex(&seal(&self.wrap, key, aad)?))
    }
    pub(super) fn unwrap(&self, wrapped: &str, aad: &[u8]) -> Result<Secret, String> {
        open(&self.wrap, &unhex(wrapped, 60)?, aad)
    }
}
fn cipher(key: &[u8]) -> Result<aead::LessSafeKey, String> {
    Ok(aead::LessSafeKey::new(
        aead::UnboundKey::new(&aead::AES_256_GCM, key).map_err(|_| INVALID)?,
    ))
}
fn seal(key: &[u8], plain: &[u8], aad: &[u8]) -> Result<Vec<u8>, String> {
    let nonce = random::<12>()?;
    let mut v = plain.to_vec();
    cipher(key)?
        .seal_in_place_append_tag(
            aead::Nonce::assume_unique_for_key(nonce),
            aead::Aad::from(aad),
            &mut v,
        )
        .map_err(|_| INVALID)?;
    let mut bytes = nonce.to_vec();
    bytes.extend(v);
    Ok(bytes)
}
fn open(key: &[u8], raw: &[u8], aad: &[u8]) -> Result<Secret, String> {
    if raw.len() < 28 {
        return Err(INVALID.into());
    }
    let nonce = aead::Nonce::try_assume_unique_for_key(&raw[..12]).map_err(|_| INVALID)?;
    let mut bytes = Zeroizing::new(raw[12..].to_vec());
    let l = cipher(key)?
        .open_in_place(nonce, aead::Aad::from(aad), &mut bytes)
        .map_err(|_| INVALID)?
        .len();
    bytes.truncate(l);
    Ok(bytes)
}
pub(super) struct Envelope {
    pub(super) id: String,
    pub(super) bytes: Vec<u8>,
}
impl Envelope {
    pub(super) fn create(owner: &str, body: &[u8]) -> Result<(Self, Secret), String> {
        let id = random::<16>()?;
        let key = Zeroizing::new(random::<32>()?.to_vec());
        let mut bytes = MAGIC.to_vec();
        bytes.extend(id);
        let e = Self {
            id: hex(&id),
            bytes,
        };
        let encrypted = seal(&key, body, &e.aad(owner))?;
        let mut e = e;
        e.bytes.extend(encrypted);
        Ok((e, key))
    }
    pub(super) fn parse(bytes: Vec<u8>) -> Result<Self, String> {
        if !(52..=MAX).contains(&bytes.len()) || !bytes.starts_with(MAGIC) {
            return Err(INVALID.into());
        }
        Ok(Self {
            id: hex(&bytes[8..24]),
            bytes,
        })
    }
    pub(super) fn aad(&self, owner: &str) -> Vec<u8> {
        format!("OnAgents-Archive-v1/{owner}/{}", self.id).into_bytes()
    }
    pub(super) fn decrypt(&self, owner: &str, key: &[u8]) -> Result<Secret, String> {
        open(key, &self.bytes[24..], &self.aad(owner))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn standard_envelope_roundtrip_is_scoped_to_account_and_separate_code() {
        let (f, key) = Envelope::create("owner-a", b"synthetic archive").unwrap();
        let code = Keys::new(&"01".repeat(32), &f.id).unwrap();
        let wrapped = code.wrap(&key, &f.aad("owner-a")).unwrap();
        let unwrapped = code.unwrap(&wrapped, &f.aad("owner-a")).unwrap();
        assert_eq!(
            &*f.decrypt("owner-a", &unwrapped).unwrap(),
            b"synthetic archive"
        );
        assert!(f.decrypt("another-owner", &unwrapped).is_err());
        assert!(Keys::new(&"02".repeat(32), &f.id)
            .unwrap()
            .unwrap(&wrapped, &f.aad("owner-a"))
            .is_err());
        let mut changed = f.bytes;
        *changed.last_mut().unwrap() ^= 1;
        assert!(Envelope::parse(changed)
            .unwrap()
            .decrypt("owner-a", &key)
            .is_err());
        assert!(Envelope::parse(vec![0; 10]).is_err());
    }
}
