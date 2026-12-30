//! One active goal per group, owned by its ordering Host. The next model
//! request and its placeholder are reserved in the same SQLite commit as the
//! step cursor. Other participants receive display-only progress.
use super::*;
pub(super) mod editions;
use onagents_scheduler::goals as plan;

pub(super) const ACTIVE: &str = "本群正在协作，请先完成或停止当前目标。";
const UNAVAILABLE: &str = "有成员暂时无法参与，请检查设备和模型后重新提交。";
const STOPPED: &str = "协作已停止，已完成的内容保留在群中。";
const TIMEOUT: &str = "目标执行已达到 20 分钟上限。";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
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
    if authority {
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
        || !valid_text(&goal.objective, plan::MAX_OBJECTIVE)
        || !valid_text(&goal.error, 240)
        || GoalState::try_from(goal.state).is_err()
        || goal.current as usize > goal.steps.len()
        || goal.steps.len() != group.agent_ids.len() + 1
        || goal.steps.iter().any(|s| {
            !group.agent_ids.contains(&s.member_id)
                || !valid_name(&s.name)
                || GoalRole::try_from(s.role).is_err()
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
                if !dir.online.contains(&p.device_id)
                    || !group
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

pub(super) fn begin(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    dir: &GroupDirectory,
    group: &ChatGroup,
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
    let members = team(conn, &cmd.owner, group, dir)?;
    let mut goal = plan::start(id, &cmd.text, &group.lead, &members, now())?;
    goal.group_revision = group.revision;
    conn.execute(
        "INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,?,?,?)",
        params![
            cmd.owner,
            cmd.thread,
            goal.started,
            format!("协作目标 · {}", goal.objective)
        ],
    )
    .map_err(db)?;
    persist(conn, &cmd.owner, &cmd.thread, &goal, true, 0)
}

fn halt(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
    seq: u32,
    reason: &str,
) -> Result<(), String> {
    if seq != 0 && !ConversationStore::stop_waiting(conn, owner, thread, seq)? {
        let changed = conn
            .execute(
                "UPDATE chat_messages SET body=?,state=?
                 WHERE owner=? AND thread=? AND seq=? AND state=1",
                params![reason, ChatState::ReplyStopped as i32, owner, thread, seq],
            )
            .map_err(db)?;
        if changed == 1 {
            groups::publish_if_shared(conn, owner, thread)?;
        }
    }
    goal.set_state(if reason == STOPPED {
        GoalState::GoalStopped
    } else {
        GoalState::GoalFailed
    });
    goal.error = reason.into();
    persist(conn, owner, thread, goal, true, 0)
}

pub(super) fn stop(conn: &Connection, cmd: &ConversationCommand) -> Result<(), String> {
    let mut goal = get(conn, &cmd.owner, &cmd.thread)?.ok_or(INVALID)?;
    let seq = conn
        .query_row(
            "SELECT pending FROM chat_goals
             WHERE owner=? AND thread=? AND authority=1 AND active=1",
            params![cmd.owner, cmd.thread],
            |r| r.get::<_, u32>(0),
        )
        .optional()
        .map_err(db)?
        .ok_or("只能从建群设备停止当前目标。")?;
    if goal.id != cmd.goal_id {
        return Err(INVALID.into());
    }
    halt(conn, &cmd.owner, &cmd.thread, &mut goal, seq, STOPPED)
}

fn advance(
    conn: &Connection,
    owner: &str,
    thread: &str,
    dir: &GroupDirectory,
    can_infer: bool,
) -> Result<Option<ChatJob>, String> {
    let (mut pending, raw) = conn
        .query_row(
            "SELECT pending,goal FROM chat_goals WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| Ok((r.get::<_, u32>(0)?, r.get::<_, Vec<u8>>(1)?)),
        )
        .map_err(db)?;
    let mut goal = ChatGoal::decode(raw.as_slice()).map_err(|_| DB)?;
    if pending != 0 {
        let (state, text) = conn
            .query_row(
                "SELECT state,body FROM chat_messages WHERE owner=? AND thread=? AND seq=?",
                params![owner, thread, pending],
                |r| Ok((r.get::<_, i32>(0)?, r.get::<_, String>(1)?)),
            )
            .map_err(db)?;
        match ChatState::try_from(state).map_err(|_| DB)? {
            ChatState::Generating | ChatState::RemotePending => {
                if now() >= goal.deadline {
                    halt(conn, owner, thread, &mut goal, pending, TIMEOUT)?;
                }
                return Ok(None);
            }
            ChatState::Posted => {
                plan::complete_step(&mut goal, pending, &text)?;
                if goal.state() == GoalState::GoalSucceeded && goal.group_revision != 0 {
                    goal.editions.push(GoalEdition {
                        result_seq: pending,
                        request: std::mem::take(&mut goal.revision_request),
                        ..Default::default()
                    });
                }
                pending = 0;
                persist(conn, owner, thread, &goal, true, 0)?;
                if goal.state() == GoalState::GoalSucceeded {
                    return Ok(None);
                }
            }
            state => {
                let reason = if state == ChatState::ReplyStopped {
                    STOPPED
                } else {
                    UNAVAILABLE
                };
                halt(conn, owner, thread, &mut goal, 0, reason)?;
                return Ok(None);
            }
        }
    }
    if now() >= goal.deadline {
        halt(conn, owner, thread, &mut goal, pending, TIMEOUT)?;
        return Ok(None);
    }
    let group = record::<ChatGroup>(conn, owner, thread)?;
    if !group.home_device_id.is_empty() && dir.local.is_empty() {
        return Ok(None);
    }
    let step = goal.steps.get(goal.current as usize).ok_or(DB)?;
    if !group.agent_ids.contains(&step.member_id)
        || group.archived
        || (!group.home_device_id.is_empty() && group.home_device_id != dir.local)
    {
        halt(conn, owner, thread, &mut goal, 0, UNAVAILABLE)?;
        return Ok(None);
    }
    let remote = step.member_id.starts_with("remote/");
    if !remote && !can_infer {
        return Ok(None);
    }
    let cmd = ConversationCommand {
        owner: owner.to_owned(),
        thread: thread.into(),
        action: ConversationAction::StartGoal as i32,
        target: step.member_id.clone(),
        text: plan::prompt(&goal)?,
        ..Default::default()
    };
    let job = if remote {
        let Some(agent) = dir.members.get(&cmd.target).filter(|a| {
            dir.online.contains(&a.device_id)
                && group
                    .participants
                    .iter()
                    .any(|p| p.id == a.id && p.device_id == a.device_id)
        }) else {
            halt(conn, owner, thread, &mut goal, 0, UNAVAILABLE)?;
            return Ok(None);
        };
        let request: String = conn
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        remote::send_turn(conn, &cmd, &request, agent)?;
        None
    } else {
        if !group.home_device_id.is_empty()
            && !record::<ChatAgent>(conn, owner, &format!("agent/{}", cmd.target))?
                .account_visible()
        {
            halt(conn, owner, thread, &mut goal, 0, UNAVAILABLE)?;
            return Ok(None);
        }
        queue(conn, &cmd, true)?
    };
    // A remote send appends transport rows after the chat placeholder.
    let seq = if let Some(job) = &job {
        job.sequence
    } else {
        conn.query_row(
            "SELECT seq FROM chat_waiting WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get::<_, u32>(0),
        )
        .map_err(db)?
    };
    conn.execute(
        "UPDATE chat_goals SET pending=? WHERE owner=? AND thread=?",
        params![seq, owner, thread],
    )
    .map_err(db)?;
    Ok(job)
}

impl ConversationStore {
    /// A different login must never resume previously scheduled model calls.
    /// Leave a read-only terminal record and enqueue any remote cancellation
    /// under the original account.
    pub fn stop_account_goals(&mut self, owner: &str) -> Result<(), String> {
        self.reviews.retain(|(user, _), _| user != owner);
        let tx = self.conn.transaction().map_err(db)?;
        let pending = tx
            .prepare(
                "SELECT thread, pending, goal FROM chat_goals
                 WHERE owner=? AND active=1 AND authority=1",
            )
            .map_err(db)?
            .query_map([owner], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, u32>(1)?,
                    r.get::<_, Vec<u8>>(2)?,
                ))
            })
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        for (thread, seq, raw) in pending {
            let mut goal = ChatGoal::decode(raw.as_slice()).map_err(|_| DB)?;
            halt(&tx, owner, &thread, &mut goal, seq, STOPPED)?;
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
        let work = tx
            .prepare(
                "SELECT thread FROM chat_goals
                 WHERE owner=? AND authority=1 AND active=1 ORDER BY rowid",
            )
            .map_err(db)?
            .query_map([owner], |r| r.get::<_, String>(0))
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        let mut next = None;
        for thread in work {
            if let Some(job) = advance(&tx, owner, &thread, dir, can_infer)? {
                next = Some(job);
                can_infer = false;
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
