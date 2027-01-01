use super::*;
use crate::DispatchItem;
use std::path::Path;

const OWNER: &str = "account";
const THREAD: &str = "group/project";

struct Device {
    db: ConversationStore,
    dir: GroupDirectory,
    index: u32,
}

impl Device {
    fn new(local: &str) -> Self {
        let mut this = Self {
            db: ConversationStore::open(Path::new(":memory:")).unwrap(),
            dir: GroupDirectory {
                local: local.into(),
                ..Default::default()
            },
            index: 0,
        };
        for name in ["A", "B", "C"] {
            let id = format!("agent-{name}");
            let label = if name == local {
                "writer".to_owned()
            } else {
                this.dir.online.insert(name.into());
                this.dir.devices.insert(name.into());
                format!("remote/{id}")
            };
            this.dir.members.insert(
                label,
                AccountAgent {
                    id,
                    device_id: name.into(),
                    name: "同名编辑".into(),
                    avatar: 1,
                },
            );
        }
        this.apply(ConversationCommand {
            action: ConversationAction::SaveAgent as i32,
            thread: "agent/writer".into(),
            agent: Some(ChatAgent {
                id: "writer".into(),
                role: "编辑".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: "同名编辑".into(),
                    instructions: "仅本机".into(),
                    avatar: 1,
                }),
                ..Default::default()
            }),
            ..Default::default()
        })
        .unwrap();
        this
    }

    fn apply(&mut self, mut cmd: ConversationCommand) -> Result<Option<ChatJob>, String> {
        cmd.owner = OWNER.into();
        self.index += 1;
        self.db.apply_with_directory(
            &cmd,
            &format!("cmd-{}-{}", self.dir.local, self.index),
            &[self.index as u8; 32],
            true,
            &self.dir,
        )
    }

    fn create(&mut self, ids: &[&str], revision: u32) -> Result<Option<ChatJob>, String> {
        self.apply(ConversationCommand {
            action: ConversationAction::SaveGroup as i32,
            thread: THREAD.into(),
            group: Some(ChatGroup {
                id: "project".into(),
                name: "研究小组".into(),
                lead: ids[0].into(),
                revision,
                agent_ids: ids.iter().map(|s| s.to_string()).collect(),
                ..Default::default()
            }),
            ..Default::default()
        })
    }

    fn say(&mut self, text: &str, target: &str) -> Result<Option<ChatJob>, String> {
        self.apply(ConversationCommand {
            action: ConversationAction::SendChat as i32,
            thread: THREAD.into(),
            text: text.into(),
            target: target.into(),
            ..Default::default()
        })
    }
    fn poll(&mut self) -> Option<ChatJob> {
        self.db.poll_groups(OWNER, &self.dir, true).unwrap()
    }
    fn sent(&mut self) -> Vec<DispatchItem> {
        self.poll();
        let items = self.db.deliveries(OWNER, now()).unwrap();
        for item in &items {
            self.db.acknowledge_delivery(OWNER, &item.id).unwrap();
        }
        items
    }
    fn accept(&mut self, from: &str, item: &DispatchItem) -> bool {
        assert_eq!(item.peer, self.dir.local);
        if item.kind == GROUP_KIND {
            self.db
                .receive_group(OWNER, &self.dir, from, &item.body)
                .unwrap()
        } else {
            self.db
                .receive_chat(OWNER, &self.dir.local, from, &item.body, |id| {
                    self.dir.accepts(id)
                })
                .unwrap()
        }
    }
    fn view(&self) -> ConversationView {
        self.db.view(OWNER, THREAD, 0).unwrap()
    }
    fn texts(&self) -> Vec<String> {
        self.view().messages.into_iter().map(|m| m.text).collect()
    }
}

#[test]
fn withdrawn_invitation_is_acknowledged_without_creating_a_transcript_or_replaying_it() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    let profile = b.dir.members.remove("writer").unwrap();
    let ids = ["writer", "remote/agent-B"];
    a.create(&ids, 0).unwrap();
    a.say("邀请被拒绝", "").unwrap();
    let delayed = a.sent();
    assert_eq!(delayed.len(), 2);
    for msg in delayed.iter().rev() {
        assert!(b.accept("A", msg));
    }
    assert!(b.db.view(OWNER, "", 0).unwrap().groups.is_empty());
    for ack in b.sent() {
        assert!(a.accept("B", &ack));
    }
    b.dir.members.insert("writer".into(), profile);
    for msg in &delayed {
        assert!(b.accept("A", msg));
    }
    a.say("尚未重新邀请", "").unwrap();
    for msg in a.sent() {
        assert!(b.accept("A", &msg));
    }
    assert!(b.db.view(OWNER, "", 0).unwrap().groups.is_empty());
    a.create(&ids, 1).unwrap();
    a.say("重新邀请后", "").unwrap();
    for msg in a.sent() {
        assert!(b.accept("A", &msg));
    }
    assert_eq!(b.texts(), ["重新邀请后"]);
    b.dir.members.remove("writer");
    a.create(&ids, 2).unwrap();
    a.say("已再次关闭", "").unwrap();
    for msg in a.sent() {
        assert!(b.accept("A", &msg));
    }
    assert!(b.view().groups[0].archived);
    assert_eq!(b.texts(), ["重新邀请后"]);
}

#[test]
fn local_visibility_blocks_existing_shared_mentions_and_goals_but_keeps_local_use() {
    let mut a = Device::new("A");
    let ids = ["writer", "remote/agent-B"];
    a.create(&ids, 0).unwrap();
    let mut writer = a.view().agents[0].clone();
    writer.hidden_from_account = Some(true);
    a.apply(ConversationCommand {
        thread: "agent/writer".into(),
        action: ConversationAction::SaveAgent as i32,
        agent: Some(writer),
        ..Default::default()
    })
    .unwrap();
    // Even a cached directory that still contains this profile cannot override the local setting.
    assert!(a.create(&ids, 1).is_err());
    assert!(a.say("请答复", "writer").is_err());
    assert!(a
        .apply(ConversationCommand {
            thread: THREAD.into(),
            action: ConversationAction::StartGoal as i32,
            text: "协作目标".into(),
            ..Default::default()
        })
        .is_err());
    assert!(a
        .apply(ConversationCommand {
            thread: "agent/writer".into(),
            action: ConversationAction::SendChat as i32,
            text: "本机私聊".into(),
            ..Default::default()
        })
        .unwrap()
        .is_some());
}

