//! Private, single-writer chat history. A user send and its pending reply are
//! committed together. A crash interrupts pending replies, never replays them.
use super::{db, lease, now, DB};
use onagents_core::{device::valid_name, model_hint, wire::*};
use prost::Message;
use rusqlite::{params, Connection, OptionalExtension};
use std::{collections::HashSet, fs::File, path::Path};

mod agent_tool;
mod archive;
pub(crate) mod attachments;
mod briefs;
mod citations;
pub mod device_name;
mod facts;
pub(crate) mod group_memo;
mod group_memory;
pub mod harnesses;
pub use briefs::DesignJob;
mod goals;
pub mod groups;
pub mod inspection;
pub mod remote;
pub(crate) mod resume;
mod search;
pub mod settings;
mod tool_access;
use groups::GroupDirectory;

const PAGE: usize = 16;
const INVALID: &str = "会话内容已变更，请刷新后重试。";
const INTERRUPTED: &str = "上次生成已中断，消息已保留。";

pub struct ConversationStore {
    conn: Connection,
    attachments: std::cell::RefCell<attachments::Exchange>,
    reviews: std::collections::HashMap<(String, String), briefs::Review>,
    _lease: Option<File>,
}

pub struct ChatJob {
    pub private_goal: bool,
    pub owner: String,
    pub thread: String,
    pub sequence: u32,
    pub agent: ChatAgent,
    pub history: Vec<ChatMessage>,
    pub facts: Vec<SavedFact>,
    pub text: String,
    pub memo: String,
}

fn key(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 64
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
}

fn valid_text(s: &str, max: usize) -> bool {
    !s.contains('\0') && s.chars().count() <= max
}

fn member(agent: &ChatAgent) -> Result<&Member, String> {
    let m = agent.member.as_ref().ok_or(INVALID)?;
    if !key(&agent.id)
        || !valid_name(&m.name)
        || m.avatar > 4
        || m.instructions.trim().is_empty()
        || !valid_text(&m.instructions, 700)
        || !valid_name(&agent.role)
        || !matches!(agent.style.as_str(), "auto" | "concise" | "detailed")
        || ChatBackend::try_from(agent.backend).is_err()
        || agent.tuning.as_ref().is_some_and(|p| {
            !p.valid()
                || (agent.backend() == ChatBackend::DeviceApi && !p.api)
                || (agent.backend() == ChatBackend::DeviceGguf && p.api)
        })
    {
        return Err("请检查名称、职责、行为指令和模型选项。".into());
    }
    Ok(m)
}

fn record<T: Default + Message>(conn: &Connection, owner: &str, thread: &str) -> Result<T, String> {
    let bytes: Vec<u8> = conn
        .query_row(
            "SELECT profile FROM chat_threads WHERE owner=?1 AND thread=?2",
            params![owner, thread],
            |row| row.get(0),
        )
        .optional()
        .map_err(db)?
        .ok_or(INVALID)?;
    T::decode(&bytes[..]).map_err(|_| DB.into())
}

fn put(
    conn: &Connection,
    owner: &str,
    thread: &str,
    before: u32,
    profile: Vec<u8>,
) -> Result<(), String> {
    if before == 0 {
        let count: usize = conn.query_row(
            "SELECT count(*) FROM chat_threads WHERE owner=? AND substr(thread,1,6)=substr(?,1,6)",
            params![owner,thread], |r| r.get(0),
        ).map_err(db)?;
        if count >= 64 {
            return Err("每个账户在本机最多可创建 64 个智能体和 64 个群组。".into());
        }
    }
    let changed = if before == 0 {
        conn.execute("INSERT OR IGNORE INTO chat_threads(owner,thread,profile,revision) VALUES(?,?,?,1)",
            params![owner,thread,profile])
    } else {
        conn.execute("UPDATE chat_threads SET profile=?,revision=revision+1 WHERE owner=? AND thread=? AND revision=?",
            params![profile,owner,thread,before])
    }.map_err(db)?;
    if changed != 1 {
        return Err(INVALID.into());
    }
    Ok(())
}

fn save_agent(conn: &Connection, cmd: &ConversationCommand) -> Result<(), String> {
    let owner = &cmd.owner;
    let mut agent = cmd.agent.clone().ok_or(INVALID)?;
    member(&agent)?;
    if cmd.thread != format!("agent/{}", agent.id) {
        return Err(INVALID.into());
    }
    let before = agent.revision;
    if before == 0 && !agent.harness_id.is_empty() {
        return Err("请从所属设备选择 Harness。".into());
    }
    if before != 0 {
        // An old editor or remote projection can change a name without
        // implicitly changing privacy settings or model-specific limits.
        let previous = record::<ChatAgent>(conn, owner, &cmd.thread)?;
        agent.harness_id = previous.harness_id;
        if !cmd.edit_tuning {
            agent.tuning = if previous.backend == agent.backend {
                previous.tuning
            } else {
                None
            };
        }
        agent.hidden_from_account = agent.hidden_from_account.or(previous.hidden_from_account);
        agent.allow_remote_settings = agent
            .allow_remote_settings
            .or(previous.allow_remote_settings);
    }
    if !agent.account_visible() && agent.allow_remote_settings == Some(true) {
        agent.allow_remote_settings = Some(false);
    }
    agent.revision = before.checked_add(1).ok_or(INVALID)?;
    put(
        conn,
        owner,
        &format!("agent/{}", agent.id),
        before,
        agent.encode_to_vec(),
    )
}

fn message_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<ChatMessage> {
    Ok(ChatMessage {
        sequence: r.get(0)?,
        created: r.get(1)?,
        author: r.get(2)?,
        name: r.get(3)?,
        avatar: r.get(4)?,
        text: r.get(5)?,
        state: r.get(6)?,
        target: r.get(7)?,
        memo_summary: r.get(8).unwrap_or_default(),
        ..Default::default()
    })
}

