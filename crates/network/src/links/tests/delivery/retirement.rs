use super::*;

async fn start_job(a: &mut Links, b: &mut Links, c: &mut Links) -> String {
    associate(a, b).await;
    associate(a, c).await;
    pub_agent(b);
    pub_agent(c);
    c.set_model_ready(true);
    until(&mut [a, b, c], |n| {
        !view(n[1]).peers.is_empty() && !view(n[2]).peers.is_empty()
    })
    .await;
    let id = send(b, &c.book.local_id, Act::RequestWork);
    until(&mut [a, b, c], |n| {
        stage(n[2], &id, Phase::AwaitingApproval)
    })
    .await;
    decision(c, &id, Act::AllowRun).unwrap();
    assert_eq!(drive_work(a, b, c).await.id, id);
    id
}

#[tokio::test]
async fn expiry_stops_the_job_while_the_store_cannot_commit() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    let id = start_job(&mut a, &mut b, &mut c).await;
    c.store = Box::new(Memory { fail: true });
    c.maintain_mailbox(mesh::now() + onagents_cluster::mailbox::TTL);
    assert!(!c.is_running(&id));
    assert!(stage(&c, &id, Phase::Expired));
    assert!(c.finish(&id, Some("too late")).is_err());
    c.store = Box::<Memory>::default();
    until(&mut [&mut c], |n| n[0].retirement.is_none()).await;
    assert!(stage(&c, &id, Phase::Expired));
    assert!(!c.is_running(&id));
}

#[tokio::test]
async fn withdrawal_stops_the_job_before_it_can_be_acknowledged() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    let id = start_job(&mut a, &mut b, &mut c).await;
    c.store = Box::new(Memory { fail: true });
    decision(&mut b, &id, Act::Withdraw).unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[2].retirement.is_some() || n[1].mesh.retrying(&id)
    })
    .await;
    assert!(!c.is_running(&id));
    assert!(stage(&c, &id, Phase::Withdrawn));
    assert!(stage(&b, &id, Phase::Withdrawing));
    assert!(c.finish(&id, Some("late result")).is_err());
    c.store = Box::<Memory>::default();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[1], &id, Phase::Withdrawn)
    })
    .await;
    assert!(stage(&c, &id, Phase::Withdrawn));
    assert!(!c.is_running(&id));
}

#[tokio::test]
async fn verified_revocation_stops_work_before_storage_recovers() {
    let tmp = tempfile::tempdir().unwrap();
    let (mut a, mut b, mut c) = (node("A"), node("B"), persisted_node(&tmp, "C"));
    let id = start_job(&mut a, &mut b, &mut c).await;
    let disk = std::mem::replace(&mut c.store, Box::new(Memory { fail: true }));
    let old = c.view();
    let sender = b.book.local_id.clone();
    a.control(&HostControl {
        host_id: sender.clone(),
        ..cmd(&a, HostAction::RevokeHost)
    })
    .unwrap();
    until(&mut [&mut a, &mut c], |n| n[1].retirement.is_some()).await;

    // The last committed pair is intact. The execution adapter sees the
    // denial immediately, including before another tick or a successful write.
    assert_eq!(c.book.trust_version, old.trust_version);
    assert!(disk.load().unwrap().unwrap().book.contains(&sender));
    assert_eq!(
        disk.read_mailbox().unwrap().unwrap().running(),
        Some(id.as_str())
    );
    assert!(!c.is_running(&id));
    assert!(view(&c).active_id.is_empty() && stage(&c, &id, Phase::Invalidated));
    assert!(view(&c).peers.is_empty() && c.server.is_none());
    assert_ne!(old.change, c.view().change);
    assert!(!c.view().notice.is_empty());
    assert!(c.reserve().unwrap().is_none());
    assert!(decision(&mut c, &id, Act::ShareResult).is_err());
    drop((a, b));
    c.store = disk;
    assert!(c.finish(&id, Some("late after revocation")).is_err());
    // Retrying the write must not require the manager to still be online.
    until(&mut [&mut c], |n| n[0].retirement.is_none()).await;
    assert!(c.view().trust_version > old.trust_version);
    assert!(!c.book.contains(&sender));
    assert!(c.finish(&id, Some("late after retry")).is_err());
    drop(c);
    let mut reopened = persisted_node(&tmp, "C");
    register(&mut reopened);
    assert!(stage(&reopened, &id, Phase::Invalidated));
    assert!(reopened.reserve().unwrap().is_none());
    assert_eq!(reopened.view().peers.len(), 1);
}

