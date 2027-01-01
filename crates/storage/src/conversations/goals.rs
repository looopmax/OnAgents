//! One active goal per thread, owned by its ordering Host. The next model
//! request and its placeholder are reserved in the same SQLite commit as the
//! step cursor. Other participants receive display-only progress.
use super::*;
mod adjustments;
pub(super) mod admission;
pub(super) mod editions;
pub(super) use adjustments::adjust;
use onagents_scheduler::goals as plan;

pub(super) const ACTIVE: &str = "请先完成或停止当前目标。";
const UNAVAILABLE: &str = "有成员暂时无法参与，请检查设备和模型后重新提交。";
const STOPPED: &str = "任务已停止，已完成的内容保留在会话中。";
const TIMEOUT: &str = "目标执行已达到 20 分钟上限。";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    admission::initialize(conn)?;
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS chat_goals(
        owner TEXT NOT NULL,thread TEXT NOT NULL,authority INTEGER NOT NULL,active INTEGER NOT NULL,
        pending INTEGER NOT NULL,goal BLOB NOT NULL,PRIMARY KEY(owner,thread));
        CREATE TABLE IF NOT EXISTS group_message_index(
        owner TEXT NOT NULL,thread TEXT NOT NULL,home_seq INTEGER NOT NULL,local_seq INTEGER NOT NULL,
        PRIMARY KEY(owner,thread,home_seq));
        CREATE TABLE IF NOT EXISTS goal_artifacts(
            owner TEXT NOT NULL, thread TEXT NOT NULL, id TEXT NOT NULL, goal BLOB NOT NULL,
            PRIMARY KEY(owner,thread,id));
        CREATE TABLE IF NOT EXISTS goal_links(
            owner TEXT NOT NULL, thread TEXT NOT NULL, seq INTEGER NOT NULL,
            goal_id TEXT NOT NULL, version INTEGER NOT NULL,
            PRIMARY KEY(owner,thread,seq), UNIQUE(owner,thread,goal_id,version));
        CREATE INDEX IF NOT EXISTS goal_work ON chat_goals(owner,authority,active);",
    )
    .map_err(db)
}

pub(super) fn get(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<Option<ChatGoal>, String> {
    conn.query_row(
        "SELECT goal FROM chat_goals WHERE owner=? AND thread=?",
        params![owner, thread],
        |r| r.get::<_, Vec<u8>>(0),
    )
    .optional()
    .map_err(db)?
    .map(|raw| ChatGoal::decode(raw.as_slice()).map_err(|_| DB.to_string()))
    .transpose()
}

pub(super) fn active(conn: &Connection, owner: &str, thread: &str) -> Result<bool, String> {
    conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM chat_goals WHERE owner=? AND thread=? AND active=1)",
        params![owner, thread],
        |r| r.get(0),
    )
    .map_err(db)
}

fn persist(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &ChatGoal,
    authority: bool,
    seq: u32,
) -> Result<(), String> {
    conn.execute(
        "INSERT INTO chat_goals VALUES(?,?,?,?,?,?)
        ON CONFLICT(owner,thread) DO UPDATE SET authority=excluded.authority,active=excluded.active,
        pending=excluded.pending,goal=excluded.goal",
        params![
            owner,
            thread,
            authority,
            goal.state() == GoalState::GoalActive,
            seq,
            goal.encode_to_vec()
        ],
    )
    .map_err(db)?;
    editions::remember(conn, owner, thread, goal, authority)?;
    if authority && thread.starts_with("group/") {
        if goal.state() != GoalState::GoalActive {
            briefs::terminal(conn, owner, thread, goal)?;
        }
        groups::share_goal(conn, owner, thread, goal)?;
    }
    Ok(())
}

