use super::*;
use AccessPhase::*;
const OWNER: &str = "profile";
const NOTE: &[u8] = b"private-text-marker";

fn db() -> ConversationStore {
    ConversationStore::open(Path::new(":memory:")).unwrap()
}
fn roster(local: &str, peer: &str) -> AccountDirectory {
    AccountDirectory {
        local_device_id: local.into(),
        ready: true,
        devices: vec![AccountDevice {
            id: peer.into(),
            host_id: peer.repeat(64),
            online: true,
            ..Default::default()
        }],
        ..Default::default()
    }
}
fn cmd(peer: &str, action: AttachmentAction) -> AttachmentCommand {
    AttachmentCommand {
        owner: OWNER.into(),
        device_id: peer.into(),
        host_id: peer.repeat(64),
        action: action.into(),
        ..Default::default()
    }
}
fn put(a: &mut ConversationStore) -> AttachmentCard {
    let receipt = AccessReceipt {
        id: "e".repeat(32),
        revision: 3,
        phase: AccessPending.into(),
        created: now(),
        expires: now() + 60,
        kind: AccessKind::AccessRead.into(),
        target: "notes.txt".into(),
        location: "/owner-only".into(),
        ..Default::default()
    };
    a.prepare_tool("scope", &receipt).unwrap();
    a.move_tool("scope", &receipt.id, AccessRunning, now() + 10, "")
        .unwrap();
    a.move_tool("scope", &receipt.id, AccessReady, now() + 300, "")
        .unwrap();
    let preview = AttachmentPreview {
        scope: "scope".into(),
        name: "notes.txt".into(),
        media_type: "text/plain".into(),
        bytes: NOTE.to_vec(),
    };
    let op = AttachmentCommand {
        source: Some(ToolAccessCommand {
            owner: OWNER.into(),
            agent_id: "writer".into(),
            receipt: receipt.id,
            revision: 3,
            ..Default::default()
        }),
        ..cmd("b", AttachmentOffer)
    };
    let index = a
        .attachment_command(&op, &"d".repeat(32), &roster("a", "b"), Some(preview), true)
        .unwrap();
    assert!(index.content.is_empty());
    index.cards[0].clone()
}
fn request(db: &ConversationStore, op: &AttachmentCommand, id: &str) -> AttachmentReply {
    db.attachment_command(op, &id.repeat(32), &roster("b", "a"), None, false)
        .unwrap()
}
fn poll(db: &ConversationStore, id: &str) -> AttachmentReply {
    request(
        db,
        &AttachmentCommand {
            request_id: id.repeat(32),
            ..cmd("a", AttachmentPoll)
        },
        "9",
    )
}
fn send(src: &ConversationStore, dst: &ConversationStore, from: &str, to: &str, expect_data: bool) {
    let items = src.attachment_deliveries(OWNER, &roster(from, to));
    assert_eq!(items.len(), 1);
    let item = &items[0];
    assert!(!item.body.windows(11).any(|w| w == b"/owner-only"));
    assert_eq!(
        item.body.windows(NOTE.len()).any(|w| w == NOTE),
        expect_data
    );
    assert!(
        src.deliveries(OWNER, now()).unwrap().is_empty(),
        "plaintext entered the persistent queue"
    );
    assert!(!src
        .acknowledge_peer(OWNER, "stranger", &item.id, ATTACHMENT_KIND)
        .unwrap());
    dst.receive_attachment(OWNER, &roster(to, from), from, &item.body, to == "a")
        .unwrap();
    assert!(src
        .acknowledge_peer(OWNER, to, &item.id, ATTACHMENT_KIND)
        .unwrap());
}
fn open(a: &ConversationStore, b: &ConversationStore, card: &AttachmentCard) -> AttachmentCommand {
    let mut op = AttachmentCommand {
        id: card.id.clone(),
        revision: card.revision,
        ..cmd("a", AttachmentOpen)
    };
    assert_eq!(request(b, &op, "1").state(), AttachmentExpired);
    assert_eq!(
        request(b, &cmd("a", AttachmentList), "2").state(),
        AttachmentPending
    );
    send(b, a, "b", "a", false);
    send(a, b, "a", "b", false);
    let index = poll(b, "2");
    assert!(index.content.is_empty());
    assert_eq!(index.cards.as_slice(), std::slice::from_ref(card));
    op.revision += 1;
    assert_eq!(request(b, &op, "3").state(), AttachmentExpired);
    op.revision -= 1;
    assert_eq!(request(b, &op, "4").state(), AttachmentPending);
    send(b, a, "b", "a", false);
    op
}

