use super::*;

fn run(d: &mut Device) -> Option<ChatJob> {
    d.db.poll_goals(OWNER, &d.dir, true).unwrap()
}

fn next(a: &mut Device, b: &mut Device, c: &mut Device) {
    for _ in 0..10 {
        let batch = a.sent();
        if batch.is_empty() {
            return;
        }
        for msg in batch {
            let dest = if msg.peer == "B" { &mut *b } else { &mut *c };
            assert!(dest.accept("A", &msg));
        }
    }
    panic!("group outbox did not drain");
}

fn arranged(plan: &str) -> (Device, Device, Device) {
    let (mut a, mut b, mut c) = (Device::new("A"), Device::new("B"), Device::new("C"));
    a.create(&["writer", "remote/agent-B", "remote/agent-C"], 0)
        .unwrap();
    a.apply(goal_cmd()).unwrap();
    let job = run(&mut a).unwrap();
    a.db.finish(&job, Ok(plan.into())).unwrap();
    assert!(run(&mut a).is_none());
    next(&mut a, &mut b, &mut c);
    (a, b, c)
}

fn count(a: &Device) -> u32 {
    a.db.conn
        .query_row(
            "SELECT count(*) FROM chat_waiting WHERE owner=? AND thread=?",
            params![OWNER, THREAD],
            |r| r.get(0),
        )
        .unwrap()
}

fn adjust(goal: &ChatGoal, resume: bool) -> ConversationCommand {
    ConversationCommand {
        action: ConversationAction::AdjustGoal.into(),
        thread: THREAD.into(),
        goal_id: goal.id.clone(),
        adjustment: Some(GoalAdjustment {
            generation: goal.generation,
            resume,
            confirm_cost: resume,
            ..Default::default()
        }),
        ..Default::default()
    }
}

#[test]
fn two_remote_workers_overlap_and_reboot_keeps_both_original_reservations() {
    let (mut a, mut b, mut c) = arranged("1 | 0 | 搜集材料\n2 | 0 | 设计路线");
    assert_eq!(count(&a), 2);
    let before = a.view().goal.unwrap();
    let one = b.db.claim_incoming(OWNER).unwrap().unwrap();
    let two = c.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(one.text.contains("搜集材料") && two.text.contains("设计路线"));
    let temp = tempfile::tempdir().unwrap();
    let file = temp.path().join("reopened.db");
    a.db.conn
        .execute("VACUUM INTO ?1", [file.to_str().unwrap()])
        .unwrap();
    a.db = ConversationStore::open(&file).unwrap();
    assert!(run(&mut a).is_none());
    assert_eq!(count(&a), 2);
    assert_eq!(a.view().goal.unwrap(), before);
    c.db.finish_incoming(&two, Some("后发先至")).unwrap();
    deliver(&mut c, &mut a);
    assert!(run(&mut a).is_none());
    let partial = a.view().goal.unwrap();
    assert_ne!(partial.steps[2].result_seq, 0);
    assert_eq!(partial.steps[1].pending_seq, before.steps[1].pending_seq);
    assert_eq!(partial.current, 1);
    b.db.finish_incoming(&one, Some("先发后至")).unwrap();
    deliver(&mut b, &mut a);
    let last = run(&mut a).unwrap();
    assert!(last.text.contains("最终交付"));
    assert_eq!(
        last.history
            .iter()
            .map(|m| m.text.as_str())
            .skip(1)
            .collect::<Vec<_>>(),
        ["先发后至", "后发先至"]
    );
    a.db.finish(&last, Ok("完成".into())).unwrap();
    assert!(run(&mut a).is_none());
    assert_eq!(count(&a), 0);
    assert!(a.view().goal.unwrap().steps.iter().all(|s| s.attempts == 1));
    next(&mut a, &mut b, &mut c);
    assert_eq!(a.texts(), b.texts());
    assert_eq!(a.texts(), c.texts());
    assert!(b.db.claim_incoming(OWNER).unwrap().is_none());
    assert!(c.db.claim_incoming(OWNER).unwrap().is_none());
}

#[test]
fn a_dependency_waits_and_uses_the_delivered_result() {
    let (mut a, mut b, mut c) = arranged("1 | 0 | 调研\n2 | 1 | 审阅");
    assert_eq!(count(&a), 1);
    assert!(c.db.claim_incoming(OWNER).unwrap().is_none());
    let job = b.db.claim_incoming(OWNER).unwrap().unwrap();
    b.db.finish_incoming(&job, Some("材料已就绪")).unwrap();
    deliver(&mut b, &mut a);
    assert!(run(&mut a).is_none());
    next(&mut a, &mut b, &mut c);
    let audit = c.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(audit.history.iter().any(|m| m.text == "材料已就绪"));
    assert_eq!(count(&a), 1);
}

