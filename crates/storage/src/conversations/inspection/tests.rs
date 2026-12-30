use super::*;
use InspectionAction::*;
use InspectionState::*;

const OWNER: &str = "same";
fn open() -> ConversationStore {
    ConversationStore::open(Path::new(":memory:")).unwrap()
}
fn directory(local: &str, peer: &str) -> AccountDirectory {
    AccountDirectory {
        local_device_id: local.into(),
        ready: true,
        devices: vec![AccountDevice {
            id: peer.into(),
            host_id: peer.repeat(64),
            name: "同名的工作站".into(),
            online: true,
            ..Default::default()
        }],
        ..Default::default()
    }
}
fn order(dir: &AccountDirectory, action: InspectionAction) -> InspectionCommand {
    InspectionCommand {
        owner: OWNER.into(),
        device_id: dir.devices[0].id.clone(),
        host_id: dir.devices[0].host_id.clone(),
        action: action as i32,
    }
}
fn run(
    s: &mut ConversationStore,
    dir: &AccountDirectory,
    action: InspectionAction,
    id: &str,
) -> InspectionResult {
    s.inspect_host(&order(dir, action), id, &[action as u8; 32], dir, true)
        .unwrap()
}
fn pop(s: &ConversationStore) -> Vec<u8> {
    let bytes = s
        .conn
        .query_row(
            "SELECT body FROM chat_outbox WHERE kind=? ORDER BY rowid LIMIT 1",
            [INSPECTION_KIND],
            |r| r.get(0),
        )
        .unwrap();
    s.conn
        .execute("DELETE FROM chat_outbox WHERE kind=?", [INSPECTION_KIND])
        .unwrap();
    bytes
}
fn fixture() -> Option<HostReport> {
    Some(HostReport {
        api_default: true,
        api_configured: true,
        default_model: "model-a".into(),
        work: HostWork::WorkChat as i32,
        ..Default::default()
    })
}
fn forbidden() -> Option<HostReport> {
    panic!("private host fields read without a grant")
}
fn receive(
    s: &mut ConversationStore,
    dir: &AccountDirectory,
    data: &[u8],
    snapshot: fn() -> Option<HostReport>,
) {
    s.receive_inspection(OWNER, dir, &dir.devices[0].id, data, snapshot)
        .unwrap();
}
fn ask() -> Vec<u8> {
    serde_json::to_vec(&Frame {
        request: "id".into(),
        op: Status::Inspect {},
    })
    .unwrap()
}

#[test]
fn denial_does_not_even_read_a_model_or_touch_a_conversation() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    run(&mut a, &da, RequestHostStatus, "first");
    receive(&mut b, &db, &pop(&a), forbidden);
    let answer = pop(&b);
    assert!(!String::from_utf8_lossy(&answer).contains("model"));
    receive(&mut a, &da, &answer, forbidden);
    let state = run(&mut a, &da, CheckHostStatus, "read");
    assert_eq!(state.state(), InspectionDenied);
    assert!(state.report.is_none());
    let book = a.view(OWNER, "", 0).unwrap();
    assert!(book.last_thread.is_empty() && book.agents.is_empty() && book.messages.is_empty());
}

#[test]
fn consent_binds_both_peers_owner_and_cert_and_cannot_be_replayed_after_offline_revocation() {
    let mut b = open();
    let mut db = directory("b", "a");
    let grant = run(&mut b, &db, ShareHostStatus, "share");
    assert!((1..=SHARE_TTL).contains(&grant.share_seconds));
    let mut replacement = db.clone();
    replacement.devices[0].host_id = "f".repeat(64);
    let request = ask();
    for other in [&replacement, &directory("b", "c"), &directory("d", "a")] {
        receive(&mut b, other, &request, forbidden);
        assert!(String::from_utf8(pop(&b)).unwrap().contains("denied"));
    }
    b.receive_inspection("else", &db, "a", &request, forbidden)
        .unwrap();
    assert!(String::from_utf8(pop(&b)).unwrap().contains("denied"));
    receive(&mut b, &db, &request, fixture);
    db.ready = false;
    assert_eq!(
        run(&mut b, &db, StopSharingHostStatus, "stop").share_seconds,
        0
    );
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    db.ready = true;
    assert_eq!(run(&mut b, &db, ShareHostStatus, "share").share_seconds, 0);
    receive(&mut b, &db, &request, forbidden);
    assert!(String::from_utf8(pop(&b)).unwrap().contains("denied"));
    assert!(b
        .inspect_host(&order(&db, ShareHostStatus), "share", &[99; 32], &db, true)
        .is_err());
}

