use super::*;

const MEMBERS: &[&str] = &["writer", "remote/agent-B"];

fn transfer(device: &str, revision: u32) -> ConversationCommand {
    ConversationCommand {
        action: ConversationAction::TransferGroup as i32,
        thread: THREAD.into(),
        target: device.into(),
        group_revision: revision,
        ..Default::default()
    }
}

fn home(device: &Device) -> String {
    device.view().groups[0].home_device_id.clone()
}

fn writable_count(devices: &[&Device]) -> usize {
    devices
        .iter()
        .filter(|d| {
            d.db.conn
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM group_home WHERE owner=? AND thread=?)",
                    params![OWNER, THREAD],
                    |row| row.get::<_, bool>(0),
                )
                .unwrap()
        })
        .count()
}

fn retry_now(d: &Device) {
    d.db.conn
        .execute("UPDATE group_handoff_peers SET retry=0", [])
        .unwrap();
}

fn pair() -> (Device, Device) {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(MEMBERS, 0).unwrap();
    a.say("旧历史", "").unwrap();
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    (a, b)
}

#[test]
fn only_an_online_current_ordering_device_can_offer_an_idle_synced_group() {
    let (mut a, mut b) = pair();
    assert!(b.apply(transfer("A", 1)).is_err());
    assert!(a.apply(transfer("B", 2)).is_err());
    assert!(a.apply(transfer("C", 1)).is_err());
    assert!(a.apply(transfer("A", 1)).is_err());
    a.dir.online.remove("B");
    assert!(a.apply(transfer("B", 1)).is_err());
    a.dir.online.insert("B".into());
    a.say("待收消息", "").unwrap();
    assert!(a.apply(transfer("B", 1)).is_err());
    deliver(&mut a, &mut b);
    assert!(a.apply(transfer("B", 1)).is_err());
    deliver(&mut b, &mut a);
    a.apply(goal_cmd()).unwrap();
    assert!(a.apply(transfer("B", 1)).is_err());
    let (mut a, _) = completed_goal();
    assert!(a.apply(transfer("B", 1)).is_err());
}

#[test]
fn prepare_can_time_out_or_be_cancelled_by_logout_but_a_stale_vote_cannot_move_the_group() {
    let (mut a, mut b) = pair();
    a.apply(transfer("B", 1)).unwrap();
    assert!(a.say("禁止插队", "").is_err());
    assert!(a.apply(goal_cmd()).is_err());
    assert!(a.create(MEMBERS, 1).is_err());
    assert!(a.apply(transfer("B", 1)).is_err());
    deliver(&mut a, &mut b);
    let delayed = b.sent().pop().unwrap();
    assert!(!a.accept("C", &delayed));
    a.db.conn
        .execute("UPDATE group_handoff SET expires=0", [])
        .unwrap();
    assert!(a.view().transfer.unwrap().expired);
    assert!(!a.accept("B", &delayed));
    assert_eq!(home(&a), "A");
    a.apply(transfer("B", 1)).unwrap();
    assert!(!a.accept("B", &delayed));
    deliver(&mut a, &mut b);
    let late = b.sent().pop().unwrap();
    a.db.stop_account_goals(OWNER).unwrap();
    assert!(!a.accept("B", &late));
    assert_eq!(writable_count(&[&a, &b]), 1);
    a.say("仍由原设备排序", "").unwrap();
    deliver(&mut a, &mut b);
    assert_eq!(a.texts(), b.texts());
}

#[test]
fn can_transfer_back_before_the_new_host_orders_its_first_message() {
    let (mut a, mut b) = pair();
    for revision in 1..=4 {
        let (from, to, name) = if revision % 2 == 1 {
            (&mut a, &mut b, "B")
        } else {
            (&mut b, &mut a, "A")
        };
        from.apply(transfer(name, revision)).unwrap();
        deliver(from, to);
        deliver(to, from);
        deliver(from, to);
        deliver(to, from);
        assert_eq!(home(from), name);
        assert_eq!(home(to), name);
        assert_eq!(writable_count(&[from, to]), 1);
        assert!(from.view().transfer.is_none());
    }
    a.say("无需占位消息", "").unwrap();
    deliver(&mut a, &mut b);
    assert_eq!(a.texts(), ["旧历史", "无需占位消息"]);
    assert_eq!(a.texts(), b.texts());
}

