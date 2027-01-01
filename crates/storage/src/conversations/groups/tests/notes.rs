use super::*;
use onagents_scheduler::brief::Selection;

fn edit(d: &mut Device, text: &str) -> Result<(), String> {
    let mut note = d.view().group_memory.unwrap();
    note.text = text.into();
    d.apply(ConversationCommand {
        action: ConversationAction::SetGroupMemory.into(),
        thread: THREAD.into(),
        group_memory: Some(note),
        ..Default::default()
    })
    .map(|_| ())
}

fn prepare(d: &mut Device, version: u32, id: &str) -> Result<ConversationCommand, String> {
    let request = ConversationCommand {
        action: ConversationAction::PrepareGoal.into(),
        owner: OWNER.into(),
        thread: THREAD.into(),
        text: "确认迭代顺序".into(),
        goal_options: Some(GoalOptions {
            group_memory_revision: version,
            recall: true,
            ..Default::default()
        }),
        ..Default::default()
    };
    d.db.prepare_goal(&request, id, &[45; 32], &d.dir, |paths| {
        Selection::inspect(&onagents_tools::NoFiles, paths)
    })?;
    Ok(ConversationCommand {
        action: ConversationAction::ApproveGoal.into(),
        owner: OWNER.into(),
        thread: THREAD.into(),
        goal_id: d.view().review.unwrap().id,
        ..Default::default()
    })
}

fn group() -> Device {
    let mut a = Device::new("A");
    a.create(&["writer", "remote/agent-B"], 0).unwrap();
    a
}

#[test]
fn note_is_never_a_message_or_an_implicit_grant() {
    let mut a = group();
    let mut b = Device::new("B");
    deliver(&mut a, &mut b);
    edit(&mut a, "仅计划阶段使用").unwrap();
    assert!(a.view().messages.is_empty() && a.sent().is_empty());
    assert!(a.db.view("other", THREAD, 0).is_err());
    assert!(b.view().group_memory.unwrap().text.is_empty());
    assert!(edit(&mut b, "更改他人的记忆").is_err());
    let command = prepare(&mut a, 0, "history").unwrap();
    let preview = a.view().review.unwrap();
    assert!(preview.group_memory.is_none() && preview.memory.is_empty());
    assert!(!command.goal_id.is_empty());
}

#[test]
fn revoke_invalidates_pending_review_and_old_pin_after_recreation() {
    let mut a = group();
    edit(&mut a, "产品文案只用中文").unwrap();
    let first = a.view().group_memory.unwrap();
    let approve = prepare(&mut a, first.revision, "review").unwrap();
    assert_eq!(a.view().review.unwrap().group_memory.as_ref(), Some(&first));
    edit(&mut a, "").unwrap();
    assert!(a.view().review.is_none());
    let previous = a.view().group_memory.unwrap();
    assert!(previous.text.is_empty());
    assert!(a
        .db
        .approve_goal(&approve, "stale", &[23; 32], &a.dir, |_| panic!("no read"))
        .is_err());
    edit(&mut a, &first.text).unwrap();
    assert!(prepare(&mut a, first.revision, "reused").is_err());
    assert!(a
        .apply(ConversationCommand {
            action: ConversationAction::SetGroupMemory.into(),
            thread: THREAD.into(),
            group_memory: Some(first),
            ..Default::default()
        })
        .is_err());
    assert!(a.view().goal.is_none());
}

#[test]
fn membership_change_requires_a_new_grant_and_does_not_resurrect_old_note() {
    let mut a = group();
    edit(&mut a, "仅甲乙").unwrap();
    let first = a.view().group_memory.unwrap();
    let approve = prepare(&mut a, first.revision, "session").unwrap();
    a.create(&["writer", "remote/agent-C"], first.group_revision)
        .unwrap();
    assert!(a.view().group_memory.unwrap().text.is_empty());
    assert!(a.view().review.is_none());
    assert!(a
        .db
        .approve_goal(&approve, "after-change", &[12; 32], &a.dir, |_| panic!(
            "no read"
        ))
        .is_err());
    a.create(&["writer", "remote/agent-B"], first.group_revision + 1)
        .unwrap();
    assert!(a.view().group_memory.unwrap().text.is_empty());
    assert!(prepare(&mut a, first.revision, "removed").is_err());
}

#[test]
fn approval_commits_the_reviewed_material_exactly_once() {
    let mut a = group();
    assert!(edit(&mut a, &"密".repeat(361)).is_err());
    assert!(edit(&mut a, "a\u{202e}b").is_err());
    edit(&mut a, "先检查端到端测试").unwrap();
    let rev = a.view().group_memory.unwrap().revision;
    let approve = prepare(&mut a, rev, "prepare").unwrap();
    for _ in 0..2 {
        a.db.approve_goal(&approve, "start", &[8; 32], &a.dir, |_| panic!("no file"))
            .unwrap();
    }
    assert!(a
        .db
        .approve_goal(&approve, "duplicate", &[9; 32], &a.dir, |_| panic!(
            "no file"
        ))
        .is_err());
    let material = briefs::material(&a.db.conn, OWNER, THREAD, "start")
        .unwrap()
        .unwrap();
    assert_eq!(material.matches("先检查端到端测试").count(), 1);
    assert!(edit(&mut a, "").is_err());
    assert_eq!(a.view().messages.len(), 1);
}

#[test]
fn single_member_reviews_group_memory_and_prior_deliveries_before_use() {
    let mut a = Device::new("A");
    a.create(&["writer"], 0).unwrap();
    edit(&mut a, "只在授权后使用").unwrap();
    a.apply(goal_cmd()).unwrap();
    let first = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    assert!(!first
        .history
        .iter()
        .any(|m| m.text.contains("只在授权后使用")));
    a.db.finish(&first, Ok("上一轮成果".into())).unwrap();
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    let revision = a.view().group_memory.unwrap().revision;
    let approve = prepare(&mut a, revision, "review").unwrap();
    let preview = a.view().review.unwrap();
    assert_eq!(preview.group_memory.unwrap().text, "只在授权后使用");
    assert!(preview.memory.contains("上一轮成果"));
    assert!(a.db.poll_goals(OWNER, &a.dir, true).unwrap().is_none());
    a.db.approve_goal(&approve, "approved", &[23; 32], &a.dir, |_| {
        panic!("no files")
    })
    .unwrap();
    let next = a.db.poll_goals(OWNER, &a.dir, true).unwrap().unwrap();
    let context = next
        .history
        .iter()
        .find(|m| m.author == "goal-context")
        .unwrap();
    assert!(context.text.contains("只在授权后使用"));
    assert!(context.text.contains("上一轮成果"));
}
