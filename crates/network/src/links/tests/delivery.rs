mod embedded;
mod listener;
mod recovery;
mod retirement;

use super::*;
use onagents_core::agents::workspace_agents;
use onagents_core::wire::{
    Collaboration, CollaborationAction as Act, CollaborationControl as Control,
    DeliveryPhase as Phase, Member, Team,
};

fn view(h: &Links) -> Collaboration {
    h.view().collaboration.unwrap()
}
fn edit(h: &mut Links, action: Act, control: Control) -> Result<HostDirectory, String> {
    h.manage(&HostControl {
        collaboration: Some(Control {
            action: action.into(),
            ..control
        }),
        ..cmd(h, HostAction::Collaborate)
    })
}
fn register(h: &mut Links) {
    let member = Member {
        name: "余白".into(),
        instructions: "私有资料绝不能进入目录".into(),
        avatar: 1,
    };
    h.update_agents(workspace_agents(Some(&member), &[]))
        .unwrap();
}
fn pub_agent(h: &mut Links) {
    register(h);
    edit(
        h,
        Act::PublishAgent,
        Control {
            slot: "primary".into(),
            ..Default::default()
        },
    )
    .unwrap();
}
fn send(h: &mut Links, to: &str, action: Act) -> String {
    let before = view(h);
    let target = before.peers.iter().find(|p| p.host_id == to).unwrap();
    let result = edit(
        h,
        action,
        Control {
            origin: before.local[0].address.clone(),
            target: target.address.clone(),
            text: "清晨，两只斑鸠飞过湖面。".into(),
            ..Default::default()
        },
    )
    .unwrap();
    result
        .collaboration
        .unwrap()
        .entries
        .into_iter()
        .find(|i| before.entries.iter().all(|old| old.id != i.id))
        .unwrap()
        .id
}
fn decision(h: &mut Links, id: &str, action: Act) -> Result<HostDirectory, String> {
    let revision = view(h)
        .entries
        .iter()
        .find(|i| i.id == id)
        .unwrap()
        .revision;
    edit(
        h,
        action,
        Control {
            id: id.into(),
            revision,
            ..Default::default()
        },
    )
}
fn stage(h: &Links, id: &str, phase: Phase) -> bool {
    view(h)
        .entries
        .iter()
        .any(|i| i.id == id && i.phase() == phase)
}
async fn drive_work(a: &mut Links, b: &mut Links, c: &mut Links) -> Reservation {
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        for h in [&mut *a, &mut *b, &mut *c] {
            h.next = Instant::now();
            h.tick().await;
        }
        if let Some(run) = c.reserve().unwrap() {
            return run;
        }
        assert!(Instant::now() < deadline);
        sleep(Duration::from_millis(10)).await;
    }
}

#[tokio::test]
async fn participant_to_participant_private_run_needs_two_local_decisions() {
    let (mut a, mut b, mut c) = (node("管理"), node("书房"), node("书房"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    pub_agent(&mut b);
    assert!(b.server.is_some() && c.server.is_none());
    until(&mut [&mut a, &mut b, &mut c], |n| view(n[1]).connected).await;
    assert!(view(&b).peers.is_empty());
    pub_agent(&mut c);
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        view(n[1]).peers.len() == 1 && view(n[2]).peers.len() == 1
    })
    .await;
    let cid = c.book.local_id.clone();
    assert!(b.book.binding(&cid).is_none());
    let id = send(&mut b, &cid, Act::RequestWork);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[1], &id, Phase::AwaitingApproval) && stage(n[2], &id, Phase::AwaitingApproval)
    })
    .await;
    assert!(!a.mailbox.enabled());
    assert!(a.mailbox.detail(&id, &a.mesh.routes).is_err());
    assert!(c.reserve().unwrap().is_none());
    let bad = decision(&mut c, &id, Act::ShareResult);
    assert!(bad.is_err());
    decision(&mut c, &id, Act::AllowRun).unwrap();
    let run = drive_work(&mut a, &mut b, &mut c).await;
    assert_eq!(run.id, id);
    assert_eq!(run.member.instructions, "私有资料绝不能进入目录");
    assert!(c.reserve().unwrap().is_none());
    c.finish(&id, Some("我的草稿")).unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[1], &id, Phase::PrivateDraft)
    })
    .await;
    assert!(b
        .mailbox
        .detail(&id, &b.mesh.routes)
        .unwrap()
        .result
        .is_empty());
    let read = |h: &mut Links| {
        edit(
            h,
            Act::ReadDelivery,
            Control {
                id: id.clone(),
                ..Default::default()
            },
        )
        .unwrap()
        .collaboration
        .unwrap()
        .detail
        .unwrap()
    };
    assert_eq!(read(&mut c).result, "我的草稿");
    decision(&mut c, &id, Act::ShareResult).unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[1], &id, Phase::Shared)
    })
    .await;
    assert_eq!(read(&mut b).result, "我的草稿");
    assert_eq!(view(&c).entries.len(), 1);
    assert!(decision(&mut c, &id, Act::AllowRun).is_err());
}

