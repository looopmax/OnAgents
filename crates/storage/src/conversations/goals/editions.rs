//! A version references an immutable, already ordered group message. Never
//! retransmit drafts, private file grants or full outputs in progress frames.
use super::*;

const MAX_EDITIONS: usize = 6;
const STALE: &str = "成果或群成员已变更，请查看最新版本。";

pub(super) fn valid(goal: &ChatGoal, group: &ChatGroup) -> bool {
    let mut last = 0;
    (goal.group_revision == 0 || goal.group_revision == group.revision)
        && valid_text(&goal.revision_request, 400)
        && goal.editions.len() <= MAX_EDITIONS
        && goal.editions.iter().all(|v| {
            let ordered = v.result_seq > last;
            last = v.result_seq;
            ordered && v.body.is_empty() && valid_text(&v.request, 400)
        })
        && (!goal.accepted
            || (!goal.editions.is_empty() && goal.state() == GoalState::GoalSucceeded))
        && (goal.state() != GoalState::GoalSucceeded
            || goal.editions.is_empty()
            || goal.steps.last().is_some_and(|s| s.result_seq == last))
}

pub(super) fn remember(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &ChatGoal,
    authority: bool,
) -> Result<(), String> {
    if goal.editions.is_empty() {
        return Ok(());
    }
    let author = goal.steps.last().ok_or(DB)?.member_id.as_str();
    for (index, edition) in goal.editions.iter().enumerate() {
        // Resolve once at delivery, independently of later home or roster changes.
        conn.execute(
            "INSERT OR IGNORE INTO goal_links
            SELECT owner,thread,seq,?6,?7 FROM chat_messages WHERE owner=?1 AND thread=?2 AND seq=CASE
            WHEN ?3 THEN ?4 ELSE (SELECT local_seq FROM group_message_index
              WHERE owner=?1 AND thread=?2 AND home_seq=?4) END AND author=?5 AND state=0",
            params![owner,thread,authority,edition.result_seq,author,goal.id,index+1]
        ).map_err(db)?;
    }
    conn.execute(
        "INSERT OR REPLACE INTO goal_artifacts VALUES(?,?,?,?)",
        params![owner, thread, goal.id, goal.encode_to_vec()],
    )
    .map_err(db)?;
    Ok(())
}

fn hydrate(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
) -> Result<(), String> {
    if goal.editions.is_empty() {
        return Ok(());
    }
    let mut statement = conn
        .prepare(
            "SELECT l.version,m.body FROM goal_links l JOIN chat_messages m
         ON m.owner=l.owner AND m.thread=l.thread AND m.seq=l.seq
         WHERE l.owner=? AND l.thread=? AND l.goal_id=? AND m.state=0",
        )
        .map_err(db)?;
    let mut rows = statement
        .query(params![owner, thread, goal.id])
        .map_err(db)?;
    while let Some(row) = rows.next().map_err(db)? {
        let idx: usize = row.get(0).map_err(db)?;
        let edition = goal
            .editions
            .get_mut(idx.checked_sub(1).ok_or(DB)?)
            .ok_or(DB)?;
        edition.body = row.get(1).map_err(db)?;
    }
    Ok(())
}

