use super::*;

#[tokio::test]
async fn probe_deadline_is_independent_of_retry_and_preserves_the_listener() {
    let (mut a, mut b) = (node("A"), node("B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut b);
    until(&mut [&mut a, &mut b], |n| view(n[1]).connected).await;
    let saved = b.book.endpoint.clone();
    let bound = b.server.as_ref().unwrap().address().unwrap();
    let mut probe = cmd(&b, HostAction::UpdateRoute);
    probe.address = Ipv4Addr::LOCALHOST.to_string();
    b.control(&probe).unwrap();
    assert_eq!(b.view().checking_address, probe.address);
    b.route_probe.as_mut().unwrap().deadline = Instant::now();
    b.next = Instant::now() + WINDOW;
    b.next_route_check = b.next;
    b.tick().await;
    assert!(b.view().checking_address.is_empty());
    assert_eq!(b.view().notice, ROUTE_RETAINED);
    assert_eq!(b.book.endpoint, saved);
    assert_eq!(b.server.as_ref().unwrap().address().unwrap(), bound);
    until(&mut [&mut a, &mut b], |n| view(n[1]).connected).await;
}

#[tokio::test]
async fn rejected_publication_keeps_the_directory_and_does_not_leak_a_listener() {
    let (mut a, mut b) = (node("A"), node("B"));
    associate(&mut a, &mut b).await;
    register(&mut b);
    until(&mut [&mut a, &mut b], |n| n[1].last_sync.is_some()).await;
    let sync = b.last_sync;
    let revision = b.token();
    let busy = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let SocketAddr::V4(addr) = busy.local_addr().unwrap() else {
        unreachable!()
    };
    b.bind = Some(addr);
    let publish = |h: &mut Links| {
        edit(
            h,
            Act::PublishAgent,
            Control {
                slot: "primary".into(),
                ..Default::default()
            },
        )
    };
    assert!(publish(&mut b).is_err());
    assert_eq!(b.last_sync, sync);
    assert_eq!(b.token(), revision);
    assert!(!b.mailbox.enabled() && b.server.is_none());
    drop(busy);
    b.store = Box::new(Memory { fail: true });
    assert!(publish(&mut b).is_err());
    assert_eq!(b.last_sync, sync);
    assert_eq!(b.token(), revision);
    assert!(!b.mailbox.enabled() && b.server.is_none());
    b.store = Box::<Memory>::default();
    // A dropped QUIC endpoint holds its socket until the driver exits.
    until(&mut [&mut a, &mut b], |_| UdpSocket::bind(addr).is_ok()).await;
    publish(&mut b).unwrap();
    until(&mut [&mut a, &mut b], |n| view(n[1]).connected).await;
    assert!(b.mailbox.enabled());
    assert_eq!(
        b.server.as_ref().unwrap().address().unwrap(),
        addr.to_string()
    );
}

#[tokio::test]
async fn persisted_publication_recovers_after_a_busy_restart_without_a_second_publish() {
    let tmp = tempfile::tempdir().unwrap();
    let (mut a, mut b) = (node("A"), persisted_node(&tmp, "B"));
    associate(&mut a, &mut b).await;
    pub_agent(&mut b);
    until(&mut [&mut a, &mut b], |n| view(n[1]).connected).await;
    let address = view(&b).local[0].address.clone();
    drop(b);

    let busy = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
    let SocketAddr::V4(addr) = busy.local_addr().unwrap() else {
        unreachable!()
    };
    let mut b = persisted_node(&tmp, "B");
    b.bind = Some(addr);
    register(&mut b);
    b.tick().await;
    assert!(b.server.is_none() && !view(&b).connected && !b.client.busy());
    assert!(!b.view().notice.is_empty());
    drop(busy);
    b.next = Instant::now() + WINDOW;
    b.next_route_check = Instant::now();
    b.tick().await;
    assert!(b.server.is_some() && b.client.busy());
    until(&mut [&mut a, &mut b], |n| view(n[1]).connected).await;
    assert_eq!(view(&b).local[0].address, address);
}
