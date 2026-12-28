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