pub(in crate::conversations) fn for_view(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<Option<ChatGoal>, String> {
    let mut goal = get(conn, owner, thread)?;
    if let Some(ref mut g) = goal {
        hydrate(conn, owner, thread, g)?;
    }
    Ok(goal)
}

pub(in crate::conversations) fn links(
    conn: &Connection,
    owner: &str,
    thread: &str,
    messages: &mut [ChatMessage],
) -> Result<(), String> {
    let (Some(first), Some(last)) = (messages.first(), messages.last()) else {
        return Ok(());
    };
    let mut statement = conn
        .prepare(
            "SELECT seq,goal_id,version FROM goal_links
         WHERE owner=? AND thread=? AND seq BETWEEN ? AND ?",
        )
        .map_err(db)?;
    let mut rows = statement
        .query(params![owner, thread, first.sequence, last.sequence])
        .map_err(db)?;
    while let Some(row) = rows.next().map_err(db)? {
        let seq: u32 = row.get(0).map_err(db)?;
        if let Some(msg) = messages.iter_mut().find(|m| m.sequence == seq) {
            msg.result_goal_id = row.get(1).map_err(db)?;
            msg.result_version = row.get(2).map_err(db)?;
        }
    }
    Ok(())
}

impl ConversationStore {
    /// Querying an earlier result never selects it for scheduling, changes read
    /// cursors or returns a file preview from the current task.
    pub fn view_for(&self, op: &ConversationCommand) -> Result<ConversationView, String> {
        if op.action() == ConversationAction::SourceFact {
            let mut view = self.view(&op.owner, &op.thread, 0)?;
            crate::conversations::facts::preview(&self.conn, op, &mut view)?;
            return Ok(view);
        }
        if op.action() == ConversationAction::ReadGroupMemoDoc {
            let mut view = self.view(&op.owner, &op.thread, 0)?;
            view.group_memo =
                super::super::group_memo::view_for(&self.conn, &op.owner, &op.thread, None)?;
            view.memo_doc_detail = super::super::group_memo::detail_for(
                &self.conn,
                &op.owner,
                &op.thread,
                &op.memo_doc_id,
            )?;
            return Ok(view);
        }
        if op.action() != ConversationAction::ReadChat || op.goal_id.is_empty() {
            let mut view = self.view(&op.owner, &op.thread, op.before)?;
            if op.thread.starts_with("group/") && op.before == 0 && op.goal_id.is_empty() {
                view.group_memo =
                    super::super::group_memo::view_for(&self.conn, &op.owner, &op.thread, None)?;
            }
            return Ok(view);
        }
        if !(op.thread.starts_with("group/") || op.thread.strip_prefix("agent/").is_some_and(key))
            || !key(&op.goal_id)
            || op.visible_through != Some(0)
            || op.before != 0
        {
            return Err(INVALID.into());
        }
        let raw: Vec<u8> = self
            .conn
            .query_row(
                "SELECT goal FROM goal_artifacts WHERE owner=? AND thread=? AND id=?",
                params![op.owner, op.thread, op.goal_id],
                |r| r.get(0),
            )
            .optional()
            .map_err(db)?
            .ok_or(INVALID)?;
        let mut goal = ChatGoal::decode(&raw[..]).map_err(|_| DB)?;
        hydrate(&self.conn, &op.owner, &op.thread, &mut goal)?;
        Ok(ConversationView {
            thread: op.thread.clone(),
            goal: Some(goal),
            ..Default::default()
        })
    }
}

pub(in crate::conversations) fn control(
    conn: &Connection,
    cmd: &ConversationCommand,
    group: &ChatGroup,
) -> Result<ChatGoal, String> {
    let goal = get(conn, &cmd.owner, &cmd.thread)?.ok_or(STALE)?;
    if cmd.goal_id != goal.id
        || cmd.goal_version == 0
        || cmd.goal_version as usize != goal.editions.len()
        || goal.state() != GoalState::GoalSucceeded
        || goal.group_revision != group.revision
        || group.archived
        || goal.accepted
        || !cmd.target.is_empty()
        || groups::busy(conn, &cmd.owner, &cmd.thread)?
    {
        return Err(STALE.into());
    }
    match cmd.action() {
        ConversationAction::AcceptGoal if cmd.text.is_empty() => {}
        ConversationAction::ReviseGoal => {
            if goal.editions.len() >= MAX_EDITIONS {
                return Err("已达到六版上限，请验收当前版本或提交新目标。".into());
            }
            if cmd.text.trim().is_empty() || !valid_text(&cmd.text, 400) {
                return Err("请用 1 至 400 个字符说明修改要求。".into());
            }
        }
        _ => return Err(INVALID.into()),
    }
    Ok(goal)
}

pub(in crate::conversations) fn describe(cmd: &ConversationCommand) -> String {
    match cmd.action() {
        ConversationAction::AcceptGoal => format!("已验收第 {} 版成果", cmd.goal_version),
        ConversationAction::ReviseGoal => {
            format!("修订第 {} 版 · {}", cmd.goal_version, cmd.text.trim())
        }
        _ => cmd.text.trim().into(),
    }
}

pub(in crate::conversations) fn decide(
    conn: &Connection,
    cmd: &ConversationCommand,
    group: &ChatGroup,
    dir: &GroupDirectory,
) -> Result<(), String> {
    let mut goal = control(conn, cmd, group)?;
    if !group.home_device_id.is_empty() && group.home_device_id != dir.local {
        return Err(STALE.into());
    }
    if cmd.action() == ConversationAction::ReviseGoal {
        admission::admit(conn, &cmd.owner, &cmd.thread)?;
        admission::bind(conn, &cmd.owner, &cmd.thread, group, dir)?;
        let last = goal.steps.last_mut().ok_or(DB)?;
        if last.member_id.starts_with("remote/") {
            let lead = dir.members.get(&last.member_id).ok_or(UNAVAILABLE)?;
            if !dir.online.contains(&lead.device_id)
                || !group
                    .participants
                    .iter()
                    .any(|p| p.id == lead.id && p.device_id == lead.device_id)
            {
                return Err(UNAVAILABLE.into());
            }
        }
        last.result_seq = 0;
        goal.current = goal.current.checked_sub(1).ok_or(DB)?;
        goal.revision_request = cmd.text.trim().into();
        goal.set_state(GoalState::GoalActive);
        goal.deadline = now().saturating_add(
            goal.execution_limits
                .as_ref()
                .map_or(plan::LIMIT_SECONDS, |l| l.seconds),
        );
        goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
    } else {
        goal.accepted = true;
    }
    conn.execute(
        "INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,?,?,?)",
        params![cmd.owner, cmd.thread, now(), describe(cmd)],
    )
    .map_err(db)?;
    persist(conn, &cmd.owner, &cmd.thread, &goal, true, 0)
}

/// Reuse the previous *delivered* answer only. A revision is not permission
/// to read the original files again or to pull in unrelated later messages.
pub(in crate::conversations) fn previous(
    conn: &Connection,
    cmd: &ConversationCommand,
    goal: &ChatGoal,
) -> Result<Vec<ChatMessage>, String> {
    let seq = goal.editions.last().ok_or(DB)?.result_seq;
    let mut line = conn
        .query_row(
            "SELECT seq,created,author,name,avatar,body,state,target FROM chat_messages
        WHERE owner=? AND thread=? AND seq=? AND state=0",
            params![cmd.owner, cmd.thread, seq],
            message_row,
        )
        .map_err(db)?;
    line.text = onagents_memory::bounded_excerpt(&line.text, 2380);
    Ok(vec![line])
}
