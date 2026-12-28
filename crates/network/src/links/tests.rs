use super::*;
use onagents_cluster::Registration;
use tokio::time::sleep;

#[derive(Default)]
struct Memory {
    fail: bool,
}
impl Repository for Memory {
    fn load(&self) -> Result<Option<Registration>, String> {
        Ok(None)
    }
    fn initialize(&mut self, _: &Registration) -> Result<(), String> {
        Ok(())
    }
    fn commit(&mut self, _: &Book) -> Result<(), String> {
        if self.fail {
            Err(INVALID.into())
        } else {
            Ok(())
        }
    }
}

fn node(name: &str) -> Links {
    let mut links = Links::open(
        Box::<Memory>::default(),
        &DeviceProfile {
            name: name.to_owned(),
            platform: "Linux".into(),
            ..Default::default()
        },
    )
    .unwrap();
    links.bind = Some(SocketAddrV4::new(Ipv4Addr::LOCALHOST, 0));
    links
}

fn cmd(host: &Links, action: HostAction) -> HostControl {
    HostControl {
        expected_change: host.token(),
        action: action.into(),
        ..Default::default()
    }
}
fn invite(host: &mut Links) -> String {
    host.control(&cmd(host, HostAction::CreateInvite)).unwrap();
    host.view().invitation
}
fn join(host: &mut Links, card: &str) {
    let mut start = cmd(host, HostAction::JoinSpace);
    start.invitation = card.into();
    host.control(&start).unwrap();
}

async fn until(nodes: &mut [&mut Links], ready: impl Fn(&[&mut Links]) -> bool) {
    let deadline = Instant::now() + Duration::from_secs(8);
    while !ready(nodes) {
        for host in nodes.iter_mut() {
            // Drive the production protocol, advancing the next poll instead
            // of sleeping through multiple wall-clock heartbeat intervals.
            host.next = Instant::now();
            host.tick().await;
        }
        if Instant::now() > deadline {
            for host in nodes.iter() {
                let v = host.view();
                eprintln!(
                    "role {:?} peers {} pending {} notice {}",
                    v.role(),
                    v.peers.len(),
                    v.pending.is_some(),
                    v.notice
                );
            }
            panic!("Timed out advancing Host state");
        }
        sleep(Duration::from_millis(15)).await;
    }
}

async fn associate(owner: &mut Links, member: &mut Links) {
    let code = invite(owner);
    join(member, &code);
    until(&mut [owner, member], |nodes| {
        nodes[0].view().pending.is_some()
    })
    .await;
    let pending = owner.view().pending.unwrap();
    assert_eq!(pending.host_id, member.book.local_id);
    assert_eq!(member.view().role(), HostRole::Joining);
    assert!(member.view().peers.is_empty());
    assert!(!owner.book.contains(&pending.host_id));
    let approve = HostControl {
        host_id: pending.host_id,
        ..cmd(owner, HostAction::ConfirmHost)
    };
    owner.control(&approve).unwrap();
    assert!(owner.control(&approve).is_err());
    until(&mut [owner, member], |n| {
        n[1].view().role() == HostRole::Participant
    })
    .await;
}

#[tokio::test]
async fn three_hosts_real_quic_shared_directory_pause_and_revoke_during_live_session() {
    let (mut a, mut b, mut c) = (node("书房"), node("客厅"), node("客厅"));
    assert!(a.server.is_none());
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    until(&mut [&mut a, &mut b, &mut c], |nodes| {
        nodes.iter().all(|h| {
            let v = h.view();
            v.trust_version == 3 && v.peers.len() == 2 && v.peers.iter().all(|p| p.online)
        })
    })
    .await;
    let b_id = b.book.local_id.clone();
    let c_id = c.book.local_id.clone();
    assert!(b.book.binding(&c_id).is_none());
    assert!(b.control(&cmd(&b, HostAction::CreateInvite)).is_err());
    c.update_device(&DeviceProfile {
        name: "卧室".into(),
        platform: "Linux".into(),
        ..Default::default()
    });
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[1].view()
            .peers
            .iter()
            .any(|p| p.host_id == c_id && p.name == "卧室" && p.model_ready)
    })
    .await;
    let remove = HostControl {
        host_id: b_id.clone(),
        ..cmd(&a, HostAction::RevokeHost)
    };
    a.control(&remove).unwrap();
    assert!(!a.book.contains(&b_id));
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[1].last_sync.is_none() && n[2].view().trust_version == 4
    })
    .await;
    assert!(b.view().peers.iter().all(|p| !p.online));
    assert_eq!(c.view().peers.len(), 1);
    assert_eq!(a.view().peers[0].host_id, c_id);
    assert!(a.view().peers[0].online);
    a.control(&cmd(&a, HostAction::PauseLinks)).unwrap();
    assert!(a.server.is_none() && a.view().paused && !a.view().peers[0].online);
    a.control(&cmd(&a, HostAction::ResumeLinks)).unwrap();
    assert!(a.server.is_some());
}