#[tokio::test]
async fn verified_agent_retirement_also_stops_work_without_a_book_change() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    let id = start_job(&mut a, &mut b, &mut c).await;
    let version = c.book.trust_version;
    c.store = Box::new(Memory { fail: true });
    edit(
        &mut b,
        Act::HideAgent,
        Control {
            slot: "primary".into(),
            ..Default::default()
        },
    )
    .unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| n[2].retirement.is_some()).await;
    assert_eq!(version, c.book.trust_version);
    assert!(c.book.contains(&b.book.local_id));
    assert!(!c.is_running(&id));
    c.store = Box::<Memory>::default();
    assert!(c.finish(&id, Some("stale")).is_err());
    until(&mut [&mut a, &mut b, &mut c], |n| n[2].retirement.is_none()).await;
    assert!(stage(&c, &id, Phase::Invalidated));
}

#[tokio::test]
async fn disconnect_or_bad_roster_cannot_retire_a_valid_run() {
    let (mut a, mut b, mut c) = (node("A"), node("B"), node("C"));
    let id = start_job(&mut a, &mut b, &mut c).await;
    let mut invalid = a.roster(true);
    invalid.entries.retain(|r| r.host_id != b.book.local_id);
    let response = Response {
        version: PROTOCOL,
        space_id: a.book.space_id.clone(),
        status: Status::Admitted.into(),
        roster: Some(invalid),
        ..Default::default()
    };
    let reason = c.receive(response).unwrap_err();
    c.failed(reason);
    assert!(c.retirement.is_none() && c.is_running(&id));
    c.finish(&id, Some("private")).unwrap();
    assert!(stage(&c, &id, Phase::PrivateDraft));
    assert!(decision(&mut c, &id, Act::ShareResult).is_err());
}

fn retire(host: &mut Links, lost: &str) -> Result<(), String> {
    host.control(&HostControl {
        host_id: lost.into(),
        ..cmd(host, HostAction::RetireLostManager)
    })
}

