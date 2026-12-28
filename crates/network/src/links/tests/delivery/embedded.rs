//! An embedding can drive the same reservation lifecycle without the
//! desktop process, IPC, a GUI or a model present. The three Hosts use
//! real QUIC and independent persistent ledgers. Only inference is a stub.
use super::*;
use onagents_models::Completion;
use onagents_runtime::{Environment, Harness};
use onagents_storage::Sqlite;
use onagents_tools::NoFiles;

fn answer(text: &str) -> Result<Completion, String> {
    Ok(Completion {
        text: text.into(),
        input_tokens: 12,
        output_tokens: 3,
        turns: vec![],
    })
}

#[tokio::test]
async fn revoking_one_sender_during_inference_preserves_the_other_senders_job() {
    let tmp = tempfile::tempdir().unwrap();
    let [mut a, mut b, mut c] = ["A", "B", "C"].map(|name| persisted_node(&tmp, name));
    let mut harness = Harness::new(
        Sqlite::open(&tmp.path().join("C-workspace")).unwrap(),
        NoFiles,
    );
    associate(&mut a, &mut b).await;
    associate(&mut a, &mut c).await;
    for host in [&mut a, &mut b, &mut c] {
        pub_agent(host);
    }
    c.set_model_ready(true);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        n.iter().all(|h| view(h).peers.len() == 2)
    })
    .await;

    // Identical visible agent names and text. Authority belongs to the
    // exact authenticated sender, receiver, publication and request.
    let receiver = c.view().host_id;
    let first = send(&mut b, &receiver, Act::RequestWork);
    let second = send(&mut a, &receiver, Act::RequestWork);
    until(&mut [&mut a, &mut b, &mut c], |n| {
        [&first, &second]
            .iter()
            .all(|id| stage(n[2], id, Phase::AwaitingApproval))
    })
    .await;
    decision(&mut c, &first, Act::AllowRun).unwrap();
    let job = drive_work(&mut a, &mut b, &mut c).await;
    assert_eq!(job.id, first);
    let env = || Environment::embedded(Ok(()));
    let old = harness
        .begin_text(&job.id, &job.member, &job.text, env())
        .unwrap();
    decision(&mut c, &second, Act::AllowRun).unwrap();
    until(&mut [&mut a, &mut b, &mut c], |n| {
        stage(n[0], &second, Phase::Authorized)
    })
    .await;
    assert!(c.reserve().unwrap().is_none());
    assert_eq!(view(&c).active_id, first);

    a.control(&HostControl {
        host_id: b.view().host_id,
        ..cmd(&a, HostAction::RevokeHost)
    })
    .unwrap();
    until(&mut [&mut a, &mut c], |n| {
        stage(n[1], &first, Phase::Invalidated)
    })
    .await;
    assert!(!c.is_running(&first));
    assert!(harness.end_text(old.ticket, Err("停止".into())).is_err());
    assert!(c.finish(&first, Some("迟到的结果")).is_err());

    let next = drive_work(&mut a, &mut b, &mut c).await;
    assert_eq!(next.id, second);
    let current = harness
        .begin_text(&next.id, &next.member, &next.text, env())
        .unwrap();
    assert!(harness.end_text(old.ticket, answer("旧回调")).is_err());
    let text = harness.end_text(current.ticket, answer("第二份")).unwrap();
    c.finish(&next.id, Some(&text)).unwrap();
    decision(&mut c, &next.id, Act::ShareResult).unwrap();
    until(&mut [&mut a, &mut c], |n| {
        stage(n[0], &second, Phase::Shared)
    })
    .await;
    let detail = edit(
        &mut a,
        Act::ReadDelivery,
        Control {
            id: second,
            ..Default::default()
        },
    )
    .unwrap()
    .collaboration
    .unwrap()
    .detail
    .unwrap();
    assert_eq!(detail.result, "第二份");
    assert!(stage(&c, &first, Phase::Invalidated));
    assert_eq!(harness.snapshot(0, 0, None).unwrap().total, 0);
}
