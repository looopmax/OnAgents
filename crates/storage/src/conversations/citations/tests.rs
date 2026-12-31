use super::*;
use crate::conversations::tests::agent;

fn setup() -> (ConversationStore, GroupDirectory) {
    let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
    db.apply(&agent("one"), "one", &[1; 32], false).unwrap();
    db.apply(&agent("two"), "two", &[2; 32], false).unwrap();
    let mut dir = GroupDirectory {
        local: "A".into(),
        ..Default::default()
    };
    let peer = AccountAgent {
        id: "peer".into(),
        device_id: "B".into(),
        name: "远端".into(),
        ..Default::default()
    };
    db.remember_remote("user-a", &peer).unwrap();
    dir.members.insert("remote/peer".into(), peer);
    db.conn
        .execute_batch(
            "INSERT INTO chat_messages(owner,thread,created,body) VALUES
        ('user-a','agent/one',1,'核对授权期限'),
        ('user-a','remote/peer',2,'核对授权目标');
        UPDATE chat_threads SET draft='尚未发送' WHERE thread='agent/two';",
        )
        .unwrap();
    (db, dir)
}

fn select(db: &ConversationStore, dir: &GroupDirectory, source: u32) -> ConversationCommand {
    let search = ChatSearch {
        text: "核对".into(),
        thread: if source == 1 {
            "agent/one"
        } else {
            "remote/peer"
        }
        .into(),
        source,
        ..Default::default()
    };
    let lookup = ConversationCommand {
        action: ConversationAction::SearchChat.into(),
        owner: "user-a".into(),
        search: Some(search.clone()),
        ..Default::default()
    };
    let hit = db
        .search_chat(&lookup, dir)
        .unwrap()
        .search_results
        .unwrap()
        .hits
        .pop()
        .unwrap();
    ConversationCommand {
        action: ConversationAction::SendCitation.into(),
        owner: "user-a".into(),
        thread: "agent/two".into(),
        citation: Some(CitationSelection {
            source: Some(search),
            stamp: hit.citation_stamp,
            revision: 1,
            recipient: "f".repeat(64),
            ..Default::default()
        }),
        ..Default::default()
    }
}

#[test]
fn preview_send_and_local_change_markers_do_not_modify_the_snapshot_or_the_draft() {
    let (mut db, dir) = setup();
    let cmd = select(&db, &dir, 1);
    let job = db.apply(&cmd, "once", &[3; 32], true).unwrap().unwrap();
    assert_eq!(job.text, "「引用 · 发送时摘录」\n核对授权期限");
    assert!(job.facts.is_empty() && job.history.is_empty());
    assert!(db.apply(&cmd, "once", &[3; 32], true).unwrap().is_none());
    assert!(db.apply(&cmd, "once", &[4; 32], true).is_err());
    db.finish(&job, Ok("已收到".into())).unwrap();
    for (sql, state) in [
        ("SELECT 1;", CitationState::CitedSnapshot),
        (
            "UPDATE chat_messages SET body='核对修改后内容' WHERE seq=1;",
            CitationState::CitedChanged,
        ),
        (
            "DELETE FROM chat_messages WHERE seq=1;",
            CitationState::CitedDeleted,
        ),
    ] {
        db.conn.execute_batch(sql).unwrap();
        let view = db.view("user-a", "agent/two", 0).unwrap();
        assert_eq!(view.messages.len(), 2);
        assert_eq!(view.messages[0].citation_state(), state);
        assert_eq!(view.messages[0].text, job.text);
        assert_eq!(view.draft, "尚未发送");
        if state != CitationState::CitedSnapshot {
            assert!(db.apply(&cmd, "again", &[5; 32], true).is_err());
        }
    }
}