fn read_messages(
    conn: &Connection,
    owner: &str,
    thread: &str,
    before: u32,
) -> Result<(Vec<ChatMessage>, bool), String> {
    let mut statement = conn
        .prepare(
            "SELECT seq,created,author,name,avatar,body,state,target,memo_summary FROM chat_messages
        WHERE owner=?1 AND thread=?2 AND (?3=0 OR seq<?3) ORDER BY seq DESC LIMIT ?4",
        )
        .map_err(db)?;
    let mut rows = statement
        .query_map(params![owner, thread, before, PAGE + 1], message_row)
        .map_err(db)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(db)?;
    let more = rows.len() > PAGE;
    rows.truncate(PAGE);
    rows.reverse();
    Ok((rows, more))
}

fn queue(
    conn: &Connection,
    cmd: &ConversationCommand,
    inference: bool,
) -> Result<Option<ChatJob>, String> {
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    let text = cmd.text.trim();
    if text.is_empty() || !valid_text(text, 1500) {
        return Err("消息需包含 1 至 1500 个字符。".into());
    }
    let target = if let Some(id) = thread.strip_prefix("agent/") {
        if !key(id) || (!cmd.target.is_empty() && id != cmd.target) {
            return Err(INVALID.into());
        }
        id
    } else if thread.starts_with("group/") {
        let group: ChatGroup = record(conn, owner, thread)?;
        if !cmd.target.is_empty() && !group.agent_ids.contains(&cmd.target) {
            return Err("选择的智能体不在这个群里。".into());
        }
        &cmd.target
    } else {
        return Err(INVALID.into());
    };
    let agent: Option<ChatAgent> = if target.is_empty() {
        None
    } else {
        if !inference {
            return Err("当前设备暂时无法生成回复。".into());
        }
        let busy: bool = conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM chat_messages WHERE state=1)",
                [],
                |r| r.get(0),
            )
            .map_err(db)?;
        if busy {
            return Err("本机有一条回复正在生成，请稍候。".into());
        }
        Some(record(conn, owner, &format!("agent/{target}"))?)
    };
    let mut history = groups::history(conn, cmd)?;
    // ACP private goals run in an isolated session. Only a revision may
    // carry its explicitly requested previous edition to that provider.
    let private_goal =
        thread.starts_with("agent/") && cmd.action() == ConversationAction::StartGoal;
    if private_goal
        && agent.as_ref().is_some_and(|a| !a.harness_id.is_empty())
        && goals::get(conn, owner, thread)?.is_none_or(|g| g.revision_request.is_empty())
    {
        history.clear();
    }
    let facts = facts::resolve(conn, cmd, agent.as_ref(), &mut history)?;
    // Goal steps are internal handoffs. Only the original objective
    // and the members' answers belong in the visible transcript.
    if cmd.action() != ConversationAction::StartGoal {
        conn.execute(
            "INSERT INTO chat_messages(owner,thread,created,body,target) VALUES(?,?,?,?,?)",
            params![owner, thread, now(), text, target],
        )
        .map_err(db)?;
        conn.execute(
            "UPDATE chat_threads SET draft='' WHERE owner=? AND thread=?",
            params![owner, thread],
        )
        .map_err(db)?;
    }
    let Some(agent) = agent else { return Ok(None) };
    let m = member(&agent)?;
    conn.execute("INSERT INTO chat_messages(owner,thread,created,author,name,avatar,state) VALUES(?,?,?,?,?,?,1)",
        params![owner,thread,now(),agent.id,m.name,m.avatar]).map_err(db)?;
    let sequence = conn.last_insert_rowid().try_into().map_err(|_| DB)?;
    if !facts.is_empty() {
        facts::separate_reply(conn, cmd, sequence)?;
    }
    let memo = if thread.starts_with("group/") {
        let target_local = if target.is_empty() {
            cmd.target.as_str()
        } else {
            target
        };
        group_memo::context_for(
            conn,
            owner,
            thread,
            target_local,
            group_memo::memo_cap(cmd.action() == ConversationAction::StartGoal),
        )?
    } else {
        String::new()
    };
    Ok(Some(ChatJob {
        private_goal,
        owner: owner.clone(),
        thread: thread.clone(),
        sequence,
        facts,
        agent,
        history,
        text: text.to_owned(),
        memo,
    }))
}

