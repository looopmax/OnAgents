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