#[tokio::test]
async fn lost_manager_replaced_by_individually_confirmed_pins_and_stays_retired_after_restart() {
    let tmp = tempfile::tempdir().unwrap();
    let mut lost = persisted_node(&tmp, "lost");
    let mut member = persisted_node(&tmp, "member");
    let mut offline = persisted_node(&tmp, "offline");
    let mut fresh = persisted_node(&tmp, "fresh");
    let lost_id = lost.view().host_id;
    let fresh_id = fresh.view().host_id;
    associate(&mut lost, &mut member).await;
    associate(&mut lost, &mut offline).await;
    let old_space = lost.view().space_id;
    pub_agent(&mut lost);
    pub_agent(&mut member);
    until(&mut [&mut lost, &mut member], |h| {
        !view(h[0]).peers.is_empty()
    })
    .await;
    let old_note = send(&mut lost, &member.view().host_id, Act::SendNote);
    until(&mut [&mut lost, &mut member], |h| {
        h[1].mailbox.has_history()
    })
    .await;
    let queued = send(&mut member, &lost_id, Act::SendNote);
    assert!(member.mailbox.detail(&queued, &member.mesh.routes).is_ok());
    let old_offer = invite(&mut lost);
    drop((lost, offline));

    assert!(retire(&mut member, &fresh_id).is_err());
    assert_eq!(member.view().manager_id, lost_id);
    let stale = cmd(&member, HostAction::LeaveSpace);
    let disk = std::mem::replace(&mut member.store, Box::new(Memory { fail: true }));
    assert!(retire(&mut member, &lost_id).is_err());
    assert_eq!(member.view().manager_id, lost_id);
    assert!(member.retirement.is_none() && !member.book.retired(&lost_id));
    assert!(member.mailbox.detail(&queued, &member.mesh.routes).is_ok());
    member.store = disk;
    retire(&mut member, &lost_id).unwrap();
    assert!(member.control(&stale).is_err() && member.server.is_none());
    assert!(member.mesh.routes.live().next().is_none());
    assert!(!member.mailbox.has_history() && !member.mailbox.enabled());
    assert!(member
        .mailbox
        .detail(&old_note, &member.mesh.routes)
        .is_err());
    assert!(member.mailbox.detail(&queued, &member.mesh.routes).is_err());
    drop(member);
    let mut member = persisted_node(&tmp, "member");
    assert!(member.view().requires_manual_pairing && member.book.retired(&lost_id));
    assert!(member.decode(&old_offer).is_err());

    let ordinary_offer = invite(&mut fresh);
    assert!(member.decode(&ordinary_offer).is_err());
    retire(&mut fresh, &lost_id).unwrap();
    let offer = invite(&mut fresh);
    let mut unrelated = persisted_node(&tmp, "different-retirement");
    retire(&mut unrelated, &"7".repeat(64)).unwrap();
    assert!(unrelated.decode(&offer).is_err()); // The same old pin must have been retired locally.
    let new_space = fresh.view().space_id;
    assert_ne!(old_space, new_space);
    assert_ne!(fresh_id, lost_id);
    let mut join = HostControl {
        invitation: offer.clone(),
        ..cmd(&member, HostAction::JoinSpace)
    };
    assert!(member.control(&join).is_err()); // older client does not provide the new pin
    join.host_id = lost_id.clone();
    assert!(member.control(&join).is_err());
    join.host_id = fresh_id.clone();
    member.control(&join).unwrap();
    until(&mut [&mut fresh, &mut member], |h| {
        h[0].view().pending.is_some()
    })
    .await;
    assert!(!fresh.book.contains(&member.view().host_id));
    let accept = HostControl {
        host_id: member.view().host_id,
        ..cmd(&fresh, HostAction::ConfirmHost)
    };
    fresh.control(&accept).unwrap();
    until(&mut [&mut fresh, &mut member], |h| {
        h[1].view().role() == HostRole::Participant
    })
    .await;
    assert_eq!(member.view().manager_id, fresh_id);
    assert!(!member.mailbox.has_history() && !fresh.mailbox.has_history());
    drop((fresh, member));

    let mut fresh = persisted_node(&tmp, "fresh");
    let member = persisted_node(&tmp, "member");
    let offline = persisted_node(&tmp, "offline");
    let lost = persisted_node(&tmp, "lost");
    assert_eq!(offline.view().manager_id, lost_id); // It has never received local revocation.
    assert_eq!(member.view().manager_id, fresh_id);
    assert!(fresh.book.retired(&lost_id) && member.book.retired(&lost_id));
    assert!(!fresh.book.contains(&lost_id) && !member.book.contains(&lost_id));
    assert!(lost.mailbox.has_history()); // Local retirement cannot erase a copy on a lost device.
    assert!(lost.mailbox.detail(&queued, &lost.mesh.routes).is_err());
    assert!(fresh.mailbox.detail(&queued, &fresh.mesh.routes).is_err());

    // The lost device returns with its original private key and even receives
    // a fresh valid ticket. Exercise the normal QUIC claim / mTLS endpoints.
    let next_offer = invite(&mut fresh);
    assert!(lost.decode(&next_offer).is_err());
    let ticket = member.decode(&next_offer).unwrap();
    assert!(!fresh.claim(Claim {
        ticket: ticket.ticket.clone(),
        certificate: offline.key.cert.clone(),
        ..Default::default() // An old client without the manual recovery capability.
    }));
    let addr = ticket.endpoint.parse().unwrap();
    let send = |client: &mut Client, authenticated: bool, action| {
        client
            .request(
                addr,
                &fresh.key.cert,
                lost.key.client(&fresh.key.cert, authenticated).unwrap(),
                Request {
                    version: PROTOCOL,
                    space_id: new_space.clone(),
                    action: Some(action),
                },
            )
            .unwrap();
    };
    let mut c = Client::default();
    send(
        &mut c,
        false,
        Action::Claim(Claim {
            ticket: ticket.ticket.clone(),
            certificate: lost.key.cert.clone(),
            retired_manager_id: lost_id.clone(),
        }),
    );
    let denied = tokio::time::timeout(Duration::from_secs(5), async {
        loop {
            fresh.tick().await;
            if let Some(result) = c.poll().await {
                break result;
            }
            sleep(Duration::from_millis(10)).await;
        }
    })
    .await
    .unwrap()
    .unwrap();
    assert_eq!(denied.status(), Status::Denied);
    assert!(denied.roster.is_none() && fresh.view().pending.is_none());
    drop(c);
    let mut c = Client::default();
    let config = lost.key.client(&fresh.key.cert, true).unwrap();
    c.request(
        addr,
        &fresh.key.cert,
        config,
        Request {
            version: PROTOCOL,
            space_id: new_space,
            action: Some(Action::Presence(Presence {
                membership_id: fingerprint(&ticket.ticket),
                profile: Some(lost.profile.clone()),
                ..Default::default()
            })),
        },
    )
    .unwrap();
    let denied = tokio::time::timeout(Duration::from_secs(5), async {
        loop {
            fresh.tick().await;
            if let Some(result) = c.poll().await {
                break result;
            }
            sleep(Duration::from_millis(10)).await;
        }
    })
    .await
    .unwrap();
    match denied {
        Ok(reply) => assert!(reply.status() == Status::Denied && reply.roster.is_none()),
        Err(issue) => assert_ne!(issue, HostLinkIssue::LinkTimeout),
    }
    assert!(fresh.view().pending.is_none() && !fresh.mailbox.has_history());
}