#[test]
fn replayed_reordered_and_offline_deliveries_materialize_one_ordered_group_on_each_host() {
    let (mut a, mut b, mut c) = (Device::new("A"), Device::new("B"), Device::new("C"));
    a.dir.online.remove("C");
    a.create(&["writer", "remote/agent-B", "remote/agent-C"], 0)
        .unwrap();
    a.say("一", "").unwrap();
    a.say("二", "").unwrap();
    let to_b = a.sent();
    assert_eq!(to_b.len(), 3);
    for item in to_b.iter().rev().chain(to_b.iter()) {
        assert!(b.accept("A", item));
    }
    assert_eq!(b.texts(), ["一", "二"]);
    assert_eq!(
        b.view().groups[0].agent_ids,
        ["remote/agent-A", "writer", "remote/agent-C"]
    );
    assert!(b.create(&["writer"], 1).is_err());
    for ack in b.sent() {
        assert!(a.accept("B", &ack));
    }
    a.dir.online.insert("C".into());
    let to_c = a.sent();
    assert_eq!(to_c.len(), 3);
    for item in &to_c {
        assert!(c.accept("A", item));
    }
    assert_eq!(c.texts(), b.texts());
    let _lost_ack = c.sent();
    a.db.conn
        .execute("UPDATE group_delivery SET retry=0", [])
        .unwrap();
    let resent = a.sent();
    assert_eq!(resent.len(), 3);
    for item in resent {
        assert!(c.accept("A", &item));
    }
    assert_eq!(c.texts(), ["一", "二"]);
    for ack in c.sent() {
        a.accept("C", &ack);
    }
    assert_eq!(
        a.db.conn
            .query_row("SELECT count(*) FROM group_delivery", [], |r| r
                .get::<_, u32>(0))
            .unwrap(),
        0
    );
}

#[test]
fn sharing_excludes_previous_transcript_and_does_not_merge_private_and_group_model_history() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer"], 0).unwrap();
    a.say("分享前的内容", "").unwrap();
    a.create(&["writer", "remote/agent-B"], 1).unwrap();
    a.say("共同资料", "").unwrap();
    a.say("请审核", "remote/agent-B").unwrap();
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    let job = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert_eq!(job.group.as_deref(), Some("project"));
    assert_eq!(job.history.len(), 1);
    assert_eq!(job.history[0].text, "共同资料");
    assert_eq!(b.texts(), ["共同资料", "请审核"]);
    b.db.finish_incoming(&job, Some("审核完成")).unwrap();
    for item in b.sent() {
        assert!(a.accept("B", &item));
    }
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    assert_eq!(b.texts(), ["共同资料", "请审核", "审核完成"]);
    let p = a.dir.members.get("remote/agent-B").unwrap();
    let cmd = ConversationCommand {
        owner: OWNER.into(),
        thread: "remote/agent-B".into(),
        text: "私聊".into(),
        action: ConversationAction::SendChat as i32,
        ..Default::default()
    };
    a.db.send_remote(&cmd, "dm", &[9; 32], p).unwrap();
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    assert!(b
        .db
        .claim_incoming(OWNER)
        .unwrap()
        .unwrap()
        .history
        .is_empty());
}

#[test]
fn guest_post_is_accepted_once_and_never_overwrites_home_draft_or_selection() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    a.apply(ConversationCommand {
        action: ConversationAction::SaveDraft as i32,
        thread: THREAD.into(),
        text: "尚未发送".into(),
        ..Default::default()
    })
    .unwrap();
    a.apply(ConversationCommand {
        thread: "agent/writer".into(),
        ..Default::default()
    })
    .unwrap();
    b.say("来自 B", "remote/agent-A").unwrap();
    assert_eq!(b.view().messages[0].state(), ChatState::Publishing);
    for item in b.sent() {
        assert!(a.accept("B", &item));
        assert!(a.accept("B", &item));
    }
    let job = a.poll().unwrap();
    assert_eq!(job.text, "来自 B");
    a.db.finish(&job, Ok("来自 A".into())).unwrap();
    assert!(a.poll().is_none());
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    assert_eq!(a.texts(), b.texts());
    assert_eq!(a.view().last_thread, "agent/writer");
    assert_eq!(a.view().draft, "尚未发送");
    assert_eq!(b.texts(), ["来自 B", "来自 A"]);
    assert_eq!(b.view().messages[1].author, "remote/agent-A");
}

#[test]
fn private_model_hints_are_not_published_to_group_participants() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    let job = a.say("问题", "writer").unwrap().unwrap();
    a.db.finish(&job, Err(onagents_core::model_hint::RATE_LIMIT.into()))
        .unwrap();
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    assert_eq!(a.texts(), b.texts());
    assert_eq!(b.view().messages[1].state(), ChatState::ReplyFailed);
    assert!(!b.texts()[1].contains("429"));
}

#[test]
fn removal_is_read_only_and_cannot_be_bypassed_by_a_late_post() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.say("之前", "").unwrap();
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    b.say("晚到", "").unwrap();
    let delayed = b.sent();
    a.create(&["writer"], 1).unwrap();
    a.say("之后", "").unwrap();
    for item in delayed {
        assert!(a.accept("B", &item));
    }
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    assert!(b.view().groups[0].archived);
    assert_eq!(a.texts(), ["之前", "之后"]);
    assert!(b.say("退出后", "").is_err());
    assert_eq!(b.view().messages[1].state(), ChatState::ReplyFailed);
    assert!(!b.texts().iter().any(|s| s.contains("之后")));
    assert!(a.create(&["remote/nonexistent"], 2).is_err());
}

fn goal_cmd() -> ConversationCommand {
    ConversationCommand {
        thread: THREAD.into(),
        action: ConversationAction::StartGoal as i32,
        text: "制定展览方案".into(),
        ..Default::default()
    }
}

