use super::*;
use crate::{
    wire::{Profile, Route},
    Binding,
};
use onagents_core::agents::workspace_agents;

const NOW: u32 = 100_000;
fn nonce(n: u32) -> String {
    format!("{n:032x}")
}
fn person() -> Member {
    Member {
        name: "余白".into(),
        instructions: "只答短句，保持专注。".into(),
        avatar: 1,
    }
}

struct Node {
    book: Book,
    routes: Routes,
    catalog: Catalog,
    db: Mailbox,
}
impl Node {
    fn new(book: Book, n: u32) -> Self {
        let mut s = Self {
            book,
            routes: Routes::default(),
            catalog: Catalog::from_local(workspace_agents(Some(&person()), &[])).unwrap(),
            db: Mailbox::default(),
        };
        s.control(
            Control {
                action: Action::PublishAgent.into(),
                slot: "primary".into(),
                ..Default::default()
            },
            n,
        )
        .unwrap();
        s
    }
    fn control(&mut self, cmd: Control, n: u32) -> Result<(), String> {
        self.db.control(
            &self.book,
            &self.catalog,
            &self.routes,
            &cmd,
            &nonce(n),
            NOW,
        )
    }
    fn send(&mut self, work: bool, n: u32) -> Exchange {
        let view = self.db.view(&self.catalog, &self.routes);
        self.control(
            Control {
                action: if work {
                    Action::RequestWork
                } else {
                    Action::SendNote
                }
                .into(),
                origin: view.local[0].address.clone(),
                target: view.peers[0].address.clone(),
                text: "把这句话写得更简洁。".into(),
                ..Default::default()
            },
            n,
        )
        .unwrap();
        let item = self
            .db
            .items
            .values()
            .find(|i| i.header.nonce == nonce(n))
            .unwrap();
        item.exchange().unwrap()
    }
    fn decide(&mut self, action: Action, id: &str) -> Result<(), String> {
        let revision = self.db.items[id].revision;
        self.control(
            Control {
                action: action.into(),
                id: id.into(),
                revision,
                ..Default::default()
            },
            16,
        )
    }
    fn receive(&mut self, packet: &Exchange) -> Result<Receipt, String> {
        let sender = packet
            .header
            .as_ref()
            .unwrap()
            .origin
            .as_ref()
            .unwrap()
            .host_id
            .clone();
        self.db
            .receive(&self.catalog, &self.routes, &sender, packet, NOW)
    }
    fn ack(&mut self, packet: &Exchange, receipt: &Receipt) -> Result<(), String> {
        self.db.acknowledge(&self.routes, packet, receipt, NOW)
    }
    fn reserve(&mut self) -> Option<Reservation> {
        self.db.reserve(&self.catalog, &self.routes, NOW)
    }
}
fn pair() -> (Node, Node) {
    let profile = Profile {
        name: "书房".into(),
        platform: "Linux".into(),
        model_ready: true,
    };
    let mut owner = Book::standalone(fingerprint(&[1]));
    owner.create(nonce(8)).unwrap();
    let binding = |key: u8| Binding {
        certificate: vec![key],
        membership_id: fingerprint(&[9]),
    };
    owner.admit(binding(2), &profile).unwrap();
    let mut b = Book::standalone(fingerprint(&[2]));
    let mut rows = owner.roster(&profile, |_| Some(profile.clone()));
    b.receive(&binding(1), &owner.space_id, "192.168.88.1:47719", &rows)
        .unwrap();
    let (mut a, mut b) = (Node::new(owner, 1), Node::new(b, 2));
    for (row, (n, x)) in rows.entries.iter_mut().zip([(1, &a), (2, &b)]) {
        row.admission = a.book.admission(&row.host_id).unwrap();
        row.route = Some(Route {
            certificate: vec![n],
            endpoint: format!("192.168.88.{n}:47719"),
            agents: x.db.adverts(&x.catalog),
        });
    }
    a.routes = Routes::verified(&a.book, &rows).unwrap();
    b.routes = Routes::verified(&b.book, &rows).unwrap();
    (a, b)
}

