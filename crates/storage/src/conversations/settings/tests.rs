use super::*;
use AgentSettingsState::*;
use ConversationAction::*;

const OWNER: &str = "user";
const THREAD: &str = "remote/shared";

fn open() -> ConversationStore {
    ConversationStore::open(Path::new(":memory:")).unwrap()
}

fn local() -> ChatAgent {
    ChatAgent {
        id: "private_key".into(),
        role: "私有职责".into(),
        style: "auto".into(),
        member: Some(Member {
            name: "夏至".into(),
            instructions: "私有的行为指令".into(),
            avatar: 3,
        }),
        backend: ChatBackend::DeviceApi as i32,
        tuning: Some(AgentTuning {
            api: true,
            model_id: "c".repeat(64),
            temperature_tenths: 11,
            max_input: 3000,
            max_output: 256,
        }),
        ..Default::default()
    }
}

fn profile(a: &ChatAgent, store: &ConversationStore) {
    save_agent(
        &store.conn,
        &ConversationCommand {
            owner: OWNER.into(),
            thread: "agent/private_key".into(),
            agent: Some(a.clone()),
            edit_tuning: true,
            ..Default::default()
        },
    )
    .unwrap()
}

fn agent(store: &ConversationStore) -> ChatAgent {
    record(&store.conn, OWNER, "agent/private_key").unwrap()
}

fn public() -> AccountAgent {
    AccountAgent {
        id: "shared".into(),
        device_id: "b".into(),
        name: "夏至".into(),
        avatar: 1,
    }
}

fn roster() -> AccountDirectory {
    AccountDirectory {
        local_device_id: "a".into(),
        ready: true,
        devices: vec![AccountDevice {
            id: "b".into(),
            online: true,
            agents: vec![public()],
            ..Default::default()
        }],
        ..Default::default()
    }
}

fn home() -> GroupDirectory {
    GroupDirectory {
        local: "b".into(),
        members: [("private_key".into(), public())].into(),
        online: ["a".into(), "c".into()].into(),
        ..Default::default()
    }
}

fn request(
    s: &mut ConversationStore,
    id: &str,
    settings: Option<AgentSettings>,
) -> Result<(), String> {
    let command = ConversationCommand {
        thread: THREAD.into(),
        owner: OWNER.into(),
        action: if settings.is_some() {
            UpdateAgentSettings
        } else {
            FetchAgentSettings
        } as i32,
        settings,
        ..Default::default()
    };
    assert!(s.route_chat(&command, id, &[id.as_bytes()[0]; 32], &roster())?);
    Ok(())
}

fn pop(s: &ConversationStore) -> Vec<u8> {
    let mut items = s.deliveries(OWNER, now()).unwrap();
    assert_eq!(items.len(), 1);
    let item = items.pop().unwrap();
    assert_eq!(item.kind, SETTINGS_KIND);
    assert!(item.expires <= now() + REQUEST_TTL);
    s.acknowledge_delivery(OWNER, &item.id).unwrap();
    let text = std::str::from_utf8(&item.body).unwrap();
    for private in [
        "private_key",
        "私有",
        "backend",
        "model_id",
        "tuning",
        "temperature",
        "cccccccccccccccc",
        "instructions",
        "allow_remote_settings",
    ] {
        assert!(!text.contains(private));
    }
    item.body
}

fn view(s: &ConversationStore) -> AgentSettingsResult {
    s.view(OWNER, THREAD, 0).unwrap().remote_settings.unwrap()
}

fn accept_reply(a: &mut ConversationStore, b: &ConversationStore) {
    let reply = pop(b);
    let directory = GroupDirectory::from_roster(&roster());
    assert!(!a.receive_settings(OWNER, &directory, "b", &reply).unwrap());
}

fn pair(authorized: bool) -> (ConversationStore, ConversationStore) {
    let (mut a, mut b) = (open(), open());
    let mut initial = local();
    initial.allow_remote_settings = Some(authorized);
    profile(&initial, &b);
    request(&mut a, "read", None).unwrap();
    assert_eq!(view(&a).state(), SettingsPending);
    let query = pop(&a);
    assert!(!b.receive_settings(OWNER, &home(), "a", &query).unwrap());
    accept_reply(&mut a, &b);
    (a, b)
}

fn change(a: &mut ConversationStore) -> Vec<u8> {
    let mut next = view(a).value.unwrap();
    next.name = "秋分".into();
    next.style = "concise".into();
    request(a, "write", Some(next)).unwrap();
    pop(a)
}

