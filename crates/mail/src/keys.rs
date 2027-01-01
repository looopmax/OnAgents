//! These paths live in the adapter's private, single-writer directory.
//! Never replace an unreadable key with a fresh identity.
use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::Path,
};
use zeroize::Zeroizing;

const ERROR: &str = "设备密钥不可用，请检查本机数据目录。";

pub(crate) fn load_or_create<T>(
    kind: onagents_credentials::Kind,
    path: &Path,
    create: impl FnOnce() -> Result<Zeroizing<Vec<u8>>, String>,
    decode: impl Fn(&[u8]) -> Result<T, String>,
) -> Result<T, String> {
    if onagents_credentials::enabled() {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(|_| ERROR)?;
        }
        return onagents_credentials::Store::new(kind, &onagents_credentials::System)
            .read_or_create(path, || create().map(Some), decode)?
            .ok_or_else(|| ERROR.into());
    }
    decode(&legacy(path, create)?)
}

fn legacy(
    path: &Path,
    create: impl FnOnce() -> Result<Zeroizing<Vec<u8>>, String>,
) -> Result<Zeroizing<Vec<u8>>, String> {
    match fs::symlink_metadata(path) {
        Ok(meta) => {
            if !meta.is_file() || !(1..=8192).contains(&meta.len()) {
                return Err(ERROR.into());
            }
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                if meta.permissions().mode() & 0o077 != 0 {
                    return Err(ERROR.into());
                }
            }
            return fs::read(path).map(Zeroizing::new).map_err(|_| ERROR.into());
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
        Err(_) => return Err(ERROR.into()),
    }
    let buf = create()?;
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|_| ERROR)?;
    }
    let mut suffix = [0u8; 16];
    getrandom::getrandom(&mut suffix).map_err(|_| ERROR)?;
    let temp = path.with_extension(format!("partial-{:032x}", u128::from_le_bytes(suffix)));
    let mut opts = OpenOptions::new();
    opts.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }
    let mut output = opts.open(&temp).map_err(|_| ERROR)?;
    let result = output.write_all(&buf).and_then(|_| output.sync_all());
    drop(output);
    if result.and_then(|_| fs::rename(&temp, path)).is_err() {
        let _ = fs::remove_file(&temp);
        return Err(ERROR.into());
    }
    Ok(buf)
}

/// Dedicated local endpoint seed, never shared with signing or mail encryption.
pub fn iroh_secret(path: &Path) -> Result<Zeroizing<[u8; 32]>, String> {
    load_or_create(
        onagents_credentials::Kind::Iroh,
        path,
        || {
            let mut bytes = Zeroizing::new(vec![0; 32]);
            getrandom::getrandom(&mut bytes).map_err(|_| ERROR)?;
            Ok(bytes)
        },
        |bytes| {
            bytes
                .try_into()
                .map(Zeroizing::new)
                .map_err(|_| ERROR.into())
        },
    )
}

#[cfg(test)]
mod tests {
    use crate::{envelope::RelayKeyPair, Identity};
    use std::fs;
    #[test]
    fn invalid_key_files_are_never_silently_reset() {
        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("identity");
        let first = Identity::load_or_create(&path).unwrap().fingerprint();
        let other = temp.path().join("other");
        let second = Identity::load_or_create(&other).unwrap().fingerprint();
        assert_ne!(first, second);
        // A valid but mismatched public certificate is also a storage error.
        let mut mixed = fs::read(&path).unwrap();
        mixed.truncate(32);
        mixed.extend_from_slice(&fs::read(&other).unwrap()[32..]);
        fs::write(&path, &mixed).unwrap();
        assert!(Identity::load_or_create(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), mixed);
        fs::write(&path, b"{}").unwrap();
        assert!(RelayKeyPair::load_or_create(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"{}");
    }
    #[test]
    #[cfg(unix)]
    fn symlink_or_public_file_cannot_become_an_identity() {
        use std::os::unix::fs::{symlink, PermissionsExt};
        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("identity");
        let link = temp.path().join("alias");
        symlink(&path, &link).unwrap();
        assert!(Identity::load_or_create(&link).is_err());
        Identity::load_or_create(&path).unwrap();
        assert!(Identity::load_or_create(&link).is_err());
        fs::set_permissions(&path, fs::Permissions::from_mode(0o644)).unwrap();
        assert!(Identity::load_or_create(&path).is_err());
    }
}