#[test]
fn approved_work_runs_in_local_order_across_restarts_and_clock_skew() {
    let (mut a, mut b) = pair();
    let mut ids = Vec::new();
    for n in 3..10 {
        let mut request = a.send(true, n);
        if n == 9 {
            request.header.as_mut().unwrap().created_at = NOW - 120;
        }
        ids.push(b.receive(&request).unwrap().id);
    }
    ids.swap(1, 4); // Receiving and approving are independent actions.
    for id in &ids {
        b.decide(Action::AllowRun, id).unwrap();
    }
    b.db = serde_json::from_slice(&serde_json::to_vec(&b.db).unwrap()).unwrap();
    b.db.validate(&b.book).unwrap();
    b.db.reconcile(&b.book, Some(&b.catalog), &b.routes, NOW, true);
    for id in ids {
        let run = b.reserve().unwrap();
        assert_eq!(run.id, id);
        assert!(b.reserve().is_none());
        b.db.finish(&id, Some("完成"), NOW).unwrap();
        b.db.validate(&b.book).unwrap();
    }
    assert!(b.reserve().is_none());
    assert!(!serde_json::to_string(&b.db)
        .unwrap()
        .contains("approval_order"));
}

#[test]
fn legacy_approvals_precede_new_work_without_synthesizing_approval() {
    let (mut a, mut b) = pair();
    let mut old = Vec::new();
    for n in 3..5 {
        let id = b.receive(&a.send(true, n)).unwrap().id;
        b.decide(Action::AllowRun, &id).unwrap();
        old.push(id);
    }
    let pending = b.receive(&a.send(true, 5)).unwrap().id;
    let mut legacy = serde_json::to_value(&b.db).unwrap();
    for item in legacy["items"].as_object_mut().unwrap().values_mut() {
        item.as_object_mut().unwrap().remove("approval_order");
    }
    b.db = serde_json::from_value(legacy).unwrap();
    b.db.validate(&b.book).unwrap();
    let new = b.receive(&a.send(true, 6)).unwrap().id;
    b.decide(Action::AllowRun, &new).unwrap();
    old.sort(); // Before the upgrade, equal timestamps were ordered by ID.
    for expected in old.into_iter().chain([new]) {
        assert_eq!(b.reserve().unwrap().id, expected);
        b.db.finish(&expected, None, NOW).unwrap();
    }
    assert!(b.reserve().is_none());
    assert_eq!(b.db.items[&pending].phase, Phase::AwaitingApproval);
}

#[test]
fn approval_index_only_orders_jobs_already_authorized_by_the_receiver() {
    let (mut a, mut b) = pair();
    let id = b.receive(&a.send(true, 3)).unwrap().id;
    let fake = BTreeMap::from([(id.clone(), 1)]);
    assert!(b.db.clone().with_approval_order(fake).is_err());
    b.decide(Action::AllowRun, &id).unwrap();
    let (body, order) = b.db.split_approval_order();
    assert!(!serde_json::to_string(&body)
        .unwrap()
        .contains("approval_order"));
    assert!(
        body.into_owned()
            .with_approval_order(order.clone())
            .unwrap()
            == b.db
    );
    b.decide(Action::RefuseWork, &id).unwrap();
    assert!(b.db.clone().with_approval_order(order).is_err());
    assert!(b.reserve().is_none());
}

#[test]
fn invalid_local_approval_order_is_rejected_and_refusal_frees_its_position() {
    let (mut a, mut b) = pair();
    let first = b.receive(&a.send(true, 3)).unwrap().id;
    let next = b.receive(&a.send(true, 4)).unwrap().id;
    b.decide(Action::AllowRun, &first).unwrap();
    let mut corrupt = b.db.clone();
    corrupt.items.get_mut(&next).unwrap().approval_order = Some(2);
    assert!(corrupt.validate(&b.book).is_err());
    b.decide(Action::AllowRun, &next).unwrap();
    for order in [0, 1, u64::MAX] {
        let mut corrupt = b.db.clone();
        corrupt.items.get_mut(&next).unwrap().approval_order = Some(order);
        assert!(corrupt.validate(&b.book).is_err());
    }
    b.decide(Action::RefuseWork, &first).unwrap();
    b.db.validate(&b.book).unwrap();
    assert_eq!(b.reserve().unwrap().id, next);
}

