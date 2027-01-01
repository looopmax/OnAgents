//! Keychain-backed records for the Apple product adapters. Files and SQLite
//! store only opaque references. There is no fallback after a failed lookup.
#![deny(unsafe_op_in_unsafe_fn)]
use serde::{Deserialize, Serialize};
use std::{fs, io::Write, path::Path};
use zeroize::Zeroizing;

#[cfg(target_vendor = "apple")]
mod apple;

pub const LOCKED: &str = "系统钥匙串不可用，请解锁设备并重试。原凭据不会被重置。";
const IO: &str = "凭据记录不可用，请检查本机存储权限。";
const PREFIX: &[u8] = br#"{"onagents_keychain_v1":"#;
pub type Secret = Zeroizing<Vec<u8>>;

#[derive(Clone, Copy)]
pub enum Kind {
    Provider,
    Session,
    Device,
    Signing,
    Iroh,
    Relay,
}

impl Kind {
    fn service(self) -> &'static str {
        match self {
            Self::Provider => "dev.looopmax.onagents.provider.v1",
            Self::Session => "dev.looopmax.onagents.session.v1",
            Self::Device => "dev.looopmax.onagents.host-tls.v1",
            Self::Signing => "dev.looopmax.onagents.signing.v1",
            Self::Iroh => "dev.looopmax.onagents.iroh.v1",
            Self::Relay => "dev.looopmax.onagents.relay.v1",
        }
    }
}

/// The packaged Host and iOS adapter opt in before opening any stores.
/// Library tests, isolated CLI harnesses and non-Apple platforms use their
/// existing platform adapters, never the user's default Keychain.
pub fn enabled() -> bool {
    #[cfg(target_os = "ios")]
    return true;
    #[cfg(target_os = "macos")]
    return MAC_APP.load(std::sync::atomic::Ordering::Acquire);
    #[cfg(not(target_vendor = "apple"))]
    false
}

#[cfg(target_os = "macos")]
static MAC_APP: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "macos")]
pub fn enable_mac_app() {
    MAC_APP.store(true, std::sync::atomic::Ordering::Release);
}

#[cfg(target_os = "macos")]
pub fn valid_mac_client(pid: libc::pid_t) -> bool {
    apple::check_client(pid)
}

pub trait Vault {
    fn get(&self, service: &str, id: &str) -> Result<Secret, String>;
    fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String>;
    fn remove(&self, service: &str, id: &str) -> Result<(), String>;
}

pub struct System;
#[cfg(not(target_vendor = "apple"))]
impl Vault for System {
    fn get(&self, _: &str, _: &str) -> Result<Secret, String> {
        Err(LOCKED.into())
    }
    fn insert(&self, _: &str, _: &str, _: &[u8]) -> Result<(), String> {
        Err(LOCKED.into())
    }
    fn remove(&self, _: &str, _: &str) -> Result<(), String> {
        Err(LOCKED.into())
    }
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Reference {
    onagents_keychain_v1: String,
}

fn nonce() -> Result<String, String> {
    let mut bytes = [0; 16];
    getrandom::getrandom(&mut bytes).map_err(|_| IO)?;
    Ok(format!("{:032x}", u128::from_be_bytes(bytes)))
}

/// A new item is always immutable and read back before publication. This
/// avoids ever pairing an old endpoint with a new model key (or vice versa).
pub struct Store<'a> {
    kind: Kind,
    vault: &'a dyn Vault,
}

