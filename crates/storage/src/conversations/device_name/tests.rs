use super::*;
use DeviceNameAction::*;
use DeviceNameState::*;

const OWNER: &str = "account";

fn directory(local: &str, peer: &str) -> AccountDirectory {
    AccountDirectory {
        local_device_id: local.into(),
        devices: vec![AccountDevice {
            id: peer.into(),
            host_id: peer.repeat(64),
            online: true,
            ..Default::default()
        }],
        ready: true,
        ..Default::default()
    }
}

fn command(action: DeviceNameAction) -> DeviceNameCommand {
    DeviceNameCommand {
        owner: OWNER.into(),
        device_id: "b".into(),
        host_id: "b".repeat(64),
        action: action as i32,
        ..Default::default()
    }
}

fn open() -> ConversationStore {
    ConversationStore::open(Path::new(":memory:")).unwrap()
}

fn workspace() -> Sqlite {
    Sqlite::open_with_device_name(Path::new(":memory:"), Some("原名")).unwrap()
}

fn pop(store: &ConversationStore) -> Vec<u8> {
    let item = store.deliveries(OWNER, now()).unwrap().pop().unwrap();
    assert_eq!(item.kind, DEVICE_NAME_KIND);
    assert!(crate::account_message(&item.kind));
    store.acknowledge_delivery(OWNER, &item.id).unwrap();
    item.body
}

fn poll(store: &mut ConversationStore, request: &str) -> DeviceNameResult {
    let mut cmd = command(CheckDeviceName);
    cmd.request_id = request.into();
    store
        .device_name(&cmd, "poll", &[0; 32], &directory("a", "b"))
        .unwrap()
}

#[test]
fn read_write_replay_and_concurrent_local_edit() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    let ws = workspace();
    let initial = ws.device_profile().unwrap();
    let read = command(RequestDeviceName);
    let pending = a.device_name(&read, "read", &[1; 32], &da).unwrap();
    assert_eq!(pending.state(), NamePending);
    assert_eq!(pending.request_id, "read");
    assert_eq!(
        a.device_name(&read, "read", &[1; 32], &da).unwrap(),
        pending
    );
    assert!(a.device_name(&read, "read", &[2; 32], &da).is_err());
    let query = pop(&a);
    assert!(a.deliveries(OWNER, now()).unwrap().is_empty());
    assert!(b
        .receive_device_name(OWNER, &db, "a", &query, &ws, true)
        .unwrap()
        .is_none());
    let answer = pop(&b);
    assert!(!std::str::from_utf8(&answer).unwrap().contains(&initial.id));
    a.receive_device_name(OWNER, &da, "b", &answer, &ws, false)
        .unwrap();
    let ready = poll(&mut a, "read");
    assert_eq!(ready.state(), NameReady);
    assert_eq!(ready.name, initial.name);
    assert_eq!(ready.revision, initial.revision);

    let mut write = command(SetDeviceName);
    write.name = "客厅电脑".into();
    write.revision = ready.revision;
    a.device_name(&write, "apply", &[3; 32], &da).unwrap();
    let set = pop(&a);
    let profile = b
        .receive_device_name(OWNER, &db, "a", &set, &ws, true)
        .unwrap()
        .unwrap();
    assert_eq!(profile.name, write.name);
    assert_eq!(profile.id, initial.id);
    assert_eq!(profile.revision, ready.revision + 1);
    assert!(b
        .receive_device_name(OWNER, &db, "a", &set, &ws, true)
        .unwrap()
        .is_none());
    let saved = pop(&b);
    a.receive_device_name(OWNER, &da, "b", &saved, &ws, false)
        .unwrap();
    assert_eq!(poll(&mut a, "apply").name, write.name);
    assert_eq!(poll(&mut a, "read").state(), NameExpired);

    crate::device::rename(&ws.conn, &initial.id, profile.revision, "本机手动改名").unwrap();
    a.device_name(&write, "stale", &[4; 32], &da).unwrap();
    a.receive_device_name(OWNER, &da, "b", &saved, &ws, false)
        .unwrap();
    assert_eq!(poll(&mut a, "stale").state(), NamePending);
    assert!(b
        .receive_device_name(OWNER, &db, "a", &pop(&a), &ws, true)
        .unwrap()
        .is_none());
    a.receive_device_name(OWNER, &da, "b", &pop(&b), &ws, false)
        .unwrap();
    let latest = poll(&mut a, "stale");
    assert_eq!(latest.state(), NameConflict);
    assert_eq!(latest.name, "本机手动改名");
    assert_eq!(latest.revision, profile.revision + 1);
}

