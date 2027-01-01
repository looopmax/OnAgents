use super::{Secret, System, Vault, LOCKED};

#[cfg(target_os = "macos")]
mod desktop {
    use super::*;
    use security_framework::os::macos::keychain::SecKeychain;

    fn unattended<T>(work: impl FnOnce() -> Result<T, String>) -> Result<T, String> {
        // Interaction policy is process-wide. Serialize and restore on drop.
        static LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());
        let _guard = LOCK.lock().map_err(|_| LOCKED)?;
        let _no_ui = SecKeychain::disable_user_interaction().map_err(|_| LOCKED)?;
        work()
    }

    #[cfg(target_os = "macos")]
    pub(crate) fn check_client(pid: libc::pid_t) -> bool {
        use security_framework::os::macos::code_signing::{
            Flags, GuestAttributes, SecCode, SecRequirement,
        };
        let Ok(me) = SecCode::for_self(Flags::empty()) else {
            return false;
        };
        let mut attrs = GuestAttributes::new();
        attrs.set_pid(pid);
        let Ok(client) = SecCode::copy_guest_with_attribues(None, &attrs, Flags::empty()) else {
            return false;
        };
        // Distribution builds require an Apple-anchored client. Locally
        // ad-hoc signed app bundles have no distribution certificate.
        let Ok(anchor) = "anchor apple generic".parse::<SecRequirement>() else {
            return false;
        };
        let trusted = me.check_validity(Flags::empty(), &anchor).is_ok();
        let requirement = if trusted {
            r#"identifier "dev.looopmax.onagents" and anchor apple generic"#
        } else {
            r#"identifier "dev.looopmax.onagents""#
        };
        requirement
            .parse::<SecRequirement>()
            .is_ok_and(|identity| client.check_validity(Flags::empty(), &identity).is_ok())
    }

    // Called only from the bundled app's one-shot, foreground access check.
    // macOS owns the permission dialog. Do not export a value to the caller
    // or change the process-wide interaction policy for background reads.
    pub(crate) fn request_access(service: &str, id: &str) -> Result<(), String> {
        let keychain = SecKeychain::default().map_err(|_| LOCKED)?;
        drop(MacVault(&keychain).get(service, id)?);
        Ok(())
    }

    impl Vault for System {
        fn get(&self, service: &str, id: &str) -> Result<Secret, String> {
            unattended(|| {
                let keychain = SecKeychain::default().map_err(|_| LOCKED)?;
                MacVault(&keychain).get(service, id)
            })
        }
        fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String> {
            unattended(|| {
                let keychain = SecKeychain::default().map_err(|_| LOCKED)?;
                MacVault(&keychain).insert(service, id, value)
            })
        }
        fn remove(&self, service: &str, id: &str) -> Result<(), String> {
            unattended(|| {
                let keychain = SecKeychain::default().map_err(|_| LOCKED)?;
                MacVault(&keychain).remove(service, id)
            })
        }
    }

    struct MacVault<'a>(&'a SecKeychain);
    impl Vault for MacVault<'_> {
        fn get(&self, service: &str, id: &str) -> Result<Secret, String> {
            self.0
                .find_generic_password(service, id)
                .map(|(data, _)| Secret::new(data.to_vec()))
                .map_err(|_| LOCKED.into())
        }
        fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String> {
            self.0
                .add_generic_password(service, id, value)
                .map_err(|_| LOCKED.into())
        }
        fn remove(&self, service: &str, id: &str) -> Result<(), String> {
            let (_, item) = self
                .0
                .find_generic_password(service, id)
                .map_err(|_| LOCKED)?;
            item.delete();
            match self.0.find_generic_password(service, id) {
                Err(error) if error.code() == -25300 => Ok(()),
                _ => Err(LOCKED.into()),
            }
        }
    }

    #[test]
    #[ignore = "manual smoke creates one temporary, non-default Keychain"]
    fn isolated_mac_round_trip() {
        use crate::{nonce, replace, Kind, Store};
        use security_framework::os::macos::keychain::CreateOptions;
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fixture.json");
        let legacy = b"synthetic-isolated-provider";
        replace(&path, legacy).unwrap();
        unattended(|| {
            let keychain = CreateOptions::new()
                .prompt_user(false)
                .password(&nonce()?)
                .create(dir.path().join("synthetic.keychain"))
                .map_err(|error| format!("fixture creation: {}", error.code()))?;
            let vault = MacVault(&keychain);
            let store = Store::new(Kind::Provider, &vault);
            let load = || {
                store.read_or_create(&path, || Ok(None), |bytes| Ok(Secret::new(bytes.to_vec())))
            };
            assert!(load()?
                .as_deref()
                .is_some_and(|bytes| bytes.as_slice() == legacy));
            let first = std::fs::read(&path).unwrap();
            assert!(first.starts_with(crate::PREFIX));
            store.write(&path, Some(b"synthetic-next"))?;
            assert!(store.resolve(&first).is_err());
            assert!(load()?
                .as_deref()
                .is_some_and(|bytes| bytes.as_slice() == b"synthetic-next"));
            let second = std::fs::read(&path).unwrap();
            store.write(&path, None)?;
            assert!(!path.exists() && store.resolve(&second).is_err());
            Ok(())
        })
        .unwrap();
    }
}

#[cfg(target_os = "ios")]
impl Vault for System {
    fn get(&self, service: &str, id: &str) -> Result<Secret, String> {
        security_framework::passwords::get_generic_password(service, id)
            .map(Secret::new)
            .map_err(|_| LOCKED.into())
    }
    fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String> {
        use security_framework::{
            access_control::{ProtectionMode, SecAccessControl},
            passwords,
        };
        let mut options = passwords::PasswordOptions::new_generic_password(service, id);
        let acl = SecAccessControl::create_with_protection(
            Some(ProtectionMode::AccessibleWhenUnlockedThisDeviceOnly),
            0,
        )
        .map_err(|_| LOCKED)?;
        options.set_access_control(acl);
        passwords::set_generic_password_options(value, options).map_err(|_| LOCKED.into())
    }
    fn remove(&self, service: &str, id: &str) -> Result<(), String> {
        security_framework::passwords::delete_generic_password(service, id)
            .map_err(|_| LOCKED.into())
    }
}

#[cfg(target_os = "macos")]
pub(crate) use desktop::{check_client, request_access};
