use super::*;

fn local_pair() -> Device {
    let mut a = Device::new("A");
    a.apply(ConversationCommand {
        action: ConversationAction::SaveAgent.into(),
        thread: "agent/second".into(),
        agent: Some(ChatAgent {
            id: "second".into(),
            role: "校对".into(),
            style: "auto".into(),
            member: Some(Member {
                name: "校对员".into(),
                instructions: "检查细节".into(),
                avatar: 2,
            }),
            ..Default::default()
        }),
        ..Default::default()
    })
    .unwrap();
    a.create(&["writer", "second"], 0).unwrap();
    a
}

fn memo_view(d: &Device) -> GroupMemoView {
    d.db.view_for(&ConversationCommand {
        action: ConversationAction::ReadChat.into(),
        owner: OWNER.into(),
        thread: THREAD.into(),
        ..Default::default()
    })
    .unwrap()
    .group_memo
    .unwrap()
}

fn save_main(d: &mut Device, text: &str, base_rev: u32) -> Result<(), String> {
    d.apply(ConversationCommand {
        action: ConversationAction::SaveGroupMemoMain.into(),
        thread: THREAD.into(),
        memo_main: Some(GroupMemoMainEdit {
            text: text.into(),
            base_rev,
        }),
        ..Default::default()
    })
    .map(|_| ())
}

fn last_body(d: &Device) -> (String, String) {
    let v = d.view();
    let m = v.messages.last().unwrap();
    (m.text.clone(), m.memo_summary.clone())
}

#[test]
fn human_main_edit_cas_limits_and_work_docs() {
    let mut a = local_pair();
    let v = memo_view(&a);
    assert!(v.enabled && v.main_rev == 1 && v.main_text.contains("共同背景"));
    save_main(
        &mut a,
        "## 共同背景\n做项目 X\n\n## 协作约定\n中文回复\n",
        v.main_rev,
    )
    .unwrap();
    let after = memo_view(&a);
    assert_eq!(after.main_rev, v.main_rev + 1);
    assert!(after.board_rev > v.board_rev);
    assert!(save_main(&mut a, "旧版本覆盖", v.main_rev).is_err());
    assert!(save_main(&mut a, "带\u{202e}控制字符", after.main_rev).is_err());
    assert!(save_main(&mut a, &"长".repeat(6000), after.main_rev).is_err());

    a.apply(ConversationCommand {
        action: ConversationAction::SaveGroupMemoWork.into(),
        thread: THREAD.into(),
        memo_work: Some(GroupMemoWorkEdit {
            title: "资料整理".into(),
            status: "doing".into(),
            plan: "收集三篇材料".into(),
            progress: "已收集两篇".into(),
            ..Default::default()
        }),
        ..Default::default()
    })
    .unwrap();
    let mv = memo_view(&a);
    assert_eq!(mv.docs.len(), 1);
    assert_eq!(mv.docs[0].status, "doing");
    assert_eq!(mv.docs[0].owner_name, "同名编辑");

    // Toggle off removes memo from session context.
    a.apply(ConversationCommand {
        action: ConversationAction::SetGroupMemoEnabled.into(),
        thread: THREAD.into(),
        memo_enabled: false,
        ..Default::default()
    })
    .unwrap();
    let job = a.say("测试关闭", "writer").unwrap().unwrap();
    assert!(job.memo.is_empty());
    a.db.finish(&job, Ok("好的".into())).unwrap();
}

