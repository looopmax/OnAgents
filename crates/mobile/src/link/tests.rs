use super::*;
use onagents_core::wire::{ChatState, ConversationAction};
use serde_json::json;

fn opening(owner: &str) -> LinkFrame {
    LinkFrame {
        owner: owner.into(),
        action: LinkAction::LinkOpen as i32,
        ..Default::default()
    }
}
fn frame(link: &Controller, action: LinkAction) -> LinkFrame {
    LinkFrame {
        owner: link.owner.clone(),
        lease: link.lease.clone(),
        action: action as i32,
        ..Default::default()
    }
}
fn catalog(a: &Controller, b: &Controller) -> Vec<u8> {
    let key = onagents_mail::directory::chat_key("agent");
    serde_json::to_vec(&json!({
        "devices":[
            {"id":"a","user_id":"u","cert_sha256":a.identity.fingerprint(),"relay_pubkey":a.relay.public_key_b64(),"name":"一","platform":"Android","last_seen_at":now()},
            {"id":"b","user_id":"u","cert_sha256":b.identity.fingerprint(),"relay_pubkey":b.relay.public_key_b64(),"name":"二","platform":"Linux","last_seen_at":now()}
        ],
        "agents":[{"user_id":"u","device_id":"b","id":"abc","agent_key":key,"workspace_id":key,"name":"阿墨"}],
    })).unwrap()
}

#[test]
fn foreground_leases_route_owner_and_partial_frames_are_bound() {
    let tmp = tempfile::tempdir().unwrap();
    let workspace = Sqlite::open_with_device_name(Path::new(":memory:"), None).unwrap();
    let dir = tmp.path();
    let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
    for bad in ["/tmp", "..", "a/b", "", "a\\b"] {
        assert!(Controller::open(dir, &opening(bad)).is_err());
    }
    let mut a = Controller::open(dir, &opening("u")).unwrap();
    let b = Controller::open(&dir.join("b"), &opening("u")).unwrap();
    let mut chunk = frame(&a, LinkAction::LinkDirectory);
    chunk.block = b"{".to_vec();
    chunk.more = true;
    a.exchange(&workspace, &mut db, &chunk).unwrap();
    chunk.offset = 3;
    assert!(a.exchange(&workspace, &mut db, &chunk).is_err());
    chunk.offset = 1;
    assert!(a.exchange(&workspace, &mut db, &chunk).is_err());
    chunk.offset = 0;
    chunk.block = vec![0; MAX_BLOCK + 1];
    assert!(a.exchange(&workspace, &mut db, &chunk).is_err());
    let data = catalog(&a, &b);
    let mut block = frame(&a, LinkAction::LinkDirectory);
    block.block = data[..14].to_vec();
    block.more = true;
    a.exchange(&workspace, &mut db, &block).unwrap();
    assert!(!a.view().ready);
    block.offset = 14;
    block.block = data[14..].to_vec();
    block.more = false;
    let state = a.exchange(&workspace, &mut db, &block).unwrap();
    assert_eq!(state.local_device_id, "a");
    assert_eq!(a.view().devices[0].agents[0].name, "阿墨");
    let mut late = frame(&a, LinkAction::LinkPollLive);
    late.owner = "v".into();
    assert!(a.exchange(&workspace, &mut db, &late).is_err());
    let restarted = Controller::open(dir, &opening("u")).unwrap();
    let other = Controller::open(dir, &opening("v")).unwrap();
    assert_ne!(a.lease, restarted.lease);
    assert_ne!(a.identity.fingerprint(), other.identity.fingerprint());
    assert_eq!(a.identity.fingerprint(), restarted.identity.fingerprint());
    assert!(a
        .exchange(
            &workspace,
            &mut db,
            &frame(&restarted, LinkAction::LinkPollLive)
        )
        .is_err());
    let mut invalid = serde_json::from_slice::<serde_json::Value>(&data).unwrap();
    invalid["devices"][0]["revoked_at"] = json!(now());
    assert!(a.observe(&serde_json::to_vec(&invalid).unwrap()).is_err());
    assert!(!a.view().ready);
    assert!(a.view().devices.is_empty());
}

