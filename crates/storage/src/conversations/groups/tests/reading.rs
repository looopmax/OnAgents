//! A read belongs to the account, not the HTTP delivery receipt. Local chat
//! row numbers need not agree, and gaps must never consume future messages.
use super::*;

impl Device {
    fn mark(&mut self, before: u32) {
        let tail = self.view().group_tails[THREAD];
        self.apply(ConversationCommand {
            thread: THREAD.into(),
            visible_through: Some(tail),
            before,
            action: ConversationAction::ReadChat as i32,
            ..Default::default()
        })
        .unwrap();
    }
    fn unread(&self) -> u32 {
        self.view().unread.get(THREAD).copied().unwrap_or_default()
    }
}

fn forward(a: &mut Device, b: &mut Device) -> usize {
    let outgoing = a.sent();
    for packet in &outgoing {
        assert!(b.accept(&a.dir.local, packet));
    }
    outgoing.len()
}

fn exchange(a: &mut Device, b: &mut Device) {
    for _ in 0..8 {
        if forward(a, b) + forward(b, a) == 0 {
            return;
        }
    }
    panic!("group read confirmation loop");
}

fn shared() -> (Device, Device) {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    exchange(&mut a, &mut b);
    (a, b)
}

#[test]
fn reading_the_home_clears_only_the_visible_prefix_and_never_forwards_the_draft() {
    let (mut a, mut b) = shared();
    a.say("第一条", "").unwrap();
    exchange(&mut a, &mut b);
    assert_eq!(b.unread(), 1, "delivery is not reading");
    a.apply(ConversationCommand {
        action: ConversationAction::SaveDraft as i32,
        thread: THREAD.into(),
        text: "只有本机有的草稿".into(),
        ..Default::default()
    })
    .unwrap();
    a.mark(0);
    a.say("第二条", "").unwrap();
    exchange(&mut a, &mut b);
    assert_eq!(b.unread(), 1, "the later post is still unread");
    assert_eq!(b.texts(), ["第一条", "第二条"]);
    assert!(b.view().draft.is_empty());
    a.mark(0);
    exchange(&mut a, &mut b);
    assert_eq!(b.unread(), 0);
    a.mark(0);
    assert!(a.sent().is_empty(), "no send on repeated polling");
}

#[test]
fn reading_a_replica_survives_offline_and_marks_only_contiguously_committed_messages() {
    let (mut a, mut b) = shared();
    let job = a.say("第一个问题", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("第一条回答".into())).unwrap();
    let job = a.say("第二个问题", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("第二条回答".into())).unwrap();
    assert_eq!(a.unread(), 2);
    let packets = a.sent();
    assert_eq!(packets.len(), 4);
    for i in [0, 1, 3] {
        assert!(b.accept("A", &packets[i]));
    }
    assert_eq!(b.texts(), ["第一个问题", "第一条回答"]);
    forward(&mut b, &mut a);
    b.mark(1);
    assert_eq!(
        b.unread(),
        2,
        "reading an older page must not mark the latest"
    );
    assert!(b.sent().is_empty());
    b.dir.online.remove("A");
    b.mark(0);
    assert!(b.sent().is_empty(), "wait for the peer to reconnect");
    b.dir.online.insert("A".into());
    exchange(&mut a, &mut b);
    assert_eq!(a.unread(), 1, "only first answer has been read");
    assert!(b.accept("A", &packets[2]));
    assert_eq!(b.unread(), 2);
    b.mark(0);
    exchange(&mut a, &mut b);
    assert_eq!((a.unread(), b.unread()), (0, 0));
}

#[test]
fn polling_pagination_stale_and_future_acknowledgements_cannot_mark_a_new_post() {
    let (mut a, mut b) = shared();
    a.say("已显示", "").unwrap();
    exchange(&mut a, &mut b);
    let first = b.view().group_tails[THREAD];
    a.say("刚到的消息", "").unwrap();
    exchange(&mut a, &mut b);
    let second = b.view().group_tails[THREAD];
    assert!(second > first);
    for through in [0, first, second + 1] {
        b.apply(ConversationCommand {
            thread: THREAD.into(),
            visible_through: Some(through),
            ..Default::default()
        })
        .unwrap();
        assert_eq!(b.unread(), 2);
        assert!(b.sent().is_empty());
    }
    b.apply(ConversationCommand {
        thread: "agent/writer".into(),
        ..Default::default()
    })
    .unwrap();
    b.mark(0);
    assert_eq!(
        b.view().last_thread,
        "agent/writer",
        "a late receipt moved the selection"
    );
    assert_eq!(b.unread(), 0);
    let receipt = b.sent().pop().unwrap();
    let mut future = Frame::decode(&receipt.body[..]).unwrap();
    if let Some(Event::Read(ref mut read)) = future.event {
        read.through = u64::MAX;
    } else {
        panic!("expected read")
    }
    assert!(!a
        .db
        .receive_group(OWNER, &a.dir, "B", &future.encode_to_vec())
        .unwrap());
    assert!(!a
        .db
        .receive_group("wrong-owner", &a.dir, "B", &receipt.body)
        .unwrap());
    assert!(!a
        .db
        .receive_group(OWNER, &a.dir, "C", &receipt.body)
        .unwrap());
    assert!(a.accept("B", &receipt));
    let job = a.say("更新的问题", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("更新的回答".into())).unwrap();
    assert!(a.accept("B", &receipt));
    assert_eq!(a.unread(), 1, "a repeated cursor marked a later reply");
}

