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

fn enrolled(manager: &Book, local: u8, owner: u8) -> Book {
    let mut book = Book::standalone(fingerprint(&[local]));
    let id = manager
        .binding(&book.local_id)
        .unwrap()
        .membership_id
        .clone();
    book.receive(
        &Binding {
            certificate: vec![owner],
            membership_id: id,
        },
        &manager.space_id,
        "127.0.0.1:47719",
        &manager.roster(&profile("管理者"), |_| Some(profile("成员"))),
    )
    .unwrap();
    book
}

fn restored(book: &Book) -> Book {
    let loaded: Book = serde_json::from_slice(&serde_json::to_vec(book).unwrap()).unwrap();
    loaded.validate(&book.local_id).unwrap();
    assert!(loaded == *book);
    loaded
}

#[test]
fn only_the_manager_can_designate_one_bound_member_and_clear_it_exactly() {
    let mut manager = manager();
    let first = binding(1, 7).id();
    let second = binding(2, 8).id();
    assert!(manager.set_recovery_manager(&first).is_err());
    assert!(manager
        .set_recovery_manager(&manager.local_id.clone())
        .is_err());
    manager.admit(binding(1, 7), &profile("同名")).unwrap();
    manager.admit(binding(2, 8), &profile("同名")).unwrap();
    let mut participant = enrolled(&manager, 2, 0);
    assert!(participant.set_recovery_manager(&first).is_err());
    manager.paused = true;
    assert!(manager.set_recovery_manager(&first).is_err());
    manager.paused = false;
    manager.set_recovery_manager(&first).unwrap();
    let mut manager = restored(&manager);
    assert_eq!(manager.trust_version, 4);
    assert_eq!(manager.recovery_manager_id(), first);
    assert!(manager.set_recovery_manager(&first).is_err());
    assert!(manager.set_recovery_manager(&second).is_err());
    assert!(manager.clear_recovery_manager(&second).is_err());
    assert!(manager.clear_recovery_manager("").is_err());
    assert_eq!(manager.trust_version, 4);
    manager.paused = true;
    manager.clear_recovery_manager(&first).unwrap();
    assert_eq!(manager.trust_version, 5);
    assert!(manager.recovery_manager_id().is_empty());
    manager.paused = false;
    manager.set_recovery_manager(&second).unwrap();
    manager.revoke(&first).unwrap();
    assert_eq!(manager.recovery_manager_id(), second);
    manager.revoke(&second).unwrap();
    assert_eq!(manager.trust_version, 8);
    assert!(restored(&manager).recovery_manager_id().is_empty());
}

#[test]
fn authenticated_designation_is_versioned_and_never_inferred_from_cached_peers() {
    let mut a = manager();
    let b = binding(1, 7);
    let c = binding(2, 8);
    a.admit(b.clone(), &profile("B")).unwrap();
    a.admit(c.clone(), &profile("C")).unwrap();
    let space = a.space_id.clone();
    let roster = |a: &Book| a.roster(&profile("A"), |_| Some(profile("peer")));
    let receive =
        |book: &mut Book, roster: &Roster| book.receive(&binding(0, 8), &space, "endpoint", roster);
    let mut peer = enrolled(&a, 2, 0);
    // Persisted old format has cached peers but no succession instruction.
    let mut legacy = serde_json::to_value(&peer).unwrap();
    assert_eq!(
        legacy
            .as_object_mut()
            .unwrap()
            .remove("recovery_manager_id"),
        Some(serde_json::json!(""))
    );
    assert!(legacy.get("retired_spaces").is_none());
    let mut old: Book = serde_json::from_value(legacy).unwrap();
    old.paused = true;
    assert!(old.recover_management(&a.local_id).is_err());
    let mut same = roster(&a);
    same.recovery_manager_id = c.id();
    assert!(receive(&mut peer, &same).is_err());
    a.set_recovery_manager(&b.id()).unwrap();
    let designated = roster(&a);
    assert_eq!(designated.recovery_manager_id, b.id());
    receive(&mut peer, &designated).unwrap();
    assert!(peer.binding(&b.id()).is_none());
    let before = restored(&peer);
    for pin in [
        String::new(),
        a.local_id.clone(),
        c.id(),
        fingerprint(&[9]),
        "bad".into(),
    ] {
        let mut invalid = designated.clone();
        invalid.recovery_manager_id = pin;
        assert!(receive(&mut peer, &invalid).is_err());
        if invalid.recovery_manager_id != c.id() && !invalid.recovery_manager_id.is_empty() {
            invalid.trust_version += 1;
            assert!(receive(&mut peer, &invalid).is_err());
        }
        assert!(peer == before);
    }
    assert!(peer.clear_recovery_manager(&b.id()).is_err());
    a.clear_recovery_manager(&b.id()).unwrap();
    receive(&mut peer, &roster(&a)).unwrap();
    assert!(peer.recovery_manager_id().is_empty());
    assert!(receive(&mut peer, &designated).is_err());
    peer.paused = true;
    assert!(peer.recover_management(&a.local_id).is_err());
}