#[test]
fn two_decisions_one_run_and_private_until_release() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let first = b.receive(&sent).unwrap();
    let id = &first.id;
    assert_eq!(first.outcome(), Outcome::Waiting);
    assert!(b.reserve().is_none());
    assert_eq!(first, b.receive(&sent).unwrap());
    assert_eq!(b.db.items.len(), 1);
    a.ack(&sent, &first).unwrap();
    let poll = a.db.packet(id).unwrap();
    assert!(poll.text.is_empty());
    assert!(a.decide(Action::AllowRun, id).is_err());
    assert!(b.decide(Action::ShareResult, id).is_err());
    b.decide(Action::AllowRun, id).unwrap();
    let run = b.reserve().unwrap();
    assert_eq!(run.member, person());
    assert_eq!(run.text, sent.text);
    assert!(b.reserve().is_none());
    b.db.finish(id, Some("简洁"), NOW).unwrap();
    assert!(b.db.finish(id, Some("替换"), NOW).is_err());
    let waiting = b.receive(&poll).unwrap();
    assert_eq!(waiting.outcome(), Outcome::Review);
    assert!(waiting.result.is_empty());
    a.ack(&poll, &waiting).unwrap();
    assert!(a.ack(&poll, &first).is_err());
    let mut early = waiting.clone();
    early.result = "不得提前回传".into();
    assert!(a.ack(&poll, &early).is_err());
    b.decide(Action::ShareResult, id).unwrap();
    let released = b.receive(&poll).unwrap();
    assert_eq!(released.result, "简洁");
    a.ack(&poll, &released).unwrap();
    assert!(a.db.packet(id).is_none());
    assert_eq!(b.receive(&sent).unwrap(), released);
    assert!(b.reserve().is_none());
    a.db.validate(&a.book).unwrap();
    b.db.validate(&b.book).unwrap();
}

#[test]
fn cancel_before_delivery_tombstone_covers_reordered_and_delayed_requests() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let id = sent.header.as_ref().unwrap().id();
    a.decide(Action::Withdraw, &id).unwrap();
    let cancel = a.db.packet(&id).unwrap();
    assert!(cancel.text.is_empty());
    let receipt = b.receive(&cancel).unwrap();
    assert_eq!(receipt.outcome(), Outcome::Cancelled);
    assert_eq!(b.receive(&sent).unwrap(), receipt);
    assert_eq!(b.db.items.len(), 1);
    assert!(b.db.detail(&id, &b.routes).unwrap().text.is_empty());
    assert!(a.ack(&sent, &receipt).is_err());
    a.ack(&cancel, &receipt).unwrap();
    assert!(b.decide(Action::AllowRun, &id).is_err());
    b.db.validate(&b.book).unwrap();
}

#[test]
fn cancellation_during_compute_rejects_late_output_and_restart_never_reruns() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let r = b.receive(&sent).unwrap();
    b.decide(Action::AllowRun, &r.id).unwrap();
    b.reserve().unwrap();
    let mut restored = b.db.clone();
    restored.reconcile(&b.book, Some(&b.catalog), &b.routes, NOW, true);
    assert!(restored.reserve(&b.catalog, &b.routes, NOW).is_none());
    assert_eq!(
        restored.items[&r.id].receipt().unwrap().outcome(),
        Outcome::Interrupted
    );
    a.decide(Action::Withdraw, &r.id).unwrap();
    let cancelled = b.receive(&a.db.packet(&r.id).unwrap()).unwrap();
    assert_eq!(cancelled.outcome(), Outcome::Cancelled);
    assert!(b.db.finish(&r.id, Some("过期结果"), NOW).is_err());
}

#[test]
fn wrong_identity_generation_content_deadline_and_direction_are_rejected() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let sender = &a.book.local_id;
    for (id, now) in [
        (sender, NOW + TTL),
        (sender, NOW - 31),
        (&b.book.local_id, NOW),
    ] {
        assert!(b.db.receive(&b.catalog, &b.routes, id, &sent, now).is_err());
    }
    assert!(b
        .db
        .receive(&b.catalog, &Routes::default(), sender, &sent, NOW)
        .is_err());
    for case in 0..7 {
        let mut f = sent.clone();
        let h = f.header.as_mut().unwrap();
        match case {
            0 => h.origin.as_mut().unwrap().admission = fingerprint(b"another"),
            1 => h.target.as_mut().unwrap().agent_id = nonce(90),
            2 => h.space_id = nonce(7),
            3 => f.text.push('!'),
            4 => f.method = Method::Poll.into(),
            5 => h.target = None,
            _ => h.body_hash.clear(),
        }
        assert!(b.receive(&f).is_err());
    }
    assert!(b.db.items.is_empty());
}

#[test]
fn profile_change_retires_address_even_when_the_display_name_is_unchanged() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let r = b.receive(&sent).unwrap();
    b.decide(Action::AllowRun, &r.id).unwrap();
    b.catalog = Catalog::from_local(workspace_agents(
        Some(&Member {
            instructions: "新职责".into(),
            ..person()
        }),
        &[],
    ))
    .unwrap();
    b.db.reconcile(&b.book, Some(&b.catalog), &b.routes, NOW, false);
    assert!(b.db.adverts(&b.catalog).is_empty());
    assert_eq!(b.db.items[&r.id].phase, Phase::Invalidated);
    assert!(b.reserve().is_none());
    assert!(b.receive(&sent).is_err());
}