#[test]
fn durable_release_survives_restart_ack_loss_duplicate_receipt_and_a_round_trip() {
    let (mut a, mut b) = pair();
    a.apply(ConversationCommand {
        action: ConversationAction::SaveDraft as i32,
        thread: THREAD.into(),
        text: "未发送草稿".into(),
        ..Default::default()
    })
    .unwrap();
    a.apply(transfer("B", 1)).unwrap();
    deliver(&mut a, &mut b);
    let ready = b.sent().pop().unwrap();
    assert!(a.accept("B", &ready));
    assert!(!a.accept("B", &ready));
    // The source may be offline before the target receives the release:
    // neither device can order a message during that window.
    assert_eq!(writable_count(&[&a, &b]), 0);
    assert!(a.view().transfer.unwrap().committed);
    assert!(a.create(MEMBERS, 2).is_err());
    assert!(b.create(MEMBERS, 1).is_err());
    let dropped = a.sent().pop().unwrap();
    let tmp = tempfile::tempdir().unwrap();
    let file = tmp.path().join("restarted.db");
    a.db.conn
        .execute("VACUUM INTO ?1", [file.to_str().unwrap()])
        .unwrap();
    a.db = ConversationStore::open(&file).unwrap();
    a.db.stop_account_goals(OWNER).unwrap();
    retry_now(&a);
    let release = a.sent().pop().unwrap();
    assert_eq!(release.body, dropped.body);
    assert!(!b.accept("C", &release));
    assert!(b.accept("A", &release));
    assert_eq!(writable_count(&[&a, &b]), 1);
    let _lost_receipt = b.sent().pop().unwrap();
    retry_now(&a);
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    assert!(a.view().transfer.is_none());
    assert_eq!(home(&a), "B");
    assert_eq!(home(&b), "B");
    assert_eq!(a.view().draft, "未发送草稿");
    assert_eq!(a.texts(), ["旧历史"]);
    assert_eq!(a.texts(), b.texts());
    let local = b.say("新分工", "writer").unwrap().unwrap();
    assert!(!local.history.iter().any(|m| m.text.contains("旧历史")));
    b.db.finish(&local, Ok("交付结果".into())).unwrap();
    deliver(&mut b, &mut a);
    deliver(&mut a, &mut b);
    assert_eq!(a.texts(), b.texts());
    b.apply(transfer("A", 2)).unwrap();
    deliver(&mut b, &mut a);
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    deliver(&mut a, &mut b);
    assert_eq!(home(&a), "A");
    assert_eq!(home(&b), "A");
    assert_eq!(writable_count(&[&a, &b]), 1);
    assert!(b.accept("A", &release));
    assert_eq!(home(&b), "A");
    assert_eq!(b.view().groups[0].revision, 3);
    a.say("转回后的新消息", "").unwrap();
    deliver(&mut a, &mut b);
    assert_eq!(a.texts(), b.texts());
    assert_eq!(
        a.texts(),
        ["旧历史", "新分工", "交付结果", "转回后的新消息"]
    );
}

#[test]
fn all_guests_prepare_and_a_controller_can_take_over_without_adding_an_agent() {
    let (mut a, mut b, mut c) = (Device::new("A"), Device::new("B"), Device::new("C"));
    for d in [&mut a, &mut b, &mut c] {
        d.dir.devices = d.dir.online.clone();
    }
    a.apply(ConversationCommand {
        action: ConversationAction::SaveGroup as i32,
        thread: THREAD.into(),
        group: Some(ChatGroup {
            id: "project".into(),
            name: "调度".into(),
            agent_ids: vec!["remote/agent-B".into()],
            lead: "remote/agent-B".into(),
            controllers: vec!["C".into()],
            ..Default::default()
        }),
        ..Default::default()
    })
    .unwrap();
    let send = |a: &mut Device, b: &mut Device, c: &mut Device| {
        for item in a.sent() {
            if item.peer == "B" {
                assert!(b.accept("A", &item));
            } else {
                assert!(c.accept("A", &item));
            }
        }
    };
    send(&mut a, &mut b, &mut c);
    deliver(&mut b, &mut a);
    deliver(&mut c, &mut a);
    a.apply(transfer("C", 1)).unwrap();
    send(&mut a, &mut b, &mut c);
    deliver(&mut c, &mut a);
    assert_eq!(a.view().transfer.unwrap().confirmed, 1);
    assert_eq!(home(&a), "A");
    deliver(&mut b, &mut a);
    assert_eq!(writable_count(&[&a, &b, &c]), 0);
    let mut releases = a.sent();
    let to_c = releases.remove(releases.iter().position(|m| m.peer == "C").unwrap());
    assert!(c.accept("A", &to_c));
    assert_eq!(writable_count(&[&a, &b, &c]), 1);
    c.say("新调度", "").unwrap();
    let mut pending = c.sent();
    let early = pending.remove(pending.iter().position(|m| m.peer == "B").unwrap());
    assert!(!b.accept("C", &early));
    assert!(b.accept("A", &releases[0]));
    assert!(b.accept("C", &early));
    for item in pending {
        assert!(a.accept("C", &item));
    }
    for d in [&a, &b, &c] {
        let group = &d.view().groups[0];
        assert_eq!(group.home_device_id, "C");
        assert_eq!(group.controllers, ["A"]);
        assert_eq!(group.agent_ids.len(), 1);
        assert_eq!(d.texts(), ["新调度"]);
    }
    assert_eq!(writable_count(&[&a, &b, &c]), 1);
}