#[test]
fn each_step_keeps_its_contract_through_delivery_restart_and_confirmed_replanning() {
    let (mut a, mut b, mut c) = (Device::new("A"), Device::new("B"), Device::new("C"));
    a.create(&["writer", "remote/agent-B", "remote/agent-C"], 0)
        .unwrap();
    a.say("PRE_GOAL_MARKER", "").unwrap();
    a.apply(goal_cmd()).unwrap();
    let initial = a.view().goal.unwrap();
    assert!(initial.steps.iter().all(|s| s
        .contract
        .as_ref()
        .is_some_and(onagents_scheduler::goals::valid_contract)));
    a.db.conn
        .execute(
            "INSERT INTO goal_material(owner,thread,goal_id,body) VALUES(?,?,?,?)",
            params![OWNER, THREAD, initial.id, "APPROVED_MARKER"],
        )
        .unwrap();
    let planner = run(&mut a).unwrap();
    assert!(planner.history.iter().any(|m| m.text == "APPROVED_MARKER"));
    a.db.finish(&planner, Ok("1 | 0 | 列事实 | 前置产物 | 列出两个例子\n2 | 1 | 写摘要 | 群内上下文 | 一句话写明结论".into())).unwrap();
    run(&mut a);
    next(&mut a, &mut b, &mut c);
    let home = a.view().goal.unwrap();
    let guest = b.view().goal.unwrap();
    assert_eq!(home.steps[1].contract, guest.steps[1].contract);
    assert_eq!(guest.steps[1].member_id, "writer");
    assert_eq!(guest.steps[1].assignment, "列事实");
    let first = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(first.text.contains("本步完成条件：列出两个例子"));
    assert!(!first.history.iter().any(|m| m.text.contains("_MARKER")));
    b.db.finish_incoming(&first, Some("两项事实")).unwrap();
    deliver(&mut b, &mut a);
    run(&mut a);
    next(&mut a, &mut b, &mut c);
    let second = c.db.claim_incoming(OWNER).unwrap().unwrap();
    for expected in ["PRE_GOAL_MARKER", "APPROVED_MARKER", "两项事实"] {
        assert!(
            second.history.iter().any(|m| m.text == expected),
            "{expected}"
        );
    }
    a.apply(adjust(&a.view().goal.unwrap(), false)).unwrap();
    let paused = a.view().goal.unwrap();
    let temp = tempfile::tempdir().unwrap();
    let file = temp.path().join("plan.sqlite");
    a.db.conn
        .execute("VACUUM INTO ?1", [file.to_str().unwrap()])
        .unwrap();
    a.db = ConversationStore::open(&file).unwrap();
    assert_eq!(a.view().goal.as_ref(), Some(&paused));

    let mut edit = adjust(&paused, true);
    let change = edit.adjustment.as_mut().unwrap();
    change.step = 3;
    change.target = "writer".into();
    change.assignment = "给出摘要和日期".into();
    change.contract = Some(GoalStepContract {
        dependencies_only: true,
        completion: "含日期和结果各一项".into(),
    });
    change.confirm_cost = false;
    assert!(a.apply(edit.clone()).is_err());
    assert!(run(&mut a).is_none());
    assert_eq!(a.view().goal.as_ref(), Some(&paused));
    edit.adjustment.as_mut().unwrap().confirm_cost = true;
    let mut invalid = edit.clone();
    invalid
        .adjustment
        .as_mut()
        .unwrap()
        .contract
        .as_mut()
        .unwrap()
        .completion = "字".repeat(97);
    assert!(a.apply(invalid).is_err());
    assert_eq!(a.view().goal.as_ref(), Some(&paused));
    a.apply(edit.clone()).unwrap();
    assert!(a.apply(edit).is_err());
    let changed = run(&mut a).unwrap();
    assert!(changed.text.contains("本步完成条件：含日期和结果各一项"));
    assert!(changed.history.iter().any(|m| m.text == "两项事实"));
    assert!(changed.history.iter().all(|m| !m.text.contains("_MARKER")));
    a.db.finish(&changed, Ok("12 月 31 日交付两项事实".into()))
        .unwrap();
    let last = run(&mut a).unwrap();
    assert!(last.history.iter().any(|m| m.text.contains("12 月 31 日")));
    a.db.finish(&last, Ok("汇总完成".into())).unwrap();
    run(&mut a);
    next(&mut a, &mut b, &mut c);
    let final_goal = b.view().goal.unwrap();
    assert_eq!(final_goal.state(), GoalState::GoalSucceeded);
    assert_eq!(final_goal.steps[1].attempts, 1);
    assert_eq!(final_goal.steps[2].attempts, 2);
    assert_eq!(
        final_goal.steps[2].contract.as_ref().unwrap().completion,
        "含日期和结果各一项"
    );
}