#[test]
fn revoked_source_changed_destination_and_forged_text_are_rejected() {
    let (mut db, mut dir) = setup();
    let direct = select(&db, &dir, 1);
    let remote = select(&db, &dir, 2);
    dir.members.clear();
    assert!(db
        .apply_with_directory(&remote, "a", &[4; 32], true, &dir)
        .is_err());
    let mut mixed = direct.clone();
    mixed.text = "伪造".into();
    assert!(db.apply(&mixed, "c", &[4; 32], true).is_err());
    mixed = direct.clone();
    mixed.citation.as_mut().unwrap().stamp[1] ^= 1;
    assert!(db.apply(&mixed, "d", &[4; 32], true).is_err());
    mixed = direct.clone();
    mixed.owner = "user-b".into();
    assert!(db.apply(&mixed, "e", &[4; 32], true).is_err());
    let mut edit = agent("two");
    edit.agent.as_mut().unwrap().revision = 1;
    db.apply(&edit, "revision", &[3; 32], false).unwrap();
    assert!(db.apply(&direct, "after", &[4; 32], true).is_err());
    assert!(db
        .view("user-a", "agent/two", 0)
        .unwrap()
        .messages
        .is_empty());
}

#[test]
fn outgoing_peer_receives_only_visible_text_and_cannot_be_silently_replaced() {
    let (mut db, mut dir) = setup();
    let mut cmd = select(&db, &dir, 1);
    cmd.thread = "remote/peer".into();
    let pick = cmd.citation.as_mut().unwrap();
    pick.remote = Some(dir.members["remote/peer"].clone());
    pick.recipient.clear();
    pick.revision = 0;
    dir.members.get_mut("remote/peer").unwrap().device_id = "C".into();
    assert!(db
        .apply_with_directory(&cmd, "send", &[7; 32], false, &dir)
        .is_err());
    assert!(db.deliveries("user-a", now()).unwrap().is_empty());
    dir.members.get_mut("remote/peer").unwrap().device_id = "B".into();
    db.apply_with_directory(&cmd, "send", &[7; 32], false, &dir)
        .unwrap();
    let deliveries = db.deliveries("user-a", now()).unwrap();
    assert_eq!(deliveries.len(), 1);
    let frame = std::str::from_utf8(&deliveries[0].body).unwrap();
    assert!(frame.contains("核对授权期限"));
    for private in [
        "agent/one",
        "阿墨",
        "source",
        "stamp",
        "recipient",
        "尚未发送",
    ] {
        assert!(!frame.contains(private));
    }
}

#[test]
fn group_recipient_is_bound_to_one_revision_and_never_starts_inference() {
    let (mut db, dir) = setup();
    let group = ConversationCommand {
        action: ConversationAction::SaveGroup.into(),
        owner: "user-a".into(),
        thread: "group/g".into(),
        group: Some(ChatGroup {
            id: "g".into(),
            lead: "one".into(),
            agent_ids: vec!["one".into()],
            name: "审核".into(),
            ..Default::default()
        }),
        ..Default::default()
    };
    db.apply(&group, "group", &[4; 32], false).unwrap();
    let mut cmd = select(&db, &dir, 1);
    cmd.thread = "group/g".into();
    cmd.citation.as_mut().unwrap().recipient.clear();
    assert!(db.apply(&cmd, "post", &[5; 32], false).unwrap().is_none());
    cmd.citation.as_mut().unwrap().revision = 2;
    assert!(db.apply(&cmd, "stale", &[6; 32], false).is_err());
    let page = db.view("user-a", "group/g", 0).unwrap();
    assert_eq!(page.messages.len(), 1);
    assert_eq!(
        page.messages[0].citation_state(),
        CitationState::CitedSnapshot
    );
}

#[test]
fn unicode_snapshot_is_bounded_and_binds_changes_beyond_its_end() {
    let mut message = ChatMessage {
        text: format!("{}\u{202e}甲", "阅".repeat(600)),
        ..Default::default()
    };
    let (first, body) = preview("owner", "agent/a", "对话", &message);
    assert_eq!(
        body,
        format!("「引用 · 发送时摘录」\n{}…", "阅".repeat(600))
    );
    message.text.push('乙');
    let (next, again) = preview("owner", "agent/a", "对话", &message);
    assert_eq!(body, again);
    assert_ne!(first, next);
}
