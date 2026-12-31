use super::*;
use std::{
    cell::{Cell, RefCell},
    collections::HashMap,
};

#[derive(Default)]
struct MemoryVault {
    data: RefCell<HashMap<(String, String), Vec<u8>>>,
    locked: Cell<bool>,
    fail_delete: Cell<bool>,
    fail_check: Cell<bool>,
}

impl Vault for MemoryVault {
    fn get(&self, service: &str, id: &str) -> Result<Secret, String> {
        if self.locked.get() || self.fail_check.get() {
            return Err(LOCKED.into());
        }
        self.data
            .borrow()
            .get(&(service.to_string(), id.to_string()))
            .cloned()
            .map(Secret::new)
            .ok_or_else(|| LOCKED.into())
    }
    fn insert(&self, service: &str, id: &str, value: &[u8]) -> Result<(), String> {
        if self.locked.get() {
            return Err(LOCKED.into());
        }
        self.data
            .borrow_mut()
            .insert((service.into(), id.into()), value.to_vec());
        Ok(())
    }
    fn remove(&self, service: &str, id: &str) -> Result<(), String> {
        if self.fail_delete.replace(false) {
            return Err(LOCKED.into());
        }
        self.data
            .borrow_mut()
            .remove(&(service.into(), id.into()))
            .map(|_| ())
            .ok_or_else(|| LOCKED.into())
    }
}

fn parse(value: &[u8]) -> Result<Vec<u8>, String> {
    if value.starts_with(b"synthetic-") {
        Ok(value.to_vec())
    } else {
        Err("格式无效".into())
    }
}

#[test]
fn migration_rotation_and_deletion_are_separated_by_service() {
    let home = tempfile::tempdir().unwrap();
    let vault = MemoryVault::default();
    for (i, kind) in [
        Kind::Provider,
        Kind::Session,
        Kind::Relay,
        Kind::Signing,
        Kind::Device,
    ]
    .into_iter()
    .enumerate()
    {
        let path = home.path().join(format!("test-{i}.json"));
        let store = Store::new(kind, &vault);
        let old = b"synthetic-legacy";
        replace(&path, old).unwrap();
        let read = || store.read_or_create(&path, || Ok(None), parse);
        assert!(read().unwrap().as_deref() == Some(old.as_slice()));
        let reference = fs::read(&path).unwrap();
        assert!(reference.starts_with(PREFIX));
        assert!(!String::from_utf8_lossy(&reference).contains("synthetic"));
        assert!(
            Store::new(if i == 0 { Kind::Device } else { Kind::Provider }, &vault)
                .resolve(&reference)
                .is_err()
        );
        store.write(&path, Some(b"synthetic-rotated")).unwrap();
        assert!(store.resolve(&reference).is_err());
        assert!(read().unwrap().as_deref() == Some(b"synthetic-rotated"));
        assert_eq!(vault.data.borrow().len(), 1);
        store.write(&path, None).unwrap();
        assert!(vault.data.borrow().is_empty());
        assert!(read().unwrap().is_none());
    }
}

#[test]
fn provider_write_if_preserves_references_on_cancel_or_stale_review() {
    let root = tempfile::tempdir().unwrap();
    let path = root.path().join("provider.json");
    let vault = MemoryVault::default();
    let store = Store::new(Kind::Provider, &vault);
    store.write(&path, Some(b"test-current")).unwrap();
    let reference = fs::read(&path).unwrap();
    let no_change = store.write_if(&path, Some(b"test-local"), |_| Err("changed".into()));
    assert_eq!(no_change, Err("changed".into()));
    assert_eq!(fs::read(&path).unwrap(), reference);
    assert_eq!(vault.data.borrow().len(), 1);
    store
        .write_if(&path, Some(b"test-next"), |existing| {
            assert!(existing == Some(b"test-current".as_slice()));
            Ok(())
        })
        .unwrap();
    assert!(store.resolve(&reference).is_err());
    assert_eq!(vault.data.borrow().len(), 1);
}

#[test]
fn locked_services_failed_validation_and_failed_commits_preserve_prior_data() {
    let home = tempfile::tempdir().unwrap();
    let path = home.path().join("test.json");
    let vault = MemoryVault::default();
    let store = Store::new(Kind::Session, &vault);
    let read = || store.read_or_create(&path, || panic!("must not reset identity"), parse);
    replace(&path, b"synthetic-session").unwrap();
    vault.locked.set(true);
    let error = read().unwrap_err();
    assert_eq!(error, LOCKED);
    assert!(fs::read(&path).unwrap() == b"synthetic-session");
    vault.locked.set(false);
    vault.fail_check.set(true);
    assert!(read().is_err());
    assert!(vault.data.borrow().is_empty());
    vault.fail_check.set(false);
    assert!(store
        .publish(b"synthetic-session", |_| Err(
            "simulated SQLite failure".into()
        ))
        .is_err());
    assert!(vault.data.borrow().is_empty());
    read().unwrap();
    let marker = fs::read(&path).unwrap();
    vault.locked.set(true);
    assert!(read().is_err());
    assert!(store.write(&path, None).is_err());
    assert!(store.write(&path, Some(b"synthetic-other")).is_err());
    assert_eq!(fs::read(&path).unwrap(), marker);
    vault.locked.set(false);
    for next in [Some(b"synthetic-other".as_slice()), None] {
        vault.fail_delete.set(true);
        assert!(store.write(&path, next).is_err());
        assert_eq!(fs::read(&path).unwrap(), marker);
        assert!(read().unwrap().as_deref() == Some(b"synthetic-session"));
        assert_eq!(vault.data.borrow().len(), 1);
    }
    vault.data.borrow_mut().clear();
    assert!(read().is_err());
    assert_eq!(fs::read(&path).unwrap(), marker);
}

#[test]
fn invalid_and_unsafe_legacy_records_are_never_replaced() {
    let home = tempfile::tempdir().unwrap();
    let path = home.path().join("bad.json");
    let vault = MemoryVault::default();
    let store = Store::new(Kind::Relay, &vault);
    let read = || {
        store.read_or_create(
            &path,
            || Ok(Some(Secret::new(b"synthetic-new".to_vec()))),
            parse,
        )
    };
    replace(&path, b"invalid-legacy").unwrap();
    assert!(read().is_err());
    assert_eq!(fs::read(&path).unwrap(), b"invalid-legacy");
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&path, fs::Permissions::from_mode(0o644)).unwrap();
        assert!(store.write(&path, Some(b"synthetic-other")).is_err());
    }
    assert!(vault.data.borrow().is_empty());
    fs::remove_file(&path).unwrap();
    assert!(read().unwrap().as_deref() == Some(b"synthetic-new"));
    assert!(fs::read(&path).unwrap().starts_with(PREFIX));
}