#[test]
fn three_members_translate_positions_and_never_count_one_message_twice() {
    let (mut a, mut b) = shared();
    a.say("邀请第三台之前", "").unwrap();
    exchange(&mut a, &mut b);
    a.create(&["writer", "remote/agent-B", "remote/agent-C"], 1)
        .unwrap();
    let mut c = Device::new("C");
    let job = a.say("新问题", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("新回答".into())).unwrap();
    let job = a.say("末尾问题", "writer").unwrap().unwrap();
    for p in a.sent() {
        let target = if p.peer == "B" { &mut b } else { &mut c };
        assert!(target.accept("A", &p));
    }
    forward(&mut b, &mut a);
    forward(&mut c, &mut a);
    assert_eq!(b.texts().len(), c.texts().len() + 1);
    assert!(!c.texts().iter().any(|s| s.contains("邀请第三台之前")));
    c.mark(0);
    a.db.finish(&job, Ok("末尾回答".into())).unwrap();
    assert_eq!(a.unread(), 2);
    forward(&mut c, &mut a);
    assert_eq!(a.unread(), 1);
    let mut to_b = Vec::new();
    for p in a.sent() {
        if p.peer == "B" {
            to_b.push(p)
        } else {
            assert!(c.accept("A", &p));
        }
    }
    for p in to_b.iter().rev() {
        assert!(b.accept("A", p));
    }
    assert_eq!(b.unread(), 1);
    assert_eq!(c.unread(), 1);
    assert_eq!(c.texts().last().unwrap(), "末尾回答");
}

#[test]
fn reading_removed_groups_is_local_only_and_old_receipts_cannot_survive_reentry() {
    let (mut a, mut b) = shared();
    let job = a.say("保留历史", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("原有回答".into())).unwrap();
    exchange(&mut a, &mut b);
    b.mark(0);
    let stale = b.sent().pop().unwrap();
    a.create(&["writer"], 1).unwrap();
    assert!(!a.accept("B", &stale));
    exchange(&mut a, &mut b);
    assert!(b.view().groups[0].archived);
    b.mark(0);
    assert!(b.sent().is_empty());
    a.create(&["writer", "remote/agent-B"], 2).unwrap();
    exchange(&mut a, &mut b);
    assert!(!a.accept("B", &stale));
    assert_eq!(a.unread(), 1);
}

#[test]
fn a_v1_client_or_peer_does_not_emit_shared_receipts() {
    let (mut a, mut b) = shared();
    a.say("旧设备", "").unwrap();
    let mut packet = a.sent().pop().unwrap();
    let mut frame = Frame::decode(&packet.body[..]).unwrap();
    frame.supports_reads = false;
    packet.body = frame.encode_to_vec();
    assert!(b.accept("A", &packet));
    let mut ack = b.sent().pop().unwrap();
    let mut old = Frame::decode(&ack.body[..]).unwrap();
    old.supports_reads = false;
    ack.body = old.encode_to_vec();
    assert!(a.accept("B", &ack));
    a.mark(0);
    assert!(a.sent().is_empty());
    b.apply(ConversationCommand {
        thread: THREAD.into(),
        ..Default::default()
    })
    .unwrap();
    assert_eq!(b.unread(), 0);
    assert!(
        b.sent().is_empty(),
        "legacy polling cannot assert a cross-device read"
    );
    b.mark(0);
    assert!(
        b.sent().is_empty(),
        "old home did not advertise read cursors"
    );
}

#[test]
fn lost_confirmation_is_retried_after_restart_without_consuming_a_later_post() {
    let (mut a, mut b) = shared();
    let job = a.say("问", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("答".into())).unwrap();
    exchange(&mut a, &mut b);
    b.mark(0);
    assert_eq!(forward(&mut b, &mut a), 1);
    assert_eq!(a.unread(), 0);
    let lost = a.sent();
    assert_eq!(lost.len(), 1);
    // Restart from the actual committed SQLite contents, including the
    // durable high-water mark but without an in-memory relay or timers.
    let temp = tempfile::tempdir().unwrap();
    let db = temp.path().join("conversations.sqlite3");
    b.db.conn
        .execute("VACUUM INTO ?", [db.to_str().unwrap()])
        .unwrap();
    b.db = ConversationStore::open(&db).unwrap();
    let next = a.say("后续", "writer").unwrap().unwrap();
    a.db.finish(&next, Ok("新回答".into())).unwrap();
    forward(&mut a, &mut b);
    assert_eq!(a.unread(), 1);
    b.db.conn
        .execute("UPDATE group_read_peers SET retry=0", [])
        .unwrap();
    exchange(&mut a, &mut b);
    assert_eq!(a.unread(), 1);
    assert_eq!(b.unread(), 2);
    b.db.conn
        .execute("UPDATE group_read_peers SET retry=0", [])
        .unwrap();
    assert!(b.sent().is_empty(), "confirmations must suppress retries");
    assert!(b.accept("A", &lost[0]));
    assert_eq!(b.unread(), 2);
    b.mark(0);
    exchange(&mut a, &mut b);
    assert_eq!(a.unread(), 0);
}

#[test]
fn refused_invitation_does_not_keep_receipt_traffic_alive() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    b.dir.members.remove("writer");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.say("不可读", "").unwrap();
    forward(&mut a, &mut b);
    forward(&mut b, &mut a);
    a.mark(0);
    assert!(
        a.sent().is_empty(),
        "the declined peer must not receive read controls"
    );
}