#[test]
fn recovery_keeps_the_space_but_requires_new_admissions_and_manual_resume() {
    let mut a = manager();
    let b = binding(1, 7);
    let c = binding(2, 8);
    a.admit(b.clone(), &profile("B")).unwrap();
    a.admit(c.clone(), &profile("C")).unwrap();
    a.set_recovery_manager(&b.id()).unwrap();
    let mut candidate = restored(&enrolled(&a, 1, 0));
    let mut peer = restored(&enrolled(&a, 2, 0));
    assert!(candidate.recover_management(&a.local_id).is_err());
    candidate.paused = true;
    peer.paused = true;
    assert!(candidate.recover_management(&c.id()).is_err());
    assert!(peer.recover_management(&a.local_id).is_err());
    let mut next = restored(&candidate.recover_management(&a.local_id).unwrap());
    assert_eq!(next.manager_id, b.id());
    assert_eq!(next.space_id, a.space_id);
    assert_eq!(next.trust_version, a.trust_version + 1);
    assert!(next.paused && next.retired(&a.local_id));
    assert!(next.bindings().next().is_none() && next.cached().next().is_none());
    assert!(next.endpoint.is_empty() && next.recovery_manager_id().is_empty());
    assert!(next.recover_management(&a.local_id).is_err());
    assert!(next.admit(binding(2, 44), &profile("C")).is_err());
    next.paused = false;
    assert!(next.admit(binding(0, 42), &profile("A")).is_err());
    next.admit(binding(2, 44), &profile("C")).unwrap();
    assert!(!next.permits(&a.space_id, &c.certificate, &c.membership_id));
    let mut retired = restored(&peer.retire_manager(&a.local_id).unwrap().disconnected());
    assert!(retired.accepts_manager(&a.space_id, &b.id()));
    assert!(!retired.accepts_manager(&a.space_id, &fingerprint(&[4])));
    assert!(!retired.accepts_manager(&"f".repeat(32), &a.local_id));
    assert!(retired.accepts_manager(&"f".repeat(32), &fingerprint(&[4])));
    assert!(retired.create(a.space_id.clone()).is_err());
    let mut impostor = Book::standalone(fingerprint(&[4]));
    impostor.create(a.space_id.clone()).unwrap();
    impostor.admit(binding(2, 45), &profile("C")).unwrap();
    let apply = |book: &mut Book, owner: u8, offered: &Book| {
        book.receive(
            &binding(owner, 44),
            &offered.space_id,
            "peer",
            &offered.roster(&profile("owner"), |_| Some(profile("C"))),
        )
    };
    assert!(apply(&mut retired, 4, &impostor).is_err());
    apply(&mut retired, 1, &next).unwrap();
    assert!(restored(&retired).retired(&a.local_id));
    // A second loss on this same space uses only its newest accepted roster.
    let locked = restored(&retired.retire_manager(&b.id()).unwrap());
    assert!(!locked.accepts_manager(&a.space_id, &b.id()));
    assert!(!locked.accepts_manager(&a.space_id, &impostor.local_id));
}

#[test]
fn absent_designation_closes_the_lost_space_and_bad_persisted_pins_fail_validation() {
    let mut a = manager();
    a.admit(binding(1, 7), &profile("B")).unwrap();
    let peer = enrolled(&a, 1, 0);
    let mut locked = restored(&peer.retire_manager(&a.local_id).unwrap());
    let other = fingerprint(&[9]);
    assert!(!locked.accepts_manager(&a.space_id, &other));
    assert!(!locked.accepts_manager("short", &other));
    assert!(!locked.accepts_manager(&a.space_id, ""));
    assert!(locked.create(a.space_id.clone()).is_err());
    for pin in ["bad".to_owned(), a.local_id.clone(), other.clone()] {
        let mut invalid = peer.clone();
        invalid.recovery_manager_id = Some(pin);
        assert!(invalid.validate(&peer.local_id).is_err());
    }
    let mut invalid = locked.clone();
    invalid
        .retired_spaces
        .insert(a.space_id.clone(), "bad".into());
    assert!(invalid.validate(&peer.local_id).is_err());
    let mut invalid = locked.clone();
    invalid
        .retired_spaces
        .insert("not-space".into(), String::new());
    assert!(invalid.validate(&peer.local_id).is_err());
    for i in 2..=64 {
        locked = locked.retire_manager(&fingerprint(&[i])).unwrap();
    }
    assert!(locked.retire_manager(&fingerprint(&[65])).is_err());
    assert!(!restored(&locked).accepts_manager(&a.space_id, &other));
}