pub(super) fn replica(
    conn: &Connection,
    owner: &str,
    thread: &str,
    group: &ChatGroup,
    goal: ChatGoal,
) -> Result<(), String> {
    if !key(&goal.id)
        || !editions::valid(&goal, group)
        || goal.objective_seq != 0
        || goal.execution_limits.is_some()
        || goal.preparation_calls.is_some()
        || goal.resumes > 3
        || (goal.paused && goal.state() != GoalState::GoalActive)
        || goal.consultation.as_ref().is_some_and(|h| {
            !goal.allow_consult
                || h.asker == 0
                || h.asker as usize >= goal.steps.len().saturating_sub(1)
                || !group.agent_ids.contains(&h.helper_id)
                || h.question.trim().is_empty()
                || !valid_text(&h.question, 160)
                || h.question_seq == 0
        })
        || goal.steps.iter().enumerate().any(|(i, s)| {
            s.requires.len() > i
                || s.requires.iter().any(|&n| n as usize >= i)
                || (s.result_seq > 0 && s.pending_seq > 0)
                || s.attempts > 16
                || s.dispatches.len() > s.attempts as usize
                || s.dispatches.iter().any(|d| {
                    !group.agent_ids.contains(&d.member_id)
                        || !valid_name(&d.name)
                        || d.sequence == 0
                        || d.deadline < d.started
                        || DispatchState::try_from(d.state).is_err()
                        || (d.state() == DispatchState::DispatchWaiting) != (d.finished == 0)
                        || (d.finished == 0 && d.sequence != s.pending_seq)
                })
        })
        || !valid_text(&goal.objective, plan::MAX_OBJECTIVE)
        || !valid_text(&goal.error, 240)
        || GoalState::try_from(goal.state).is_err()
        || goal.current as usize > goal.steps.len()
        || goal.steps.len() != group.agent_ids.len() + 1
        || goal.steps.iter().any(|s| {
            !group.agent_ids.contains(&s.member_id)
                || !valid_name(&s.name)
                || GoalRole::try_from(s.role).is_err()
                || s.contract
                    .as_ref()
                    .is_some_and(|c| !plan::valid_contract(c))
                || !valid_text(&s.assignment, 180)
        })
    {
        return Err(INVALID.into());
    }
    persist(conn, owner, thread, &goal, false, 0)?;
    // Wake a client whose current transcript has not changed yet.
    conn.execute(
        "UPDATE chat_threads SET unread=max(1,unread) WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    Ok(())
}

// Reuse the scheduling shape without creating a group or any shared records.
// Pin the local agent revision so a later profile cannot inherit a live task.
pub(super) fn roster(conn: &Connection, owner: &str, thread: &str) -> Result<ChatGroup, String> {
    if thread.starts_with("group/") {
        return record(conn, owner, thread);
    }
    let id = thread
        .strip_prefix("agent/")
        .filter(|id| key(id))
        .ok_or(INVALID)?;
    let agent: ChatAgent = record(conn, owner, thread)?;
    if agent.id != id || agent.revision == 0 {
        return Err(INVALID.into());
    }
    Ok(ChatGroup {
        lead: agent.id.clone(),
        agent_ids: vec![agent.id],
        revision: agent.revision,
        ..Default::default()
    })
}

pub(super) fn team(
    conn: &Connection,
    owner: &str,
    group: &ChatGroup,
    dir: &GroupDirectory,
) -> Result<Vec<(String, String)>, String> {
    group
        .agent_ids
        .iter()
        .map(|id| {
            let name = if id.starts_with("remote/") {
                let p = dir.members.get(id).ok_or(UNAVAILABLE)?;
                if !group
                    .participants
                    .iter()
                    .any(|g| g.id == p.id && g.device_id == p.device_id)
                {
                    return Err(UNAVAILABLE.into());
                }
                p.name.clone()
            } else {
                let local = record::<ChatAgent>(conn, owner, &format!("agent/{id}"))?;
                if !group.home_device_id.is_empty() && !local.account_visible() {
                    return Err(UNAVAILABLE.into());
                }
                member(&local)?.name.clone()
            };
            Ok((id.clone(), name))
        })
        .collect()
}

// A single step is local only. Even a group reduced to one local member
// retains its shared identity once another device has joined.
pub(super) fn check_roster(group: &ChatGroup, consult: bool, ask: bool) -> Result<(), String> {
    match group.agent_ids.as_slice() {
        [] => Err(INVALID.into()),
        [id] if !group.home_device_id.is_empty() || id.starts_with("remote/") => {
            Err("跨设备群目标至少需要两位成员。".into())
        }
        [_] if consult || ask => Err("单成员目标不支持成员提问或同伴求助。".into()),
        _ => Ok(()),
    }
}

pub(super) fn begin(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    dir: &GroupDirectory,
    group: &ChatGroup,
) -> Result<(), String> {
    begin_with_preparation(conn, cmd, id, dir, group, 0)
}

pub(super) fn begin_with_preparation(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    dir: &GroupDirectory,
    group: &ChatGroup,
    preparation_calls: u32,
) -> Result<(), String> {
    if !key(id)
        || !cmd.target.is_empty()
        || group.archived
        || (!group.home_device_id.is_empty() && group.home_device_id != dir.local)
    {
        return Err(INVALID.into());
    }
    if groups::busy(conn, &cmd.owner, &cmd.thread)? || active(conn, &cmd.owner, &cmd.thread)? {
        return Err(ACTIVE.into());
    }
    check_roster(group, cmd.allow_consult, preparation_calls != 0)?;
    let members = team(conn, &cmd.owner, group, dir)?;
    let mut goal = plan::start(id, &cmd.text, &group.lead, &members, now())?;
    admission::admit(conn, &cmd.owner, &cmd.thread)?;
    admission::bind(conn, &cmd.owner, &cmd.thread, group, dir)?;
    goal.preparation_calls = (preparation_calls != 0).then_some(preparation_calls);
    goal.execution_limits = cmd.execution_limits;
    if let Some(limits) = &goal.execution_limits {
        admission::validate(limits)?;
        goal.deadline = goal.started.saturating_add(limits.seconds);
    }
    goal.group_revision = group.revision;
    goal.generation = 1;
    goal.allow_consult = cmd.allow_consult;
    conn.execute(
        "INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,?,?,?)",
        params![
            cmd.owner,
            cmd.thread,
            goal.started,
            if cmd.thread.starts_with("agent/") {
                format!("任务目标 · {}", goal.objective)
            } else {
                format!("协作目标 · {}", goal.objective)
            }
        ],
    )
    .map_err(db)?;
    goal.objective_seq = conn.last_insert_rowid().try_into().map_err(|_| DB)?;
    persist(conn, &cmd.owner, &cmd.thread, &goal, true, 0)
}

fn load_run(conn: &Connection, owner: &str, thread: &str) -> Result<ChatGoal, String> {
    let (seq, raw) = conn
        .query_row(
            "SELECT pending,goal FROM chat_goals WHERE owner=? AND thread=? AND authority=1",
            params![owner, thread],
            |r| Ok((r.get::<_, u32>(0)?, r.get::<_, Vec<u8>>(1)?)),
        )
        .optional()
        .map_err(db)?
        .ok_or("只能从调度设备管理当前目标。")?;
    let mut goal = ChatGoal::decode(raw.as_slice()).map_err(|_| DB)?;
    // v18 stored a single pointer separately. Never issue a replacement just
    // because the upgrade happened while the remote worker was running.
    if seq != 0 && !goal.steps.iter().any(|s| s.pending_seq != 0) {
        let step = goal.steps.get_mut(goal.current as usize).ok_or(DB)?;
        step.pending_seq = seq;
        step.attempts = 1;
    }
    Ok(goal)
}

// A reservation may be interrupted before reaching a provider. Keep the
// execution history separate from provider-measured tokens and charges.
fn close_dispatch(step: &mut GoalStep, seq: u32, outcome: DispatchState) {
    if let Some(last) = step
        .dispatches
        .last_mut()
        .filter(|d| d.sequence == seq && d.finished == 0)
    {
        last.set_state(outcome);
        last.finished = now().max(last.started);
    }
}

fn cancel_pending(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
    reason: &str,
) -> Result<(), String> {
    for step in &mut goal.steps {
        let seq = std::mem::take(&mut step.pending_seq);
        close_dispatch(step, seq, DispatchState::DispatchRetired);
        if seq == 0 || ConversationStore::stop_waiting(conn, owner, thread, seq)? {
            continue;
        }
        let changed = conn.execute(
            "UPDATE chat_messages SET body=?,state=? WHERE owner=? AND thread=? AND seq=? AND state=1",
            params![reason,ChatState::ReplyStopped as i32,owner,thread,seq],
        ).map_err(db)?;
        if changed == 1 {
            groups::publish_if_shared(conn, owner, thread)?;
        }
    }
    Ok(())
}

fn halt(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
    reason: &str,
) -> Result<(), String> {
    cancel_pending(conn, owner, thread, goal, reason)?;
    goal.set_state(if reason == STOPPED {
        GoalState::GoalStopped
    } else {
        GoalState::GoalFailed
    });
    goal.paused = false;
    goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
    goal.error = reason.into();
    persist(conn, owner, thread, goal, true, 0)
}

pub(super) fn stop(conn: &Connection, cmd: &ConversationCommand) -> Result<(), String> {
    let mut goal = load_run(conn, &cmd.owner, &cmd.thread)?;
    // Older clients did not send a generation. A delayed stop from an
    // earlier run must never cancel a resumed job or a new revision.
    let version_ok = if cmd.goal_version != 0 {
        cmd.goal_version == goal.generation
    } else {
        goal.resumes == 0 && goal.editions.is_empty() && !goal.paused
    };
    if !version_ok || goal.id != cmd.goal_id || goal.state() != GoalState::GoalActive {
        return Err(INVALID.into());
    }
    halt(conn, &cmd.owner, &cmd.thread, &mut goal, STOPPED)
}

fn progress(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
) -> Result<Option<&'static str>, String> {
    let mut failure = None;
    for i in 0..goal.steps.len() {
        let seq = goal.steps[i].pending_seq;
        if seq == 0 {
            continue;
        }
        let (state, text) = conn
            .query_row(
                "SELECT state,body FROM chat_messages WHERE owner=? AND thread=? AND seq=?",
                params![owner, thread, seq],
                |r| Ok((r.get::<_, i32>(0)?, r.get::<_, String>(1)?)),
            )
            .map_err(db)?;
        match ChatState::try_from(state).map_err(|_| DB)? {
            ChatState::Generating | ChatState::RemotePending => {}
            ChatState::Posted => {
                close_dispatch(&mut goal.steps[i], seq, DispatchState::DispatchReturned);
                plan::complete_at(goal, i, seq, &text)?;
                if goal.state() == GoalState::GoalSucceeded && goal.group_revision != 0 {
                    goal.editions.push(GoalEdition {
                        result_seq: seq,
                        request: std::mem::take(&mut goal.revision_request),
                        ..Default::default()
                    });
                }
            }
            other => {
                let (outcome, reason) = if other == ChatState::ReplyStopped {
                    (DispatchState::DispatchRetired, STOPPED)
                } else if text == remote::EXPIRED {
                    (DispatchState::DispatchTimeout, remote::EXPIRED)
                } else {
                    (DispatchState::DispatchFailed, UNAVAILABLE)
                };
                close_dispatch(&mut goal.steps[i], seq, outcome);
                goal.steps[i].pending_seq = 0;
                failure = Some(reason);
            }
        }
    }
    Ok(failure)
}

