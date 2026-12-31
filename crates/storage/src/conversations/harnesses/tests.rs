use super::*;
use crate::conversations::tests::agent;

const OWNER: &str = "user-a";

fn db() -> ConversationStore {
    ConversationStore::open(Path::new(":memory:")).unwrap()
}
fn ctx() -> HarnessContext {
    HarnessContext {
        builtin: AcpService::text_v1_v2("0.6.0", true),
        installed: vec!["kimi".into(), "opencode".into()],
        connected: vec![],
        checked: Some((
            "kimi".into(),
            AcpService {
                name: "kimi".into(),
                title: "Kimi".into(),
                ..AcpService::text_v1("1.2.0", false)
            },
        )),
        active: None,
    }
}
fn dir(local: &str, peer: &str) -> AccountDirectory {
    AccountDirectory {
        local_device_id: local.into(),
        ready: true,
        devices: vec![AccountDevice {
            id: peer.into(),
            host_id: peer.repeat(64),
            name: "同名设备".into(),
            online: true,
            ..Default::default()
        }],
        ..Default::default()
    }
}
fn cmd(action: HarnessAction) -> HarnessCommand {
    HarnessCommand {
        owner: OWNER.into(),
        action: action.into(),
        ..Default::default()
    }
}
fn peer(action: HarnessAction, device: &str) -> HarnessCommand {
    HarnessCommand {
        device_id: device.into(),
        host_id: device.repeat(64),
        ..cmd(action)
    }
}
fn local(store: &mut ConversationStore, op: &HarnessCommand, id: &str) -> HarnessDirectory {
    store
        .manage_harnesses(op, id, &[1; 32], &dir("b", "a"), Some(&ctx()))
        .unwrap()
}
fn install(store: &mut ConversationStore) -> HarnessDirectory {
    let list = local(store, &cmd(HarnessList), "initial");
    assert_eq!(list.entries.len(), 1);
    assert!(list.installable.contains(&"kimi".into()));
    let op = HarnessCommand {
        revision: list.revision,
        harness_id: "kimi".into(),
        ..cmd(HarnessMount)
    };
    local(store, &op, "mount")
}
fn pop(store: &ConversationStore) -> Vec<u8> {
    let item = store.deliveries(OWNER, now()).unwrap().pop().unwrap();
    assert_eq!(item.kind, HARNESS_KIND);
    assert!(crate::account_message(&item.kind));
    store.acknowledge_delivery(OWNER, &item.id).unwrap();
    item.body
}
fn emit(a: &mut ConversationStore, op: &HarnessCommand, id: &str) -> Vec<u8> {
    let pending = a
        .manage_harnesses(op, id, &[2; 32], &dir("a", "b"), None)
        .unwrap();
    assert_eq!(pending.state(), HarnessPending);
    pop(a)
}
fn deliver(
    a: &mut ConversationStore,
    b: &mut ConversationStore,
    body: &[u8],
    id: &str,
) -> HarnessDirectory {
    b.receive_harnesses(OWNER, &dir("b", "a"), "a", body, Some(&ctx()))
        .unwrap();
    let result = pop(b);
    a.receive_harnesses(OWNER, &dir("a", "b"), "b", &result, None)
        .unwrap();
    let poll = HarnessCommand {
        request_id: id.into(),
        ..peer(HarnessPoll, "b")
    };
    a.manage_harnesses(&poll, "poll", &[4; 32], &dir("a", "b"), None)
        .unwrap()
}
fn fetch(a: &mut ConversationStore, b: &mut ConversationStore, id: &str) -> HarnessDirectory {
    let body = emit(a, &peer(HarnessList, "b"), id);
    deliver(a, b, &body, id)
}