#[test]
fn overflow_never_partially_mutates_designation_or_recovery() {
    let mut a = manager();
    a.admit(binding(1, 7), &profile("B")).unwrap();
    let id = fingerprint(&[1]);
    a.trust_version = u32::MAX;
    assert!(a.set_recovery_manager(&id).is_err());
    assert!(a.recovery_manager_id().is_empty());
    a.trust_version -= 1;
    a.set_recovery_manager(&id).unwrap();
    let before = a.clone();
    assert!(a.clear_recovery_manager(&id).is_err());
    assert!(a.revoke(&id).is_err());
    assert!(a == before);
    let mut peer = enrolled(&a, 1, 0);
    peer.paused = true;
    assert!(peer.recover_management(&a.local_id).is_err());
    assert!(peer.manager_id == a.local_id && !peer.retired(&a.local_id));
}

#[test]
fn a_retired_pin_in_an_otherwise_valid_roster_never_becomes_a_successor() {
    let mut a = manager();
    a.admit(binding(1, 7), &profile("B")).unwrap();
    a.admit(binding(2, 8), &profile("C")).unwrap();
    a.set_recovery_manager(&fingerprint(&[2])).unwrap();
    let mut b = Book::standalone(fingerprint(&[1]))
        .retire_manager(&fingerprint(&[2]))
        .unwrap();
    let before = b.clone();
    let roster = a.roster(&profile("A"), |_| Some(profile("member")));
    assert!(b
        .receive(&binding(0, 7), &a.space_id, "peer", &roster)
        .is_err());
    assert!(b == before);

    let mut candidate = enrolled(&a, 2, 0);
    a.revoke(&candidate.local_id).unwrap();
    let revoked = a.roster(&profile("A"), |_| Some(profile("member")));
    assert!(revoked.recovery_manager_id.is_empty());
    // A member who has not yet received a new version knows only its own last roster.
    // A local leave, on the other hand, must erase any active designation.
    candidate = candidate.disconnected();
    assert!(candidate.recovery_manager_id().is_empty());
    candidate.paused = true;
    assert!(candidate.recover_management(&a.local_id).is_err());
}

#[test]
fn rolling_upgrade_backfills_once_from_the_same_authenticated_directory() {
    let mut a = manager();
    let b = binding(1, 7);
    let c = binding(2, 8);
    a.admit(b.clone(), &profile("B")).unwrap();
    a.admit(c.clone(), &profile("C")).unwrap();
    a.set_recovery_manager(&b.id()).unwrap();
    let space = a.space_id.clone();
    let roster = a.roster(&profile("A"), |_| Some(profile("peer")));
    let receive =
        |book: &mut Book, roster: &Roster| book.receive(&binding(0, 7), &space, "endpoint", roster);
    // The old decoder recorded the new trust version but dropped field 286.
    let mut legacy = serde_json::to_value(enrolled(&a, 1, 0)).unwrap();
    legacy
        .as_object_mut()
        .unwrap()
        .remove("recovery_manager_id");
    let mut candidate = restored(&serde_json::from_value(legacy.clone()).unwrap());
    assert_eq!(candidate.trust_version, roster.trust_version);
    candidate.paused = true;
    assert!(candidate.recover_management(&a.local_id).is_err());
    candidate.paused = false;
    let before = candidate.clone();
    assert!(candidate
        .receive(&binding(0, 55), &space, "peer", &roster)
        .is_err());
    let mut altered = roster.clone();
    altered.entries.retain(|r| r.host_id != c.id());
    assert!(receive(&mut candidate, &altered).is_err());
    assert!(candidate == before);
    receive(&mut candidate, &roster).unwrap();
    let mut candidate = restored(&candidate);
    assert_eq!(candidate.recovery_manager_id(), b.id());
    let mut revoked = roster.clone();
    revoked.recovery_manager_id.clear();
    assert!(receive(&mut candidate, &revoked).is_err());
    candidate.paused = true;
    assert!(candidate.recover_management(&a.local_id).is_ok());
    candidate.paused = false;
    a.clear_recovery_manager(&b.id()).unwrap();
    receive(
        &mut candidate,
        &a.roster(&profile("A"), |_| Some(profile("peer"))),
    )
    .unwrap();
    let mut candidate = restored(&candidate);
    let mut replay = roster.clone();
    replay.trust_version = candidate.trust_version;
    assert!(receive(&mut candidate, &replay).is_err());
    candidate.paused = true;
    assert!(candidate.recover_management(&a.local_id).is_err());

    // A first empty roster is also authoritative, including across restart.
    let mut unknown: Book = serde_json::from_value(legacy.clone()).unwrap();
    receive(&mut unknown, &revoked).unwrap();
    assert!(receive(&mut restored(&unknown), &roster).is_err());
    legacy["recovery_manager_id"] = serde_json::Value::Null;
    assert!(serde_json::from_value::<Book>(legacy).is_err());
}