#[tokio::test]
async fn losing_directory_capability_allows_only_private_completion_of_an_existing_run() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    pub_agent(&mut b);
    pub_agent(&mut c);
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        !view(n[1]).peers.is_empty() && !view(n[2]).peers.is_empty()
    })
    .await;
    let id = send(&mut b, &c.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[2], &id, Phase::AwaitingApproval)
    })
    .await;
    decision(&mut c, &id, Act::AllowRun).unwrap();
    let run = drive_work(&mut a, &mut b, &mut c).await;
    c.directory_only = true;
    c.reset_routes();
    assert!(c.is_running(&run.id));
    c.finish(&id, Some("离线完成")).unwrap();
    assert!(!c.is_running(&id));
    assert!(stage(&c, &id, Phase::PrivateDraft));
    assert!(c.reserve().unwrap().is_none());
    assert!(view(&c).peers.is_empty());
}

#[tokio::test]
async fn publication_and_owner_approval_are_separate_and_bound_to_profiles() {
    let (mut a, mut b) = (node("A"), node("B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut a);
    pub_agent(&mut b);
    until(&mut [&mut a, &mut b], |n| {
        view(n[0]).peers.len() == 1 && view(n[1]).peers.len() == 1
    })
    .await;
    let before = view(&a);
    let note = send(&mut a, &b.book.local_id, Act::SendNote);
    let task = send(&mut b, &a.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b], |n| {
        stage(n[0], &note, Phase::Delivered) && stage(n[0], &task, Phase::AwaitingApproval)
    })
    .await;
    assert!(decision(&mut a, &task, Act::AllowRun).is_err()); // no model
    assert!(decision(&mut b, &note, Act::AllowRun).is_err());
    b.update_agents(workspace_agents(
        Some(&Member {
            name: "余白".into(),
            instructions: "新职责".into(),
            avatar: 1,
        }),
        &[],
    ))
    .unwrap();
    assert!(b.server.is_none());
    assert!(view(&b).local[0].address.is_empty());
    until(&mut [&mut a, &mut b], |n| {
        stage(n[0], &task, Phase::Invalidated)
    })
    .await;
    pub_agent(&mut b);
    until(&mut [&mut a, &mut b], |n| !view(n[0]).peers.is_empty()).await;
    assert_ne!(before.peers[0].address, view(&a).peers[0].address);
    assert!(edit(
        &mut a,
        Act::SendNote,
        Control {
            origin: before.local[0].address.clone(),
            target: before.peers[0].address.clone(),
            text: "旧目标".into(),
            ..Default::default()
        }
    )
    .is_err());
}

#[tokio::test]
async fn fresh_authority_required_after_queueing_and_before_reserving() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    pub_agent(&mut b);
    pub_agent(&mut c);
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        !view(n[1]).peers.is_empty() && !view(n[2]).peers.is_empty()
    })
    .await;
    let id = send(&mut b, &c.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[2], &id, Phase::AwaitingApproval)
    })
    .await;
    decision(&mut c, &id, Act::AllowRun).unwrap();
    let note = send(&mut b, &c.book.local_id, Act::SendNote);
    // Freeze the manager. Even the response to a heartbeat already in
    // flight cannot dispatch the note or consume the local approval.
    for _ in 0..16 {
        for h in [&mut b, &mut c] {
            h.next = Instant::now();
            h.tick().await;
        }
        assert!(c.reserve().unwrap().is_none());
        sleep(Duration::from_millis(10)).await;
    }
    assert!(stage(&b, &note, Phase::Queued));
    assert!(!view(&c).entries.iter().any(|d| d.id == note));
    a.control(&HostControl {
        host_id: b.book.local_id.clone(),
        ..cmd(&a, HostAction::RevokeHost)
    })
    .unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[2], &id, Phase::Invalidated)
    })
    .await;
    assert!(c.reserve().unwrap().is_none());
    assert!(!view(&c).entries.iter().any(|d| d.id == note));
}