impl<'a> Store<'a> {
    pub fn new(kind: Kind, vault: &'a dyn Vault) -> Self {
        Self { kind, vault }
    }
    fn reference(&self, bytes: &[u8]) -> Result<Option<String>, String> {
        if !bytes.starts_with(PREFIX) {
            return Ok(None);
        }
        let r: Reference = serde_json::from_slice(bytes).map_err(|_| IO)?;
        let id = r.onagents_keychain_v1;
        if id.len() != 32 || !id.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(IO.into());
        }
        Ok(Some(id))
    }
    /// Check only an existing OnAgents reference. A legacy record has no
    /// Keychain item to authorize and must not be migrated by this check.
    #[cfg(target_os = "macos")]
    pub fn request_mac_access(&self, reference: &[u8]) -> Result<(), String> {
        if !enabled() {
            return Err(LOCKED.into());
        }
        if let Some(id) = self.reference(reference)? {
            apple::request_access(self.kind.service(), &id)?;
        }
        Ok(())
    }

    #[cfg(target_os = "macos")]
    pub fn request_mac_file_access(&self, path: &Path) -> Result<(), String> {
        let record = self.locked(path, Ok)?;
        if let Some(bytes) = record {
            self.request_mac_access(&bytes)?;
        }
        Ok(())
    }

    pub fn resolve(&self, bytes: &[u8]) -> Result<Option<Secret>, String> {
        self.reference(bytes)?
            .map(|id| self.vault.get(self.kind.service(), &id))
            .transpose()
    }
    pub fn publish(
        &self,
        value: &[u8],
        commit: impl FnOnce(&[u8]) -> Result<(), String>,
    ) -> Result<(), String> {
        if value.is_empty() || value.len() > 65536 {
            return Err(IO.into());
        }
        let service = self.kind.service();
        let id = nonce()?;
        let reference = serde_json::to_vec(&Reference {
            onagents_keychain_v1: id.clone(),
        })
        .map_err(|_| IO)?;
        self.vault.insert(service, &id, value)?;
        let result = self.vault.get(service, &id).and_then(|stored| {
            if stored.as_slice() != value {
                return Err(LOCKED.into());
            }
            commit(&reference)
        });
        if result.is_err() {
            self.vault.remove(service, &id)?;
        }
        result
    }

    /// Serialize all migrations, refreshes and replacements across processes.
    /// The caller owns the private parent directory. The old session's
    /// separate POSIX refresh lock is retained to protect the HTTP round trip.
    fn locked<T>(
        &self,
        path: &Path,
        work: impl FnOnce(Option<Secret>) -> Result<T, String>,
    ) -> Result<T, String> {
        let mut options = fs::OpenOptions::new();
        options.write(true).create(true).truncate(false);
        #[cfg(target_vendor = "apple")]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600).custom_flags(libc::O_NOFOLLOW);
        }
        let lock = options
            .open(path.with_extension("vault-lock"))
            .map_err(|_| IO)?;
        #[cfg(unix)]
        {
            use std::os::fd::AsRawFd;
            // SAFETY: the descriptor is kept alive until work returns. A flock
            // is independent of Supabase's POSIX refresh lock on Darwin.
            if unsafe { libc::flock(lock.as_raw_fd(), libc::LOCK_EX) } != 0 {
                return Err(IO.into());
            }
        }
        #[cfg(not(unix))]
        let _ = lock;
        let current = match fs::symlink_metadata(path) {
            Ok(meta) => {
                if !meta.is_file() || meta.len() > 65536 {
                    return Err(IO.into());
                }
                #[cfg(unix)]
                {
                    use std::os::unix::fs::MetadataExt;
                    if meta.mode() & 0o077 != 0 || meta.nlink() != 1 {
                        return Err(IO.into());
                    }
                }
                Some(Zeroizing::new(fs::read(path).map_err(|_| IO)?))
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
            Err(_) => return Err(IO.into()),
        };
        work(current)
    }

    pub fn read_or_create<T>(
        &self,
        path: &Path,
        create: impl FnOnce() -> Result<Option<Secret>, String>,
        decode: impl Fn(&[u8]) -> Result<T, String>,
    ) -> Result<Option<T>, String> {
        if !path.try_exists().map_err(|_| IO)? && !path.parent().is_some_and(Path::is_dir) {
            return Ok(None);
        }
        self.locked(path, |current| {
            let raw = match current {
                Some(bytes) => bytes,
                None => match create()? {
                    Some(bytes) => bytes,
                    None => return Ok(None),
                },
            };
            if let Some(secret) = self.resolve(&raw)? {
                return decode(&secret).map(Some);
            }
            let parsed = decode(&raw)?;
            self.publish(&raw, |reference| replace(path, reference))?;
            Ok(Some(parsed))
        })
    }

    pub fn write(&self, path: &Path, value: Option<&[u8]>) -> Result<(), String> {
        self.write_if(path, value, |_| Ok(()))
    }

    /// Read, validate and publish under the same advisory lock as the app.
    /// A stale owner confirmation must never replace a newer credential.
    pub fn write_if(
        &self,
        path: &Path,
        value: Option<&[u8]>,
        check: impl FnOnce(Option<&[u8]>) -> Result<(), String>,
    ) -> Result<(), String> {
        self.locked(path, |before| {
            let old = before
                .as_deref()
                .map(|b| self.reference(b))
                .transpose()?
                .flatten();
            let protected = old
                .as_ref()
                .map(|id| self.vault.get(self.kind.service(), id))
                .transpose()?;
            check(
                protected
                    .as_deref()
                    .or(before.as_deref())
                    .map(Vec::as_slice),
            )?;
            if let Some(new) = value {
                self.publish(new, |reference| {
                    replace(path, reference)?;
                    if let Some(id) = old {
                        if self.vault.remove(self.kind.service(), &id).is_err() {
                            replace(path, before.as_ref().ok_or(IO)?)?;
                            return Err(LOCKED.into());
                        }
                    }
                    Ok(())
                })
            } else if let Some(raw) = before {
                fs::remove_file(path).map_err(|_| IO)?;
                if let Some(id) = old {
                    if self.vault.remove(self.kind.service(), &id).is_err() {
                        replace(path, &raw)?;
                        return Err(LOCKED.into());
                    }
                }
                Ok(())
            } else {
                Ok(())
            }
        })
    }
}

fn replace(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let temp = path.with_extension(format!("{}.stage", nonce()?));
    let mut opts = fs::OpenOptions::new();
    opts.create_new(true).write(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    let mut output = opts.open(&temp).map_err(|_| IO)?;
    if output
        .write_all(bytes)
        .and_then(|_| output.sync_all())
        .and_then(|_| fs::rename(&temp, path))
        .is_err()
    {
        let _ = fs::remove_file(&temp);
        return Err(IO.into());
    }
    Ok(())
}

#[cfg(test)]
mod tests;