#[test]
fn local_assignment_is_atomic_keeps_history_and_survives_legacy_edits() {
    let mut b = db();
    b.apply(&agent("one"), "one", &[1; 32], true).unwrap();
    let job = b
        .apply(
            &super::super::tests::send("agent/one", "不要丢弃"),
            "message",
            &[1; 32],
            true,
        )
        .unwrap()
        .unwrap();
    b.finish(&job, Ok("收到".into())).unwrap();
    let installed = install(&mut b);
    assert_eq!(installed.entries.len(), 2);
    let bind = HarnessCommand {
        agent_id: "one".into(),
        harness_id: "kimi".into(),
        revision: installed.revision,
        ..cmd(HarnessAssign)
    };
    let changed = local(&mut b, &bind, "bind");
    assert_eq!(changed.agents[0].harness_id, "kimi");
    assert_eq!(local(&mut b, &bind, "bind"), changed);
    assert_eq!(local(&mut b, &bind, "stale").state(), HarnessStale);
    assert!(b.harness_available(OWNER, "kimi") && !b.harness_available("other", "kimi"));
    let mut edit = agent("one");
    edit.agent.as_mut().unwrap().revision = 2;
    b.apply(&edit, "edit", &[3; 32], true).unwrap();
    let view = b.view(OWNER, "agent/one", 0).unwrap();
    assert_eq!(view.agents[0].harness_id, "kimi");
    assert_eq!(view.messages.len(), 2);
    let latest = local(&mut b, &cmd(HarnessList), "list");
    let mut remove = HarnessCommand {
        harness_id: "kimi".into(),
        revision: latest.revision,
        ..cmd(HarnessRemove)
    };
    assert_eq!(local(&mut b, &remove, "keep").state(), HarnessBusy);
    let unbind = HarnessCommand {
        harness_id: INTERNAL.into(),
        revision: latest.revision,
        ..bind
    };
    remove.revision = local(&mut b, &unbind, "unassign").revision;
    assert_eq!(local(&mut b, &remove, "drop").entries.len(), 1);
    assert!(!b.harness_available(OWNER, "kimi"));
}

#[test]
fn revocation_expiry_and_same_name_identity_changes_fail_closed() {
    let (mut a, mut b) = (db(), db());
    install(&mut b);
    assert_eq!(fetch(&mut a, &mut b, "no").state(), HarnessDenied);
    local(&mut b, &peer(HarnessGrant, "a"), "first-grant");
    let list = fetch(&mut a, &mut b, "read");
    assert_eq!(list.state(), HarnessReady);
    assert!(list.installable.is_empty());
    let pause = HarnessCommand {
        revision: list.revision,
        harness_id: "kimi".into(),
        grant: list.grant,
        ..peer(HarnessPause, "b")
    };
    let delayed = emit(&mut a, &pause, "delayed");
    local(&mut b, &peer(HarnessRevoke, "a"), "stop");
    local(&mut b, &peer(HarnessGrant, "a"), "second-grant");
    assert_eq!(
        deliver(&mut a, &mut b, &delayed, "delayed").state(),
        HarnessDenied
    );
    assert!(b.harness_available(OWNER, "kimi"));
    let mut changed = dir("b", "a");
    changed.devices[0].host_id = "c".repeat(64);
    let body = emit(&mut a, &peer(HarnessList, "b"), "read-again");
    b.receive_harnesses(OWNER, &changed, "a", &body, Some(&ctx()))
        .unwrap();
    a.receive_harnesses(OWNER, &dir("a", "b"), "b", &pop(&b), None)
        .unwrap();
    let poll = HarnessCommand {
        request_id: "read-again".into(),
        ..peer(HarnessPoll, "b")
    };
    assert_eq!(
        a.manage_harnesses(&poll, "check", &[1; 32], &dir("a", "b"), None)
            .unwrap()
            .state(),
        HarnessDenied
    );
    b.conn
        .execute("UPDATE harness_grants SET expires=1", [])
        .unwrap();
    assert_eq!(fetch(&mut a, &mut b, "expired").state(), HarnessDenied);
}