#[tokio::test]
async fn sqlite_restores_receiver_approval_order_and_clears_it_on_claim() {
    let tmp = tempfile::tempdir().unwrap();
    let (mut a, mut b) = (node("A"), persisted_node(&tmp, "B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut a);
    pub_agent(&mut b);
    b.set_model_ready(true);
    until(&mut [&mut a, &mut b], |n| view(n[0]).peers.len() == 1).await;
    let ids: Vec<_> = (0..3)
        .map(|_| send(&mut a, &b.book.local_id, Act::RequestWork))
        .collect();
    until(&mut [&mut a, &mut b], |n| {
        ids.iter()
            .all(|id| stage(n[1], id, Phase::AwaitingApproval))
    })
    .await;
    for id in ids.iter().rev() {
        decision(&mut b, id, Act::AllowRun).unwrap();
    }
    let expected = b.mailbox.clone();
    drop(b);
    let mut b = persisted_node(&tmp, "B");
    register(&mut b);
    b.set_model_ready(true);
    assert!(b.mailbox == expected);
    until(&mut [&mut a, &mut b], |n| {
        n[1].mesh.verified.is_some() && !view(n[1]).peers.is_empty()
    })
    .await;
    for id in ids.iter().rev() {
        assert_eq!(b.reserve().unwrap().unwrap().id, *id);
        b.finish(id, None).unwrap();
        assert!(b.store.read_mailbox().unwrap().unwrap() == b.mailbox);
    }
    assert!(b.mailbox.split_approval_order().1.is_empty());
}

#[tokio::test]
async fn a_restored_approval_cannot_use_a_directory_older_than_the_online_window() {
    let tmp = tempfile::tempdir().unwrap();
    let (mut a, mut b) = (node("A"), persisted_node(&tmp, "B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut a);
    pub_agent(&mut b);
    b.set_model_ready(true);
    until(&mut [&mut a, &mut b], |n| {
        !view(n[0]).peers.is_empty() && !view(n[1]).peers.is_empty()
    })
    .await;
    let id = send(&mut a, &b.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b], |n| {
        stage(n[1], &id, Phase::AwaitingApproval)
    })
    .await;
    decision(&mut b, &id, Act::AllowRun).unwrap();
    drop(b);

    // Approved but never executed. Restart the embedding with its own
    // journals, then simulate an OS suspension between tick and reserve.
    let mut b = persisted_node(&tmp, "B");
    register(&mut b);
    b.set_model_ready(true);
    assert!(b.reserve().unwrap().is_none());
    until(&mut [&mut a, &mut b], |n| {
        n[1].mesh.verified.is_some() && !view(n[1]).peers.is_empty()
    })
    .await;
    assert!(stage(&b, &id, Phase::Authorized));
    b.mesh.verified = Some(Instant::now() - ONLINE);
    assert!(b.reserve().unwrap().is_none());
    until(&mut [&mut a, &mut b], |n| {
        n[1].mesh.verified.is_some_and(|t| t.elapsed() < ONLINE)
    })
    .await;
    assert_eq!(b.reserve().unwrap().unwrap().id, id);
    assert!(b.reserve().unwrap().is_none());
}

#[tokio::test]
async fn full_roster_fits_wire_and_an_unpublished_member_gets_no_addresses() {
    use onagents_cluster::{agents::MAX_PUBLISHED, MAX_CERT, MAX_HOSTS};
    let mut a = node("A");
    let _ = invite(&mut a);
    let live = std::sync::Arc::new(());
    let primary = Member {
        name: "🪴".repeat(24),
        instructions: "secret".into(),
        avatar: 4,
    };
    let team = Team {
        id: 5,
        name: "团队".into(),
        editor: Some(primary.clone()),
        reviewer: Some(primary.clone()),
        researcher: Some(primary.clone()),
        ..Default::default()
    };
    a.update_agents(workspace_agents(Some(&primary), &[team]))
        .unwrap();
    for slot in view(&a).local {
        edit(
            &mut a,
            Act::PublishAgent,
            Control {
                slot: slot.slot,
                ..Default::default()
            },
        )
        .unwrap();
    }
    assert_eq!(a.adverts().len(), MAX_PUBLISHED);
    for key in 1..MAX_HOSTS {
        let cert = vec![key as u8; MAX_CERT];
        let id = fingerprint(&cert);
        let profile = Profile {
            name: "🌳".repeat(32),
            platform: "HarmonyOS".into(),
            model_ready: true,
        };
        a.book
            .admit(
                Binding {
                    certificate: cert.clone(),
                    membership_id: fingerprint(&[key as u8]),
                },
                &profile,
            )
            .unwrap();
        a.live.insert(
            id,
            Report {
                at: Instant::now(),
                session: std::sync::Arc::downgrade(&live),
                profile,
                route: Some(onagents_cluster::wire::Route {
                    certificate: cert,
                    endpoint: "192.168.100.150:47719".into(),
                    agents: a.adverts(),
                }),
            },
        );
    }
    let small = a.roster(false);
    assert!(small
        .entries
        .iter()
        .all(|r| r.route.is_none() && r.admission.is_empty()));
    let response = Response {
        version: PROTOCOL,
        space_id: a.book.space_id.clone(),
        status: Status::Admitted.into(),
        roster: Some(a.roster(true)),
        ..Default::default()
    };
    assert!(response.encoded_len() <= transport::MAX_REPLY);
    assert!(!response.encode_to_vec().windows(6).any(|b| b == b"secret"));
}

#[tokio::test]
async fn a_stalled_participant_does_not_block_other_inbound_or_outbound_streams() {
    let (mut a, mut b, mut c, mut d) = (node("A"), node("B"), node("C"), node("D"));
    for n in [&mut b, &mut c, &mut d] {
        associate(&mut a, n).await;
    }
    for n in [&mut a, &mut b, &mut c, &mut d] {
        pub_agent(n);
    }
    until(&mut [&mut a, &mut b, &mut c, &mut d], |nodes| {
        nodes.iter().all(|n| view(n).peers.len() == 3)
    })
    .await;
    let waiting = send(&mut b, &c.book.local_id, Act::RequestWork);
    let fast = send(&mut b, &d.book.local_id, Act::SendNote);
    let inbound = send(&mut a, &b.book.local_id, Act::SendNote);
    // C has accepted the TLS connection but is not polling its actor.
    until(&mut [&mut a, &mut b, &mut d], |n| {
        stage(n[1], &fast, Phase::Delivered) && stage(n[0], &inbound, Phase::Delivered)
    })
    .await;
    assert!(stage(&b, &waiting, Phase::Queued));
    assert!(view(&c).entries.is_empty());
    until(&mut [&mut a, &mut b, &mut c, &mut d], |n| {
        stage(n[1], &waiting, Phase::AwaitingApproval)
    })
    .await;
    assert_eq!(view(&b).entries.len(), 3);
    assert_eq!(view(&d).entries.len(), 1);
    assert_eq!(view(&a).entries.len(), 1);
}

#[tokio::test]
async fn failed_durability_never_acknowledges_a_delivery_or_starts_work() {
    let (mut a, mut b) = (node("A"), node("B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut a);
    pub_agent(&mut b);
    b.set_model_ready(true);
    until(&mut [&mut a, &mut b], |n| {
        view(n[0]).peers.len() == 1 && view(n[1]).peers.len() == 1
    })
    .await;
    b.store = Box::new(Memory { fail: true });
    let id = send(&mut a, &b.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b], |n| n[0].mesh.retrying(&id)).await;
    assert!(view(&b).entries.is_empty());
    assert!(stage(&a, &id, Phase::Queued));
    b.store = Box::<Memory>::default();
    until(&mut [&mut a, &mut b], |n| {
        stage(n[0], &id, Phase::AwaitingApproval)
    })
    .await;
    b.store = Box::new(Memory { fail: true });
    assert!(decision(&mut b, &id, Act::AllowRun).is_err());
    assert!(stage(&b, &id, Phase::AwaitingApproval));
    b.store = Box::<Memory>::default();
    decision(&mut b, &id, Act::AllowRun).unwrap();
    b.store = Box::new(Memory { fail: true });
    let deadline = Instant::now() + Duration::from_secs(4);
    loop {
        for n in [&mut a, &mut b] {
            n.next = Instant::now();
            n.tick().await;
        }
        match b.reserve() {
            Err(_) => break,
            Ok(Some(_)) => panic!("uncommitted reservation escaped"),
            Ok(None) => assert!(Instant::now() < deadline),
        }
        sleep(Duration::from_millis(10)).await;
    }
    assert!(!b.is_running(&id));
    assert!(stage(&b, &id, Phase::Authorized));
    assert_eq!(view(&b).entries.len(), 1);
}
