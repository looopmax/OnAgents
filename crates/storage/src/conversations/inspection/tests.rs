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
        request: wire_request("req"),
        op: report(fixture().unwrap(), &wire_request("req")),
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

fn with_acp() -> Option<HostReport> {
    let mut value = fixture()?;
    // The wire conveys only the version. Readiness comes from the active model.
    value.acp = Some(AcpService::text_v1("1.2.3", false));
    Some(value)
}

#[test]
fn granted_status_negotiates_acp_without_changing_the_local_receipt() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    run(&mut b, &db, ShareHostStatus, "grant");
    let pending = run(&mut a, &da, RequestHostStatus, "read");
    assert_eq!(pending.request_id, "read");
    let request = pop(&a);
    assert_eq!(
        serde_json::from_slice::<serde_json::Value>(&request).unwrap(),
        serde_json::json!({"request":"acp1-v2-read","op":{"action":"inspect"}})
    );
    receive(&mut b, &db, &request, with_acp);
    let reply = pop(&b);
    let body: serde_json::Value = serde_json::from_slice(&reply).unwrap();
    assert_eq!(body["op"]["acp_v1"], "1.2.3");
    assert!(!String::from_utf8_lossy(&reply).contains("model_ready"));
    receive(&mut a, &da, &reply, forbidden);
    let view = run(&mut a, &da, CheckHostStatus, "check");
    assert_eq!(view.request_id, "read");
    assert_eq!(
        view.report.unwrap().acp,
        Some(AcpService::text_v1("1.2.3", true))
    );
}

#[test]
fn legacy_request_and_legacy_report_need_no_new_fields() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    run(&mut b, &db, ShareHostStatus, "grant");
    receive(&mut b, &db, &ask(), with_acp);
    let legacy = pop(&b);
    assert_eq!(
        serde_json::from_slice::<serde_json::Value>(&legacy).unwrap(),
        serde_json::json!({"request":"id","op":{"action":"report","model":"model-a",
            "api_default":true,"api_configured":true,"local_supported":false,
            "local_ready":false,"work":HostWork::WorkChat as i32}})
    );
    // An older Host echoes the entire opaque token but has no service field.
    run(&mut a, &da, RequestHostStatus, "old");
    let mut response: Frame = serde_json::from_slice(&legacy).unwrap();
    response.request = serde_json::from_slice::<Frame>(&pop(&a)).unwrap().request;
    receive(
        &mut a,
        &da,
        &serde_json::to_vec(&response).unwrap(),
        forbidden,
    );
    assert_eq!(run(&mut a, &da, CheckHostStatus, "view").report, fixture());
    let long = "f".repeat(64);
    assert_eq!(wire_request(&long), long);
    assert_eq!(wire_request(&"x".repeat(59)).len(), 64);
}

#[test]
fn version_metadata_is_bounded_and_cannot_bypass_request_matching() {
    let mut a = open();
    let da = directory("a", "b");
    run(&mut a, &da, RequestHostStatus, "req");
    let mut body = serde_json::to_value(Frame {
        request: "req".to_owned(),
        op: report(with_acp().unwrap(), "acp1-req"),
    })
    .unwrap();
    receive(&mut a, &da, &serde_json::to_vec(&body).unwrap(), forbidden);
    body["request"] = wire_request("req").into();
    for bad in [
        "",
        "1.2",
        "1.2.3.4",
        "1.2.3-rc",
        "1.2.000",
        "100000.0.0",
        "1.2.3/path",
    ] {
        body["op"]["acp_v1"] = bad.into();
        receive(&mut a, &da, &serde_json::to_vec(&body).unwrap(), forbidden);
        let mut sample = fixture().unwrap();
        sample.acp = Some(AcpService::text_v1(bad, true));
        assert!(serde_json::to_value(report(sample, "acp1-req"))
            .unwrap()
            .get("acp_v1")
            .is_none());
    }
    assert_eq!(
        run(&mut a, &da, CheckHostStatus, "check").state(),
        InspectionPending
    );
    body["op"]["acp_v1"] = "0.6.0".into();
    body["op"]["api_default"] = false.into();
    receive(&mut a, &da, &serde_json::to_vec(&body).unwrap(), forbidden);
    let profile = run(&mut a, &da, CheckHostStatus, "check").report.unwrap();
    assert_eq!(profile.acp, Some(AcpService::text_v1("0.6.0", false)));
}

fn with_both() -> Option<HostReport> {
    let mut sample = fixture()?;
    sample.acp = Some(AcpService::text_v1_v2("0.6.0", true));
    Some(sample)
}

#[test]
fn dual_profile_requires_both_an_opted_in_reader_and_a_dual_host() {
    let (mut a, mut b) = (open(), open());
    let (da, db) = (directory("a", "b"), directory("b", "a"));
    run(&mut b, &db, ShareHostStatus, "grant");

    // The old ACP-aware client rejects additions to the report object.
    let old = serde_json::to_value(report(with_both().unwrap(), "acp1-old")).unwrap();
    assert_eq!(old["acp_v1"], "0.6.0");
    assert!(old.get("acp_v2").is_none());
    let prior = serde_json::to_value(report(with_acp().unwrap(), "acp1-v2-new")).unwrap();
    assert!(prior.get("acp_v2").is_none());

    run(&mut a, &da, RequestHostStatus, "both");
    receive(&mut b, &db, &pop(&a), with_both);
    let valid = pop(&b);
    let reply: serde_json::Value = serde_json::from_slice(&valid).unwrap();
    assert_eq!(reply["op"]["acp_v2"], true);
    for malformed in [
        serde_json::json!("true"),
        serde_json::json!(false),
        serde_json::json!([1, 2]),
    ] {
        let mut frame = reply.clone();
        frame["op"]["acp_v2"] = malformed;
        receive(&mut a, &da, &serde_json::to_vec(&frame).unwrap(), forbidden);
    }
    let mut missing = reply.clone();
    missing["op"].as_object_mut().unwrap().remove("acp_v1");
    receive(
        &mut a,
        &da,
        &serde_json::to_vec(&missing).unwrap(),
        forbidden,
    );
    assert_eq!(
        run(&mut a, &da, CheckHostStatus, "check").state(),
        InspectionPending
    );
    receive(&mut a, &da, &valid, forbidden);
    let seen = run(&mut a, &da, CheckHostStatus, "check");
    assert_eq!(seen.report, with_both());
}
