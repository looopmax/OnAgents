use super::*;
use crate::links::tls;
use crate::punch::{client_endpoint_on, punch_udp};
use onagents_core::agents::workspace_agents;
use onagents_core::wire::{CollaborationAction as Act, CollaborationControl as Control};

fn pub_agent(h: &mut Links) {
    let member = onagents_core::wire::Member {
        name: "余白".into(),
        instructions: "打洞链路私有指令".into(),
        avatar: 1,
    };
    h.update_agents(workspace_agents(Some(&member), &[]))
        .unwrap();
    h.manage(&HostControl {
        action: HostAction::Collaborate.into(),
        expected_change: h.token(),
        collaboration: Some(Control {
            action: Act::PublishAgent.into(),
            slot: "primary".into(),
            ..Default::default()
        }),
        ..Default::default()
    })
    .unwrap();
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn punched_socket_carries_quic_exchange_and_rejects_foreign_certs() {
    let (mut a, mut b, mut c) = (node("管理"), node("书房"), node("客厅"));
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    pub_agent(&mut b);
    pub_agent(&mut c);
    c.set_model_ready(true);
    let (bid, cid) = (b.book.local_id.clone(), c.book.local_id.clone());
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n[1].mesh.routes.route(&cid).is_some() && n[2].mesh.routes.route(&bid).is_some()
    })
    .await;

    // Foreign or mismatched certificates and zero-port endpoints are refused.
    let foreign = node("外部设备");
    let dummy_sock = || std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
    let dummy_addr: SocketAddrV4 = "127.0.0.1:9".parse().unwrap();
    assert!(b
        .attach_punched_socket(dummy_sock(), dummy_addr, &foreign.key.cert)
        .is_err());
    assert!(b
        .attach_punched_socket(dummy_sock(), dummy_addr, &a.key.cert)
        .is_err());
    assert!(b
        .attach_punched_socket(dummy_sock(), "127.0.0.1:0".parse().unwrap(), &c.key.cert)
        .is_err());
    let unpinned = tls::generate().unwrap();
    assert!(b
        .attach_punched_socket(dummy_sock(), dummy_addr, &unpinned.certificate)
        .is_err());

    // Real UDP hole punch on loopback sockets.
    let sb = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let sc = tokio::net::UdpSocket::bind("127.0.0.1:0").await.unwrap();
    let b_target: SocketAddrV4 = match sb.local_addr().unwrap() {
        SocketAddr::V4(v) => v,
        _ => unreachable!(),
    };
    let c_target: SocketAddrV4 = match sc.local_addr().unwrap() {
        SocketAddr::V4(v) => v,
        _ => unreachable!(),
    };
    let b_cands = [c_target];
    let c_cands = [b_target];
    let (pb, pc) = tokio::join!(
        punch_udp(sb, &b_cands, Duration::from_secs(3)),
        punch_udp(sc, &c_cands, Duration::from_secs(3)),
    );
    let (pb, pc) = (pb.unwrap(), pc.unwrap());
    let b_local = match pb.socket.local_addr().unwrap() {
        SocketAddr::V4(v) => v,
        _ => unreachable!(),
    };
    b.attach_punched_socket(pb.socket, pb.peer, &c.key.cert)
        .unwrap();
    c.attach_punched_socket(pc.socket, pc.peer, &b.key.cert)
        .unwrap();

    // A foreign certificate cannot complete mTLS against the punched listener.
    let outsider_sock = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
    let outsider_ep = client_endpoint_on(outsider_sock).unwrap();
    let attempt = outsider_ep.connect_with(
        foreign.key.client(&b.key.cert, true).unwrap(),
        b_local.into(),
        tls::NAME,
    );
    if let Ok(connecting) = attempt {
        if let Ok(Ok(conn)) = tokio::time::timeout(Duration::from_secs(3), connecting).await {
            if let Ok(Ok((mut writer, _reader))) =
                tokio::time::timeout(Duration::from_secs(2), conn.open_bi()).await
            {
                let _ = writer.write_all(b"probe").await;
            }
            assert!(
                tokio::time::timeout(Duration::from_secs(3), conn.closed())
                    .await
                    .is_ok(),
                "untrusted client certificate was not rejected by punched listener"
            );
        }
    }
    outsider_ep.close(0u32.into(), b"done");

    // Drive the real mailbox protocol over the punched path.
    let before: Vec<String> = c
        .view()
        .collaboration
        .unwrap()
        .entries
        .into_iter()
        .map(|e| e.id)
        .collect();
    let view_c = c.view().collaboration.unwrap();
    let target_b = view_c.peers.iter().find(|p| p.host_id == bid).unwrap();
    let updated = c
        .manage(&HostControl {
            action: HostAction::Collaborate.into(),
            expected_change: c.token(),
            collaboration: Some(Control {
                action: Act::RequestWork.into(),
                origin: view_c.local[0].address.clone(),
                target: target_b.address.clone(),
                text: "通过 NAT 打洞直连投递的任务".into(),
                ..Default::default()
            }),
            ..Default::default()
        })
        .unwrap();
    let id = updated
        .collaboration
        .unwrap()
        .entries
        .into_iter()
        .find(|e| !before.contains(&e.id))
        .unwrap()
        .id;
    let deadline = Instant::now() + Duration::from_secs(8);
    let mut reached = false;
    while !reached && Instant::now() < deadline {
        for h in [&mut a, &mut b, &mut c] {
            h.next = Instant::now();
            h.tick().await;
        }
        reached = b.punched_received > 0
            && c.view().collaboration.as_ref().is_some_and(|v| {
                v.entries.iter().any(|e| {
                    e.id == id
                        && matches!(
                            e.phase(),
                            onagents_core::wire::DeliveryPhase::AwaitingApproval
                        )
                })
            });
        if !reached {
            sleep(Duration::from_millis(15)).await;
        }
    }
    if !reached {
        eprintln!(
            "DEBUG punched_received={} c_punch_eps={} b_punch_eps={} c_last_sync={:?} c_view_notice={}",
            b.punched_received,
            c.punch_endpoints.len(),
            b.punch_endpoints.len(),
            c.last_sync.map(|t| t.elapsed().as_millis()),
            c.view().collaboration.map(|v| v.notice).unwrap_or_default(),
        );
    }
    assert!(reached, "punched delivery did not complete");
    assert!(b.punched_received > 0);
    assert!(c.view().collaboration.unwrap().entries.iter().any(|e| {
        e.id == id
            && matches!(
                e.phase(),
                onagents_core::wire::DeliveryPhase::AwaitingApproval
            )
    }));
}
