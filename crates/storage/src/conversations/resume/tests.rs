use super::*;

const OWNER: &str = "synthetic";
const THREAD: &str = "remote/editor";

fn directory() -> GroupDirectory {
    let agent = AccountAgent {
        id: "editor".into(),
        device_id: "B".into(),
        name: "同名成员".into(),
        ..Default::default()
    };
    GroupDirectory {
        local: "A".into(),
        devices: ["B".into()].into(),
        online: ["B".into()].into(),
        members: [(THREAD.into(), agent)].into(),
        ..Default::default()
    }
}
fn store(path: &Path, dir: &GroupDirectory) -> ConversationStore {
    let store = ConversationStore::open(path).unwrap();
    store.remember_remote(OWNER, &dir.members[THREAD]).unwrap();
    bind(&store.conn, OWNER, dir).unwrap();
    store
}
fn command(action: ConversationAction) -> ConversationCommand {
    ConversationCommand {
        owner: OWNER.into(),
        thread: THREAD.into(),
        action: action as i32,
        ..Default::default()
    }
}
fn drafts(store: &mut ConversationStore, dir: &GroupDirectory, enabled: bool, id: &str) {
    let req = ConversationCommand {
        thread: String::new(),
        resume_edit: Some(ResumeEdit {
            operation: "drafts".into(),
            allow_drafts: enabled,
            ..Default::default()
        }),
        ..command(ConversationAction::UpdateChatResume)
    };
    store
        .apply_with_directory(&req, id, &[0; 32], false, dir)
        .unwrap();
}
fn save(
    store: &mut ConversationStore,
    dir: &GroupDirectory,
    text: &str,
    id: &str,
    base: Option<&str>,
) {
    let req = ConversationCommand {
        text: text.into(),
        resume_draft_base: base.map(String::from),
        ..command(ConversationAction::SaveDraft)
    };
    store
        .apply_with_directory(&req, id, &[0; 32], false, dir)
        .unwrap();
}
fn ready(store: &mut ConversationStore, dir: &GroupDirectory) {
    assert!(store
        .receive_resume(OWNER, dir, "B", br#"{"type":"ready","drafts":true}"#)
        .unwrap());
}
fn has_private_frame(store: &ConversationStore, text: &str) -> bool {
    store
        .deliveries(OWNER, now() + 5)
        .unwrap()
        .iter()
        .any(|d| String::from_utf8_lossy(&d.body).contains(text))
}

#[test]
fn adopt_legacy_draft_then_partition_requires_reverified_mapping_before_dispatch() {
    let mut dir = directory();
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("test.db");
    let mut db = store(&path, &dir);
    save(&mut db, &dir, "以前的本机草稿", "old", None);
    assert!(!db.resume_view(OWNER, THREAD).unwrap().drafts_enabled);
    drafts(&mut db, &dir, true, "consent");
    assert_eq!(
        heads(&db.conn, OWNER, "draft", THREAD).unwrap()[0].v.value,
        "以前的本机草稿"
    );
    save(
        &mut db,
        &GroupDirectory::default(),
        "断网的私有草稿",
        "offline",
        None,
    );
    ready(&mut db, &dir);
    db.poll_resume(OWNER, &dir, now()).unwrap();
    assert!(has_private_frame(&db, "断网的私有草稿"));
    dir.members.get_mut(THREAD).unwrap().device_id = "C".into();
    db.poll_resume(OWNER, &dir, now()).unwrap();
    assert!(!has_private_frame(&db, "断网的私有草稿"));
    drop(db);
    let reopened = ConversationStore::open(&path).unwrap();
    assert_eq!(
        reopened.view(OWNER, THREAD, 0).unwrap().draft,
        "断网的私有草稿"
    );
    assert!(
        !reopened
            .resume_view("another", THREAD)
            .unwrap()
            .drafts_enabled
    );
}
#[test]
fn stale_editor_and_incoming_edits_survive_until_explicit_current_revision() {
    let dir = directory();
    let mut db = store(Path::new(":memory:"), &dir);
    drafts(&mut db, &dir, true, "enable");
    save(&mut db, &dir, "初稿", "base", None);
    let base = db.resume_view(OWNER, THREAD).unwrap().draft_base;
    ready(&mut db, &dir);
    let msg = br#"{"type":"value","data":{"kind":"draft","target":{"group":false,"id":"editor","device":"B"},"writer":"B","clock":{"A":1,"B":1},"value":"online"}}"#;
    assert!(db.receive_resume(OWNER, &dir, "B", msg).unwrap());
    save(
        &mut db,
        &dir,
        "本机编辑器未保存的修改",
        "local",
        Some(&base),
    );
    let v = db.resume_view(OWNER, THREAD).unwrap();
    assert_eq!(v.conflicts[0].choices.len(), 2);
    let winner = v.conflicts[0]
        .choices
        .iter()
        .find(|p| p.value == "online")
        .unwrap();
    let mut resolve = command(ConversationAction::UpdateChatResume);
    resolve.resume_edit = Some(ResumeEdit {
        operation: "resolve".into(),
        kind: "draft".into(),
        keep: winner.version.clone(),
        revision: "outdated".into(),
        ..Default::default()
    });
    assert!(db
        .apply_with_directory(&resolve, "stale", &[2; 32], false, &dir)
        .is_err());
    assert!(db
        .send_remote(
            &command(ConversationAction::SendChat),
            "blocked",
            &[4; 32],
            &dir.members[THREAD]
        )
        .is_err());
    assert!(db.view(OWNER, THREAD, 0).unwrap().messages.is_empty());
    resolve.resume_edit.as_mut().unwrap().revision = v.conflicts[0].revision.clone();
    db.apply_with_directory(&resolve, "choose", &[1; 32], false, &dir)
        .unwrap();
    assert!(db.receive_resume(OWNER, &dir, "B", msg).unwrap());
    assert!(db.resume_view(OWNER, THREAD).unwrap().conflicts.is_empty());
    assert_eq!(db.view(OWNER, THREAD, 0).unwrap().draft, "online");
}
#[test]
fn duplicate_message_anchors_and_changed_owner_never_guess() {
    let mut dir = directory();
    let mut db = store(Path::new(":memory:"), &dir);
    for _ in 0..2 {
        db.conn
            .execute(
                "INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,?,10,'same')",
                params![OWNER, THREAD],
            )
            .unwrap();
    }
    let value = anchor(&db.conn, OWNER, THREAD, 1).unwrap();
    assert_eq!(position(&db.conn, OWNER, THREAD, &value).unwrap(), None);
    assert!(!value.contains("same"));
    drafts(&mut db, &dir, true, "opt");
    save(&mut db, &dir, "keep-private", "save", None);
    ready(&mut db, &dir);
    db.poll_resume(OWNER, &dir, now()).unwrap();
    assert!(has_private_frame(&db, "keep-private"));
    dir.local = "different".into();
    db.poll_resume(OWNER, &dir, now()).unwrap();
    assert!(!has_private_frame(&db, "keep-private"));
    assert!(!db
        .receive_resume(OWNER, &dir, "B", br#"{"type":"ready","drafts":true}"#)
        .unwrap());
}