#[test]
fn explicit_open_only_one_poll_and_no_plaintext_in_the_chat_queue() {
    let (mut a, b) = (db(), db());
    let card = put(&mut a);
    open(&a, &b, &card);
    send(&a, &b, "a", "b", true);
    let body = poll(&b, "4");
    assert_eq!(body.content, NOTE);
    assert!((1..=LEASE).contains(&body.lease_seconds));
    assert_eq!(poll(&b, "4").state(), AttachmentExpired);
    assert!(poll(&b, "4").content.is_empty());
}
#[test]
fn offline_revocation_wins_over_queued_data_and_new_opens() {
    let (mut a, b) = (db(), db());
    let card = put(&mut a);
    let op = open(&a, &b, &card);
    let revoke = AttachmentCommand {
        id: card.id.clone(),
        revision: card.revision,
        ..cmd("b", AttachmentWithdraw)
    };
    let result = a
        .attachment_command(
            &revoke,
            &"5".repeat(32),
            &AccountDirectory::default(),
            None,
            true,
        )
        .unwrap();
    assert!(result.cards.is_empty());
    a.wake_peer(OWNER, "b").unwrap();
    assert!(a.attachment_deliveries(OWNER, &roster("a", "b")).is_empty());
    request(
        &b,
        &AttachmentCommand {
            request_id: "4".repeat(32),
            ..cmd("a", AttachmentCancel)
        },
        "6",
    );
    assert_eq!(request(&b, &op, "7").state(), AttachmentPending);
    send(&b, &a, "b", "a", false);
    send(&a, &b, "a", "b", false);
    assert_eq!(poll(&b, "7").state(), AttachmentDenied);
}
#[test]
fn stale_pin_cancellation_and_session_replacement_never_expose_content() {
    let (mut a, b) = (db(), db());
    let card = put(&mut a);
    open(&a, &b, &card);
    let mut changed = roster("a", "b");
    changed.devices[0].host_id = "c".repeat(64);
    assert!(a.attachment_deliveries(OWNER, &changed).is_empty());
    let mut forged = cmd("a", AttachmentList);
    forged.host_id = "c".repeat(64);
    assert_eq!(request(&b, &forged, "5").state(), AttachmentOffline);
    assert_eq!(poll(&b, "4").state(), AttachmentPending);
    request(
        &b,
        &AttachmentCommand {
            request_id: "4".repeat(32),
            ..cmd("a", AttachmentCancel)
        },
        "7",
    );
    assert_eq!(poll(&b, "4").state(), AttachmentExpired);
    a.clear_account_controls().unwrap();
    assert!(a.attachment_sources().is_empty());
    assert!(a.attachment_deliveries(OWNER, &roster("a", "b")).is_empty());
}
#[test]
fn renewal_checks_real_expiry_and_rejects_mixed_operations() {
    let (mut a, b) = (db(), db());
    let card = put(&mut a);
    let mut op = open(&a, &b, &card);
    op.source = Some(ToolAccessCommand {
        target: "notes.txt".into(),
        ..Default::default()
    });
    assert!(b
        .attachment_command(&op, &"1".repeat(32), &roster("b", "a"), None, false)
        .is_err());
    a.attachments.borrow_mut().expire(card.expires + 1);
    assert!(a.attachment_deliveries(OWNER, &roster("a", "b")).is_empty());
    assert!(a.attachment_sources().is_empty());
    b.attachments.borrow_mut().expire(card.expires + 1);
    assert_eq!(poll(&b, "4").state(), AttachmentExpired);
}

#[test]
fn re_enrollment_cannot_inherit_a_previous_device_catalogue() {
    let mut a = db();
    let card = put(&mut a);
    let op = cmd("b", AttachmentOutbox);
    let other = roster("c", "b");
    let listing = a
        .attachment_command(&op, &"3".repeat(32), &other, None, true)
        .unwrap();
    assert!(listing.cards.is_empty());
    let original = roster("a", "b");
    let listing = a
        .attachment_command(&op, &"4".repeat(32), &original, None, true)
        .unwrap();
    assert_eq!(listing.cards, vec![card]);
    assert!(a
        .attachment_command(&op, &"5".repeat(32), &original, None, false)
        .is_err());
}