#[test]
fn pausing_cancels_the_other_host_and_reassigns_only_the_unfinished_step() {
    let (mut a, mut b, mut c) = arranged("1 | 0 | 搜集\n2 | 0 | 设计");
    let early = a.view().goal.unwrap();
    let late = b.db.claim_incoming(OWNER).unwrap().unwrap();
    let peer = c.db.claim_incoming(OWNER).unwrap().unwrap();
    c.db.finish_incoming(&peer, Some("仅做一次的工作")).unwrap();
    deliver(&mut c, &mut a);
    // A posted result received just before pause is not an unfinished slot.
    assert!(a.apply(adjust(&early, false)).is_err());
    assert!(run(&mut a).is_none());
    assert!(a.apply(adjust(&early, false)).is_err());
    let frozen = adjust(&a.view().goal.unwrap(), false);
    a.apply(frozen.clone()).unwrap();
    assert!(a.apply(frozen).is_err());
    let paused = a.view().goal.unwrap();
    assert!(paused.paused);
    assert!(paused.steps.iter().all(|s| s.pending_seq == 0));
    assert_ne!(paused.steps[2].result_seq, 0);
    assert_eq!(count(&a), 0);
    assert!(run(&mut a).is_none());
    let mut change = adjust(&paused, true);
    change.adjustment.as_mut().unwrap().confirm_cost = false;
    assert!(a.apply(change.clone()).is_err());
    let params = change.adjustment.as_mut().unwrap();
    params.confirm_cost = true;
    params.step = 2;
    params.target = "writer".into();
    params.assignment = "接手搜集".into();
    a.apply(change.clone()).unwrap();
    assert!(a.apply(change).is_err());
    let now = run(&mut a).unwrap();
    assert!(now.text.contains("接手搜集"));
    b.db.finish_incoming(&late, Some("迟到的回答")).unwrap();
    deliver(&mut b, &mut a);
    assert!(!a.texts().iter().any(|s| s == "迟到的回答"));
    a.db.finish(&now, Ok("新的搜集结果".into())).unwrap();
    let last = run(&mut a).unwrap();
    assert!(last.history.iter().any(|m| m.text == "仅做一次的工作"));
    assert!(last.history.iter().any(|m| m.text == "新的搜集结果"));
    assert!(!last.history.iter().any(|m| m.text == "迟到的回答"));
    a.db.finish(&last, Ok("最终".into())).unwrap();
    run(&mut a);
    let finished = a.view().goal.unwrap();
    assert_eq!(finished.state(), GoalState::GoalSucceeded);
    assert_eq!(finished.steps[1].attempts, 2);
    assert_eq!(finished.steps[2].attempts, 1);
    assert_eq!(finished.resumes, 1);
}