#[test]
fn stale_directory_invalid_commands_and_expired_mail_cannot_rename() {
    let mut a = open();
    let dir = directory("a", "b");
    let ws = workspace();
    let mut set = command(SetDeviceName);
    set.revision = 1;
    set.name = "工作站".into();
    let mut paused = dir.clone();
    paused.sync_paused = true;
    let mut offline = dir.clone();
    offline.devices[0].online = false;
    let mut rotated = dir.clone();
    rotated.devices[0].host_id = "f".repeat(64);
    for invalid in [
        paused,
        offline,
        rotated,
        directory("b", "b"),
        AccountDirectory::default(),
    ] {
        assert!(a.device_name(&set, "set", &[1; 32], &invalid).is_err());
    }
    for bad in ["", "\u{202e}隐藏", " 设备"] {
        set.name = bad.into();
        assert!(a.device_name(&set, "set", &[1; 32], &dir).is_err());
    }
    assert!(a
        .device_name(&command(CheckDeviceName), "poll", &[0; 32], &dir)
        .is_err());
    let request = command(RequestDeviceName);
    a.device_name(&request, "read", &[2; 32], &dir).unwrap();
    let mut b = open();
    let db = directory("b", "a");
    b.receive_device_name(OWNER, &db, "a", &pop(&a), &ws, false)
        .unwrap();
    a.receive_device_name(OWNER, &dir, "b", &pop(&b), &ws, false)
        .unwrap();
    assert_eq!(poll(&mut a, "read").state(), NameUnavailable);
    for expires in [now(), now() + 1000] {
        let forged = serde_json::to_vec(&Frame {
            request: "old".into(),
            expires,
            op: DeviceOp::Set {
                revision: 1,
                name: "旧指令".into(),
            },
        })
        .unwrap();
        assert!(b
            .receive_device_name(OWNER, &db, "a", &forged, &ws, true)
            .unwrap()
            .is_none());
    }
    assert_eq!(ws.device_profile().unwrap().revision, 1);
    a.device_name(&request, "next", &[3; 32], &dir).unwrap();
    a.clear_account_controls().unwrap();
    assert!(a.deliveries(OWNER, now()).unwrap().is_empty());
    assert_eq!(poll(&mut a, "next").state(), NameExpired);
}

#[test]
fn reply_requires_live_owner_local_peer_fingerprint_and_request() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    let ws = workspace();
    a.device_name(&command(RequestDeviceName), "query", &[7; 32], &da)
        .unwrap();
    b.receive_device_name(OWNER, &db, "a", &pop(&a), &ws, true)
        .unwrap();
    let answer = pop(&b);
    let mut rotated = da.clone();
    rotated.devices[0].host_id = "d".repeat(64);
    for (owner, directory, peer) in [
        ("other", &da, "b"),
        (OWNER, &rotated, "b"),
        (OWNER, &directory("c", "b"), "b"),
        (OWNER, &da, "a"),
    ] {
        a.receive_device_name(owner, directory, peer, &answer, &ws, false)
            .unwrap();
        assert_eq!(poll(&mut a, "query").state(), NamePending);
    }
    a.conn
        .execute("UPDATE device_name_exchange SET expires=?", [now()])
        .unwrap();
    a.receive_device_name(OWNER, &da, "b", &answer, &ws, false)
        .unwrap();
    let expired = poll(&mut a, "query");
    assert_eq!(expired.state(), NameExpired);
    assert!(expired.name.is_empty());
    assert_eq!(expired.revision, 0);
}

