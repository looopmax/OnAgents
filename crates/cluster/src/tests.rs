use super::*;

fn profile(name: &str) -> Profile {
    Profile {
        name: name.into(),
        platform: "Linux".into(),
        model_ready: true,
    }
}
fn binding(key: u8, generation: u8) -> Binding {
    Binding {
        certificate: vec![key],
        membership_id: fingerprint(&[generation]),
    }
}
fn manager() -> Book {
    let mut book = Book::standalone(fingerprint(&[0]));
    book.create("a".repeat(32)).unwrap();
    book
}

#[test]
fn membership_is_scoped_to_the_space_certificate_and_admission() {
    let mut book = manager();
    let b = binding(1, 42);
    let c = binding(2, 43);
    book.admit(b.clone(), &profile("书房")).unwrap();
    book.admit(c.clone(), &profile("书房")).unwrap();
    let permits = |ledger: &Book, b: &Binding| {
        ledger.permits(&ledger.space_id, &b.certificate, &b.membership_id)
    };
    assert_eq!(book.trust_version, 3);
    assert!(permits(&book, &b) && permits(&book, &c));
    assert!(!book.permits("wrong", &b.certificate, &b.membership_id));
    assert!(!book.permits(&book.space_id, &c.certificate, &b.membership_id));
    book.revoke(&b.id()).unwrap();
    assert!(!permits(&book, &b) && permits(&book, &c));
    book.admit(binding(1, 55), &profile("书房")).unwrap();
    assert!(!permits(&book, &b));
    assert!(permits(&book, &binding(1, 55)));
    book.paused = true;
    assert!(!permits(&book, &c));
    assert_eq!(book.trust_version, 5);
}

#[test]
fn shared_directory_never_creates_transitive_trust_and_rejects_rollback() {
    let mut a = manager();
    let b = binding(1, 50);
    let c = binding(2, 51);
    a.admit(b.clone(), &profile("B")).unwrap();
    let mut local = Book::standalone(b.id());
    let apply = |book: &mut Book, list: &Roster| {
        book.receive(
            &binding(0, 50),
            &a.space_id.clone(),
            "192.168.0.5:47719",
            list,
        )
    };
    let list = a.roster(&profile("A"), |_| Some(profile("B")));
    let mut updated = a.clone();
    updated.admit(c.clone(), &profile("C")).unwrap();
    let next = updated.roster(&profile("A"), |_| Some(profile("B")));
    assert_eq!(apply(&mut local, &list).unwrap().len(), 1);
    assert_eq!(apply(&mut local, &next).unwrap().len(), 2);
    assert!(local.contains(&c.id()) && local.binding(&c.id()).is_none());
    assert_eq!(local.bindings().count(), 1);
    assert!(local.cached().all(|row| !row.online && !row.model_ready));
    let before = local.clone();
    assert!(local.revoke(&c.id()).is_err());
    assert!(local.admit(binding(3, 52), &profile("D")).is_err());
    assert!(apply(&mut local, &list).is_err());
    let mut changed = list.clone();
    changed.trust_version = next.trust_version;
    assert!(apply(&mut local, &changed).is_err());
    let mut invalid = next.clone();
    invalid.entries.push(invalid.entries[0].clone());
    assert!(apply(&mut local, &invalid).is_err());
    invalid.entries.retain(|r| r.host_id != b.id());
    assert!(apply(&mut local, &invalid).is_err());
    assert!(local == before);
}

#[test]
fn admission_is_bounded_even_for_duplicate_names() {
    let mut a = manager();
    assert!(a.admit(binding(0, 1), &profile("A")).is_err());
    assert!(a.admit(binding(1, 2), &profile("a\nb")).is_err());
    assert!(a.admit(binding(1, 2), &profile("A\u{202e}B")).is_err());
    for i in 1..MAX_HOSTS as u8 {
        a.admit(binding(i, i), &profile("工作台")).unwrap();
    }
    assert!(a.full());
    assert_eq!(a.admit(binding(99, 3), &profile("D")).unwrap_err(), FULL);
    assert!(a.validate(&a.local_id).is_ok());
    assert!(a.validate("other-installation").is_err());
}

#[test]
fn retirement_preserves_legacy_books_and_never_evicts_an_old_pin() {
    let local = fingerprint(&[0]);
    let original = Book::standalone(local.clone());
    let legacy = serde_json::to_value(&original).unwrap();
    assert!(legacy.get("retired_managers").is_none());
    let mut book: Book = serde_json::from_value(legacy).unwrap();
    assert!(book == original);
    assert!(book.retire_manager(&local).is_err());
    assert!(book.retire_manager("short").is_err());
    let first = fingerprint(&[1]);
    for i in 1..=64 {
        book = book.retire_manager(&fingerprint(&[i])).unwrap();
    }
    assert!(book.retire_manager(&first).is_err());
    assert!(book.retire_manager(&fingerprint(&[65])).is_err());
    let mut restored: Book = serde_json::from_slice(&serde_json::to_vec(&book).unwrap()).unwrap();
    assert!(restored.validate(&local).is_ok() && restored.retired(&first));
    restored.create("b".repeat(32)).unwrap();
    assert!(restored.admit(binding(1, 99), &profile("old")).is_err());
    assert!(restored.disconnected().retired(&first));
}