#[test]
fn paused_mobile_link_keeps_names_but_requires_a_new_snapshot_before_delivery() {
    let tmp = tempfile::tempdir().unwrap();
    let workspace = Sqlite::open_with_device_name(Path::new(":memory:"), None).unwrap();
    let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
    let mut a = Controller::open(tmp.path(), &opening("u")).unwrap();
    let b = Controller::open(&tmp.path().join("b"), &opening("u")).unwrap();
    let data = catalog(&a, &b);
    a.observe(&data).unwrap();
    assert!(a.view().devices[0].online);
    let mut pause = frame(&a, LinkAction::LinkDirectoryPaused);
    pause.block = vec![1];
    assert!(a.exchange(&workspace, &mut db, &pause).is_err());
    assert!(a.view().ready);
    pause.block.clear();
    assert!(
        a.exchange(&workspace, &mut db, &pause)
            .unwrap()
            .refresh_directory
    );
    let state = a
        .exchange(&workspace, &mut db, &frame(&a, LinkAction::LinkPollLive))
        .unwrap();
    assert!(state.refresh_directory && state.outgoing.is_empty());
    let view = a.view();
    assert!(view.sync_paused && !view.ready && !view.devices[0].online);
    assert_eq!(view.devices[0].agents[0].name, "阿墨");
    a.observe(&data).unwrap();
    assert!(a.view().ready && a.view().devices[0].online);
    assert!(!a.view().sync_paused);
}

#[test]
fn sealed_message_replay_and_unacknowledged_send_preserve_the_journal() {
    let tmp = tempfile::tempdir().unwrap();
    let workspace = Sqlite::open_with_device_name(Path::new(":memory:"), None).unwrap();
    let mut a = Controller::open(tmp.path(), &opening("u")).unwrap();
    let mut b = Controller::open(&tmp.path().join("b"), &opening("u")).unwrap();
    let mut left = ConversationStore::open(Path::new(":memory:")).unwrap();
    let mut right = ConversationStore::open(Path::new(":memory:")).unwrap();
    let data = catalog(&a, &b);
    a.observe(&data).unwrap();
    b.observe(&data).unwrap();
    let mut cmd = ConversationCommand {
        action: ConversationAction::SendChat as i32,
        owner: "other".into(),
        thread: "remote/abc".into(),
        text: "你好".into(),
        ..Default::default()
    };
    assert!(a
        .conversation(&mut left, &cmd, "request1", &[9; 32])
        .is_err());
    cmd.owner = "u".into();
    let view = a
        .conversation(&mut left, &cmd, "request1", &[9; 32])
        .unwrap();
    assert_ne!(view.pending, 0);
    let state = a
        .exchange(&workspace, &mut left, &frame(&a, LinkAction::LinkPollLive))
        .unwrap();
    assert_eq!(a.opening().live_topic, b.opening().live_topic);
    assert!(view.device_only);
    let mut recv = frame(&b, LinkAction::LinkLive);
    let mut send = frame(&a, LinkAction::LinkLive);
    recv.block = state.outgoing[0].sealed.clone();
    assert!(state.outgoing[0].delivery_id.is_empty());
    let mut legacy = frame(&a, LinkAction::LinkSent);
    legacy.delivery_id = "fake".into();
    assert!(a.exchange(&workspace, &mut left, &legacy).is_err());
    assert!(a
        .exchange(&workspace, &mut left, &frame(&a, LinkAction::LinkTick))
        .is_err());
    let response = b.exchange(&workspace, &mut right, &recv).unwrap();
    assert!(right.claim_incoming("u").unwrap().is_none());
    send.block = response.outgoing[0].sealed.clone();
    a.exchange(&workspace, &mut left, &send).unwrap();
    let message = a
        .exchange(&workspace, &mut left, &frame(&a, LinkAction::LinkPollLive))
        .unwrap();
    recv.block = message.outgoing[0].sealed.clone();
    recv.block[55] ^= 1;
    assert!(b
        .exchange(&workspace, &mut right, &recv)
        .unwrap()
        .outgoing
        .is_empty());
    assert!(right.claim_incoming("u").unwrap().is_none());
    recv.block[55] ^= 1;
    let dropped = b.exchange(&workspace, &mut right, &recv).unwrap();
    assert_eq!(dropped.outgoing.len(), 1);
    let pending = left.deliveries("u", now() + 10).unwrap();
    assert_eq!(pending.len(), 1);
    legacy.delivery_id = pending[0].id.clone();
    assert!(a.exchange(&workspace, &mut left, &legacy).is_err());
    let again = b.exchange(&workspace, &mut right, &recv).unwrap();
    let job = right.claim_incoming("u").unwrap().unwrap();
    assert_eq!(job.text, "你好");
    assert!(right.claim_incoming("u").unwrap().is_none());
    send.block = again.outgoing[0].sealed.clone();
    a.exchange(&workspace, &mut left, &send).unwrap();
    a.exchange(&workspace, &mut left, &send).unwrap();
    assert!(left.deliveries("u", now() + 20).unwrap().is_empty());
    assert!(left
        .view("u", "remote/abc", 0)
        .unwrap()
        .messages
        .iter()
        .all(|m| m.state() != ChatState::ReplyFailed));
}