fn target(host: &Links, action: HostAction, id: &str) -> HostControl {
    HostControl {
        host_id: id.into(),
        ..cmd(host, action)
    }
}

#[tokio::test]
async fn authenticated_recovery_is_rollback_safe_and_requires_a_new_admission() {
    use HostAction::*;
    let tmp = tempfile::tempdir().unwrap();
    let mut old = persisted_node(&tmp, "old");
    let mut standby = persisted_node(&tmp, "standby");
    let mut peer = persisted_node(&tmp, "peer");
    let id = start_job(&mut old, &mut peer, &mut standby).await;
    let lost = old.view().host_id;
    let nominated = standby.view().host_id;
    let other = peer.view().host_id;
    let space = old.view().space_id;
    let before = standby.book.admission(&nominated).unwrap();

    // A participant cannot self-appoint, or turn an open dialog into an
    // appointment after a later membership change.
    assert!(standby
        .control(&target(&standby, SetRecoveryManager, &nominated))
        .is_err());
    let stale = target(&old, SetRecoveryManager, &other);
    old.control(&target(&old, SetRecoveryManager, &nominated))
        .unwrap();
    assert!(old.control(&stale).is_err());
    assert!(old
        .control(&target(&old, ClearRecoveryManager, &other))
        .is_err());
    until(&mut [&mut old, &mut standby, &mut peer], |h| {
        h[1].view().recovery_manager_id == nominated && h[2].view().recovery_manager_id == nominated
    })
    .await;
    assert!(standby.is_running(&id));
    old.control(&target(&old, ClearRecoveryManager, &nominated))
        .unwrap();
    until(&mut [&mut old, &mut standby, &mut peer], |h| {
        h[1].view().recovery_manager_id.is_empty() && h[2].view().recovery_manager_id.is_empty()
    })
    .await;
    standby.control(&cmd(&standby, PauseLinks)).unwrap();
    assert!(standby
        .control(&target(&standby, RecoverManagement, &lost))
        .is_err());
    standby.control(&cmd(&standby, ResumeLinks)).unwrap();
    old.control(&target(&old, SetRecoveryManager, &nominated))
        .unwrap();
    until(&mut [&mut old, &mut standby, &mut peer], |h| {
        h[1].view().recovery_manager_id == nominated && h[2].view().recovery_manager_id == nominated
    })
    .await;
    let old_offer = invite(&mut old);
    drop(old);
    let earlier = target(&standby, RecoverManagement, &lost);
    standby.control(&cmd(&standby, PauseLinks)).unwrap();
    assert!(standby.control(&earlier).is_err());
    let take = target(&standby, RecoverManagement, &lost);
    let mut mixed = take.clone();
    mixed.invitation.clone_from(&old_offer);
    assert!(standby.control(&mixed).is_err());
    let disk = std::mem::replace(&mut standby.store, Box::new(Memory { fail: true }));
    assert!(standby.control(&take).is_err());
    assert_eq!(standby.book.manager_id, lost);
    assert_eq!(disk.load().unwrap().unwrap().book.manager_id, lost);
    assert!(standby.book.paused && !standby.book.retired(&lost));
    standby.store = disk;
    standby.control(&take).unwrap();
    assert!(standby.control(&take).is_err());
    assert!(standby.book.paused && standby.book.retired(&lost));
    assert!(standby.server.is_none() && standby.mesh.routes.live().next().is_none());
    assert!(!standby.is_running(&id) && standby.finish(&id, Some("late")).is_err());
    assert!(!standby.mailbox.has_history() && !standby.mailbox.enabled());
    assert_eq!(standby.book.space_id, space);
    assert_ne!(standby.book.admission(&nominated).unwrap(), before);
    drop(standby);

    // The old space number is not an invitation. A genuine recovery ticket
    // must match both the last synchronized designation and the manual pin.
    let mut standby = persisted_node(&tmp, "standby");
    assert_eq!(standby.book.manager_id, nominated);
    standby.control(&cmd(&standby, ResumeLinks)).unwrap();
    let code = invite(&mut standby);
    assert!(peer.decode(&code).is_err());
    retire(&mut peer, &lost).unwrap();
    assert!(peer.decode(&old_offer).is_err());
    let mut wrong = peer.decode(&code).unwrap();
    let outsider = node("unrelated");
    wrong.manager_certificate.clone_from(&outsider.key.cert);
    let other_code = format!("{PREFIX}{}", URL_SAFE_NO_PAD.encode(wrong.encode_to_vec()));
    assert!(peer.decode(&other_code).is_err());
    let mut join = target(&peer, JoinSpace, &other);
    join.invitation = code;
    assert!(peer.control(&join).is_err());
    join.host_id.clone_from(&nominated);
    peer.control(&join).unwrap();
    until(&mut [&mut standby, &mut peer], |h| {
        h[0].view().pending.is_some()
    })
    .await;
    assert!(!standby.book.contains(&other));
    standby
        .control(&target(&standby, ConfirmHost, &other))
        .unwrap();
    until(&mut [&mut standby, &mut peer], |h| {
        h[1].book.manager_id == nominated
    })
    .await;
    assert_eq!(peer.view().space_id, space);
    assert!(!peer.mailbox.has_history() && !standby.mailbox.has_history());
    assert!(peer.mailbox.detail(&id, &peer.mesh.routes).is_err());
}
