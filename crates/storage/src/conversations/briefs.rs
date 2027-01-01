//! Local, one-shot goal review. Candidate bindings and unsubmitted forms
//! exist only in this writer. A restart drops them, never reopens files.
//! No operation in this module is reachable from a group relay event.
use super::*;
use onagents_core::agent_ui;
use onagents_memory::Exchange;
use onagents_scheduler::{
    brief::{self, Selection},
    goals as plan,
};
use sha2::{Digest, Sha256};

const TTL: u32 = 600;
const UNAVAILABLE: &str = "请在建群设备核对本次协作资料。";
const STALE: &str = "本次确认已失效，请重新准备目标。";
const CHANGED: &str = "成员或资料已变化，请放弃本次确认后重新选择。";
const DESIGN_FAILED: &str = "成员未能生成有效的问题，请放弃本次确认后重试。";

pub(super) struct Review {
    preview: GoalReview,
    files: Option<Selection>,
    snapshot: Vec<(String, u32)>,
}

pub struct DesignJob {
    pub owner: String,
    pub thread: String,
    pub id: String,
    pub objective: String,
    pub agent: ChatAgent,
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS goal_approvals(
            owner TEXT NOT NULL, thread TEXT NOT NULL, review TEXT NOT NULL,
            revision INTEGER NOT NULL, approved INTEGER NOT NULL, bindings BLOB NOT NULL,
            source_count INTEGER NOT NULL, recalled INTEGER NOT NULL, answered INTEGER NOT NULL,
            PRIMARY KEY(owner,review));
        CREATE TABLE IF NOT EXISTS goal_material(
            owner TEXT NOT NULL, thread TEXT NOT NULL, goal_id TEXT NOT NULL, body TEXT NOT NULL,
            PRIMARY KEY(owner,thread));
        CREATE TABLE IF NOT EXISTS goal_memory(
            owner TEXT NOT NULL, thread TEXT NOT NULL, revision INTEGER NOT NULL,
            seq INTEGER NOT NULL, body TEXT NOT NULL, PRIMARY KEY(owner,thread,seq));",
    )
    .map_err(db)
}

pub(super) fn terminal(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &ChatGoal,
) -> Result<(), String> {
    conn.execute(
        "DELETE FROM goal_material WHERE owner=? AND thread=? AND goal_id=?",
        params![owner, thread, goal.id],
    )
    .map_err(db)?;
    if goal.state() != GoalState::GoalSucceeded || goal.accepted {
        return Ok(());
    }
    let group: ChatGroup = record(conn, owner, thread)?;
    let seq = goal.steps.last().ok_or(DB)?.result_seq;
    let reply = conn
        .query_row(
            "SELECT body FROM chat_messages WHERE owner=? AND thread=? AND seq=? AND state=0",
            params![owner, thread, seq],
            |r| r.get::<_, String>(0),
        )
        .map_err(db)?;
    // Retain the latest edition per goal in the optional group recall.
    for prior in goal.editions.iter().filter(|v| v.result_seq != seq) {
        conn.execute(
            "DELETE FROM goal_memory WHERE owner=? AND thread=? AND seq=?",
            params![owner, thread, prior.result_seq],
        )
        .map_err(db)?;
    }
    let exchange = Exchange {
        task: seq,
        user: goal.objective.clone(),
        assistant: reply,
    }
    .abbreviated();
    let text = format!("目标　{}\n成果　{}", exchange.user, exchange.assistant);
    conn.execute(
        "INSERT OR REPLACE INTO goal_memory VALUES(?,?,?,?,?)",
        params![owner, thread, group.revision, seq, text],
    )
    .map_err(db)?;
    conn.execute(
        "DELETE FROM goal_memory WHERE owner=?1 AND thread=?2 AND seq NOT IN (
            SELECT seq FROM goal_memory WHERE owner=?1 AND thread=?2 AND revision=?3
            ORDER BY seq DESC LIMIT 3)",
        params![owner, thread, group.revision],
    )
    .map_err(db)?;
    Ok(())
}