#[test]
fn local_single_member_delivers_revises_accepts_and_retains_history() {
    let mut a = Device::new("A");
    a.create(&["writer"], 0).unwrap();
    assert!(a
        .apply(ConversationCommand {
            allow_consult: true,
            ..goal_cmd()
        })
        .is_err());
    assert!(a.texts().is_empty());
    a.apply(goal_cmd()).unwrap();
    let goal = a.view().goal.unwrap();
    assert_eq!(goal.steps.len(), 1);
    assert_eq!(goal.steps[0].role(), GoalRole::GoalSynthesize);
    assert_eq!(goal.steps[0].member_id, "writer");
    assert!(!goal.allow_consult);
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(first.text.contains("制定展览方案"));
    assert!(a.apply(goal_cmd()).is_err());
    a.db.finish(&first, Ok("首稿".into())).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    let delivered = a.view().goal.unwrap();
    assert_eq!(delivered.state(), GoalState::GoalSucceeded);
    assert_eq!(delivered.editions[0].body, "首稿");
    a.apply(decision(&delivered, Some("精简"))).unwrap();
    let revise = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(revise.text.contains("精简"));
    assert_eq!(revise.history.len(), 1);
    assert_eq!(revise.history[0].text, "首稿");
    a.db.finish(&revise, Ok("终稿".into())).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    let revised = a.view().goal.unwrap();
    assert_eq!(revised.editions.len(), 2);
    assert_eq!(revised.editions[1].body, "终稿");
    assert!(a.apply(decision(&delivered, None)).is_err());
    a.apply(decision(&revised, None)).unwrap();
    a.apply(goal_cmd()).unwrap();
    let saved =
        a.db.view_for(&ConversationCommand {
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: goal.id.clone(),
            visible_through: Some(0),
            ..Default::default()
        })
        .unwrap()
        .goal
        .unwrap();
    assert!(saved.accepted);
    assert_eq!(saved.editions, revised.editions);
    assert_ne!(a.view().goal.unwrap().id, goal.id);
    assert!(a.db.deliveries(OWNER, now()).unwrap().is_empty());
}

#[test]
fn single_member_goals_cannot_run_on_shared_groups() {
    let mut a = Device::new("A");
    a.create(&["remote/agent-B"], 0).unwrap();
    assert!(a.apply(goal_cmd()).is_err());
    a.create(&["writer"], 1).unwrap();
    assert!(!a.view().groups[0].home_device_id.is_empty());
    assert!(a.apply(goal_cmd()).is_err());
}

#[test]
fn a_goal_hands_off_only_finished_answers_and_a_stale_stop_never_cancels_a_new_turn() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.apply(goal_cmd()).unwrap();
    let id = a.view().goal.unwrap().id;
    assert!(a.say("another", "").is_err());
    assert!(a.create(&["writer"], 1).is_err());
    let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(job.text.contains("制定展览方案"));
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    a.db.finish(&job, Ok("1 | 收集三个案例".into())).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    assert_eq!(a.view().goal.unwrap().current, 1);
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    let task = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert!(task.text.contains("收集三个案例"));
    assert!(task.text.contains("制定展览方案"));
    assert_eq!(task.history.len(), 1);
    assert_eq!(task.history[0].text, "1 | 收集三个案例");
    b.db.finish_incoming(&task, Some("案例甲乙丙")).unwrap();
    for item in b.sent() {
        assert!(a.accept("B", &item));
    }
    let last = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(!last.text.contains("案例甲乙丙"));
    assert_eq!(
        last.history
            .iter()
            .filter(|m| m.text == "案例甲乙丙")
            .count(),
        1
    );
    a.db.finish(&last, Ok("最终方案".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    assert_eq!(a.view().goal.unwrap().state(), GoalState::GoalSucceeded);
    assert_eq!(
        a.texts(),
        [
            "协作目标 · 制定展览方案",
            "1 | 收集三个案例",
            "案例甲乙丙",
            "最终方案"
        ]
    );
    a.apply(goal_cmd()).unwrap();
    let active = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    let mut stop = ConversationCommand {
        thread: THREAD.into(),
        action: ConversationAction::StopGoal as i32,
        goal_id: id,
        ..Default::default()
    };
    assert!(a.apply(stop.clone()).is_err());
    stop.goal_id = a.view().goal.unwrap().id;
    a.apply(stop).unwrap();
    assert!(a.db.chat_cancelled(&active).unwrap());
    assert!(a.db.finish(&active, Ok("late".into())).is_err());
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    assert_eq!(a.view().goal.unwrap().state(), GoalState::GoalStopped);
}

#[test]
fn goal_requires_an_existing_member_but_allows_an_offline_peer_to_wait() {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.dir.online.clear();
    let member = a.dir.members.remove("remote/agent-B").unwrap();
    assert!(a.apply(goal_cmd()).is_err());
    assert!(a.texts().is_empty());
    a.dir.members.insert("remote/agent-B".into(), member);
    a.apply(goal_cmd()).unwrap();
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    a.db.finish(&first, Err("provider detail".to_owned()))
        .unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    let goal = a.view().goal.unwrap();
    assert_eq!(goal.state(), GoalState::GoalFailed);
    assert!(!goal.error.contains("provider detail"));
    assert_eq!(a.texts().len(), 2);
}

#[test]
fn account_change_stops_reserved_and_dispatched_steps_without_touching_other_owners() {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.apply(goal_cmd()).unwrap();
    a.db.stop_account_goals("some-other-owner").unwrap();
    assert_eq!(a.view().goal.unwrap().state(), GoalState::GoalActive);
    a.db.stop_account_goals(OWNER).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    assert_eq!(a.view().goal.unwrap().state(), GoalState::GoalStopped);

    a.apply(goal_cmd()).unwrap();
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    a.db.finish(&first, Ok("1 | 开始准备".into())).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    assert_ne!(a.view().pending, 0);
    a.db.stop_account_goals(OWNER).unwrap();
    a.db.stop_account_goals(OWNER).unwrap();
    assert_eq!(a.view().pending, 0);
    assert_eq!(a.view().goal.unwrap().state(), GoalState::GoalStopped);
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
}

#[test]
fn goal_deadline_interrupts_a_busy_local_worker_and_ignores_its_late_answer() {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.apply(goal_cmd()).unwrap();
    let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    let mut goal = a.view().goal.unwrap();
    goal.deadline = now();
    a.db.conn
        .execute(
            "UPDATE chat_goals SET goal=? WHERE owner=? AND thread=?",
            params![goal.encode_to_vec(), OWNER, THREAD],
        )
        .unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, false).unwrap().is_none());
    assert!(a.db.chat_cancelled(&job).unwrap());
    assert!(a.db.finish(&job, Ok("deadline passed".into())).is_err());
    let outcome = a.view().goal.unwrap();
    assert_eq!(outcome.state(), GoalState::GoalFailed);
    assert!(outcome.error.contains("20 分钟"));
    assert_eq!(outcome.current, 0);
    assert_eq!(a.view().pending, 0);
}