#[test]
fn authorized_controller_can_manage_only_listed_editable_agents_and_existing_mounts() {
    let (mut a, mut b) = (db(), db());
    let mut hidden = agent("secret");
    hidden.agent.as_mut().unwrap().hidden_from_account = Some(true);
    b.apply(&hidden, "hide", &[1; 32], true).unwrap();
    b.apply(&agent("private-slot"), "member", &[2; 32], true)
        .unwrap();
    install(&mut b);
    local(&mut b, &peer(HarnessGrant, "a"), "grant");
    let list = fetch(&mut a, &mut b, "read");
    assert_eq!(list.agents.len(), 1);
    assert!(!list.agents[0].editable);
    assert_ne!(list.agents[0].id, "private-slot");
    let mut op = HarnessCommand {
        agent_id: list.agents[0].id.clone(),
        revision: list.revision,
        grant: list.grant.clone(),
        name: "改名".into(),
        ..peer(HarnessRenameAgent, "b")
    };
    let body = emit(&mut a, &op, "denied");
    assert_eq!(
        deliver(&mut a, &mut b, &body, "denied").state(),
        HarnessDenied
    );
    op.set_action(HarnessCreateAgent);
    op.agent_id.clear();
    op.name = "核对员".into();
    op.harness_id = "kimi".into();
    let body = emit(&mut a, &op, "create");
    let changed = deliver(&mut a, &mut b, &body, "create");
    assert_eq!(changed.agents.len(), 2);
    assert!(changed.agents[1].editable);
    b.receive_harnesses(OWNER, &dir("b", "a"), "a", &body, Some(&ctx()))
        .unwrap();
    assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
    assert_eq!(b.view(OWNER, "", 0).unwrap().agents.len(), 3);
    op.set_action(HarnessAssign);
    op.name.clear();
    op.harness_id = INTERNAL.into();
    op.revision = changed.revision;
    op.agent_id = changed.agents[1].id.clone();
    let body = emit(&mut a, &op, "bind");
    let bound = deliver(&mut a, &mut b, &body, "bind");
    assert_eq!(bound.agents[1].harness_id, INTERNAL);
    op.set_action(HarnessPause);
    op.harness_id = "kimi".into();
    op.revision = bound.revision;
    op.agent_id.clear();
    let body = emit(&mut a, &op, "disable");
    assert!(!deliver(&mut a, &mut b, &body, "disable").entries[1].enabled);
    assert!(!b.harness_available(OWNER, "kimi"));
    b.clear_account_controls().unwrap();
    assert_eq!(fetch(&mut a, &mut b, "after-login").state(), HarnessDenied);
}

#[test]
fn disallow_arbitrary_probes_forged_bindings_offline_delivery_and_busy_removal() {
    let mut b = db();
    let list = install(&mut b);
    let mut context = ctx();
    context.active = Some("kimi".into());
    let mut op = HarnessCommand {
        harness_id: "kimi".into(),
        revision: list.revision,
        ..cmd(HarnessRemove)
    };
    let result = b
        .manage_harnesses(&op, "rm", &[0; 32], &dir("b", "a"), Some(&context))
        .unwrap();
    assert_eq!(result.state(), HarnessBusy);
    op.harness_id = "/tmp/custom".into();
    assert!(b
        .manage_harnesses(&op, "unsafe", &[0; 32], &dir("b", "a"), Some(&context))
        .is_err());
    let mut invalid = agent("three");
    invalid.agent.as_mut().unwrap().harness_id = "kimi".into();
    assert!(b.apply(&invalid, "invalid", &[9; 32], true).is_err());
    let mut offline = dir("a", "b");
    offline.ready = false;
    assert!(b
        .manage_harnesses(&peer(HarnessList, "b"), "old", &[1; 32], &offline, None)
        .is_err());
    assert!(b
        .manage_harnesses(
            &peer(HarnessGrant, "b"),
            "deny",
            &[1; 32],
            &dir("a", "b"),
            None
        )
        .is_err());
    let mount = HarnessCommand {
        harness_id: "kimi".into(),
        revision: 1,
        grant: "old".into(),
        ..peer(HarnessMount, "b")
    };
    assert!(b
        .manage_harnesses(&mount, "mount", &[1; 32], &dir("a", "b"), None)
        .is_err());
}
