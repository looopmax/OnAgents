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
    let mut directory: serde_json::Value = serde_json::from_slice(&data).unwrap();
    for (index, controller) in [&mut a, &mut b].into_iter().enumerate() {
        let binding = controller.observe(&data).unwrap();
        assert_eq!(
            binding.iroh_endpoint_id,
            controller.opening().iroh_endpoint_id
        );
        assert_eq!(binding.iroh_key_version, 1);
        let row = &mut directory["devices"][index];
        row["iroh_endpoint_id"] = json!(binding.iroh_endpoint_id);
        row["iroh_binding_sig"] = json!(binding.iroh_binding_sig);
        row["iroh_key_version"] = json!(binding.iroh_key_version);
    }
    let bound = serde_json::to_vec(&directory).unwrap();
    assert!(a.observe(&bound).unwrap().iroh_binding_sig.is_empty());
    assert!(b.observe(&bound).unwrap().iroh_binding_sig.is_empty());
    a.network.test_route(&b.network);
    b.network.test_route(&a.network);
    fn read(dst: &Controller, src: &Controller) -> Vec<u8> {
        let start = std::time::Instant::now();
        loop {
            if let Some((pin, data)) = dst.network.receive() {
                assert_eq!(pin, src.identity.fingerprint());
                return data;
            }
            assert!(start.elapsed().as_secs() < 6, "no iroh frame received");
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
    }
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
    assert!(state.outgoing.is_empty());
    assert!(view.device_only);
    for action in [
        LinkAction::LinkLive,
        LinkAction::LinkSent,
        LinkAction::LinkTick,
    ] {
        assert!(a
            .exchange(&workspace, &mut left, &frame(&a, action))
            .is_err());
    }
    let mut ipc = LinkState::default();
    let a_pin = a.identity.fingerprint();
    let b_pin = b.identity.fingerprint();
    let probe = read(&b, &a);
    b.receive(&workspace, &mut right, &probe, Some(&a_pin), &mut ipc)
        .unwrap();
    assert!(right.claim_incoming("u").unwrap().is_none());
    let response = read(&a, &b);
    a.receive(&workspace, &mut left, &response, Some(&b_pin), &mut ipc)
        .unwrap();
    a.exchange(&workspace, &mut left, &frame(&a, LinkAction::LinkPollLive))
        .unwrap();
    let mut message = read(&b, &a);
    message[55] ^= 1;
    b.receive(&workspace, &mut right, &message, Some(&a_pin), &mut ipc)
        .unwrap();
    message[55] ^= 1;
    b.receive(&workspace, &mut right, &message, Some(&b_pin), &mut ipc)
        .unwrap();
    assert!(right.claim_incoming("u").unwrap().is_none());
    b.receive(&workspace, &mut right, &message, Some(&a_pin), &mut ipc)
        .unwrap();
    let _dropped = read(&a, &b);
    assert_eq!(left.deliveries("u", now() + 10).unwrap().len(), 1);
    b.receive(&workspace, &mut right, &message, Some(&a_pin), &mut ipc)
        .unwrap();
    let job = right.claim_incoming("u").unwrap().unwrap();
    assert_eq!(job.text, "你好");
    assert!(right.claim_incoming("u").unwrap().is_none());
    let receipt = read(&a, &b);
    for _ in 0..2 {
        a.receive(&workspace, &mut left, &receipt, Some(&b_pin), &mut ipc)
            .unwrap();
    }
    assert!(ipc.outgoing.is_empty());
    directory["devices"][1]["iroh_binding_sig"] = json!("forged");
    a.observe(&serde_json::to_vec(&directory).unwrap()).unwrap();
    assert!(!a.network.send(&b_pin, b"rejected"));
    a.observe(&bound).unwrap();
    directory["devices"][1]["revoked_at"] = json!(now());
    a.observe(&serde_json::to_vec(&directory).unwrap()).unwrap();
    assert!(!a.network.send(&b_pin, b"revoked"));
    assert!(left.deliveries("u", now() + 20).unwrap().is_empty());
    assert!(left
        .view("u", "remote/abc", 0)
        .unwrap()
        .messages
        .iter()
        .all(|m| m.state() != ChatState::ReplyFailed));
}