#[test]
fn remote_goal_keeps_a_valid_context_after_many_short_group_posts() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    a.create(&["remote/agent-B", "writer"], 0).unwrap();
    for n in 0..28 {
        a.say(&format!("第{n}条"), "").unwrap();
    }
    a.apply(goal_cmd()).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    for item in a.sent() {
        assert!(b.accept("A", &item));
    }
    let task = b.db.claim_incoming(OWNER).unwrap().unwrap();
    assert_eq!(task.history.len(), 15);
    assert!(task.text.contains("制定展览方案"));
    assert!(task.history.iter().any(|m| m.text == "第27条"));
    assert!(task.history.iter().all(|m| m.text != "第0条"));
}

#[cfg(any(
    target_os = "macos",
    all(target_os = "linux", not(target_env = "ohos"))
))]
mod reviewed {
    use super::*;
    use onagents_scheduler::brief::Selection;
    use onagents_tools::linux::LinuxFiles;
    use std::fs;

    fn request(path: &str) -> ConversationCommand {
        ConversationCommand {
            action: ConversationAction::PrepareGoal as i32,
            owner: OWNER.into(),
            thread: THREAD.into(),
            text: "核实一份资料".into(),
            goal_options: Some(GoalOptions {
                paths: vec![path.into()],
                ..Default::default()
            }),
            ..Default::default()
        }
    }

    fn prepare(a: &mut Device, path: &str, id: &str) -> ConversationCommand {
        let cmd = request(path);
        a.db.prepare_goal(&cmd, id, &[11; 32], &a.dir, |paths| {
            Selection::inspect(&LinuxFiles, paths)
        })
        .unwrap();
        let review = a.view().review.unwrap();
        assert_eq!(review.sources[0].path, path);
        ConversationCommand {
            action: ConversationAction::ApproveGoal as i32,
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: review.id,
            allow_files: true,
            ..Default::default()
        }
    }

    #[test]
    fn local_single_member_requires_explicit_material_review_and_no_designer() {
        let mut a = Device::new("A");
        a.create(&["writer"], 0).unwrap();
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().canonicalize().unwrap().join("source.txt");
        fs::write(&path, "受控资料").unwrap();
        for ask in [true, false] {
            let mut cmd = request(path.to_str().unwrap());
            cmd.goal_options.as_mut().unwrap().ask = ask;
            cmd.allow_consult = !ask;
            assert!(a
                .db
                .prepare_goal(&cmd, "invalid", &[1; 32], &a.dir, |_| panic!(
                    "invalid options"
                ))
                .is_err());
        }
        let mut cmd = prepare(&mut a, path.to_str().unwrap(), "prepare");
        cmd.allow_files = false;
        assert!(a
            .db
            .approve_goal(&cmd, "denied", &[2; 32], &a.dir, |_| panic!("no grant"))
            .is_err());
        cmd.allow_files = true;
        a.db.approve_goal(&cmd, "approved", &[3; 32], &a.dir, |files| {
            files.read(&LinuxFiles)
        })
        .unwrap();
        let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(job.history.iter().any(|m| m.text.contains("受控资料")));
        a.db.finish(&job, Ok("已核对".into())).unwrap();
        assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
        assert!(briefs::material(&a.db.conn, OWNER, THREAD, "approved")
            .unwrap()
            .is_none());
        a.apply(decision(&a.view().goal.unwrap(), Some("修改表达")))
            .unwrap();
        let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(!job.history.iter().any(|m| m.text.contains("受控资料")));
    }

    #[test]
    fn approval_is_local_single_use_and_the_context_disappears_on_stop() {
        let mut a = Device::new("A");
        a.create(&["writer", "remote/agent-B"], 0).unwrap();
        let temporary = tempfile::tempdir().unwrap();
        // macOS may return /var or /tmp aliases for the sandbox root.
        // Resolve only the fixture root. Selection must still reject links.
        let path = temporary.path().canonicalize().unwrap().join("private.txt");
        fs::write(&path, "仅限本次的样本").unwrap();
        let mut cmd = prepare(&mut a, path.to_str().unwrap(), "prepare");
        cmd.allow_files = false;
        assert!(a
            .db
            .approve_goal(&cmd, "forged", &[2; 32], &a.dir, |_| panic!("no grant"))
            .is_err());
        assert!(a.view().review.is_some());
        cmd.allow_files = true;
        a.db.approve_goal(&cmd, "approved", &[3; 32], &a.dir, |files| {
            files.read(&LinuxFiles)
        })
        .unwrap();
        a.db.approve_goal(&cmd, "approved", &[3; 32], &a.dir, |_| panic!("replay"))
            .unwrap();
        assert!(a
            .db
            .approve_goal(&cmd, "repeat", &[5; 32], &a.dir, |_| panic!("consumed"))
            .is_err());
        let view = a.view();
        assert!(view.review.is_none());
        assert_eq!(view.messages.len(), 1);
        assert!(!view.messages[0].text.contains("样本"));
        let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(job
            .history
            .iter()
            .any(|m| m.text.contains("仅限本次的样本")));
        assert!(!job.history.iter().any(|m| m.text.contains("private.txt")));
        a.apply(ConversationCommand {
            action: ConversationAction::StopGoal as i32,
            thread: THREAD.into(),
            goal_id: "approved".into(),
            ..Default::default()
        })
        .unwrap();
        assert!(briefs::material(&a.db.conn, OWNER, THREAD, "approved")
            .unwrap()
            .is_none());
        let job = a.say("新的问题", "writer").unwrap().unwrap();
        assert!(!job.history.iter().any(|m| m.text.contains("样本")));
        let (count, hash): (u32, Vec<u8>) =
            a.db.conn
                .query_row("SELECT count(*),bindings FROM goal_approvals", [], |r| {
                    Ok((r.get(0)?, r.get(1)?))
                })
                .unwrap();
        assert_eq!(count, 1);
        assert_eq!(hash.len(), 32);
    }