fn available<'a>(
    group: &ChatGroup,
    dir: &'a GroupDirectory,
    target: &str,
) -> Option<&'a AccountAgent> {
    dir.members.get(target).filter(|a| {
        group
            .participants
            .iter()
            .any(|p| p.id == a.id && p.device_id == a.device_id)
    })
}

fn advance(
    conn: &Connection,
    owner: &str,
    thread: &str,
    dir: &GroupDirectory,
    can_infer: bool,
) -> Result<Option<ChatJob>, String> {
    let mut goal = load_run(conn, owner, thread)?;
    if goal.paused {
        return Ok(None);
    }
    let previous = goal.clone();
    if let Some(reason) = progress(conn, owner, thread, &mut goal)? {
        halt(conn, owner, thread, &mut goal, reason)?;
        return Ok(None);
    }
    if goal.state() == GoalState::GoalSucceeded {
        goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
        persist(conn, owner, thread, &goal, true, 0)?;
        return Ok(None);
    }
    if now() >= goal.deadline {
        if goal.execution_limits.is_some() {
            admission::pause(conn, owner, thread, &mut goal, "已达到执行时间上限。")?;
            return Ok(None);
        }
        halt(conn, owner, thread, &mut goal, TIMEOUT)?;
        return Ok(None);
    }
    let group = roster(conn, owner, thread)?;
    if group.archived
        || (goal.group_revision != 0 && group.revision != goal.group_revision)
        || (!group.home_device_id.is_empty()
            && !dir.local.is_empty()
            && group.home_device_id != dir.local)
    {
        halt(conn, owner, thread, &mut goal, UNAVAILABLE)?;
        return Ok(None);
    }

    // Resolve the just-finished dependencies for history in this same tx.
    // Only the final reservation snapshot is published to group peers.
    if previous != goal {
        conn.execute(
            "UPDATE chat_goals SET goal=? WHERE owner=? AND thread=?",
            params![goal.encode_to_vec(), owner, thread],
        )
        .map_err(db)?;
    }
    let mut local = None;
    let mut occupied = goal.steps.iter().filter(|s| s.pending_seq != 0).count();
    for i in 0..goal.steps.len() {
        if occupied >= 4 || (!group.home_device_id.is_empty() && dir.local.is_empty()) {
            break;
        }
        if !plan::ready(&goal, i) {
            continue;
        }
        let target = plan::actor(&goal, i).ok_or(DB)?.to_string();
        let remote = target.starts_with("remote/");
        if let Some(limits) = &goal.execution_limits {
            let calls = admission::calls(&goal);
            let reason = if calls >= limits.calls {
                Some("已达到模型调用次数上限。")
            } else if limits.external_usd_cents.is_some()
                && !dir.free_local_agents.contains(&target)
            {
                Some("该执行端的外部费用未知，无法保证金额上限。")
            } else {
                None
            };
            if let Some(reason) = reason {
                if occupied == 0 {
                    admission::pause(conn, owner, thread, &mut goal, reason)?;
                    return Ok(None);
                }
                continue;
            }
        }
        if !remote && (!can_infer || local.is_some() || dir.memory_waiting.contains(&target)) {
            continue;
        }
        if !admission::still_bound(conn, owner, thread, &target, dir)? {
            if occupied == 0 {
                admission::pause(
                    conn,
                    owner,
                    thread,
                    &mut goal,
                    "成员或模型接收方已变化，请核对后再执行。",
                )?;
                return Ok(None);
            }
            continue;
        }
        if !group.agent_ids.contains(&target) {
            halt(conn, owner, thread, &mut goal, UNAVAILABLE)?;
            return Ok(None);
        }
        let cmd = ConversationCommand {
            owner: owner.into(),
            thread: thread.into(),
            action: ConversationAction::StartGoal as i32,
            text: plan::prompt_for(&goal, i)?,
            target,
            ..Default::default()
        };
        let seq = if remote {
            let Some(agent) = available(&group, dir, &cmd.target) else {
                halt(conn, owner, thread, &mut goal, UNAVAILABLE)?;
                return Ok(None);
            };
            let busy: bool = conn
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM chat_waiting WHERE owner=? AND peer=?)",
                    params![owner, agent.device_id],
                    |r| r.get(0),
                )
                .map_err(db)?;
            if busy {
                continue;
            }
            let request: String = conn
                .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
                .map_err(db)?;
            remote::send_turn(conn, &cmd, &request, agent)?;
            conn.query_row(
                "SELECT seq FROM chat_waiting WHERE owner=? AND request=?",
                params![owner, request],
                |r| r.get(0),
            )
            .map_err(db)?
        } else {
            if !group.home_device_id.is_empty()
                && !record::<ChatAgent>(conn, owner, &format!("agent/{}", cmd.target))?
                    .account_visible()
            {
                halt(conn, owner, thread, &mut goal, UNAVAILABLE)?;
                return Ok(None);
            }
            let job = queue(conn, &cmd, true)?.ok_or(DB)?;
            let seq = job.sequence;
            local = Some(job);
            seq
        };
        let (name, started): (String, u32) = conn
            .query_row(
                "SELECT name,created FROM chat_messages WHERE owner=? AND thread=? AND seq=?",
                params![owner, thread, seq],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .map_err(db)?;
        let deadline = if remote {
            goal.deadline.min(started.saturating_add(remote::DEADLINE))
        } else {
            goal.deadline
        };
        goal.steps[i].dispatches.push(GoalDispatch {
            sequence: seq,
            member_id: cmd.target,
            name,
            started,
            deadline: deadline.max(started),
            ..Default::default()
        });
        goal.steps[i].pending_seq = seq;
        goal.steps[i].attempts = goal.steps[i].attempts.checked_add(1).ok_or(DB)?;
        occupied += 1;
    }
    if goal != previous {
        goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
        let first = goal
            .steps
            .iter()
            .map(|s| s.pending_seq)
            .find(|&seq| seq != 0)
            .unwrap_or(0);
        persist(conn, owner, thread, &goal, true, first)?;
    }
    Ok(local)
}