pub(super) fn material(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal_id: &str,
) -> Result<Option<String>, String> {
    conn.query_row(
        "SELECT body FROM goal_material WHERE owner=? AND thread=? AND goal_id=?",
        params![owner, thread, goal_id],
        |r| r.get(0),
    )
    .optional()
    .map_err(db)
}

fn memory(conn: &Connection, owner: &str, thread: &str, revision: u32) -> Result<String, String> {
    let mut stmt = conn.prepare("SELECT body FROM goal_memory WHERE owner=? AND thread=? AND revision=? ORDER BY seq DESC LIMIT 3").map_err(db)?;
    let entries = stmt
        .query_map(params![owner, thread, revision], |r| r.get::<_, String>(0))
        .map_err(db)?
        .collect::<rusqlite::Result<Vec<_>>>()
        .map_err(db)?;
    Ok(entries.join("\n\n"))
}

fn snapshot(
    conn: &Connection,
    owner: &str,
    group: &ChatGroup,
) -> Result<Vec<(String, u32)>, String> {
    group
        .agent_ids
        .iter()
        .filter(|id| !id.starts_with("remote/"))
        .map(|id| {
            let agent: ChatAgent = record(conn, owner, &format!("agent/{id}"))?;
            Ok((id.clone(), agent.revision))
        })
        .collect()
}