#[test]
fn timeout_is_terminal_until_reassigned_and_an_old_stop_cannot_cancel_the_retry() {
    let (mut a, mut b, mut c) = arranged("1 | 0 | 工作一\n2 | 0 | 工作二");
    let early = a.view().goal.unwrap();
    let retired = b.db.claim_incoming(OWNER).unwrap().unwrap();
    let timely = c.db.claim_incoming(OWNER).unwrap().unwrap();
    c.db.finish_incoming(&timely, Some("保留成果")).unwrap();
    deliver(&mut c, &mut a);
    a.db.deliveries(OWNER, now() + 301).unwrap();
    assert!(run(&mut a).is_none());
    let failed = a.view().goal.unwrap();
    assert_eq!(failed.state(), GoalState::GoalFailed);
    assert_eq!(failed.steps[1].result_seq, 0);
    assert_ne!(failed.steps[2].result_seq, 0);
    assert_eq!(count(&a), 0);
    assert!(run(&mut a).is_none());
    a.dir.online.remove("B");
    a.dir.members.remove("remote/agent-B");
    let mut resume = adjust(&failed, true);
    resume.adjustment.as_mut().unwrap().step = 2;
    resume.adjustment.as_mut().unwrap().target = "remote/agent-B".into();
    assert!(a.apply(resume.clone()).is_err());
    resume.adjustment.as_mut().unwrap().target = "writer".into();
    a.apply(resume).unwrap();
    let job = run(&mut a).unwrap();
    let mut stop = ConversationCommand {
        action: ConversationAction::StopGoal.into(),
        goal_id: early.id,
        thread: THREAD.into(),
        goal_version: early.generation,
        ..Default::default()
    };
    assert!(a.apply(stop.clone()).is_err());
    stop.goal_version = 0;
    assert!(a.apply(stop).is_err());
    b.db.finish_incoming(&retired, Some("超时后的旧成果"))
        .unwrap();
    deliver(&mut b, &mut a);
    assert!(!a.texts().iter().any(|t| t.contains("超时后的旧成果")));
    a.db.finish(&job, Ok("完成重派".into())).unwrap();
    let last = run(&mut a).unwrap();
    assert!(last.history.iter().any(|m| m.text == "保留成果"));
    assert!(last.history.iter().any(|m| m.text == "完成重派"));
    a.db.finish(&last, Ok("交付".into())).unwrap();
    run(&mut a);
    let done = a.view().goal.unwrap();
    assert_eq!(done.state(), GoalState::GoalSucceeded);
    assert_eq!(done.steps[1].attempts, 2);
    assert_eq!(done.steps[2].attempts, 1);
    let trace = &done.steps[1].dispatches;
    assert_eq!(trace.len(), 2);
    assert_eq!(trace[0].member_id, "remote/agent-B");
    assert_eq!(trace[0].state(), DispatchState::DispatchTimeout);
    assert_eq!(trace[1].member_id, "writer");
    assert_eq!(trace[1].state(), DispatchState::DispatchReturned);
    assert!(trace
        .iter()
        .all(|d| d.finished >= d.started && d.started > 0));
}

#[test]
fn consultation_is_opt_in_public_bounded_and_correlated() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.db.conn.execute("INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,'agent/writer',0,'绝不能转发的私聊')",[OWNER]).unwrap();
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    let mut goal = goal_cmd();
    goal.allow_consult = true;
    a.apply(goal).unwrap();
    let plan = run(&mut a).unwrap();
    a.db.finish(&plan, Ok("1 | 0 | 问卷".into())).unwrap();
    run(&mut a);
    deliver(&mut a, &mut b);
    let assignment = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(assignment.text.contains("求助"));
    b.db.finish_incoming(&assignment, Some("求助 | 0 | 目标人群是谁？"))
        .unwrap();
    deliver(&mut b, &mut a);
    let question = run(&mut a).unwrap();
    assert!(question.text.contains("目标人群是谁？"));
    assert!(question.history.is_empty());
    a.db.finish(&question, Ok("在校学生".into())).unwrap();
    run(&mut a);
    deliver(&mut a, &mut b);
    let continuing = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(continuing.text.contains("不再转问"));
    assert!(continuing.history.iter().any(|m| m.text == "在校学生"));
    assert!(continuing
        .history
        .iter()
        .all(|m| !m.text.contains("绝不能转发")));
    b.db.finish_incoming(&continuing, Some("求助 | 0 | 不该再问"))
        .unwrap();
    deliver(&mut b, &mut a);
    let last = run(&mut a).unwrap();
    assert!(last.text.contains("最终交付"));
    a.db.finish(&last, Ok("学生问卷".into())).unwrap();
    run(&mut a);
    let goal = a.view().goal.unwrap();
    let help = goal.consultation.unwrap();
    assert_eq!(help.helper_id, "writer");
    assert_eq!(help.asker, 1);
    assert!(help.answer_seq > help.question_seq);
    assert_eq!(goal.steps[1].attempts, 3);
    assert_eq!(goal.steps.iter().map(|s| s.attempts).sum::<u32>(), 5);
    deliver(&mut a, &mut b);
    assert_eq!(
        b.view().goal.unwrap().consultation.unwrap().helper_id,
        "remote/agent-A"
    );
}