#[test]
fn oa_memo_plan_propagation_ownership_and_batch_atomicity() {
    let mut a = local_pair();
    let job1 = a.say("请制定你的计划", "writer").unwrap().unwrap();
    assert!(job1.memo.contains("协同备忘录"));
    a.db
        .finish(
            &job1,
            Ok("我先把整体框架搭起来。\nOA_MEMO {\"op\":\"work_open\",\"title\":\"搭建框架\",\"plan\":\"先列提纲，再写初稿\"}\n".into()),
        )
        .unwrap();
    let (body, summary) = last_body(&a);
    assert_eq!(body, "我先把整体框架搭起来。");
    assert!(summary.contains("备忘录"));
    let mv = memo_view(&a);
    assert_eq!(mv.docs.len(), 1);
    let doc_id = mv.docs[0].doc_id.clone();

    let job2 = a.say("你怎么看当前进展", "second").unwrap().unwrap();
    assert!(job2.memo.contains("搭建框架"), "memo: {}", job2.memo);
    assert!(job2.memo.contains("先列提纲"));
    assert!(job2.memo.contains(&doc_id));

    // Invalid JSON is stripped and reply falls back to non-empty text.
    a.db.finish(&job2, Ok("OA_MEMO 这不是合法JSON".into()))
        .unwrap();
    let (body2, _) = last_body(&a);
    assert_eq!(body2, "已更新协同备忘录。");
    assert!(memo_view(&a).recent_log.iter().any(|l| !l.ok));

    // Cross-owner plan update + stale main_replace in one batch: neither applies.
    let job3 = a.say("补充一下", "second").unwrap().unwrap();
    a.db
        .finish(
            &job3,
            Ok(format!(
                "我想改一下\nOA_MEMO {{\"op\":\"work_comment\",\"doc_id\":\"{doc_id}\",\"text\":\"补充一条有效留言\"}}\nOA_MEMO {{\"op\":\"work_update\",\"doc_id\":\"{doc_id}\",\"status\":\"done\",\"progress\":\"篡改\"}}\n"
            )),
        )
        .unwrap();
    assert_eq!(last_body(&a).0, "我想改一下");
    let mv = memo_view(&a);
    assert_eq!(mv.docs[0].status, "planned");
    assert_eq!(
        mv.docs[0].comment_count, 0,
        "whole batch must roll back when one op fails"
    );

    // Failure feedback is shown to that agent on next context build and consumed once.
    let next_for_second = a.say("再试一次", "second").unwrap().unwrap();
    assert!(
        next_for_second.memo.contains("不能改它的计划"),
        "feedback missing: {}",
        next_for_second.memo
    );
    a.db.finish(&next_for_second, Ok("收到".into())).unwrap();
    let next2 = a.say("再来", "second").unwrap().unwrap();
    assert!(
        !next2.memo.contains("不能改它的计划"),
        "feedback must be consumed once"
    );
    a.db.finish(&next2, Ok("好".into())).unwrap();

    // work_comment by non-owner is allowed; work_read delivers full doc only to requester next turn.
    let doc_id_clone = doc_id.clone();
    let jobc = a.say("给同伴留言", "second").unwrap().unwrap();
    a.db
        .finish(
            &jobc,
            Ok(format!("已留言\nOA_MEMO {{\"op\":\"work_comment\",\"doc_id\":\"{doc_id_clone}\",\"text\":\"请注意核对数字\"}}\nOA_MEMO {{\"op\":\"work_read\",\"doc_id\":\"{doc_id_clone}\"}}\n")),
        )
        .unwrap();
    assert_eq!(memo_view(&a).docs[0].comment_count, 1);

    let read_job = a.say("再看", "second").unwrap().unwrap();
    assert!(
        read_job.memo.contains("先列提纲，再写初稿"),
        "work_read full text should appear: {}",
        read_job.memo
    );
    assert!(read_job.memo.contains("请注意核对数字"));
}

#[test]
fn cross_device_human_forwarding_remote_agent_memo_and_offline_guard() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    deliver(&mut a, &mut b);

    // Human edit on non-home B forwards to home A and converges.
    let initial_main = memo_view(&b).main_text.clone();
    let b_rev1 = memo_view(&b).main_rev;
    save_main(&mut b, "## 共同背景\n来自 B 设备用户确认的项目目标", b_rev1).unwrap();
    assert!(!memo_view(&b).pending_request.is_empty());
    assert_eq!(memo_view(&b).main_text, initial_main);
    deliver(&mut b, &mut a);
    assert!(memo_view(&a)
        .main_text
        .contains("来自 B 设备用户确认的项目目标"));
    deliver(&mut a, &mut b);
    assert_eq!(memo_view(&b).main_text, memo_view(&a).main_text);
    assert_eq!(memo_view(&b).board_rev, memo_view(&a).board_rev);
    assert!(memo_view(&b).pending_request.is_empty());

    // Remote agent on B emits memo write in its incoming reply, home A parses and syncs back.
    a.say("请处理一个子任务", "remote/agent-B").unwrap();
    deliver(&mut a, &mut b);
    let task = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(
        task.memo.contains("来自 B 设备用户确认的项目目标"),
        "executing replica should inject locally synced memo into session context: {}",
        task.memo
    );
    b.db
        .finish_incoming(&task, Some("已完成初步调研\nOA_MEMO {\"op\":\"work_open\",\"title\":\"B 的调研计划\",\"plan\":\"查资料并汇总三条要点\"}\n"))
        .unwrap();
    deliver(&mut b, &mut a);
    a.db.poll_groups(OWNER, &a.dir, true).unwrap();
    // Home resolves remote replies inside receive_chat; verify after polling message resolution.
    for _ in 0..4 {
        a.db.poll_groups(OWNER, &a.dir, true).unwrap();
    }
    let mv_a = memo_view(&a);
    assert!(
        mv_a.docs.iter().any(|d| d.title == "B 的调研计划"),
        "docs on A: {:?}",
        mv_a.docs.iter().map(|d| &d.title).collect::<Vec<_>>()
    );
    assert!(a
        .texts()
        .iter()
        .any(|t| t.contains("已完成初步调研") && !t.contains("OA_MEMO")));
    deliver(&mut a, &mut b);
    assert!(memo_view(&b).docs.iter().any(|d| d.title == "B 的调研计划"));

    // Offline home -> write is rejected with explicit error and nothing pending.
    b.dir.online.remove("A");
    let b_rev2 = memo_view(&b).main_rev;
    let res = save_main(&mut b, "离线修改不应提交", b_rev2);
    assert!(res.is_err());
    assert!(res.unwrap_err().contains("离线"));
    assert!(memo_view(&b).pending_request.is_empty());
}