#[test]
fn receiver_rejects_invalid_names_and_external_profile_ids_before_writing() {
    let mut b = open();
    let db = directory("b", "a");
    let ws = workspace();
    let before = ws.device_profile().unwrap();
    for op in [
        serde_json::json!({"action":"set","revision":1,"name":" 其他"}),
        serde_json::json!({"action":"set","revision":0,"name":"其他"}),
        serde_json::json!({"action":"set","revision":1,"name":"其他","id":before.id}),
        serde_json::json!({"action":"set","revision":1,"name":"其他","workspace":"/"}),
    ] {
        let body = serde_json::to_vec(&serde_json::json!({
            "request":"malformed", "expires":now()+REQUEST_TTL, "op":op
        }))
        .unwrap();
        assert!(b
            .receive_device_name(OWNER, &db, "a", &body, &ws, true)
            .unwrap()
            .is_none());
    }
    assert_eq!(ws.device_profile().unwrap(), before);
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
}

#[test]
fn small_clock_lead_allows_read_and_matching_replies_only() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    let ws = workspace();
    let original = ws.device_profile().unwrap();
    let ahead = |raw: &[u8]| {
        let mut frame: Frame = serde_json::from_slice(raw).unwrap();
        frame.expires = now() + REQUEST_TTL + 4;
        serde_json::to_vec(&frame).unwrap()
    };

    for (id, allowed, expected) in [
        ("profile", true, NameReady),
        ("hidden", false, NameUnavailable),
    ] {
        a.device_name(&command(RequestDeviceName), id, &[1; 32], &da)
            .unwrap();
        let request = ahead(&pop(&a));
        b.receive_device_name(OWNER, &db, "a", &request, &ws, allowed)
            .unwrap();
        let reply = ahead(&pop(&b));
        a.receive_device_name(OWNER, &da, "b", &reply, &ws, false)
            .unwrap();
        assert_eq!(poll(&mut a, id).state(), expected);
    }

    let mut set = command(SetDeviceName);
    set.name = "改名".into();
    set.revision = original.revision;
    a.device_name(&set, "rename", &[2; 32], &da).unwrap();
    let write = pop(&a);
    b.receive_device_name(OWNER, &db, "a", &ahead(&write), &ws, true)
        .unwrap();
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    assert_eq!(ws.device_profile().unwrap(), original);
    b.receive_device_name(OWNER, &db, "a", &write, &ws, true)
        .unwrap();
    let reply = pop(&b);
    a.receive_device_name(OWNER, &da, "b", &ahead(&reply), &ws, false)
        .unwrap();
    assert_eq!(poll(&mut a, "rename").state(), NamePending);
    a.receive_device_name(OWNER, &da, "b", &reply, &ws, false)
        .unwrap();
    assert_eq!(poll(&mut a, "rename").state(), NameReady);
}

#[test]
fn expired_or_distant_read_frames_remain_invalid() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    let ws = workspace();
    a.device_name(&command(RequestDeviceName), "read", &[1; 32], &da)
        .unwrap();
    let query = pop(&a);
    let mut request: Frame = serde_json::from_slice(&query).unwrap();
    for expires in [now(), now() + REQUEST_TTL + 10] {
        request.expires = expires;
        b.receive_device_name(
            OWNER,
            &db,
            "a",
            &serde_json::to_vec(&request).unwrap(),
            &ws,
            true,
        )
        .unwrap();
        assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    }
    b.receive_device_name(OWNER, &db, "a", &query, &ws, true)
        .unwrap();
    let mut reply: Frame = serde_json::from_slice(&pop(&b)).unwrap();
    for expires in [now(), now() + REQUEST_TTL + 10] {
        reply.expires = expires;
        a.receive_device_name(
            OWNER,
            &da,
            "b",
            &serde_json::to_vec(&reply).unwrap(),
            &ws,
            false,
        )
        .unwrap();
        assert_eq!(poll(&mut a, "read").state(), NamePending);
    }
}