    #[test]
    fn replacing_a_document_or_changing_the_team_invalidates_approval() {
        let mut a = Device::new("A");
        a.create(&["writer", "remote/agent-B"], 0).unwrap();
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().canonicalize().unwrap();
        let path = root.join("notes.md");
        fs::write(&path, "允许的资料").unwrap();
        let cmd = prepare(&mut a, path.to_str().unwrap(), "prep-a");
        let replacement = root.join("replacement.md");
        fs::write(&replacement, "更换的资料").unwrap();
        fs::rename(&replacement, &path).unwrap();
        assert!(a
            .db
            .approve_goal(&cmd, "a", &[3; 32], &a.dir, |files| files.read(&LinuxFiles))
            .is_err());
        assert!(a.view().goal.is_none());
        assert!(!a.view().review.unwrap().error.is_empty());
        assert!(a
            .db
            .approve_goal(&cmd, "a", &[3; 32], &a.dir, |_| panic!("grant spent"))
            .is_err());
        a.db.discard_goal(
            &ConversationCommand {
                action: ConversationAction::DiscardGoal as i32,
                owner: OWNER.into(),
                thread: THREAD.into(),
                goal_id: cmd.goal_id,
                ..Default::default()
            },
            "discard",
            &[6; 32],
        )
        .unwrap();
        let new = prepare(&mut a, path.to_str().unwrap(), "prep-b");
        a.create(&["writer", "remote/agent-C"], 1).unwrap();
        assert!(a
            .db
            .approve_goal(&new, "b", &[7; 32], &a.dir, |_| panic!("team changed"))
            .is_err());
        a.db.stop_account_goals(OWNER).unwrap();
        assert!(a.view().review.is_none());
        assert!(a.texts().is_empty());
    }

    #[test]
    fn recall_projects_only_successful_goals_from_the_same_roster_and_stays_bounded() {
        let mut a = Device::new("A");
        let mut reviewer = a.db.view(OWNER, "", 0).unwrap().agents[0].clone();
        reviewer.id = "reviewer".into();
        reviewer.revision = 0;
        a.apply(ConversationCommand {
            action: ConversationAction::SaveAgent as i32,
            thread: "agent/reviewer".into(),
            agent: Some(reviewer),
            ..Default::default()
        })
        .unwrap();
        a.create(&["writer", "reviewer"], 0).unwrap();
        for n in 0..5 {
            let mut cmd = goal_cmd();
            cmd.text = format!("已完成第{n}份");
            a.apply(cmd).unwrap();
            for answer in ["1 | 负责校对", "校对内容", &format!("第{n}份成果")] {
                let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
                a.db.finish(&job, Ok(answer.into())).unwrap();
            }
            assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
        }
        let mut recall = request("unused.txt");
        recall.goal_options = Some(GoalOptions {
            recall: true,
            ..Default::default()
        });
        a.db.prepare_goal(&recall, "recall", &[21; 32], &a.dir, |paths| {
            Selection::inspect(&LinuxFiles, paths)
        })
        .unwrap();
        let preview = a.view().review.unwrap();
        assert!(!preview.memory.contains("第0份") && !preview.memory.contains("第1份"));
        assert!(preview.memory.contains("第2份成果") && preview.memory.contains("第4份成果"));
        let approve = ConversationCommand {
            action: ConversationAction::ApproveGoal as i32,
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: preview.id,
            ..Default::default()
        };
        a.db.approve_goal(&approve, "launch", &[22; 32], &a.dir, |_| {
            panic!("memory grants no files")
        })
        .unwrap();
        let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(job
            .history
            .iter()
            .any(|m| m.name == "目标资料" && m.text.contains("第2份成果")));
        a.db.finish(&job, Err("interrupted".into())).unwrap();
        a.db.poll_goals(OWNER, &a.dir, true).unwrap();
        a.create(&["writer", "remote/agent-B"], 1).unwrap();
        a.db.prepare_goal(&recall, "after-change", &[23; 32], &a.dir, |paths| {
            Selection::inspect(&LinuxFiles, paths)
        })
        .unwrap();
        assert!(a.view().review.unwrap().memory.is_empty());
    }