impl ConversationStore {
    pub fn open(path: &Path) -> Result<Self, String> {
        let (conn, lease) = lease::open(path)?;
        #[cfg(unix)]
        if lease.is_some() {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))
                .map_err(|_| DB)?;
        }
        conn.execute_batch(
            "PRAGMA synchronous=FULL;
             CREATE TABLE IF NOT EXISTS chat_threads(
                owner TEXT NOT NULL, thread TEXT NOT NULL, profile BLOB NOT NULL, revision INTEGER NOT NULL,
                draft TEXT NOT NULL DEFAULT '', unread INTEGER NOT NULL DEFAULT 0,
                UNIQUE(owner,thread));
             CREATE TABLE IF NOT EXISTS chat_messages(
                seq INTEGER PRIMARY KEY AUTOINCREMENT, owner TEXT NOT NULL, thread TEXT NOT NULL,
                created INTEGER NOT NULL, author TEXT NOT NULL DEFAULT '', name TEXT NOT NULL DEFAULT '',
                avatar INTEGER NOT NULL DEFAULT 0, body TEXT NOT NULL DEFAULT '',
                state INTEGER NOT NULL DEFAULT 0, target TEXT NOT NULL DEFAULT '');
             CREATE INDEX IF NOT EXISTS chat_page ON chat_messages(owner,thread,seq);
             CREATE INDEX IF NOT EXISTS chat_by_owner ON chat_messages(owner,seq);
             CREATE UNIQUE INDEX IF NOT EXISTS one_reply ON chat_messages(state) WHERE state=1;
             CREATE TABLE IF NOT EXISTS chat_prefs(owner TEXT PRIMARY KEY, data BLOB NOT NULL);
             CREATE TABLE IF NOT EXISTS chat_selection(owner TEXT PRIMARY KEY, thread TEXT NOT NULL);
             CREATE TABLE IF NOT EXISTS chat_receipts(
                owner TEXT NOT NULL, id TEXT NOT NULL, digest BLOB NOT NULL, PRIMARY KEY(owner,id));"
        ).map_err(db)?;
        let has_memo_summary: bool = conn.query_row("SELECT EXISTS(SELECT 1 FROM pragma_table_info('chat_messages') WHERE name='memo_summary')", [], |r| r.get(0)).map_err(db)?;
        if !has_memo_summary {
            conn.execute(
                "ALTER TABLE chat_messages ADD COLUMN memo_summary TEXT NOT NULL DEFAULT ''",
                [],
            )
            .map_err(db)?;
        }
        let has_rate_limit_detail: bool = conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM pragma_table_info('chat_messages') WHERE name='rate_limit_detail')",
            [], |r| r.get(0),
        ).map_err(db)?;
        if !has_rate_limit_detail {
            conn.execute(
                "ALTER TABLE chat_messages ADD COLUMN rate_limit_detail TEXT",
                [],
            )
            .map_err(db)?;
        }
        citations::initialize(&conn)?;
        facts::initialize(&conn)?;
        group_memory::initialize(&conn)?;
        agent_tool::initialize(&conn)?;
        group_memo::initialize(&conn)?;
        remote::initialize(&conn)?;
        harnesses::initialize(&conn)?;
        harnesses::models::initialize(&conn)?;
        settings::initialize(&conn)?;
        tool_access::initialize(&conn)?;
        inspection::initialize(&conn)?;
        device_name::initialize(&conn)?;
        conn.execute(
            "UPDATE chat_messages SET state=2,body=? WHERE state=1",
            [INTERRUPTED],
        )
        .map_err(db)?;
        briefs::initialize(&conn)?;
        resume::initialize(&conn)?;
        goals::initialize(&conn)?;
        groups::initialize(&conn)?;
        Ok(Self {
            conn,
            reviews: Default::default(),
            attachments: Default::default(),
            _lease: lease,
        })
    }

    /// A replay never reserves another model call. Save the command receipt
    /// in the same transaction as its effects.
    pub fn apply(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        inference: bool,
    ) -> Result<Option<ChatJob>, String> {
        self.apply_with_directory(cmd, id, digest, inference, &GroupDirectory::default())
    }

    pub fn apply_with_directory(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        inference: bool,
        directory: &GroupDirectory,
    ) -> Result<Option<ChatJob>, String> {
        let action = ConversationAction::try_from(cmd.action).map_err(|_| INVALID)?;
        if cmd.resume_edit.is_some()
            && !matches!(
                action,
                ConversationAction::UpdateChatResume | ConversationAction::ReadChat
            )
            || cmd.resume_draft_base.is_some() && action != ConversationAction::SaveDraft
            || action == ConversationAction::ReadChat
                && cmd
                    .resume_edit
                    .as_ref()
                    .is_some_and(|e| e.operation != "preview")
        {
            return Err(INVALID.into());
        }
        if !cmd.agent_directory_bookmark.is_empty()
            || !cmd.tool_approval_id.is_empty()
            || cmd.approve_tool
            || cmd.search.is_some()
            || (cmd.citation.is_some() != (action == ConversationAction::SendCitation))
        {
            return Err(INVALID.into());
        }
        if cmd.fact_selection.is_some()
            && (action != ConversationAction::SendChat || !cmd.thread.starts_with("agent/"))
        {
            return Err(INVALID.into());
        }
        if (cmd.memo_main.is_some() != (action == ConversationAction::SaveGroupMemoMain))
            || (cmd.memo_work.is_some() != (action == ConversationAction::SaveGroupMemoWork))
            || (!cmd.memo_doc_id.is_empty() != (action == ConversationAction::ReadGroupMemoDoc))
            || (action != ConversationAction::SetGroupMemoEnabled && cmd.memo_enabled)
            || (cmd.tool_policy.is_some() != (action == ConversationAction::SaveAgentToolPolicy))
            || (cmd.tool_permission.is_some()
                != (action == ConversationAction::SetDeviceToolPermission))
        {
            return Err(INVALID.into());
        }
        if action == ConversationAction::SourceFact {
            if !key(&cmd.owner)
                || !cmd.thread.strip_prefix("agent/").is_some_and(key)
                || cmd.fact.is_none()
            {
                return Err(INVALID.into());
            }
            return Ok(None);
        }
        if action == ConversationAction::ReadGroupMemoDoc {
            if !key(&cmd.owner)
                || !cmd.thread.strip_prefix("group/").is_some_and(key)
                || cmd.memo_doc_id.is_empty()
                || cmd.memo_doc_id.len() > 32
            {
                return Err(INVALID.into());
            }
            return Ok(None);
        }
        if !key(&cmd.owner) || id.is_empty() || id.len() > 96 || cmd.thread.len() > 72 {
            return Err(INVALID.into());
        }
        let tx = self.conn.transaction().map_err(db)?;
        let args = params![cmd.owner, id];
        if action != ConversationAction::ReadChat {
            let old: Option<Vec<u8>> = tx
                .query_row(
                    "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                    args,
                    |r| r.get(0),
                )
                .optional()
                .map_err(db)?;
            if let Some(old) = old {
                if old != digest {
                    return Err(INVALID.into());
                }
                return Ok(None);
            }
        }
        resume::before_send(&tx, cmd)?;
        let mut job = None;
        if !cmd.thread.is_empty()
            && !matches!(
                action,
                ConversationAction::SaveAgent | ConversationAction::SaveGroup
            )
            && !tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM chat_threads WHERE owner=? AND thread=?)",
                    params![cmd.owner, cmd.thread],
                    |row| row.get::<_, bool>(0),
                )
                .map_err(db)?
        {
            return Err(INVALID.into());
        }
        if cmd.thread.starts_with("group/")
            && !matches!(
                action,
                ConversationAction::ReadChat
                    | ConversationAction::SaveDraft
                    | ConversationAction::UpdateChatResume
            )
        {
            groups::handoff::writable(&tx, &cmd.owner, &cmd.thread)?;
        }
        match action {
            ConversationAction::UpdateChatResume => resume::edit(&tx, cmd, directory)?,
            // A decision belongs to one live Host call, never a replayable receipt.
            ConversationAction::DecideAgentTool | ConversationAction::SearchChat => {
                return Err(INVALID.into())
            }
            ConversationAction::SendCitation => {
                job = citations::send(&tx, cmd, id, inference, directory)?
            }
            ConversationAction::SetTaskSync
            | ConversationAction::CheckTaskCopies
            | ConversationAction::DeleteTaskCopies => {
                return Err("请在支持任务同步的桌面设备上调整。".into());
            }
            ConversationAction::TransferGroup => {
                if self
                    .reviews
                    .contains_key(&(cmd.owner.clone(), cmd.thread.clone()))
                {
                    return Err("请先结束本群的资料审核。".into());
                }
                groups::handoff::begin(&tx, cmd, directory)?;
            }
            ConversationAction::ReadChat => {
                if cmd.goal_id.is_empty()
                    && cmd.before == 0
                    && !cmd.thread.is_empty()
                    && groups::reading::mark(&tx, cmd)?
                {
                    tx.execute(
                        "UPDATE chat_threads SET unread=0 WHERE owner=? AND thread=? AND unread>0",
                        params![cmd.owner, cmd.thread],
                    )
                    .map_err(db)?;
                }
            }
            ConversationAction::SourceFact => unreachable!("handled as read-only"),
            ConversationAction::SaveFact | ConversationAction::RemoveFact => {
                facts::change(&tx, cmd)?
            }
            ConversationAction::SaveAgent => save_agent(&tx, cmd)?,
            ConversationAction::FetchAgentSettings | ConversationAction::UpdateAgentSettings => {
                return Err("请先连接智能体的所属设备。".into());
            }
            ConversationAction::SaveGroup => groups::save(&tx, cmd, directory)?,
            ConversationAction::SetGroupMemory => group_memory::replace(&tx, cmd, directory)?,
            ConversationAction::SetGroupMemoEnabled
            | ConversationAction::SaveGroupMemoMain
            | ConversationAction::SaveGroupMemoWork => {
                group_memo::user_command(&tx, cmd, id, directory)?;
            }
            ConversationAction::ReadGroupMemoDoc => unreachable!("handled as read-only"),
            ConversationAction::SaveAgentToolPolicy
            | ConversationAction::SetDeviceToolPermission => {
                agent_tool::user_command(&tx, cmd, directory)?;
            }
            ConversationAction::SaveDraft => {
                resume::write_draft(&tx, cmd, directory)?;
                if !valid_text(&cmd.text, 1500)
                    || tx
                        .execute(
                            "UPDATE chat_threads SET draft=? WHERE owner=? AND thread=?",
                            params![cmd.text, cmd.owner, cmd.thread],
                        )
                        .map_err(db)?
                        != 1
                {
                    return Err(INVALID.into());
                }
            }
            ConversationAction::SendChat
            | ConversationAction::StartGoal
            | ConversationAction::ReviseGoal
            | ConversationAction::AcceptGoal
                if cmd.thread.starts_with("group/") =>
            {
                job = groups::local_submit(&tx, cmd, id, inference, directory)?;
            }
            ConversationAction::StartGoal
            | ConversationAction::ReviseGoal
            | ConversationAction::AcceptGoal => {
                let roster = goals::roster(&tx, &cmd.owner, &cmd.thread)?;
                if action == ConversationAction::StartGoal {
                    goals::begin(&tx, cmd, id, directory, &roster)?;
                } else {
                    goals::editions::decide(&tx, cmd, &roster, directory)?;
                }
            }
            ConversationAction::StopGoal => goals::stop(&tx, cmd)?,
            ConversationAction::AdjustGoal => goals::adjust(&tx, cmd, directory)?,
            ConversationAction::SendChat => {
                if goals::active(&tx, &cmd.owner, &cmd.thread)? {
                    return Err(goals::ACTIVE.into());
                }
                job = queue(&tx, cmd, inference)?;
            }
            ConversationAction::SavePreferences => {
                let prefs = cmd.preferences.as_ref().ok_or(INVALID)?;
                if !prefs.display_name.is_empty() && !valid_name(&prefs.display_name) {
                    return Err(INVALID.into());
                }
                tx.execute(
                    "INSERT OR REPLACE INTO chat_prefs(owner,data) VALUES(?,?)",
                    params![cmd.owner, prefs.encode_to_vec()],
                )
                .map_err(db)?;
            }
            ConversationAction::PrepareGoal
            | ConversationAction::ApproveGoal
            | ConversationAction::DiscardGoal => {
                return Err("此设备无法准备协作材料。".into());
            }
            ConversationAction::CancelReply => return Err("需由执行这条回复的服务停止。".into()),
        }
        if action == ConversationAction::SendChat {
            resume::clear_sent_draft(&tx, cmd, directory)?;
        }
        if !cmd.thread.is_empty()
            && cmd.before == 0
            && cmd.goal_id.is_empty()
            // A display acknowledgement can arrive after switching threads.
            && cmd.visible_through.unwrap_or_default() == 0
            && cmd.resume_edit.is_none()
            && matches!(
                action,
                ConversationAction::ReadChat
                    | ConversationAction::SaveAgent
                    | ConversationAction::SaveGroup
            )
        {
            // Polling does not keep rewriting the same selection.
            tx.execute(
                "INSERT INTO chat_selection(owner,thread) VALUES(?,?)
                 ON CONFLICT(owner) DO UPDATE SET thread=excluded.thread WHERE thread<>excluded.thread",
                params![cmd.owner, cmd.thread],
            ).map_err(db)?;
        }
        if action != ConversationAction::ReadChat {
            tx.execute(
                "INSERT INTO chat_receipts(owner,id,digest) VALUES(?,?,?)",
                params![cmd.owner, id, digest],
            )
            .map_err(db)?;
        }
        tx.commit().map_err(db)?;
        if matches!(
            action,
            ConversationAction::SetGroupMemory | ConversationAction::SaveGroup
        ) {
            let key = (cmd.owner.clone(), cmd.thread.clone());
            if self
                .preview(&cmd.owner, &cmd.thread)
                .is_some_and(|p| p.group_memory.is_some())
            {
                self.reviews.remove(&key);
            }
        }
        Ok(job)
    }

    pub fn tool_policy_for(&self, owner: &str, agent_id: &str) -> Result<AgentToolPolicy, String> {
        agent_tool::policy_for_agent(&self.conn, owner, agent_id)
    }

    pub fn device_tool_permission(&self, owner: &str) -> Result<DeviceToolPermission, String> {
        agent_tool::permission_for(&self.conn, owner)
    }

    pub fn send_agent_tool_envelope(
        &self,
        owner: &str,
        peer: &str,
        body: &[u8],
    ) -> Result<(), String> {
        agent_tool::enqueue_envelope(&self.conn, owner, peer, body)
    }

    pub fn finish(&mut self, job: &ChatJob, result: Result<String, String>) -> Result<(), String> {
        let (text, state) = match result {
            Ok(text) if text.len() <= 32 * 1024 && !text.trim().is_empty() => {
                (text, ChatState::Posted)
            }
            // Never persist arbitrary model or transport errors, nor disclose
            // the owner's policy to a group or a remote sender.
            Err(error)
                if job.thread.starts_with("agent/")
                    && onagents_core::model_hint::private_chat(&error) =>
            {
                (error, ChatState::ReplyFailed)
            }
            _ => (
                "本次回复未完成，请检查模型或网络后重试。".into(),
                ChatState::ReplyFailed,
            ),
        };
        self.resolve(job, &text, state)
    }

    /// Store the Host's sanitized request snapshot separately from the static
    /// failure text. Late completions must not overwrite another diagnostic.
    pub fn record_rate_limit(&self, job: &ChatJob, detail: &str) -> Result<(), String> {
        if job.thread.strip_prefix("agent/") != Some(job.agent.id.as_str())
            || !key(&job.agent.id)
            || detail.is_empty()
            || !valid_text(detail, 2048)
        {
            return Ok(());
        }
        self.conn
            .execute(
                "UPDATE chat_messages SET rate_limit_detail=?1
             WHERE owner=?2 AND thread=?3 AND seq=?4 AND author=?5
               AND state=?6 AND body=?7 AND rate_limit_detail IS NULL",
                params![
                    detail,
                    job.owner,
                    job.thread,
                    job.sequence,
                    job.agent.id,
                    ChatState::ReplyFailed as i32,
                    model_hint::RATE_LIMIT
                ],
            )
            .map_err(db)?;
        Ok(())
    }

    pub fn cancel(&mut self, job: &ChatJob) -> Result<(), String> {
        self.resolve(job, "已停止回复。", ChatState::ReplyStopped)
    }

    fn resolve(&mut self, job: &ChatJob, text: &str, state: ChatState) -> Result<(), String> {
        let tx = self.conn.transaction().map_err(db)?;
        let (body, memo_summary) = if job.thread.starts_with("group/") && state == ChatState::Posted
        {
            group_memo::apply_agent_reply(
                &tx,
                &job.owner,
                &job.thread,
                job.sequence,
                &job.agent.id,
                text,
            )?
        } else {
            (text.to_owned(), String::new())
        };
        let n=tx.execute("UPDATE chat_messages SET body=?,state=?,memo_summary=? WHERE owner=? AND thread=? AND seq=? AND state=1",
            params![body,state as i32,memo_summary,job.owner,job.thread,job.sequence]).map_err(db)?;
        if n != 1 {
            return Err(INVALID.into());
        }
        if state != ChatState::ReplyStopped {
            tx.execute(
                "UPDATE chat_threads SET unread=unread+1 WHERE owner=? AND thread=?",
                params![job.owner, job.thread],
            )
            .map_err(db)?;
        }
        groups::publish_if_shared(&tx, &job.owner, &job.thread)?;
        tx.commit().map_err(db)
    }

    pub fn view(&self, owner: &str, thread: &str, before: u32) -> Result<ConversationView, String> {
        let mut view = ConversationView {
            thread: thread.into(),
            supports_group_controllers: true,
            supports_goal_controls: true,
            supports_group_transfer: true,
            last_thread: self
                .conn
                .query_row(
                    "SELECT thread FROM chat_selection WHERE owner=?",
                    [owner],
                    |r| r.get(0),
                )
                .optional()
                .map_err(db)?
                .unwrap_or_default(),
            ..Default::default()
        };
        if !owner.is_empty() {
            view.tool_permission = Some(agent_tool::permission_for(&self.conn, owner)?);
        }
        if let Some(agent_id) = thread.strip_prefix("agent/") {
            view.tool_policy = Some(agent_tool::policy_for_agent(&self.conn, owner, agent_id)?);
        }
        let mut stmt = self
            .conn
            .prepare(
                "SELECT thread,profile,unread,
              CASE WHEN t.thread LIKE 'group/%' THEN coalesce((SELECT max(m.seq)
                FROM chat_messages m WHERE m.owner=t.owner AND m.thread=t.thread),0) END
              FROM chat_threads t WHERE owner=? ORDER BY rowid",
            )
            .map_err(db)?;
        let mut rows = stmt.query([owner]).map_err(db)?;
        while let Some(r) = rows.next().map_err(db)? {
            let id: String = r.get(0).map_err(db)?;
            let profile: Vec<u8> = r.get(1).map_err(db)?;
            if id.starts_with("agent/") {
                view.agents
                    .push(ChatAgent::decode(&profile[..]).map_err(|_| DB)?);
            } else if id.starts_with("remote/") {
                if thread == id {
                    view.remote_agent = Some(AccountAgent::decode(&profile[..]).map_err(|_| DB)?);
                    view.remote_settings = settings::result(&self.conn, owner, thread)?;
                }
            } else {
                view.groups
                    .push(ChatGroup::decode(&profile[..]).map_err(|_| DB)?);
                view.group_tails.insert(id.clone(), r.get(3).map_err(db)?);
            }
            let unread: u32 = r.get(2).map_err(db)?;
            if unread > 0 {
                view.unread.insert(id, unread);
            }
        }
        if let Some((busy, pending)) = self
            .conn
            .query_row(
                "SELECT thread,seq FROM chat_messages WHERE owner=?1 AND
                 (state=1 OR (state=?2 AND thread=?3)) ORDER BY (thread=?3) DESC LIMIT 1",
                params![owner, ChatState::RemotePending as i32, thread],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(db)?
        {
            view.busy_thread = busy;
            view.pending = pending;
        }
        if let Some(raw) = self
            .conn
            .query_row("SELECT data FROM chat_prefs WHERE owner=?", [owner], |r| {
                r.get::<_, Vec<u8>>(0)
            })
            .optional()
            .map_err(db)?
        {
            view.preferences = Some(ChatPreferences::decode(&raw[..]).map_err(|_| DB)?);
        }
        if !thread.is_empty() {
            view.draft = self
                .conn
                .query_row(
                    "SELECT draft FROM chat_threads WHERE owner=? AND thread=?",
                    params![owner, thread],
                    |r| r.get(0),
                )
                .optional()
                .map_err(db)?
                .ok_or(INVALID)?;
            (view.messages, view.has_more) = read_messages(&self.conn, owner, thread, before)?;
            // Only the originating device knows whether the peer has
            // acknowledged delivery. Never put queue state in a group post.
            if view
                .messages
                .iter()
                .any(|m| m.state() == ChatState::RemotePending)
            {
                view.queued_messages = self
                    .conn
                    .prepare(
                        "SELECT w.seq FROM chat_waiting w WHERE w.owner=?1 AND w.thread=?2
                     AND EXISTS(SELECT 1 FROM chat_outbox o WHERE o.owner=w.owner
                     AND o.peer=w.peer AND o.request=w.request AND o.kind=?3) ORDER BY w.seq",
                    )
                    .map_err(db)?
                    .query_map(params![owner, thread, remote::CHAT_KIND], |row| row.get(0))
                    .map_err(db)?
                    .collect::<rusqlite::Result<_>>()
                    .map_err(db)?;
            }
            citations::mark(&self.conn, owner, &mut view.messages)?;
            if thread.starts_with("agent/") && before == 0 {
                view.facts = Some(facts::book(&self.conn, owner, thread, &view.messages)?);
            }
            // Only the local private view gets diagnostics. Shared row decoders
            // also serve inference history, citations and search.
            if let Some(agent) = thread.strip_prefix("agent/") {
                for row in &mut view.messages {
                    if row.state() == ChatState::ReplyFailed
                        && row.text == model_hint::RATE_LIMIT
                        && row.author == agent
                    {
                        row.rate_limit_detail = self
                            .conn
                            .prepare_cached(
                                "SELECT rate_limit_detail FROM chat_messages
                             WHERE owner=? AND thread=? AND seq=?",
                            )
                            .map_err(db)?
                            .query_row(params![owner, thread, row.sequence], |r| {
                                r.get::<_, Option<String>>(0)
                            })
                            .map_err(db)?
                            .unwrap_or_default();
                    }
                }
            }
            if thread.starts_with("group/") {
                if before == 0 {
                    view.group_memory = group_memory::current(&self.conn, owner, thread)?;
                }
                view.transfer = groups::handoff::status(&self.conn, owner, thread)?;
            }
            if thread.starts_with("group/") || thread.starts_with("agent/") {
                view.goal = goals::editions::for_view(&self.conn, owner, thread)?;
                goals::editions::links(&self.conn, owner, thread, &mut view.messages)?;
                if thread.starts_with("group/")
                    && view
                        .goal
                        .as_ref()
                        .is_none_or(|g| g.state() != GoalState::GoalActive)
                {
                    view.review = self.preview(owner, thread);
                }
            }
        }
        Ok(view)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub(super) fn agent(id: &str) -> ConversationCommand {
        ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SaveAgent.into(),
            thread: format!("agent/{id}"),
            agent: Some(ChatAgent {
                id: id.into(),
                member: Some(Member {
                    name: "阿墨".into(),
                    instructions: "校对".into(),
                    avatar: 1,
                }),
                role: "编辑".into(),
                style: "auto".into(),
                ..Default::default()
            }),
            ..Default::default()
        }
    }
    pub(super) fn send(thread: &str, text: &str) -> ConversationCommand {
        ConversationCommand {
            owner: "user-a".into(),
            thread: thread.into(),
            text: text.into(),
            action: ConversationAction::SendChat.into(),
            ..Default::default()
        }
    }
    #[test]
    fn inference_overrides_survive_legacy_edits_but_not_backend_changes_or_explicit_reset() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        let tuning = AgentTuning {
            api: true,
            model_id: "a".repeat(64),
            temperature_tenths: 12,
            max_input: 10000,
            max_output: 256,
        };
        let mut cmd = agent("writer");
        cmd.edit_tuning = true;
        cmd.agent.as_mut().unwrap().tuning = Some(tuning.clone());
        db.apply(&cmd, "new", &[1; 32], true).unwrap();
        db.apply(&cmd, "new", &[1; 32], true).unwrap();
        let read = |db: &ConversationStore| db.view("user-a", "", 0).unwrap().agents.pop().unwrap();
        assert_eq!(read(&db).tuning.as_ref(), Some(&tuning));
        assert!(db.view("user-b", "", 0).unwrap().agents.is_empty());

        cmd.edit_tuning = false;
        let agent = cmd.agent.as_mut().unwrap();
        agent.revision = 1;
        agent.tuning = None;
        agent.role = "文字助手".into();
        db.apply(&cmd, "rename", &[2; 32], true).unwrap();
        assert_eq!(read(&db).tuning.as_ref(), Some(&tuning));
        cmd.agent.as_mut().unwrap().revision = 2;
        cmd.agent.as_mut().unwrap().backend = ChatBackend::DeviceGguf.into();
        db.apply(&cmd, "switch", &[3; 32], true).unwrap();
        assert_eq!(read(&db).tuning, None);

        cmd.edit_tuning = true;
        cmd.agent.as_mut().unwrap().revision = 3;
        cmd.agent.as_mut().unwrap().tuning = Some(tuning);
        assert!(db.apply(&cmd, "bad", &[4; 32], true).is_err());
        let local = cmd.agent.as_mut().unwrap().tuning.as_mut().unwrap();
        local.api = false;
        local.max_input = 1024;
        db.apply(&cmd, "local", &[5; 32], true).unwrap();
        assert!(read(&db).tuning.is_some());
        cmd.agent.as_mut().unwrap().revision = 4;
        cmd.agent.as_mut().unwrap().tuning = None;
        db.apply(&cmd, "reset", &[6; 32], true).unwrap();
        assert!(read(&db).tuning.is_none());
    }

    #[test]
    fn selection_and_stop_are_scoped_and_stale_writes_cannot_create_ghost_threads() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        let mut mismatched = agent("one");
        mismatched.thread = "agent/two".into();
        assert!(db.apply(&mismatched, "a", &[1; 32], true).is_err());
        assert!(db
            .apply(&send("agent/", "orphan"), "b", &[2; 32], true)
            .is_err());
        assert!(db.view("user-a", "", 0).unwrap().agents.is_empty());
        db.apply(&agent("one"), "a", &[1; 32], false).unwrap();
        db.apply(&agent("two"), "b", &[2; 32], false).unwrap();
        let mut read = ConversationCommand {
            owner: "user-a".into(),
            thread: "agent/one".into(),
            ..Default::default()
        };
        db.apply(&read, "select", &[0; 32], false).unwrap();
        read.thread = "agent/two".into();
        read.before = 1;
        db.apply(&read, "earlier", &[0; 32], false).unwrap();
        assert_eq!(db.view("user-a", "", 0).unwrap().last_thread, "agent/one");
        assert!(db.view("user-b", "", 0).unwrap().last_thread.is_empty());
        let job = db
            .apply(&send("agent/one", "hello"), "post", &[3; 32], true)
            .unwrap()
            .unwrap();
        db.cancel(&job).unwrap();
        assert!(db.finish(&job, Ok("late".into())).is_err());
        let page = db.view("user-a", "agent/one", 0).unwrap();
        assert_eq!(page.messages[1].state(), ChatState::ReplyStopped);
        assert!(page.unread.is_empty());
        assert_eq!(page.pending, 0);
    }

    #[test]
    fn private_chat_allows_only_exact_static_recovery_hints() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        db.apply(&agent("one"), "a", &[1; 32], false).unwrap();
        let quota = "模型接口返回 HTTP 429。模型接口限流，请稍后重试或查看服务额度。";
        for (key, error, allowed) in [
            ("b", AgentTuning::INPUT_LIMIT.to_string(), true),
            ("c", AgentTuning::OUTPUT_LIMIT.to_string(), true),
            ("d", format!("{}secret", AgentTuning::OUTPUT_LIMIT), false),
            ("e", "请先在本机安装并验证模型。".into(), true),
            (
                "f",
                "无法连接模型接口，请检查地址与网络后重试。".into(),
                true,
            ),
            ("g", quota.into(), true),
            ("h", format!("{quota}secret"), false),
            ("i", "模型接口返回 HTTP 429。secret".into(), false),
        ] {
            let job = db
                .apply(&send("agent/one", "问题"), key, &[2; 32], true)
                .unwrap()
                .unwrap();
            db.finish(&job, Err(error.clone())).unwrap();
            db.record_rate_limit(&job, "模型：test").unwrap();
            let view = db.view("user-a", "agent/one", 0).unwrap();
            let last = view.messages.last().unwrap();
            assert_eq!(last.state(), ChatState::ReplyFailed);
            assert_eq!(last.text == error, allowed, "{key}");
            assert!(!last.text.contains("secret"));
            assert_eq!(!last.rate_limit_detail.is_empty(), error == quota);
        }
    }

    #[test]
    fn rate_limit_detail_survives_reopen_only_in_matching_private_view() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("conversations.sqlite3");
        let mut db = ConversationStore::open(&path).unwrap();
        db.apply(&agent("one"), "create", &[1; 32], true).unwrap();
        let mut other = agent("one");
        other.owner = "user-b".into();
        db.apply(&other, "create", &[1; 32], true).unwrap();
        let command = send("agent/one", "问题");
        let mut job = db.apply(&command, "ask", &[2; 32], true).unwrap().unwrap();
        db.record_rate_limit(&job, "premature").unwrap();
        db.finish(&job, Err(model_hint::RATE_LIMIT.into())).unwrap();
        job.owner = "user-b".into();
        db.record_rate_limit(&job, "other account").unwrap();
        job.owner = "user-a".into();
        job.thread = "group/one".into();
        db.record_rate_limit(&job, "group").unwrap();
        job.thread = "agent/one".into();
        let detail = "服务商：测试\n模型：org/model";
        db.record_rate_limit(&job, detail).unwrap();
        db.record_rate_limit(&job, "late").unwrap();
        drop(db);
        let mut db = ConversationStore::open(&path).unwrap();
        let page = db.view("user-a", "agent/one", job.sequence + 1).unwrap();
        let row = page.messages.last().unwrap();
        assert_eq!(row.text, model_hint::RATE_LIMIT);
        assert_eq!(row.rate_limit_detail, detail);
        assert!(db
            .view("user-b", "agent/one", 0)
            .unwrap()
            .messages
            .is_empty());
        let next = db.apply(&command, "next", &[3; 32], true).unwrap().unwrap();
        assert!(next
            .history
            .iter()
            .all(|m| m.rate_limit_detail.is_empty() && !m.text.contains(detail)));
    }

    #[test]
    fn same_name_does_not_mix_drafts_replies_or_accounts() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        db.apply(&agent("one"), "a", &[1; 32], false).unwrap();
        db.apply(&agent("two"), "b", &[2; 32], false).unwrap();
        let mut draft = send("agent/two", "先放在这里");
        draft.action = ConversationAction::SaveDraft.into();
        db.apply(&draft, "c", &[3; 32], false).unwrap();
        let msg = send("agent/one", "第一轮");
        let job = db.apply(&msg, "d", &[4; 32], true).unwrap().unwrap();
        assert!(db.apply(&msg, "d", &[4; 32], true).unwrap().is_none());
        assert!(db.apply(&msg, "d", &[5; 32], true).is_err());
        assert!(db.apply(&msg, "busy", &[6; 32], true).is_err());
        db.finish(&job, Ok("回复".into())).unwrap();
        assert!(db.finish(&job, Ok("迟到".into())).is_err());
        let second = db
            .apply(&send("agent/one", "第二轮"), "f", &[7; 32], true)
            .unwrap()
            .unwrap();
        assert_eq!(second.history.len(), 2);
        assert_eq!(second.history[1].text, "回复");
        db.finish(&second, Ok("第二轮回复".into())).unwrap();
        let other = db.view("user-a", "agent/two", 0).unwrap();
        assert!(other.messages.is_empty());
        assert_eq!(other.draft, "先放在这里");
        assert!(db.view("user-b", "agent/one", 0).is_err());
        assert!(db.view("user-b", "", 0).unwrap().agents.is_empty());
        assert!(db.apply(&agent("one"), "stale", &[8; 32], false).is_err());
        let mut edit = agent("one");
        edit.agent.as_mut().unwrap().revision = 1;
        edit.agent.as_mut().unwrap().member.as_mut().unwrap().name = "新名字".into();
        db.apply(&edit, "edit", &[9; 32], true).unwrap();
        assert_eq!(
            db.view("user-a", "agent/one", 0).unwrap().messages[1].name,
            "阿墨"
        );
    }

    #[test]
    fn group_notes_never_infer_and_history_is_paged_and_scoped() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        db.apply(&agent("one"), "a", &[1; 32], false).unwrap();
        db.apply(&agent("two"), "b", &[2; 32], false).unwrap();
        let group = ConversationCommand {
            action: ConversationAction::SaveGroup.into(),
            owner: "user-a".into(),
            thread: "group/g".into(),
            group: Some(ChatGroup {
                name: "编辑部".into(),
                id: "g".into(),
                lead: "one".into(),
                agent_ids: vec!["one".into()],
                ..Default::default()
            }),
            ..Default::default()
        };
        db.apply(&group, "c", &[3; 32], false).unwrap();
        let mut msg = send("group/g", "仅记录");
        for i in 0..21 {
            assert!(db
                .apply(&msg, &format!("post-{i}"), &[i; 32], false)
                .unwrap()
                .is_none());
        }
        let newest = db.view("user-a", "group/g", 0).unwrap();
        assert_eq!(newest.messages.len(), PAGE);
        assert!(newest.has_more);
        let older = db
            .view("user-a", "group/g", newest.messages[0].sequence)
            .unwrap();
        assert_eq!(older.messages.len(), 21 - PAGE);
        assert!(!older.has_more);
        msg.target = "two".into();
        assert!(db.apply(&msg, "bad", &[32; 32], true).is_err());
        msg.target = "one".into();
        assert!(db.apply(&msg, "unavailable", &[33; 32], false).is_err());
        let job = db.apply(&msg, "run", &[34; 32], true).unwrap().unwrap();
        assert_eq!(job.agent.id, "one");
        assert!(db
            .view("user-a", "agent/one", 0)
            .unwrap()
            .messages
            .is_empty());
    }

    #[test]
    fn reopening_interrupts_pending_reply_without_replaying_it() {
        let tmp = tempfile::tempdir().unwrap();
        let path = tmp.path().join("conversations.sqlite3");
        let mut store = ConversationStore::open(&path).unwrap();
        assert!(ConversationStore::open(&path).is_err());
        store.apply(&agent("one"), "a", &[1; 32], true).unwrap();
        let msg = send("agent/one", "未完成");
        let job = store.apply(&msg, "send", &[2; 32], true).unwrap().unwrap();
        drop(store);
        let mut store = ConversationStore::open(&path).unwrap();
        let view = store.view("user-a", "agent/one", 0).unwrap();
        assert_eq!(view.messages[1].state(), ChatState::ReplyFailed);
        assert!(store.apply(&msg, "send", &[2; 32], true).unwrap().is_none());
        assert!(store.finish(&job, Ok("旧结果".into())).is_err());
        assert_eq!(view.pending, 0);
    }
}