#[test]
fn default_denial_legacy_edits_and_local_withdrawal() {
    let (mut a, b) = pair(false);
    assert_eq!(view(&a).state(), SettingsReadOnly);
    assert!(view(&a).value.is_none());
    let forged = Projection::from_local(&agent(&b)).unwrap().wire();
    assert!(request(&mut a, "forged", Some(forged)).is_err());
    let (_, b) = pair(true);
    let mut edited = agent(&b);
    edited.allow_remote_settings = None;
    edited.member.as_mut().unwrap().name = "新名称".into();
    profile(&edited, &b);
    assert_eq!(agent(&b).allow_remote_settings, Some(true));
    let mut hidden = agent(&b);
    hidden.hidden_from_account = Some(true);
    profile(&hidden, &b);
    assert_eq!(agent(&b).allow_remote_settings, Some(false));
    let mut shown = agent(&b);
    shown.hidden_from_account = Some(false);
    shown.allow_remote_settings = None;
    profile(&shown, &b);
    assert_eq!(agent(&b).allow_remote_settings, Some(false));
}

#[test]
fn successful_edit_is_scoped_and_duplicate_delivery_never_applies_twice() {
    let (mut a, mut b) = pair(true);
    assert_eq!(view(&a).state(), SettingsEditable);
    let body = change(&mut a);
    assert!(b.receive_settings(OWNER, &home(), "a", &body).unwrap());
    accept_reply(&mut a, &b);
    assert_eq!(view(&a).state(), SettingsSaved);
    assert_eq!(view(&a).value.unwrap().revision, 2);
    b.receive_settings(OWNER, &home(), "a", &body).unwrap();
    accept_reply(&mut a, &b);
    let mut expected = local();
    expected.member.as_mut().unwrap().name = "秋分".into();
    expected.style = "concise".into();
    expected.allow_remote_settings = Some(true);
    expected.revision = 2;
    assert_eq!(agent(&b), expected);
    assert!(a.view(OWNER, THREAD, 0).unwrap().messages.is_empty());
    assert!(b
        .view(OWNER, "agent/private_key", 0)
        .unwrap()
        .messages
        .is_empty());
    assert!(b.view("other", "", 0).unwrap().agents.is_empty());
}

#[test]
fn recheck_revision_and_permission_on_arrival() {
    for (allow, expected) in [(true, SettingsConflict), (false, SettingsReadOnly)] {
        let (mut a, mut b) = pair(true);
        let body = change(&mut a);
        let mut local = agent(&b);
        local.allow_remote_settings = Some(allow);
        local.member.as_mut().unwrap().name = "本地修改".into();
        profile(&local, &b);
        assert!(!b.receive_settings(OWNER, &home(), "a", &body).unwrap());
        accept_reply(&mut a, &b);
        assert_eq!(view(&a).state(), expected);
        assert!(view(&a).value.is_none());
        assert_eq!(agent(&b).member.unwrap().name, "本地修改");
    }
}

#[test]
fn grants_do_not_transfer_to_another_device_or_survive_expiry_or_signout() {
    for case in ["wrong_peer", "expired", "logout", "withdrawn", "offline"] {
        let (mut a, mut b) = pair(true);
        let body = change(&mut a);
        let mut directory = home();
        let mut peer = "a";
        match case {
            "wrong_peer" => peer = "c",
            "expired" => {
                b.conn
                    .execute("UPDATE settings_grant SET expires=0", [])
                    .unwrap();
            }
            "logout" => b.clear_account_controls().unwrap(),
            "withdrawn" => directory.members.clear(),
            _ => directory.online.clear(),
        }
        assert!(!b.receive_settings(OWNER, &directory, peer, &body).unwrap());
        assert_eq!(agent(&b).revision, 1);
        assert!(view(&a).value.is_none());
        assert_eq!(view(&a).state(), SettingsPending);
    }
}

#[test]
fn invalid_fields_never_appear_in_a_profile_or_an_inference() {
    let (mut a, mut b) = pair(true);
    let body = change(&mut a);
    for (field, value) in [
        ("backend", "api"),
        ("instructions", "invalid"),
        ("name", " "),
        ("style", "invalid"),
    ] {
        let mut forged: serde_json::Value = serde_json::from_slice(&body).unwrap();
        forged["op"]["value"][field] = value.into();
        let data = serde_json::to_vec(&forged).unwrap();
        assert!(!b.receive_settings(OWNER, &home(), "a", &data).unwrap());
        assert_eq!(agent(&b).revision, 1);
    }
    assert!(b.claim_incoming(OWNER).unwrap().is_none());
}

#[test]
fn expired_round_trips_and_late_responses_cannot_resurrect_access() {
    let (mut a, mut b) = pair(true);
    let mut next = view(&a).value.unwrap();
    next.style = "detailed".into();
    a.conn
        .execute("UPDATE settings_exchange SET expires=0", [])
        .unwrap();
    assert_eq!(view(&a).state(), SettingsExpired);
    assert!(request(&mut a, "notfresh", Some(next)).is_err());
    request(&mut a, "another", None).unwrap();
    assert!(!b.receive_settings(OWNER, &home(), "a", &pop(&a)).unwrap());
    a.clear_account_controls().unwrap();
    accept_reply(&mut a, &b);
    assert!(a.view(OWNER, THREAD, 0).unwrap().remote_settings.is_none());
    request(&mut a, "last", None).unwrap();
    a.clear_account_controls().unwrap();
    assert!(a.deliveries(OWNER, now()).unwrap().is_empty());
}