impl ConversationStore {
    pub fn group_inference_queue(&self, owner: &str) -> Result<Vec<GroupInferenceSlot>, String> {
        Ok(admission::ordered(&self.conn, owner)?
            .into_iter()
            .map(|(thread, g)| GroupInferenceSlot {
                goal_id: g.id,
                generation: g.generation,
                thread,
                objective: g.objective,
                urgent: g.execution_limits.is_some_and(|l| l.urgent),
                running: g.steps.iter().any(|s| s.pending_seq > 0),
                paused: g.paused,
            })
            .collect())
    }

    pub fn active_goal_for_job(&self, job: &ChatJob) -> Result<Option<String>, String> {
        if !job.thread.starts_with("group/") && !job.private_goal {
            return Ok(None);
        }
        Ok(get(&self.conn, &job.owner, &job.thread)?
            .filter(|g| g.steps.iter().any(|s| s.pending_seq == job.sequence))
            .map(|g| g.id))
    }

    /// A different login must never resume previously scheduled model calls.
    /// Leave a read-only terminal record and enqueue any remote cancellation
    /// under the original account.
    pub fn stop_account_goals(&mut self, owner: &str) -> Result<(), String> {
        self.reviews.retain(|(user, _), _| user != owner);
        let tx = self.conn.transaction().map_err(db)?;
        groups::handoff::logout(&tx, owner)?;
        let pending = tx
            .prepare(
                "SELECT thread FROM chat_goals
                 WHERE owner=? AND active=1 AND authority=1",
            )
            .map_err(db)?
            .query_map([owner], |r| r.get::<_, String>(0))
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        for thread in pending {
            let mut goal = load_run(&tx, owner, &thread)?;
            halt(&tx, owner, &thread, &mut goal, STOPPED)?;
        }
        tx.commit().map_err(db)
    }

