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
    fn save_mailbox(&mut self, _: Option<&Book>, _: &Mailbox) -> Result<(), String> {
        if self.fail {
            Err(INVALID.into())
        } else {
            Ok(())
        }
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

fn persisted_node(tmp: &tempfile::TempDir, name: &str) -> Links {
    let db = onagents_storage::HostStore::open(&tmp.path().join(name)).unwrap();
    let mut host = Links::open(
        Box::new(db),
        &DeviceProfile {
            name: name.into(),
            platform: "Linux".into(),
            ..Default::default()
        },
    )
    .unwrap();
    host.bind = Some(SocketAddrV4::new(Ipv4Addr::LOCALHOST, 0));
    host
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
        ..Default::default()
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
            ..Default::default()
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

#[tokio::test]
async fn standalone_hosts_restore_only_authority_and_authenticated_routes() {
    // This test also runs from the standalone SDK archive: no Linux service,
    // workspace tasks, model, SDK process, Flutter or external network.
    let tmp = tempfile::tempdir().unwrap();
    let open = |name: &str| persisted_node(&tmp, name);
    let (mut a, mut b, mut c) = (open("A"), open("B"), open("C"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    let online = |hosts: &[&mut Links]| {
        hosts.iter().all(|host| {
            let view = host.view();
            view.trust_version == 3 && view.peers.len() == 2 && view.peers.iter().all(|p| p.online)
        })
    };
    until(&mut [&mut a, &mut b, &mut c], online).await;
    let address = a.manager_address().unwrap().parse().unwrap();
    let owner = a.book.local_id.clone();
    let previous = a.view().change;
    let _pending = invite(&mut a);
    drop((a, b, c));
    let (mut a, mut b, mut c) = (open("A"), open("B"), open("C"));
    a.bind = Some(address);
    assert_ne!(previous, a.view().change);
    for node in [&a, &b, &c] {
        let view = node.view();
        assert_eq!(view.manager_id, owner);
        assert_eq!(view.peers.len(), 2);
        assert!(view.peers.iter().all(|p| !p.online && !p.model_ready));
        assert!(view.invitation.is_empty() && view.pending.is_none() && view.seconds_left == 0);
    }
    until(&mut [&mut a, &mut b, &mut c], online).await;
    assert_eq!(b.book.bindings().count(), 1);
    assert_eq!(c.book.bindings().count(), 1);
}

#[tokio::test]
async fn a_single_invitation_cannot_admit_two_concurrent_claimants() {
    let (mut a, mut b, mut c) = (node("A"), node("同名"), node("同名"));
    let card = invite(&mut a);
    join(&mut b, &card);
    join(&mut c, &card);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[0].view().pending.is_some() && (n[1].joining.is_none() || n[2].joining.is_none())
    })
    .await;
    let pending = a.view().pending.unwrap().host_id;
    let (winner, rejected) = if pending == b.book.local_id {
        (&mut b, &mut c)
    } else {
        (&mut c, &mut b)
    };
    assert!(rejected.joining.is_none());
    assert_eq!(pending, winner.book.local_id);
    a.control(&HostControl {
        host_id: pending,
        ..cmd(&a, HostAction::ConfirmHost)
    })
    .unwrap();
    until(&mut [&mut a, winner, rejected], |n| {
        n[1].book.role() == HostRole::Participant
    })
    .await;
    assert_eq!(a.view().peers.len(), 1);
    assert!(rejected.view().peers.is_empty());
    assert_eq!(rejected.book.role(), HostRole::Standalone);
    assert!(a.book.binding(&rejected.book.local_id).is_none());
}

#[tokio::test]
async fn a_full_space_converges_and_only_the_revoked_member_loses_access() {
    use onagents_cluster::MAX_HOSTS;
    let mut owner = node("管理设备");
    let mut members: Vec<_> = (1..MAX_HOSTS).map(|_| node("工作站")).collect();
    for member in &mut members {
        associate(&mut owner, member).await;
    }
    assert!(owner
        .control(&cmd(&owner, HostAction::CreateInvite))
        .is_err());
    let mut hosts: Vec<_> = std::iter::once(&mut owner)
        .chain(members.iter_mut())
        .collect();
    until(&mut hosts, |all| {
        all.iter().all(|host| {
            let d = host.view();
            d.trust_version as usize == MAX_HOSTS
                && d.peers.len() == MAX_HOSTS - 1
                && d.peers.iter().all(|p| p.online)
        })
    })
    .await;
    let removed = hosts.last().unwrap().book.local_id.clone();
    let remove = HostControl {
        host_id: removed.clone(),
        ..cmd(hosts[0], HostAction::RevokeHost)
    };
    hosts[0].control(&remove).unwrap();
    until(&mut hosts, |all| {
        all.iter().all(|host| {
            let d = host.view();
            if d.host_id == removed {
                d.peers.iter().all(|p| !p.online)
            } else {
                d.trust_version as usize == MAX_HOSTS + 1
                    && d.peers.len() == MAX_HOSTS - 2
                    && d.peers.iter().all(|p| p.online && p.host_id != removed)
            }
        })
    })
    .await;
    assert!(!hosts[0].book.full());
}
mod delivery;
mod punched;
