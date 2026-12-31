use super::*;
use std::{fs, os::unix::fs::symlink};

const ID: &str = "77777777777777777777777777777777";

#[test]
fn only_one_regular_file_and_no_parent_or_final_link() {
    let tmp = tempfile::tempdir().unwrap();
    let base = tmp.path().canonicalize().unwrap();
    let dir = base.join("scope");
    fs::create_dir(&dir).unwrap();
    let root = dir.to_str().unwrap();
    let outside = base.join("secret.txt");
    fs::write(&outside, "untouched").unwrap();
    symlink(&outside, dir.join("symlink.txt")).unwrap();
    fs::hard_link(&outside, dir.join("hard.txt")).unwrap();
    symlink(&dir, base.join("alias")).unwrap();
    for name in [
        "../secret.txt",
        "/outside.txt",
        "a/../secret.txt",
        "symlink.txt",
        "hard.txt",
        ".settings.json",
        "file.exe",
        "bad\u{202e}.md",
    ] {
        assert!(
            Selection::prepare(root, name, ModeOfUse::Write).is_err(),
            "{name}"
        );
    }
    assert!(Selection::prepare(
        base.join("alias").to_str().unwrap(),
        "new.md",
        ModeOfUse::Write
    )
    .is_err());
    let pending = Selection::prepare(root, "pending.md", ModeOfUse::Write).unwrap();
    symlink(&outside, dir.join("pending.md")).unwrap();
    assert!(pending.apply(ID, "changed").is_err());
    assert_eq!(fs::read_to_string(outside).unwrap(), "untouched");
}

#[cfg(target_os = "macos")]
#[test]
fn single_file_only_pins_the_approved_regular_file() {
    let tmp = tempfile::tempdir().unwrap();
    let base = tmp.path().canonicalize().unwrap();
    let dir = base.join("selected");
    fs::create_dir(&dir).unwrap();
    let root = dir.to_str().unwrap();
    let selected = dir.join("notes.md");
    fs::write(&selected, "approved").unwrap();
    let pick = |name| Selection::prepare_single_file(root, name, ModeOfUse::Read);
    assert_eq!(pick("notes.md").unwrap().read().unwrap(), b"approved");
    for mode in [ModeOfUse::Write, ModeOfUse::Remove] {
        assert!(Selection::prepare_single_file(root, "notes.md", mode).is_err());
    }
    let old = pick("notes.md").unwrap();
    assert!(old.apply(ID, "unexpected").is_err());
    fs::rename(&selected, dir.join("old.md")).unwrap();
    fs::write(&selected, "replaced").unwrap();
    assert!(old.read().is_err());
    let changed = pick("notes.md").unwrap();
    fs::write(&selected, "changed again").unwrap();
    assert!(changed.read().is_err());
    let alias = base.join("alias");
    symlink(&dir, &alias).unwrap();
    assert!(
        Selection::prepare_single_file(alias.to_str().unwrap(), "notes.md", ModeOfUse::Read)
            .is_err()
    );
    symlink(&selected, dir.join("link.md")).unwrap();
    fs::hard_link(&selected, dir.join("hard.md")).unwrap();
    for name in [
        "link.md",
        "hard.md",
        "notes.md",
        "../notes.md",
        ".",
        "onagents-previous-1.md",
    ] {
        assert!(pick(name).is_err(), "{name}");
    }
}

#[test]
fn applies_once_and_preserves_replaced_or_removed_targets() {
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().canonicalize().unwrap();
    let root = dir.to_str().unwrap();
    let select = |mode| Selection::prepare(root, "notes.md", mode).unwrap();
    let job = select(ModeOfUse::Write);
    assert_eq!(job.bytes(), None);
    job.apply(ID, "first").unwrap();
    assert!(job.apply(ID, "twice").is_err());
    let previous = select(ModeOfUse::Read);
    assert_eq!(previous.read().unwrap(), b"first");
    assert!(previous.apply(ID, "unexpected write").is_err());
    select(ModeOfUse::Write).apply(ID, "second").unwrap();
    assert!(previous.read().is_err());
    assert_eq!(
        fs::read_to_string(dir.join(format!("onagents-previous-{ID}.bak"))).unwrap(),
        "first"
    );
    let erase = select(ModeOfUse::Remove);
    assert!(erase.apply(ID, "").is_err());
    assert_eq!(select(ModeOfUse::Read).read().unwrap(), b"second");
    let id = "a".repeat(32);
    erase.apply(&id, "").unwrap();
    assert!(!dir.join("notes.md").exists());
    assert_eq!(
        fs::read_to_string(dir.join(format!("onagents-previous-{id}.bak"))).unwrap(),
        "second"
    );
}

#[test]
fn member_directories_are_private_pinned_and_distinct() {
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().canonicalize().unwrap();
    let a = workspace(&dir, &"1".repeat(64)).unwrap();
    let b = workspace(&dir, &"2".repeat(64)).unwrap();
    assert_ne!(a, b);
    assert_eq!(fs::metadata(&a).unwrap().mode() & 0o777, 0o700);
    Selection::prepare(&a, "notes.txt", ModeOfUse::Write)
        .unwrap()
        .apply(ID, "member one")
        .unwrap();
    assert!(Selection::prepare(&b, "notes.txt", ModeOfUse::Read).is_err());
    let pending = Selection::prepare(&a, "notes.txt", ModeOfUse::Read).unwrap();
    fs::rename(&a, dir.join("hidden")).unwrap();
    fs::create_dir(&a).unwrap();
    assert!(pending.read().is_err());
    assert!(workspace(&dir, "../second").is_err());
}

#[test]
fn edits_invalid_utf8_and_large_or_stale_content_are_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    let dir = tmp.path().canonicalize().unwrap();
    let root = dir.to_str().unwrap();
    let path = dir.join("notes.txt");
    fs::write(&path, [0xff, 0]).unwrap();
    let select = || Selection::prepare(root, "notes.txt", ModeOfUse::Read);
    assert!(select().unwrap().read().is_err());
    let pending = Selection::prepare(root, "notes.txt", ModeOfUse::Remove).unwrap();
    fs::write(&path, "changed").unwrap();
    assert!(pending.apply(ID, "").is_err());
    fs::write(&path, vec![1; TEXT_MAX + 1]).unwrap();
    assert!(select().is_err());
    assert!(Selection::prepare(root, "notes.png", ModeOfUse::Write).is_err());
}