fn scope(
    conn: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<ChatGroup, String> {
    let group: ChatGroup = record(conn, &cmd.owner, &cmd.thread)?;
    if !cmd.thread.starts_with("group/")
        || group.archived
        || (!group.home_device_id.is_empty() && group.home_device_id != dir.local)
    {
        return Err(UNAVAILABLE.into());
    }
    goals::check_roster(
        &group,
        cmd.allow_consult,
        cmd.goal_options.as_ref().is_some_and(|o| o.ask),
    )?;
    groups::handoff::writable(conn, &cmd.owner, &cmd.thread)?;
    if goals::active(conn, &cmd.owner, &cmd.thread)? || groups::busy(conn, &cmd.owner, &cmd.thread)?
    {
        return Err(goals::ACTIVE.into());
    }
    goals::team(conn, &cmd.owner, &group, dir)?;
    Ok(group)
}

fn replay(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    digest: &[u8; 32],
) -> Result<bool, String> {
    if !key(id) || !key(&cmd.owner) || !cmd.thread.starts_with("group/") || cmd.thread.len() > 72 {
        return Err(INVALID.into());
    }
    let old = conn
        .query_row(
            "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
            params![cmd.owner, id],
            |r| r.get::<_, Vec<u8>>(0),
        )
        .optional()
        .map_err(db)?;
    match old {
        Some(saved) if saved == digest => Ok(true),
        Some(_) => Err(INVALID.into()),
        None => Ok(false),
    }
}

fn receipt(conn: &Connection, owner: &str, id: &str, digest: &[u8; 32]) -> Result<(), String> {
    conn.execute(
        "INSERT INTO chat_receipts VALUES(?,?,?)",
        params![owner, id, digest],
    )
    .map_err(db)?;
    Ok(())
}

impl ConversationStore {
    pub(super) fn retire_expired_reviews(&mut self) {
        let at = now();
        self.reviews.retain(|_, r| r.preview.expires > at);
    }

    pub(super) fn preview(&self, owner: &str, thread: &str) -> Option<GoalReview> {
        self.reviews
            .get(&(owner.into(), thread.into()))
            .filter(|r| r.preview.expires > now())
            .map(|r| r.preview.clone())
    }

    pub fn prepare_goal(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        dir: &GroupDirectory,
        inspect: impl FnOnce(&[String]) -> Result<Selection, String>,
    ) -> Result<Option<DesignJob>, String> {
        if replay(&self.conn, cmd, id, digest)? {
            return Ok(None);
        }
        let objective = cmd.text.trim().to_owned();
        let options = cmd.goal_options.as_ref().ok_or(INVALID)?;
        if cmd.action() != ConversationAction::PrepareGoal
            || objective.is_empty()
            || !valid_text(&objective, plan::MAX_OBJECTIVE)
            || (!options.ask
                && !options.recall
                && options.paths.is_empty()
                && options.group_memory_revision == 0)
            || cmd.allow_files
            || cmd.skip_questions
            || cmd.answer.is_some()
        {
            return Err(INVALID.into());
        }
        if let Some(limits) = &cmd.execution_limits {
            goals::admission::validate(limits)?;
        }
        let scope_key = (cmd.owner.clone(), cmd.thread.clone());
        self.retire_expired_reviews();
        if self.reviews.contains_key(&scope_key) || self.reviews.len() >= 8 {
            return Err("请先处理已有的协作确认。".into());
        }
        let g = scope(&self.conn, cmd, dir)?;
        let identity: String = self
            .conn
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        let members = snapshot(&self.conn, &cmd.owner, &g)?;
        let files = inspect(&options.paths)?;
        let mut preview = GoalReview {
            id: identity.clone(),
            objective: objective.clone(),
            group_revision: g.revision,
            expires: now().saturating_add(TTL),
            sources: files.manifest(),
            recall: options.recall,
            group_memory: group_memory::select(
                &self.conn,
                &cmd.owner,
                &cmd.thread,
                options.group_memory_revision,
            )?,
            designing: options.ask,
            allow_consult: cmd.allow_consult,
            execution_limits: cmd.execution_limits,
            ..Default::default()
        };
        if options.recall {
            preview.memory = memory(&self.conn, &cmd.owner, &cmd.thread, g.revision)?;
        }
        let design = if options.ask {
            let local = members
                .iter()
                .find(|(id, _)| id == &g.lead)
                .or_else(|| members.first())
                .ok_or("请先在群里加入一位本机智能体。")?;
            let agent: ChatAgent = record(&self.conn, &cmd.owner, &format!("agent/{}", local.0))?;
            if cmd
                .execution_limits
                .as_ref()
                .is_some_and(|l| l.external_usd_cents.is_some())
                && !dir.free_local_agents.contains(&agent.id)
            {
                return Err(
                    "本机提问使用的接口费用未知。请选择本机模型、关闭提问或明确允许未知价格。"
                        .into(),
                );
            }
            preview.designer = member(&agent)?.name.clone();
            Some(DesignJob {
                owner: cmd.owner.clone(),
                thread: cmd.thread.clone(),
                id: identity,
                agent,
                objective,
            })
        } else {
            None
        };
        receipt(&self.conn, &cmd.owner, id, digest)?;
        self.reviews.insert(
            scope_key,
            Review {
                preview,
                files: Some(files),
                snapshot: members,
            },
        );
        Ok(design)
    }

    pub fn finish_design(&mut self, job: &DesignJob, result: Result<String, String>) {
        let Some(r) = self
            .reviews
            .get_mut(&(job.owner.clone(), job.thread.clone()))
        else {
            return;
        };
        if !r.preview.designing || job.id != r.preview.id || r.preview.expires <= now() {
            return;
        }
        r.preview.designing = false;
        match result.and_then(|s| agent_ui::parse(job.id.clone(), &s)) {
            Ok(value) => r.preview.surface = Some(value),
            Err(_) => {
                r.preview.error = DESIGN_FAILED.into();
                r.files = None;
            }
        }
    }

    pub fn discard_goal(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<(), String> {
        if replay(&self.conn, cmd, id, digest)? {
            return Ok(());
        }
        let scope_key = (cmd.owner.clone(), cmd.thread.clone());
        if cmd.action() != ConversationAction::DiscardGoal
            || self
                .reviews
                .get(&scope_key)
                .is_none_or(|r| r.preview.id != cmd.goal_id)
        {
            return Err(STALE.into());
        }
        receipt(&self.conn, &cmd.owner, id, digest)?;
        self.reviews.remove(&scope_key);
        Ok(())
    }

    pub fn approve_goal(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        dir: &GroupDirectory,
        read: impl FnOnce(Selection) -> Result<Vec<String>, String>,
    ) -> Result<(), String> {
        if replay(&self.conn, cmd, id, digest)? {
            return Ok(());
        }
        let scope_key = (cmd.owner.clone(), cmd.thread.clone());
        let review = self.reviews.get_mut(&scope_key).ok_or(STALE)?;
        let preview = &review.preview;
        if cmd.action() != ConversationAction::ApproveGoal
            || cmd.goal_options.is_some()
            || cmd.goal_id != preview.id
            || preview.expires <= now()
            || preview.designing
            || !preview.error.is_empty()
        {
            return Err(STALE.into());
        }
        let g = scope(&self.conn, cmd, dir)?;
        if preview.group_revision != g.revision
            || (preview.group_memory.is_some()
                && preview.group_memory
                    != group_memory::current(&self.conn, &cmd.owner, &cmd.thread)?)
            || snapshot(&self.conn, &cmd.owner, &g)? != review.snapshot
        {
            return Err(CHANGED.into());
        }
        // A valid answer is data. It never supplies or implies file access.
        let answer = match (&preview.surface, &cmd.answer, cmd.skip_questions) {
            (Some(surface), Some(event), false) => agent_ui::context(surface, event)?,
            (Some(_), None, true) => String::new(),
            (None, None, false) if preview.designer.is_empty() => String::new(),
            _ => return Err("请先回答本次目标的问题。".into()),
        };
        if cmd.allow_files == preview.sources.is_empty() {
            return Err("文件读取需要针对本次清单单独确认。".into());
        }
        let files = review.files.as_ref().ok_or(STALE)?;
        if preview.sources != files.manifest() {
            return Err(CHANGED.into());
        }

        // Commit the precise binding digest *before* the first content byte.
        // We deliberately keep paths, raw answers and revision capabilities
        // out of the audit table. A consumed grant is never reconstructed.
        let fingerprint = Sha256::digest(serde_json::to_vec(files).map_err(|_| DB)?);
        self.conn
            .execute(
                "INSERT INTO goal_approvals VALUES(?,?,?,?,?,?,?,?,?)",
                params![
                    cmd.owner,
                    cmd.thread,
                    preview.id,
                    g.revision,
                    now(),
                    &fingerprint[..],
                    preview.sources.len(),
                    !preview.memory.is_empty() || preview.group_memory.is_some(),
                    cmd.answer.is_some()
                ],
            )
            .map_err(db)?;
        let selection = review.files.take().ok_or(STALE)?;
        // No retry after I/O failure. A changed source needs a new review.
        review.preview.error = CHANGED.into();
        let documents = if cmd.allow_files {
            read(selection)?
        } else {
            Vec::new()
        };
        if documents.len() != review.preview.sources.len() {
            return Err(CHANGED.into());
        }
        let note = review
            .preview
            .group_memory
            .as_ref()
            .map_or("", |item| item.text.as_str());
        let material = brief::reviewed_context(&answer, &review.preview.memory, note, &documents);
        let start = ConversationCommand {
            action: ConversationAction::StartGoal as i32,
            owner: cmd.owner.clone(),
            thread: cmd.thread.clone(),
            text: review.preview.objective.clone(),
            allow_consult: review.preview.allow_consult,
            execution_limits: review.preview.execution_limits,
            ..Default::default()
        };
        let tx = self.conn.transaction().map_err(db)?;
        goals::begin_with_preparation(
            &tx,
            &start,
            id,
            dir,
            &g,
            u32::from(!review.preview.designer.is_empty()),
        )?;
        if !material.is_empty() {
            tx.execute(
                "INSERT INTO goal_material(owner,thread,goal_id,body) VALUES(?,?,?,?)",
                params![cmd.owner, cmd.thread, id, material],
            )
            .map_err(db)?;
        }
        groups::publish_if_shared(&tx, &cmd.owner, &cmd.thread)?;
        receipt(&tx, &cmd.owner, id, digest)?;
        tx.commit().map_err(db)?;
        self.reviews.remove(&scope_key);
        Ok(())
    }
}