#[tokio::test]
async fn ticket_is_single_candidate_and_stale_or_wrong_space_messages_fail_closed() {
    let (mut a, b, c) = (node("A"), node("B"), node("C"));
    let code = invite(&mut a);
    let ticket = b.decode(&code).unwrap().ticket;
    let make = |cert: &[u8]| Claim {
        ticket: ticket.clone(),
        certificate: cert.to_vec(),
    };
    assert!(!a.claim(Claim {
        ticket: vec![0; 32],
        ..make(&b.key.cert)
    }));
    assert!(!a.claim(make(&[1, 2, 3])));
    assert!(a.claim(make(&b.key.cert)));
    assert!(a.claim(make(&b.key.cert))); // Same lost acknowledgement.
    assert!(!a.claim(make(&c.key.cert)));
    assert!(a.view().invitation.is_empty() && a.view().pending.is_none());
    let confirm = HostControl {
        host_id: b.book.local_id.clone(),
        ..cmd(&a, HostAction::ConfirmHost)
    };
    assert!(a.control(&confirm).is_err()); // No mTLS proof.
    let active = std::sync::Arc::new(());
    let session = std::sync::Arc::downgrade(&active);
    let req = Request {
        space_id: a.book.space_id.clone(),
        version: PROTOCOL,
        action: Some(Action::Presence(Presence {
            membership_id: fingerprint(&ticket),
            profile: Some(b.profile.clone()),
        })),
    };
    assert_eq!(
        a.handle(session.clone(), None, req.clone()).status(),
        Status::Denied
    );
    assert_eq!(
        a.handle(session.clone(), Some(&c.key.cert), req.clone())
            .status(),
        Status::Denied
    );
    assert_eq!(
        a.handle(
            session.clone(),
            Some(&b.key.cert),
            Request {
                space_id: "wrong".into(),
                ..req.clone()
            }
        )
        .status(),
        Status::Denied
    );
    assert_eq!(
        a.handle(
            session.clone(),
            Some(&b.key.cert),
            Request {
                version: 99,
                ..req.clone()
            }
        )
        .status(),
        Status::Denied
    );
    assert_eq!(
        a.handle(session.clone(), Some(&b.key.cert), req).status(),
        Status::Pending
    );
    a.store = Box::new(Memory { fail: true });
    let confirm = HostControl {
        host_id: b.book.local_id.clone(),
        ..cmd(&a, HostAction::ConfirmHost)
    };
    assert!(a.control(&confirm).is_err());
    assert!(!a.book.contains(&b.book.local_id));
    a.offer.as_mut().unwrap().deadline = Instant::now();
    assert!(a.control(&confirm).is_err());
    assert!(a.server.is_none() && !a.claim(make(&b.key.cert)));
}

#[tokio::test]
async fn invitation_is_not_an_arbitrary_network_target() {
    let (mut a, b) = (node("A"), node("B"));
    let code = invite(&mut a);
    let mut inv = b.decode(&code).unwrap();
    assert!(a.decode(&code).is_err());
    assert!(b.decode(&"z".repeat(MAX_CODE + 1)).is_err());
    for target in [
        "https://example.org",
        "8.8.8.8:47719",
        "127.0.0.1:0",
        "0.0.0.0:47719",
        "[::1]:47719",
    ] {
        inv.endpoint = target.into();
        let text = format!("{PREFIX}{}", URL_SAFE_NO_PAD.encode(inv.encode_to_vec()));
        assert!(b.decode(&text).is_err());
    }
    let mut lan = node("LAN");
    lan.bind = None;
    assert!(lan.remote("127.0.0.1:47719").is_err());
    assert!(lan.remote("192.168.0.5:22").is_err());
    assert!(lan.remote("192.168.0.5:47719").is_ok());
    a.control(&cmd(&a, HostAction::CancelPairing)).unwrap();
    assert!(a.server.is_none());
}

#[test]
fn unicast_only_lan_requires_an_unambiguous_private_address() {
    let lan = Ipv4Addr::new(192, 168, 0, 2);
    let vpn = Ipv4Addr::new(10, 0, 0, 7);
    let public = Ipv4Addr::new(203, 0, 113, 4);
    assert!(only_lan([public, Ipv4Addr::LOCALHOST].into_iter()).is_err());
    assert!(only_lan([lan, vpn].into_iter()).is_err());
    assert_eq!(
        only_lan([public, lan, lan].into_iter()).unwrap(),
        SocketAddrV4::new(lan, PORT)
    );
}

#[tokio::test]
async fn a_disconnected_applicant_invalidates_the_approval_before_the_next_timeout() {
    let (mut a, mut b) = (node("A"), node("B"));
    let code = invite(&mut a);
    join(&mut b, &code);
    until(&mut [&mut a, &mut b], |n| n[0].view().pending.is_some()).await;
    let approve = HostControl {
        host_id: b.book.local_id.clone(),
        ..cmd(&a, HostAction::ConfirmHost)
    };
    let before = Instant::now();
    b.control(&cmd(&b, HostAction::CancelPairing)).unwrap();
    until(&mut [&mut a, &mut b], |n| n[0].view().pending.is_none()).await;
    assert!(before.elapsed() < ONLINE);
    assert!(a.control(&approve).is_err());
    assert_eq!(b.view().role(), HostRole::Standalone);
    assert!(a.view().peers.is_empty());
    a.control(&cmd(&a, HostAction::CancelPairing)).unwrap();
    associate(&mut a, &mut b).await;
    assert!(a.control(&approve).is_err());
}