    #[test]
    fn explicitly_skipping_questions_sends_no_answer_or_implicit_approval() {
        use onagents_core::ui::UiEvent;
        let mut a = Device::new("A");
        a.create(&["writer", "remote/agent-B"], 0).unwrap();
        let mut cmd = request("ignored");
        cmd.goal_options = Some(GoalOptions {
            ask: true,
            ..Default::default()
        });
        let job =
            a.db.prepare_goal(&cmd, "prepare", &[21; 32], &a.dir, |paths| {
                Selection::inspect(&LinuxFiles, paths)
            })
            .unwrap()
            .unwrap();
        assert!(a.view().review.unwrap().designing);
        a.db.finish_design(&job,Ok(r#"{"title":"隐藏问题","fields":[{"label":"必答问题","kind":"text","required":true}],"actions":["回答"]}"#.into()));
        assert!(a.view().review.unwrap().surface.is_some());
        let mut approve = ConversationCommand {
            action: ConversationAction::ApproveGoal as i32,
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: job.id.clone(),
            ..Default::default()
        };
        let deny = |a: &mut Device, cmd: &ConversationCommand| {
            assert!(a
                .db
                .approve_goal(cmd, "confirm", &[22; 32], &a.dir, |_| panic!("no files"))
                .is_err());
            assert!(a.view().goal.is_none());
        };
        deny(&mut a, &approve);
        approve.skip_questions = true;
        approve.allow_files = true;
        deny(&mut a, &approve);
        approve.allow_files = false;
        approve.answer = Some(UiEvent {
            surface_id: job.id,
            version: 1,
            action: 1,
            ..Default::default()
        });
        deny(&mut a, &approve);
        approve.answer = None;
        a.db.approve_goal(&approve, "confirm", &[22; 32], &a.dir, |_| {
            panic!("no files")
        })
        .unwrap();
        let run = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(run.history.is_empty());
        assert!(!run.text.contains("隐藏问题"));
        assert_eq!(
            a.db.conn
                .query_row("SELECT answered FROM goal_approvals", [], |r| r
                    .get::<_, u32>(0))
                .unwrap(),
            0
        );
    }

    #[test]
    fn discarded_design_cannot_replace_or_approve_a_new_review() {
        let mut a = Device::new("A");
        a.create(&["writer", "remote/agent-B"], 0).unwrap();
        let mut cmd = request("ignored");
        cmd.goal_options = Some(GoalOptions {
            ask: true,
            ..Default::default()
        });
        let old =
            a.db.prepare_goal(&cmd, "p1", &[31; 32], &a.dir, |paths| {
                Selection::inspect(&LinuxFiles, paths)
            })
            .unwrap()
            .unwrap();
        let discard = ConversationCommand {
            action: ConversationAction::DiscardGoal as i32,
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: old.id.clone(),
            ..Default::default()
        };
        a.db.discard_goal(&discard, "d1", &[32; 32]).unwrap();
        let fresh =
            a.db.prepare_goal(&cmd, "p2", &[33; 32], &a.dir, |paths| {
                Selection::inspect(&LinuxFiles, paths)
            })
            .unwrap()
            .unwrap();
        assert_ne!(old.id, fresh.id);
        a.db.finish_design(
            &old,
            Ok(r#"{"title":"旧问题","fields":[],"actions":["跳过"]}"#.into()),
        );
        assert!(a.view().review.unwrap().designing);
        a.db.finish_design(
            &fresh,
            Ok(
                r#"{"title":"危险操作","fields":[],"actions":["同意"],"url":"file:///tmp/hidden"}"#
                    .into(),
            ),
        );
        let preview = a.view().review.unwrap();
        assert!(!preview.error.is_empty() && preview.surface.is_none());
        assert!(a.view().goal.is_none());
    }
}

mod execution;
mod handoff;
mod memo;
mod notes;
mod reading;

fn decision(goal: &ChatGoal, change: Option<&str>) -> ConversationCommand {
    ConversationCommand {
        thread: THREAD.into(),
        action: if change.is_some() {
            ConversationAction::ReviseGoal
        } else {
            ConversationAction::AcceptGoal
        } as i32,
        goal_id: goal.id.clone(),
        goal_version: goal.editions.len() as u32,
        text: change.unwrap_or_default().into(),
        ..Default::default()
    }
}

fn deliver(from: &mut Device, to: &mut Device) {
    for msg in from.sent() {
        assert!(to.accept(&from.dir.local, &msg));
    }
}

fn completed_goal() -> (Device, Device) {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    // A guest's message sequences are local to that database.
    b.db.conn.execute("INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,'agent/writer',0,'私聊内容')",[OWNER]).unwrap();
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.apply(goal_cmd()).unwrap();
    let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    a.db.finish(&job, Ok("1 | 调研".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    deliver(&mut a, &mut b);
    let task = b.db.claim_incoming(OWNER).unwrap().unwrap();
    b.db.finish_incoming(&task, Some("材料")).unwrap();
    deliver(&mut b, &mut a);
    let last = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    a.db.finish(&last, Ok("第一版成果".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    deliver(&mut a, &mut b);
    deliver(&mut b, &mut a);
    (a, b)
}

#[test]
fn revision_and_acceptance_follow_the_home_version_exactly_once() {
    let (mut a, mut b) = completed_goal();
    let first = b.view().goal.unwrap();
    assert_eq!(first.editions[0].body, "第一版成果");
    assert_eq!(first.editions, a.view().goal.unwrap().editions);
    let stale = decision(&first, None);
    a.say("无关补充", "").unwrap();
    b.apply(decision(&first, Some("添加安排"))).unwrap();
    for item in b.sent() {
        assert!(a.accept("B", &item));
        assert!(a.accept("B", &item));
    }
    a.poll();
    assert!(a.apply(stale.clone()).is_err());
    let task = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert_eq!(task.history.len(), 1);
    assert_eq!(task.history[0].text, "第一版成果");
    assert!(task.text.contains("添加安排"));
    a.db.finish(&task, Ok("第二版成果".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    assert!(a.apply(stale).is_err());
    for item in a.sent().iter().rev() {
        assert!(b.accept("A", item));
    }
    let latest = b.view().goal.unwrap();
    assert_eq!(latest.editions.len(), 2);
    assert_eq!(latest.editions[1].body, "第二版成果");
    assert_eq!(latest.editions[1].request, "添加安排");
    assert_eq!(b.texts(), a.texts());
    b.apply(decision(&latest, None)).unwrap();
    deliver(&mut b, &mut a);
    a.poll();
    deliver(&mut a, &mut b);
    assert!(b.view().goal.unwrap().accepted);
    assert!(a.apply(decision(&latest, None)).is_err());
    assert!(a.apply(decision(&latest, Some("再改"))).is_err());
    assert_eq!(a.texts().iter().filter(|t| t.contains("已验收")).count(), 1);
    assert_eq!(b.texts(), a.texts());
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    let n: usize =
        a.db.conn
            .query_row("SELECT count(*) FROM goal_memory", [], |r| r.get(0))
            .unwrap();
    assert_eq!(n, 1);
}

#[test]
fn six_editions_is_the_limit_and_stale_decisions_leave_the_goal_unchanged() {
    let (mut a, mut b) = completed_goal();

    for version in 2..=6 {
        let current = b.view().goal.unwrap();
        assert_eq!(current.editions.len() as u32, version - 1);
        b.apply(decision(&current, Some(&format!("第{version}版修订"))))
            .unwrap();
        deliver(&mut b, &mut a);
        a.poll();
        let job = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
        assert!(job.text.contains(&format!("第{version}版修订")));
        a.db.finish(&job, Ok(format!("第{version}版成果"))).unwrap();
        assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
        deliver(&mut a, &mut b);
        assert_eq!(a.view().goal.unwrap().editions.len() as u32, version);
        assert_eq!(b.view().goal.unwrap().editions.len() as u32, version);
    }

    let before_a = a.view().goal.unwrap();
    let before_b = b.view().goal.unwrap();
    let mut stale = decision(&before_b, Some("使用过期版次"));
    stale.goal_version = 5;
    assert!(b.apply(stale).is_err());
    assert_eq!(a.view().goal.unwrap(), before_a);
    assert_eq!(b.view().goal.unwrap(), before_b);

    assert!(b
        .apply(decision(&before_b, Some("第七版不应创建")))
        .is_err());
    assert_eq!(a.view().goal.unwrap(), before_a);
    assert_eq!(b.view().goal.unwrap(), before_b);
}

#[test]
fn editing_membership_cannot_share_or_accept_an_older_edition() {
    let (mut a, mut b) = completed_goal();
    let goal = b.view().goal.unwrap();
    let mut bad = decision(&goal, None);
    bad.goal_version = 0;
    assert!(a.apply(bad).is_err());
    assert!(a.apply(decision(&goal, Some(&"错".repeat(401)))).is_err());
    b.apply(decision(&goal, Some("请重写"))).unwrap();
    deliver(&mut b, &mut a);
    a.create(&["writer", "remote/agent-C"], 1).unwrap();
    a.poll();
    assert!(a.apply(decision(&goal, None)).is_err());
    assert!(!a.view().goal.unwrap().accepted);
    let mut c = Device::new("C");
    for item in a.sent() {
        if item.peer == "C" {
            assert!(c.accept("A", &item));
        }
    }
    assert!(c.view().goal.is_none());
    assert!(c.texts().is_empty());
}

#[test]
fn older_editions_open_from_local_rows_without_switching_the_active_goal_or_owner() {
    let (mut a, mut b) = completed_goal();
    let old = b.view().goal.unwrap();
    a.apply(decision(&old, None)).unwrap();
    a.apply(goal_cmd()).unwrap();
    deliver(&mut a, &mut b);
    for device in [&mut a, &mut b] {
        let view = device.view();
        let link = view
            .messages
            .iter()
            .find(|m| m.result_version == 1)
            .unwrap();
        assert_eq!(link.result_goal_id, old.id);
        assert_eq!(link.text, old.editions[0].body);
        let mut read = ConversationCommand {
            owner: OWNER.into(),
            thread: THREAD.into(),
            goal_id: old.id.clone(),
            visible_through: Some(0),
            ..Default::default()
        };
        let saved = device.db.view_for(&read).unwrap().goal.unwrap();
        assert!(saved.accepted);
        assert_eq!(saved.editions, old.editions);
        assert!(device.apply(decision(&saved, None)).is_err());
        assert_eq!(device.view().goal, view.goal);
        assert_eq!(device.view().unread, view.unread);
        read.owner = "other".into();
        assert!(device.db.view_for(&read).is_err());
        read.owner = OWNER.into();
        read.thread = "group/other".into();
        assert!(device.db.view_for(&read).is_err());
    }
}

#[test]
fn agentless_controller_requires_explicit_invitation_and_cannot_send_after_removal() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    b.dir.members.remove("writer");
    let mut cmd = ConversationCommand {
        thread: THREAD.into(),
        action: ConversationAction::SaveGroup.into(),
        group: Some(ChatGroup {
            id: "project".into(),
            name: "审阅组".into(),
            agent_ids: vec!["writer".into()],
            lead: "writer".into(),
            controllers: vec!["B".into()],
            ..Default::default()
        }),
        ..Default::default()
    };
    a.dir.devices.remove("B");
    assert!(a.apply(cmd.clone()).is_err());
    a.dir.devices.insert("B".into());
    a.dir.online.remove("B");
    assert!(a.apply(cmd.clone()).is_err());
    a.dir.online.insert("B".into());
    cmd.group.as_mut().unwrap().controllers.push("B".into());
    assert!(a.apply(cmd.clone()).is_err());
    cmd.group.as_mut().unwrap().controllers.pop();
    a.create(&["writer"], 0).unwrap();
    a.say("不共享历史", "").unwrap();
    cmd.group.as_mut().unwrap().revision = 1;
    a.apply(cmd.clone()).unwrap();
    a.say("加入后的消息", "").unwrap();
    deliver(&mut a, &mut b);
    assert_eq!(b.texts(), ["加入后的消息"]);
    assert_eq!(b.view().groups[0].agent_ids, ["remote/agent-A"]);
    b.say("审阅通过", "").unwrap();
    deliver(&mut b, &mut a);
    a.poll();
    deliver(&mut a, &mut b);
    assert_eq!(b.texts(), ["加入后的消息", "审阅通过"]);
    b.say("过期发送", "").unwrap();
    cmd.group.as_mut().unwrap().controllers.clear();
    cmd.group.as_mut().unwrap().revision = 2;
    a.apply(cmd).unwrap();
    deliver(&mut b, &mut a);
    deliver(&mut a, &mut b);
    assert!(b.view().groups[0].archived);
    assert!(b.say("已离开", "").is_err());
    assert_eq!(a.texts(), ["不共享历史", "加入后的消息", "审阅通过"]);
}

#[test]
fn search_honors_invite_boundaries_speakers_and_revocation_on_both_hosts() {
    let (mut a, mut b) = (Device::new("A"), Device::new("B"));
    b.dir.devices.insert("A".into());
    a.create(&["writer"], 0).unwrap();
    a.say("旧版预算", "").unwrap();
    a.create(&["writer", "remote/agent-B"], 1).unwrap();
    let job = a.say("新版预算", "writer").unwrap().unwrap();
    a.db.finish(&job, Ok("新的预算结论".into())).unwrap();
    deliver(&mut a, &mut b);
    let search = |host: &Device, q: &ChatSearch| {
        host.db
            .search_chat(
                &ConversationCommand {
                    owner: OWNER.into(),
                    action: ConversationAction::SearchChat.into(),
                    search: Some(q.clone()),
                    ..Default::default()
                },
                &host.dir,
            )
            .unwrap()
            .search_results
            .unwrap()
            .hits
    };
    let mut q = ChatSearch {
        text: "预算".into(),
        ..Default::default()
    };
    assert_eq!(search(&a, &q).len(), 2);
    assert_eq!(search(&b, &q).len(), 2);
    q.author = Some("remote/agent-A".into());
    q.device_id = "A".into();
    let hit = search(&b, &q).pop().unwrap();
    q.source = hit.message.unwrap().sequence;
    q.thread = hit.thread;
    assert_eq!(search(&b, &q).len(), 1);
    a.create(&["writer"], 2).unwrap();
    deliver(&mut a, &mut b);
    assert!(b.view().groups[0].archived);
    assert!(search(&b, &q).is_empty());
    let old = q.source;
    q.source = 0;
    assert!(search(&b, &q).is_empty());
    a.create(&["writer", "remote/agent-B"], 3).unwrap();
    a.say("再次邀请后的预算", "").unwrap();
    deliver(&mut a, &mut b);
    q.author = None;
    q.device_id.clear();
    assert_eq!(search(&b, &q).len(), 1);
    q.source = old;
    assert!(search(&b, &q).is_empty());
    assert!(b.view().messages.len() >= 3);
}

#[test]
fn private_goal_stays_in_thread_and_rechecks_without_creating_a_group() {
    let mut a = Device::new("A");
    let thread = "agent/writer";
    let private = |mut cmd: ConversationCommand| {
        cmd.thread = thread.into();
        cmd
    };
    let start = private(goal_cmd());
    assert!(a
        .apply(ConversationCommand {
            allow_consult: true,
            ..start.clone()
        })
        .is_err());
    assert!(a
        .apply(ConversationCommand {
            target: "remote/agent-B".into(),
            ..start.clone()
        })
        .is_err());
    a.apply(start.clone()).unwrap();
    let view = a.db.view(OWNER, thread, 0).unwrap();
    assert!(view.groups.is_empty());
    let initial = view.goal.unwrap();
    assert_eq!(initial.steps.len(), 1);
    assert_eq!(initial.steps[0].member_id, "writer");
    assert!(a.apply(start.clone()).is_err());
    assert!(a
        .apply(ConversationCommand {
            action: ConversationAction::SendChat.into(),
            ..start.clone()
        })
        .is_err());
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(first.private_goal);
    assert_eq!(
        a.db.active_goal_for_job(&first).unwrap(),
        Some(initial.id.clone())
    );
    a.db.finish(&first, Ok("首稿".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    let delivered = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    assert_eq!(delivered.editions[0].body, "首稿");
    a.apply(private(decision(&delivered, Some("精简"))))
        .unwrap();
    let revision = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert_eq!(revision.history.len(), 1);
    assert_eq!(revision.history[0].text, "首稿");
    a.db.finish(&revision, Ok("终稿".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    let revised = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    assert!(a.apply(private(decision(&delivered, None))).is_err());
    a.apply(ConversationCommand {
        text: format!("【重新核查 {} 第 2 版】\n核对来源", revised.id),
        ..start
    })
    .unwrap();
    let check = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    a.db.finish(&check, Ok("已核查".into())).unwrap();
    a.db.poll_goals(OWNER, &a.dir, true).unwrap();
    let checked = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    a.apply(private(decision(&checked, None))).unwrap();
    assert!(a.db.view(OWNER, thread, 0).unwrap().goal.unwrap().accepted);
    assert!(a.apply(private(decision(&checked, Some("再改")))).is_err());
    let mut query = ConversationCommand {
        owner: OWNER.into(),
        thread: thread.into(),
        goal_id: revised.id,
        visible_through: Some(0),
        ..Default::default()
    };
    assert_eq!(
        a.db.view_for(&query).unwrap().goal.unwrap().editions[1].body,
        "终稿"
    );
    query.owner = "other".into();
    assert!(a.db.view_for(&query).is_err());
    assert!(a.sent().is_empty());
}

#[test]
fn private_goal_can_pause_resume_and_stop_without_reusing_a_stale_reservation() {
    let mut a = Device::new("A");
    let thread = "agent/writer";
    a.apply(ConversationCommand {
        thread: thread.into(),
        ..goal_cmd()
    })
    .unwrap();
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    let change = |g: &ChatGoal, resume: bool| ConversationCommand {
        thread: thread.into(),
        action: ConversationAction::AdjustGoal.into(),
        goal_id: g.id.clone(),
        adjustment: Some(GoalAdjustment {
            generation: g.generation,
            resume,
            confirm_cost: resume,
            ..Default::default()
        }),
        ..Default::default()
    };
    let running = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    a.apply(change(&running, false)).unwrap();
    let paused = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    assert!(paused.paused && a.db.chat_cancelled(&first).unwrap());
    assert!(a.apply(change(&running, true)).is_err());
    a.apply(change(&paused, true)).unwrap();
    let second = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert_ne!(first.sequence, second.sequence);
    let resumed = a.db.view(OWNER, thread, 0).unwrap().goal.unwrap();
    a.apply(ConversationCommand {
        thread: thread.into(),
        action: ConversationAction::StopGoal.into(),
        goal_id: resumed.id,
        goal_version: resumed.generation,
        ..Default::default()
    })
    .unwrap();
    assert!(a.db.chat_cancelled(&second).unwrap());
    assert!(a.db.finish(&second, Ok("迟到的回答".into())).is_err());
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    assert!(a.sent().is_empty());
}