#[test]
fn an_old_vote_cannot_release_a_newer_message_prefix_after_a_clock_correction() {
    let (mut a, mut b) = pair();
    a.apply(transfer("B", 1)).unwrap();
    deliver(&mut a, &mut b);
    let ready = b.sent().pop().unwrap();
    a.db.conn
        .execute("UPDATE group_handoff SET expires=0", [])
        .unwrap();
    a.say("超时后已经发言", "").unwrap();
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    a.db.conn
        .execute("UPDATE group_handoff SET expires=?", [now() + 60])
        .unwrap();
    assert!(!a.accept("B", &ready));
    assert_eq!(home(&a), "A");
    assert_eq!(writable_count(&[&a, &b]), 1);
    assert_eq!(a.texts(), b.texts());
}

#[test]
fn preparation_rejects_an_in_flight_post_and_keeps_both_drafts() {
    let (mut a, mut b) = pair();
    b.say("飞行中的发言", "").unwrap();
    let posted = b.sent().pop().unwrap();
    a.apply(transfer("B", 1)).unwrap();
    assert!(a.accept("B", &posted));
    for d in [&mut a, &mut b] {
        d.apply(ConversationCommand {
            action: ConversationAction::SaveDraft as i32,
            thread: THREAD.into(),
            text: "草稿".into(),
            ..Default::default()
        })
        .unwrap();
    }
    let mut batch = a.sent();
    // The probe arrives first, while B's local post is unconfirmed.
    let probe = batch.remove(
        batch
            .iter()
            .position(|m| {
                matches!(
                    Frame::decode(&m.body[..]).unwrap().event,
                    Some(Event::Handoff(_))
                )
            })
            .unwrap(),
    );
    assert!(!b.accept("A", &probe));
    for item in batch {
        assert!(b.accept("A", &item));
    }
    assert!(!a.texts().iter().any(|t| t.contains("飞行中的发言")));
    retry_now(&a);
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    assert_eq!(home(&a), "B");
    assert_eq!(a.view().draft, "草稿");
    assert_eq!(b.view().draft, "草稿");
    assert_eq!(
        b.view().messages.last().unwrap().state(),
        ChatState::ReplyFailed
    );
    assert!(a.view().transfer.is_none());
}

#[test]
fn search_preserves_only_post_invite_matches_after_a_handoff_and_reopen() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.dir.devices.insert("B".into());
    b.dir.devices.insert("A".into());
    a.create(&["writer"], 0).unwrap();
    a.say("私有记录", "").unwrap();
    a.create(MEMBERS, 1).unwrap();
    a.say("共同记录", "").unwrap();
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    a.apply(transfer("B", 2)).unwrap();
    for _ in 0..2 {
        deliver(&mut a, &mut b);
        deliver(&mut b, &mut a);
    }
    assert_eq!(home(&a), "B");
    let tmp = tempfile::tempdir().unwrap();
    for d in [&mut a, &mut b] {
        let file = tmp.path().join(format!("{}.db", d.dir.local));
        d.db.conn
            .execute("VACUUM INTO ?1", [file.to_str().unwrap()])
            .unwrap();
        d.db = ConversationStore::open(&file).unwrap();
        let hits =
            d.db.search_chat(
                &ConversationCommand {
                    owner: OWNER.into(),
                    action: ConversationAction::SearchChat.into(),
                    search: Some(ChatSearch {
                        text: "记录".into(),
                        ..Default::default()
                    }),
                    ..Default::default()
                },
                &d.dir,
            )
            .unwrap()
            .search_results
            .unwrap()
            .hits;
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].message.as_ref().unwrap().text, "共同记录");
    }
}
