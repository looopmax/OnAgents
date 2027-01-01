//! Exercise recovery with paired Hosts, real QUIC and a silent UDP endpoint.
//! No external service or change to the user's network is needed.
use super::*;

fn interrupted_link(from: &mut Links, peer: &Links) -> UdpSocket {
    // Keep the port open so the failure is a timeout, not an ICMP refusal.
    let silent = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let SocketAddr::V4(remote) = silent.local_addr().unwrap() else {
        unreachable!()
    };
    let socket = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    from.attach_punched_for_account(socket, remote, &peer.book.local_id)
        .unwrap();
    silent
}

#[tokio::test]
async fn stale_manager_listener_allows_recovery_without_forgetting_the_peer() {
    let (mut a, mut b) = (node("管理"), node("书房"));
    associate(&mut a, &mut b).await;
    until(&mut [&mut a, &mut b], |n| {
        n[0].fresh(&n[1].book.local_id).is_some()
    })
    .await;
    let previous = a.book.clone();
    let _silent = interrupted_link(&mut a, &b);
    let peer = &b.book.local_id;
    assert!(a.active_punch_peers().contains(peer));
    a.punch_endpoints.get_mut(peer).unwrap().since -= ONLINE;
    assert!(a.active_punch_peers().contains(peer));
    a.live.clear();
    assert!(!a.active_punch_peers().contains(peer));
    assert!(a.punch_endpoints.contains_key(peer));
    assert!(a.book == previous);
}

#[tokio::test]
async fn stale_punch_cannot_permanently_mask_the_saved_manager_route() {
    let (mut a, mut b) = (node("管理"), node("书房"));
    associate(&mut a, &mut b).await;
    let previous = b.book.clone();
    let _old = interrupted_link(&mut b, &a);
    assert_eq!(b.punched_peer_ids(), [a.book.local_id.as_str()]);
    until(&mut [&mut a, &mut b], |n| {
        n[1].punched_peer_ids().is_empty() && n[1].view().peers.iter().any(|p| p.online)
    })
    .await;
    assert!(b.book == previous);
}

#[tokio::test]
async fn stale_punch_during_work_resumes_one_delivery_with_its_original_id() {
    let (mut a, mut b, mut c) = (node("管理"), node("书房"), node("工作室"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    pub_agent(&mut b);
    pub_agent(&mut c);
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        view(n[1]).peers.len() == 1 && view(n[2]).peers.len() == 1
    })
    .await;
    let _old = interrupted_link(&mut b, &c);
    let id = send(&mut b, &c.book.local_id, Act::RequestWork);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[1].punched_peer_ids().is_empty()
            && stage(n[1], &id, Phase::AwaitingApproval)
            && stage(n[2], &id, Phase::AwaitingApproval)
    })
    .await;
    assert_eq!(view(&c).entries.len(), 1);
    decision(&mut c, &id, Act::AllowRun).unwrap();
    let job = drive_work(&mut a, &mut b, &mut c).await;
    assert_eq!(job.id, id);
    assert!(c.reserve().unwrap().is_none());
    c.finish(&id, Some("任务只执行一次")).unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[1], &id, Phase::PrivateDraft)
    })
    .await;
    assert_eq!(view(&b).entries.len(), 1);
    assert_eq!(view(&c).entries.len(), 1);
}

#[tokio::test]
async fn wrong_manager_hint_never_replaces_the_trusted_route() {
    let (mut a, mut b, mut other) = (node("书房"), node("客厅"), node("书房"));
    associate(&mut a, &mut b).await;
    let before = b.book.clone();
    let code = invite(&mut other);
    let candidates = vec![b.decode(&code).unwrap().endpoint];
    let hint = |b: &mut Links| {
        b.suggest_manager_addresses(&before.manager_id, &before.space_id, &candidates)
    };
    hint(&mut b);
    assert!(
        b.route_probe.is_none(),
        "must not interrupt healthy sessions"
    );
    b.failed(NO_ROUTE.into());
    b.suggest_manager_addresses(&other.book.local_id, &before.space_id, &candidates);
    b.suggest_manager_addresses(&before.manager_id, &other.book.space_id, &candidates);
    assert!(b.route_probe.is_none(), "must match both manager and space");
    hint(&mut b);
    assert!(b.route_probe.is_some());
    assert!(b.control(&cmd(&b, HostAction::RetryLink)).is_err());
    let pending = interrupted_during_probe(&mut b, &a);
    assert!(
        pending.is_err(),
        "no simultaneous punch may validate a different address"
    );
    until(&mut [&mut b, &mut other], |n| n[0].route_probe.is_none()).await;
    assert_eq!(b.view().notice, ROUTE_RETAINED);
    assert_eq!(b.view().link_issue(), HostLinkIssue::LinkIdentity);
    assert!(b.book == before);
    hint(&mut b);
    assert!(
        b.route_probe.is_none(),
        "must back off a rejected suggestion"
    );
}

fn interrupted_during_probe(b: &mut Links, a: &Links) -> Result<(), String> {
    b.attach_punched_for_account(
        UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap(),
        a.server
            .as_ref()
            .unwrap()
            .address()
            .unwrap()
            .parse()
            .unwrap(),
        &a.book.local_id,
    )
}

#[tokio::test]
async fn retry_only_reschedules_offline_participants_and_rejects_stale_dialogs() {
    let (mut a, mut b) = (node("管理"), node("书房"));
    associate(&mut a, &mut b).await;
    assert!(a.control(&cmd(&a, HostAction::RetryLink)).is_err());
    assert!(b.control(&cmd(&b, HostAction::RetryLink)).is_err());
    b.failed(NO_ROUTE.into());
    let book = b.book.clone();
    let packet_state = b.mailbox.clone();
    let retry = cmd(&b, HostAction::RetryLink);
    assert!(b.next > Instant::now());
    b.control(&retry).unwrap();
    assert!(b.next <= Instant::now());
    assert!(b.control(&retry).is_err());
    assert!(b.mailbox == packet_state && b.book == book);
    b.control(&cmd(&b, HostAction::PauseLinks)).unwrap();
    assert!(b.control(&cmd(&b, HostAction::RetryLink)).is_err());
    assert!(interrupted_during_probe(&mut b, &a).is_err());
    assert!(b.punch_endpoints.is_empty() && b.server.is_none());
}