#[test]
fn snapshots_require_a_pending_request_and_expire_without_automatic_refresh() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    run(&mut b, &db, ShareHostStatus, "allow");
    run(&mut a, &da, RequestHostStatus, "first");
    receive(&mut b, &db, &pop(&a), fixture);
    let first = pop(&b);
    assert!(a
        .inspect_host(
            &order(&da, RequestHostStatus),
            "pending",
            &[17; 32],
            &da,
            false
        )
        .is_err());
    receive(&mut a, &da, &first, forbidden);
    let view = run(&mut a, &da, CheckHostStatus, "check");
    assert_eq!(view.state(), InspectionReady);
    assert_eq!(view.report, fixture());
    assert!((1..=REPORT_TTL).contains(&view.fresh_seconds));
    let mut stale = da.clone();
    stale.sync_paused = true;
    assert!(run(&mut a, &stale, CheckHostStatus, "check")
        .report
        .is_none());
    a.conn
        .execute("UPDATE host_sample SET expires=0", [])
        .unwrap();
    let expired = run(&mut a, &da, CheckHostStatus, "check");
    assert_eq!(expired.state(), InspectionExpired);
    assert!(expired.report.is_none());
    assert!(a.deliveries(OWNER, now()).unwrap().is_empty());
    run(&mut a, &da, RequestHostStatus, "second");
    receive(&mut a, &da, &first, forbidden);
    assert_eq!(
        run(&mut a, &da, CheckHostStatus, "check").state(),
        InspectionPending
    );
    a.conn
        .execute("UPDATE host_sample SET expires=0", [])
        .unwrap();
    receive(&mut b, &db, &pop(&a), fixture);
    receive(&mut a, &da, &pop(&b), forbidden);
    assert_eq!(
        run(&mut a, &da, CheckHostStatus, "check").state(),
        InspectionExpired
    );
}

#[test]
fn expired_or_closed_grants_reject_access_and_link_resets_clear_outgoing_status() {
    let mut b = open();
    let dir = directory("b", "a");
    run(&mut b, &dir, ShareHostStatus, "allow");
    b.conn
        .execute("UPDATE host_share SET expires=0", [])
        .unwrap();
    receive(&mut b, &dir, &ask(), forbidden);
    run(&mut b, &dir, ShareHostStatus, "again");
    run(&mut b, &dir, RequestHostStatus, "pending");
    b.clear_account_controls().unwrap();
    let result = run(&mut b, &dir, CheckHostStatus, "read");
    assert_eq!(result.share_seconds, 0);
    assert_eq!(result.state(), InspectionNone);
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    receive(&mut b, &dir, &ask(), forbidden);
}

#[test]
fn invalid_requests_cannot_read_fields_create_access_or_invoke_actions() {
    let mut b = open();
    let mut dir = directory("b", "a");
    let grant = order(&dir, ShareHostStatus);
    assert!(b
        .inspect_host(&grant, "mobile", &[0; 32], &dir, false)
        .is_err());
    dir.devices[0].online = false;
    assert!(b
        .inspect_host(&grant, "offline", &[1; 32], &dir, true)
        .is_err());
    dir.devices[0].online = true;
    run(&mut b, &dir, ShareHostStatus, "allow");
    for bad in [
        br#"{"request":"req","op":{"action":"inspect","path":"local"}}"#.as_slice(),
        br#"{"request":"req","op":{"action":"install"}}"#,
        br#"{"request":"req","op":{"action":"inspect"},"extra":1}"#,
        &[0; 641],
    ] {
        receive(&mut b, &dir, bad, forbidden);
    }
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    dir.sync_paused = true;
    receive(&mut b, &dir, &ask(), forbidden);
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
}

#[test]
fn responses_never_transport_a_model_path_or_extra_configuration() {
    let mut a = open();
    let dir = directory("a", "b");
    run(&mut a, &dir, RequestHostStatus, "req");
    let mut status = serde_json::to_value(Frame {
        request: "req".into(),
        op: report(fixture().unwrap()),
    })
    .unwrap();
    for (field, bad) in [
        ("model", serde_json::json!("/storage/models/a")),
        ("work", serde_json::json!(999)),
        ("provider", serde_json::json!("secret-value")),
        ("local_ready", serde_json::json!(true)),
    ] {
        let mut edited = status.clone();
        edited["op"][field] = bad;
        receive(
            &mut a,
            &dir,
            &serde_json::to_vec(&edited).unwrap(),
            forbidden,
        );
        assert_eq!(
            run(&mut a, &dir, CheckHostStatus, "check").state(),
            InspectionPending
        );
    }
    status["op"]["model"] = serde_json::json!("other");
    receive(
        &mut a,
        &dir,
        &serde_json::to_vec(&status).unwrap(),
        forbidden,
    );
    assert_eq!(
        run(&mut a, &dir, CheckHostStatus, "check").state(),
        InspectionReady
    );
}