#[test]
fn legacy_pending_table_migrates_exactly_once_with_no_lost_envelopes() {
    let conn = Connection::open_in_memory().unwrap();
    conn.execute_batch("CREATE TABLE chat_waiting(owner TEXT NOT NULL,request TEXT NOT NULL,peer TEXT NOT NULL,
       agent TEXT NOT NULL,thread TEXT NOT NULL,seq INTEGER UNIQUE NOT NULL,expires INTEGER NOT NULL,
       PRIMARY KEY(owner,request),UNIQUE(owner,thread));
       INSERT INTO chat_waiting VALUES('user','one','B','a','group/team',1,12345);").unwrap();
    remote::initialize(&conn).unwrap();
    remote::initialize(&conn).unwrap();
    assert_eq!(
        conn.query_row(
            "SELECT expires FROM chat_waiting WHERE request='one' AND seq=1",
            [],
            |r| r.get::<_, u32>(0)
        )
        .unwrap(),
        12345
    );
    conn.execute(
        "INSERT INTO chat_waiting VALUES('user','two','C','b','group/team',2,12345)",
        [],
    )
    .unwrap();
    assert!(conn
        .execute(
            "INSERT INTO chat_waiting VALUES('user','three','B','b','group/team',3,12345)",
            []
        )
        .is_err());
}

#[test]
fn budgeted_dispatch_pauses_on_memory_model_drift_calls_and_timeout() {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.dir
        .model_bindings
        .insert("writer".into(), "original".into());
    a.dir.memory_waiting.insert("writer".into());
    let mut cmd = goal_cmd();
    cmd.execution_limits = Some(InferenceRunLimits {
        calls: 1,
        seconds: 30,
        ..Default::default()
    });
    a.apply(cmd).unwrap();
    assert!(run(&mut a).is_none());
    assert_eq!(a.db.group_inference_queue(OWNER).unwrap().len(), 1);
    assert_eq!(a.view().goal.unwrap().steps[0].attempts, 0);
    a.dir.memory_waiting.clear();
    a.dir
        .model_bindings
        .insert("writer".into(), "changed".into());
    assert!(run(&mut a).is_none());
    let paused = a.view().goal.unwrap();
    assert!(paused.paused && paused.error.contains("接收方"));
    let mut resume = adjust(&paused, true);
    let ch = resume.adjustment.as_mut().unwrap();
    ch.confirm_limits = true;
    ch.execution_limits = paused.execution_limits;
    a.apply(resume).unwrap();
    let job = run(&mut a).unwrap();
    a.db.finish(&job, Ok("1 | 0 | 调研".into())).unwrap();
    assert!(run(&mut a).is_none());
    let paused = a.view().goal.unwrap();
    assert!(paused.paused && paused.error.contains("次数上限") && paused.steps[1].attempts == 0);
    assert!(a.apply(adjust(&paused, true)).is_err());
    let mut resume = adjust(&paused, true);
    let ch = resume.adjustment.as_mut().unwrap();
    ch.confirm_limits = true;
    ch.execution_limits = Some(InferenceRunLimits {
        calls: 4,
        seconds: 30,
        ..Default::default()
    });
    a.apply(resume).unwrap();
    let mut g = a.view().goal.unwrap();
    g.deadline = now();
    a.db.conn
        .execute(
            "UPDATE chat_goals SET goal=? WHERE owner=? AND thread=?",
            params![g.encode_to_vec(), OWNER, THREAD],
        )
        .unwrap();
    assert!(run(&mut a).is_none());
    let timed = a.view().goal.unwrap();
    assert!(timed.paused && timed.error.contains("执行时间上限"));
}

#[test]
fn two_urgent_grants_yield_to_the_oldest_normal_goal_and_the_queue_is_bounded() {
    let mut a = Device::new("A");
    for i in 0..17 {
        let id = format!("room{i}");
        let thread = format!("group/{id}");
        a.apply(ConversationCommand {
            action: ConversationAction::SaveGroup.into(),
            thread: thread.clone(),
            group: Some(ChatGroup {
                id,
                name: "组".into(),
                lead: "writer".into(),
                agent_ids: vec!["writer".into(), "remote/agent-B".into()],
                ..Default::default()
            }),
            ..Default::default()
        })
        .unwrap();
        let mut cmd = goal_cmd();
        cmd.thread = thread;
        cmd.execution_limits = Some(InferenceRunLimits {
            urgent: i > 0,
            calls: 4,
            seconds: 300,
            ..Default::default()
        });
        assert_eq!(a.apply(cmd).is_ok(), i < 16);
    }
    let mut order = vec![];
    for _ in 0..3 {
        let job = run(&mut a).unwrap();
        order.push(job.thread.clone());
        a.db.finish(&job, Ok("1 | 0 | 调研".into())).unwrap();
    }
    assert_eq!(order, ["group/room1", "group/room2", "group/room0"]);
}