    pub fn poll_goals(
        &mut self,
        owner: &str,
        dir: &GroupDirectory,
        mut can_infer: bool,
    ) -> Result<Option<ChatJob>, String> {
        self.retire_expired_reviews();
        let tx = self.conn.transaction().map_err(db)?;
        let work = admission::ordered(&tx, owner)?;
        let mut next = None;
        for (thread, goal) in work {
            let before: u32 = goal.steps.iter().map(|s| s.attempts).sum();
            if let Some(job) = advance(&tx, owner, &thread, dir, can_infer)? {
                next = Some(job);
                can_infer = false;
            }
            if get(&tx, owner, &thread)?
                .is_some_and(|g| g.steps.iter().map(|s| s.attempts).sum::<u32>() > before)
            {
                admission::served(
                    &tx,
                    owner,
                    &thread,
                    goal.execution_limits.is_some_and(|l| l.urgent),
                )?;
            }
        }
        tx.commit().map_err(db)?;
        Ok(next)
    }

    pub fn chat_cancelled(&self, job: &ChatJob) -> Result<bool, String> {
        self.conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM chat_messages
                 WHERE owner=? AND thread=? AND seq=? AND state=?)",
                params![
                    job.owner,
                    job.thread,
                    job.sequence,
                    ChatState::ReplyStopped as i32
                ],
                |r| r.get(0),
            )
            .map_err(db)
    }
}
