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
                .receive_chat(OWNER, &self.dir.local, from, &item.body)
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
fn goal_failure_does_not_create_more_work_and_an_offline_member_cannot_start() {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a.dir.online.clear();
    assert!(a.apply(goal_cmd()).is_err());
    assert!(a.texts().is_empty());
    a.dir.online.insert("B".into());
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