#[test]
fn notes_never_run_and_capacity_does_not_evict_live_dedup_keys() {
    let (mut a, mut b) = pair();
    let first = a.send(false, 4);
    let r = b.receive(&first).unwrap();
    assert_eq!(r.outcome(), Outcome::Delivered);
    assert!(b.decide(Action::AllowRun, &r.id).is_err());
    for n in 1..PER_SENDER {
        let p = a.send(false, n as u32 + 4);
        assert_eq!(b.receive(&p).unwrap().outcome(), Outcome::Delivered);
    }
    let over = a.send(true, 72);
    assert_eq!(b.receive(&over).unwrap().outcome(), Outcome::Full);
    assert_eq!(b.receive(&first).unwrap(), r);
    assert!(b.reserve().is_none());
}

#[test]
fn no_reply_loss_recreates_previously_acknowledged_work() {
    let (mut a, mut b) = pair();
    let sent = a.send(true, 3);
    let r = b.receive(&sent).unwrap();
    a.ack(&sent, &r).unwrap();
    let poll = a.db.packet(&r.id).unwrap();
    b.db.items.clear();
    let missing = b.receive(&poll).unwrap();
    assert_eq!(missing.outcome(), Outcome::Missing);
    a.ack(&poll, &missing).unwrap();
    assert!(a.db.packet(&r.id).is_none());
    assert!(b.db.items.is_empty());
}

#[test]
fn routing_uses_an_opaque_slot_not_a_role_name_or_the_order_of_the_roster() {
    use onagents_core::agents::LocalAgent;
    let (mut a, mut b) = pair();
    let same = person();
    let alternate = Member {
        instructions: "另一份本机配置".into(),
        ..person()
    };
    let agent = |slot: &str, member| LocalAgent {
        slot: slot.into(),
        group: String::new(),
        member,
    };
    assert!(Catalog::from_local([agent("x", &same), agent("x", &alternate)]).is_err());
    b.catalog =
        Catalog::from_local([agent("custom-42", &alternate), agent("primary", &same)]).unwrap();
    b.control(
        Control {
            action: Action::PublishAgent.into(),
            slot: "custom-42".into(),
            ..Default::default()
        },
        34,
    )
    .unwrap();
    let view = b.db.view(&b.catalog, &b.routes);
    assert_eq!(view.local.len(), 2);
    assert_eq!(view.local[0].name, view.local[1].name);
    assert_ne!(view.local[0].address, view.local[1].address);
    let mut request = a.send(true, 100);
    let header = request.header.as_mut().unwrap();
    header.target.as_mut().unwrap().agent_id = nonce(34);
    let id = b.receive(&request).unwrap().id;
    b.decide(Action::AllowRun, &id).unwrap();
    let run = b.reserve().unwrap();
    assert_eq!(run.member.instructions, alternate.instructions);
    assert_ne!(run.member.instructions, same.instructions);
}

#[test]
fn queued_requests_expire_without_dispatch_and_only_past_deadlines_are_evictable() {
    let (mut a, mut b) = pair();
    let req = a.send(true, 100);
    let id = b.receive(&req).unwrap().id;
    b.decide(Action::AllowRun, &id).unwrap();
    assert!(b.db.reserve(&b.catalog, &b.routes, NOW + TTL).is_none());
    assert_eq!(a.db.pending(&a.routes, NOW + TTL).count(), 0);
    for n in [&mut a, &mut b] {
        n.db.reconcile(&n.book, Some(&n.catalog), &n.routes, NOW + TTL, false);
        assert_eq!(n.db.items[&id].phase, Phase::Expired);
        assert!(n.db.packet(&id).is_none());
        n.db.reconcile(&n.book, Some(&n.catalog), &n.routes, NOW + 7 * TTL, false);
        assert!(n.db.items.is_empty());
    }
}

#[test]
fn unapproved_work_cannot_become_a_command_via_additional_owner_fields() {
    let (mut a, mut b) = pair();
    let id = b.receive(&a.send(true, 52)).unwrap().id;
    for bad in [
        Control {
            action: Action::AllowRun.into(),
            id: id.clone(),
            revision: 1,
            text: "偷换文字".into(),
            ..Default::default()
        },
        Control {
            action: Action::ShareResult.into(),
            id: id.clone(),
            revision: 1,
            ..Default::default()
        },
        Control {
            action: Action::AllowRun.into(),
            id: id.clone(),
            revision: 2,
            ..Default::default()
        },
    ] {
        assert!(b.control(bad, 24).is_err());
    }
    assert_eq!(b.db.items[&id].phase, Phase::AwaitingApproval);
    assert!(b.reserve().is_none());
}
