//! Durable request/reply state for account devices. The transport handles
//! ciphertext and retries. A delivery acknowledgement is not a model reply.
use super::*;
use serde::{Deserialize, Serialize};

pub const CHAT_KIND: &str = "agent-chat-v1";
pub(super) const DEADLINE: u32 = 300;
const FAILED: &str = "远端智能体未能完成回复，请检查所属设备的模型与网络。";
pub(super) const EXPIRED: &str = "等待远端回复超时，请检查设备连接。";

#[derive(Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Action {
    Ask {
        text: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        group: Option<SharedContext>,
    },
    Reply {
        text: String,
        ok: bool,
        #[serde(default)]
        interrupted: bool,
    },
    Stop,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct SharedContext {
    id: String,
    // Only public names and text. No local keys, model settings or instructions.
    lines: Vec<(String, String)>,
}

impl SharedContext {
    fn valid(&self) -> bool {
        key(&self.id)
            && self.lines.len() <= 16
            && self
                .lines
                .iter()
                .all(|(name, text)| (name.is_empty() || valid_name(name)) && valid_text(text, 3000))
            && self
                .lines
                .iter()
                .map(|(_, t)| t.chars().count())
                .sum::<usize>()
                <= 3000
    }

    fn collect(conn: &Connection, cmd: &ConversationCommand) -> Result<Option<Self>, String> {
        let Some(id) = cmd.thread.strip_prefix("group/") else {
            return Ok(None);
        };
        let history = groups::history(conn, cmd)?;
        let mut budget = 3000;
        let mut lines = Vec::new();
        for message in history.into_iter().rev().take(16) {
            if budget == 0 {
                break;
            }
            let text = message.text.chars().take(budget).collect::<String>();
            budget -= text.chars().count();
            lines.push((message.name, text));
        }
        lines.reverse();
        Ok(Some(Self {
            id: id.into(),
            lines,
        }))
    }

    fn messages(self) -> Vec<ChatMessage> {
        self.lines
            .into_iter()
            .map(|(name, text)| ChatMessage {
                author: if name == "协同备忘录" {
                    "group-memo".to_string()
                } else if name.is_empty() {
                    String::new()
                } else {
                    "group-member".to_string()
                },
                name,
                text,
                ..Default::default()
            })
            .collect()
    }
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Frame {
    request: String,
    agent: String,
    destination: String,
    message: Action,
}

pub struct DispatchItem {
    pub expires: u32,
    pub id: String,
    pub peer: String,
    pub kind: String,
    pub body: Vec<u8>,
}

/// Approved by the receiving Host after resolving a public Agent ID back to
/// its own account catalog. The sender can only provide a bounded text turn.
pub struct IncomingChat {
    pub owner: String,
    pub request: String,
    pub peer: String,
    pub agent_id: String,
    pub text: String,
    pub history: Vec<ChatMessage>,
    pub interrupted: bool,
    pub group: Option<String>,
    pub memo: String,
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    // v18 had a single remote slot per thread. Preserve outstanding envelopes
    // and their exact sequence numbers across the atomic schema upgrade.
    let tx = conn.unchecked_transaction().map_err(db)?;
    let old: bool = tx
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='chat_waiting'
           AND replace(lower(sql),' ','') LIKE '%unique(owner,thread)%')",
            [],
            |r| r.get(0),
        )
        .map_err(db)?;
    if old {
        tx.execute_batch("ALTER TABLE chat_waiting RENAME TO chat_waiting_legacy;")
            .map_err(db)?;
    }
    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS live_receipts(
            owner TEXT NOT NULL,peer TEXT NOT NULL,id TEXT NOT NULL,kind TEXT NOT NULL,expires INTEGER NOT NULL,
            PRIMARY KEY(owner,peer,id,kind)) WITHOUT ROWID;
         CREATE INDEX IF NOT EXISTS live_expiry ON live_receipts(expires);
         CREATE TABLE IF NOT EXISTS chat_outbox(
            id TEXT PRIMARY KEY,owner TEXT NOT NULL,peer TEXT NOT NULL,kind TEXT NOT NULL,
            request TEXT NOT NULL,body BLOB NOT NULL,retry_at INTEGER NOT NULL,expires INTEGER NOT NULL);
         CREATE INDEX IF NOT EXISTS chat_due ON chat_outbox(owner,retry_at);
         CREATE TABLE IF NOT EXISTS chat_waiting(
            owner TEXT NOT NULL,request TEXT NOT NULL,peer TEXT NOT NULL,agent TEXT NOT NULL,
            thread TEXT NOT NULL,seq INTEGER UNIQUE NOT NULL,expires INTEGER NOT NULL,
            PRIMARY KEY(owner,request),UNIQUE(owner,thread,peer));
         CREATE TABLE IF NOT EXISTS chat_incoming(
            owner TEXT NOT NULL,peer TEXT NOT NULL,request TEXT NOT NULL,agent TEXT NOT NULL,
            body TEXT NOT NULL,answer TEXT,state TEXT NOT NULL,expires INTEGER NOT NULL,
            PRIMARY KEY(owner,peer,request));
         CREATE TABLE IF NOT EXISTS chat_shared_context(
            owner TEXT NOT NULL,peer TEXT NOT NULL,request TEXT NOT NULL,context BLOB NOT NULL,
            PRIMARY KEY(owner,peer,request),
            FOREIGN KEY(owner,peer,request) REFERENCES chat_incoming(owner,peer,request) ON DELETE CASCADE);
         CREATE INDEX IF NOT EXISTS chat_job ON chat_incoming(owner,state);
         CREATE INDEX IF NOT EXISTS chat_history ON chat_incoming(owner,peer,agent,state);
         UPDATE chat_incoming SET state='interrupted' WHERE state='running';"
    ).map_err(db)?;
    if old {
        tx.execute_batch(
            "INSERT INTO chat_waiting(owner,request,peer,agent,thread,seq,expires)
            SELECT owner,request,peer,agent,thread,seq,expires FROM chat_waiting_legacy;
            DROP TABLE chat_waiting_legacy;",
        )
        .map_err(db)?;
    }
    tx.commit().map_err(db)
}

fn queue(
    conn: &Connection,
    owner: &str,
    peer: &str,
    request: &str,
    agent: &str,
    message: Action,
) -> Result<(), String> {
    let frame = Frame {
        request: request.into(),
        agent: agent.into(),
        destination: peer.into(),
        message,
    };
    let raw = serde_json::to_vec(&frame).map_err(|_| DB)?;
    enqueue(conn, owner, peer, request, CHAT_KIND, &raw)
}

pub(super) fn enqueue(
    conn: &Connection,
    owner: &str,
    peer: &str,
    request: &str,
    kind: &str,
    raw: &[u8],
) -> Result<(), String> {
    conn.execute(
        "INSERT INTO chat_outbox VALUES(lower(hex(randomblob(16))),?1,?2,?3,?4,?5,0,?6)",
        params![
            owner,
            peer,
            kind,
            request,
            raw,
            now().saturating_add(match kind {
                settings::SETTINGS_KIND => settings::REQUEST_TTL,
                inspection::INSPECTION_KIND => inspection::REQUEST_TTL,
                device_name::DEVICE_NAME_KIND => device_name::REQUEST_TTL,
                harnesses::HARNESS_KIND | harnesses::models::MODEL_KIND => harnesses::REQUEST_TTL,
                _ => DEADLINE,
            })
        ],
    )
    .map_err(db)?;
    Ok(())
}

fn retire(
    conn: &Connection,
    owner: &str,
    request: &str,
    seq: u32,
    body: &str,
    state: ChatState,
) -> Result<(), String> {
    let (final_body, memo_summary) = if state == ChatState::Posted {
        let info: Option<(String, String, String)> = conn
            .query_row(
                "SELECT m.thread, m.author, w.peer FROM chat_messages m JOIN chat_waiting w ON m.seq=w.seq WHERE m.owner=?1 AND m.seq=?2 AND w.request=?3",
                params![owner, seq, request],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()
            .map_err(db)?;
        if let Some((thread, author, peer)) = info {
            if thread.starts_with("group/") {
                let group: ChatGroup = record(conn, owner, &thread)?;
                let public_author = super::groups::public_id(&group, &author).ok();
                let valid_origin = public_author.is_some_and(|pa| {
                    group
                        .participants
                        .iter()
                        .any(|p| p.id == pa && p.device_id == peer)
                });
                if valid_origin {
                    super::group_memo::apply_agent_reply(conn, owner, &thread, seq, &author, body)?
                } else {
                    (body.to_owned(), String::new())
                }
            } else {
                (body.to_owned(), String::new())
            }
        } else {
            (body.to_owned(), String::new())
        }
    } else {
        (body.to_owned(), String::new())
    };
    conn.execute(
        "UPDATE chat_messages SET body=?1,state=?2,memo_summary=?6 WHERE owner=?3 AND seq=?4 AND state=?5",
        params![final_body, state as i32, owner, seq, ChatState::RemotePending as i32, memo_summary],
    )
    .map_err(db)?;
    conn.execute(
        "DELETE FROM chat_waiting WHERE owner=? AND request=?",
        params![owner, request],
    )
    .map_err(db)?;
    conn.execute(
        "DELETE FROM chat_outbox WHERE owner=? AND request=? AND kind=?",
        params![owner, request, CHAT_KIND],
    )
    .map_err(db)?;
    if state != ChatState::ReplyStopped {
        conn.execute(
            "UPDATE chat_threads SET unread=unread+1 WHERE owner=?1 AND thread=(SELECT thread FROM chat_messages WHERE seq=?2 AND owner=?1)",
            params![owner, seq],
        )
        .map_err(db)?;
    }
    let thread: String = conn
        .query_row(
            "SELECT thread FROM chat_messages WHERE owner=? AND seq=?",
            params![owner, seq],
            |r| r.get(0),
        )
        .map_err(db)?;
    groups::publish_if_shared(conn, owner, &thread)
}

impl ConversationStore {
    /// Only a verified, device-signed receipt can retire a delivery.
    pub fn acknowledge_peer(
        &self,
        owner: &str,
        peer: &str,
        id: &str,
        kind: &str,
    ) -> Result<bool, String> {
        if kind == attachments::ATTACHMENT_KIND {
            return Ok(self.attachments.borrow_mut().acknowledge(owner, peer, id));
        }
        self.conn
            .execute(
                "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND id=? AND kind=?",
                params![owner, peer, id, kind],
            )
            .map(|count| count == 1)
            .map_err(db)
    }

    pub fn wake_peer(&self, owner: &str, peer: &str) -> Result<(), String> {
        self.attachments.borrow_mut().wake(owner, peer);
        self.conn
            .execute(
                "UPDATE chat_outbox SET retry_at=0 WHERE owner=? AND peer=?",
                params![owner, peer],
            )
            .map_err(db)?;
        Ok(())
    }

    pub fn received_live(
        &self,
        owner: &str,
        peer: &str,
        id: &str,
        kind: &str,
    ) -> Result<bool, String> {
        self.conn.query_row("SELECT EXISTS(SELECT 1 FROM live_receipts WHERE owner=? AND peer=? AND id=? AND kind=? AND expires>?)",
            params![owner,peer,id,kind,now()], |row|row.get(0)).map_err(db)
    }

    /// The domain tables deduplicate commands themselves. Keep an opaque ID
    /// beyond the maximum signed lifetime as well, so losing an ACK never
    /// reapplies an old group snapshot or settings change.
    pub fn commit_live(&self, owner: &str, peer: &str, id: &str, kind: &str) -> Result<(), String> {
        let at = now();
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        tx.execute("DELETE FROM live_receipts WHERE expires<=?", [at])
            .map_err(db)?;
        tx.execute(
            "INSERT OR IGNORE INTO live_receipts VALUES(?,?,?,?,?)",
            params![owner, peer, id, kind, at.saturating_add(420)],
        )
        .map_err(db)?;
        tx.commit().map_err(db)
    }

    /// Handle the network-backed actions before generic journal writes.
    /// Returns false when the caller should apply the ordinary command.
    pub fn route_chat(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        roster: &AccountDirectory,
    ) -> Result<bool, String> {
        if cmd.thread.starts_with("group/") && cmd.action() == ConversationAction::CancelReply {
            let stopped = self.stop_remote(&cmd.owner, &cmd.thread, cmd.pending)?;
            return Ok(stopped);
        }
        let Some(public_id) = cmd.thread.strip_prefix("remote/") else {
            return Ok(false);
        };
        let peer = roster.devices.iter().find_map(|device| {
            device
                .agents
                .iter()
                .find(|a| a.id == public_id && a.device_id == device.id)
                .map(|a| (device, a))
        });
        match cmd.action() {
            ConversationAction::FetchAgentSettings | ConversationAction::UpdateAgentSettings => {
                let (device, agent) = peer
                    .filter(|(d, _)| roster.ready && d.online && d.id != roster.local_device_id)
                    .ok_or("所属设备未连接，只能查看已公开的资料。")?;
                self.remember_remote(&cmd.owner, agent)?;
                self.request_settings(
                    cmd,
                    id,
                    digest,
                    &roster.local_device_id,
                    &device.id,
                    public_id,
                )?;
                Ok(true)
            }
            // The transaction rechecks both the original and the pinned peer.
            ConversationAction::SendCitation => Ok(false),
            ConversationAction::SendChat => {
                if !roster.ready {
                    return Err("设备目录尚未同步，请稍后再试。".into());
                }
                let (device, agent) = peer.ok_or("所属设备或智能体已不在账号目录中。")?;
                if device.id == roster.local_device_id {
                    return Err("不能向本机发送远端请求。".into());
                }
                self.send_remote(cmd, id, digest, agent)?;
                Ok(true)
            }
            ConversationAction::CancelReply => {
                if !self.stop_remote(&cmd.owner, &cmd.thread, cmd.pending)? {
                    return Err("这条回复已结束。".into());
                }
                Ok(true)
            }
            ConversationAction::ReadChat
            | ConversationAction::UpdateChatResume
            | ConversationAction::SaveDraft
            | ConversationAction::SavePreferences => {
                if let Some((_, profile)) = peer {
                    self.remember_remote(&cmd.owner, profile)?;
                }
                Ok(false)
            }
            _ => Err("不能在这里修改远端智能体。".into()),
        }
    }

    pub fn remember_remote(&self, owner: &str, profile: &AccountAgent) -> Result<(), String> {
        if !key(owner)
            || !key(&profile.id)
            || !key(&profile.device_id)
            || !valid_name(&profile.name)
            || profile.avatar > 4
        {
            return Err(INVALID.into());
        }
        let thread = format!("remote/{}", profile.id);
        let raw = profile.encode_to_vec();
        if let Ok(previous) = record::<AccountAgent>(&self.conn, owner, &thread) {
            if profile.device_id != previous.device_id {
                return Err("智能体的所属设备已变更。".into());
            }
            if profile == &previous {
                return Ok(());
            }
        }
        self.conn
            .execute(
                "INSERT INTO chat_threads(owner,thread,profile,revision) VALUES(?1,?2,?3,1)
            ON CONFLICT(owner,thread) DO UPDATE SET profile=excluded.profile,revision=revision+1",
                params![owner, thread, raw],
            )
            .map_err(db)?;
        Ok(())
    }

    pub fn send_remote(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        agent: &AccountAgent,
    ) -> Result<(), String> {
        if cmd.action() != ConversationAction::SendChat
            || !key(&cmd.owner)
            || !key(id)
            || !cmd.target.is_empty()
            || cmd.thread != format!("remote/{}", agent.id)
        {
            return Err(INVALID.into());
        }
        self.remember_remote(&cmd.owner, agent)?;
        let owner = &cmd.owner;
        let tx = self.conn.transaction().map_err(db)?;
        if let Some(old) = tx
            .query_row(
                "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                params![owner, id],
                |r| r.get::<_, Vec<u8>>(0),
            )
            .optional()
            .map_err(db)?
        {
            return if old == digest {
                Ok(())
            } else {
                Err(INVALID.into())
            };
        }
        resume::before_send(&tx, cmd)?;
        send_turn(&tx, cmd, id, agent)?;
        tx.execute(
            "INSERT INTO chat_receipts VALUES(?,?,?)",
            params![owner, id, digest],
        )
        .map_err(db)?;
        tx.commit().map_err(db)
    }

    pub fn stop_remote(&mut self, owner: &str, thread: &str, seq: u32) -> Result<bool, String> {
        let tx = self.conn.transaction().map_err(db)?;
        let stopped = Self::stop_waiting(&tx, owner, thread, seq)?;
        tx.commit().map_err(db)?;
        Ok(stopped)
    }

    pub(super) fn stop_waiting(
        tx: &Connection,
        owner: &str,
        thread: &str,
        seq: u32,
    ) -> Result<bool, String> {
        let Some((request, peer, agent)) = tx
            .query_row(
                "SELECT request,peer,agent FROM chat_waiting WHERE owner=? AND thread=? AND seq=?",
                params![owner, thread, seq],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                },
            )
            .optional()
            .map_err(db)?
        else {
            return Ok(false);
        };
        retire(
            tx,
            owner,
            &request,
            seq,
            "已停止等待远端回复。",
            ChatState::ReplyStopped,
        )?;
        queue(tx, owner, &peer, &request, &agent, Action::Stop)?;
        Ok(true)
    }

    /// Persist before the first attempt. An unacknowledged send becomes
    /// eligible for a retry after a crash, using the same envelope ID.
    pub fn deliveries(&self, owner: &str, at: u32) -> Result<Vec<DispatchItem>, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let expired = tx
            .prepare("SELECT request,seq FROM chat_waiting WHERE owner=? AND expires<=?")
            .map_err(db)?
            .query_map(params![owner, at], |r| {
                Ok((r.get::<_, String>(0)?, r.get::<_, u32>(1)?))
            })
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        for (request, seq) in expired {
            retire(&tx, owner, &request, seq, EXPIRED, ChatState::ReplyFailed)?;
        }
        tx.execute(
            "DELETE FROM chat_outbox WHERE owner=? AND expires<=?",
            params![owner, at],
        )
        .map_err(db)?;
        let list=tx.prepare("SELECT id,peer,kind,body,expires FROM chat_outbox WHERE owner=? AND retry_at<=? ORDER BY retry_at,rowid LIMIT 8").map_err(db)?
            .query_map(params![owner,at],|r|Ok(DispatchItem{id:r.get(0)?,peer:r.get(1)?,kind:r.get(2)?,body:r.get(3)?,expires:r.get(4)?})).map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>().map_err(db)?;
        for delivery in &list {
            tx.execute(
                "UPDATE chat_outbox SET retry_at=? WHERE id=?",
                params![at.saturating_add(3), delivery.id],
            )
            .map_err(db)?;
        }
        tx.commit().map_err(db)?;
        Ok(list)
    }

    #[cfg(test)]
    pub fn acknowledge_delivery(&self, owner: &str, id: &str) -> Result<(), String> {
        self.conn
            .execute(
                "DELETE FROM chat_outbox WHERE owner=? AND id=?",
                params![owner, id],
            )
            .map_err(db)?;
        Ok(())
    }

    pub fn receive_chat(
        &mut self,
        owner: &str,
        local: &str,
        peer: &str,
        body: &[u8],
        accepts: impl FnOnce(&str) -> bool,
    ) -> Result<bool, String> {
        if !key(owner) || !key(peer) || !key(local) || local == peer || body.len() > 180_000 {
            return Ok(false);
        }
        let Ok(frame) = serde_json::from_slice::<Frame>(body) else {
            return Ok(false);
        };
        let Frame {
            request,
            agent,
            destination,
            message,
        } = frame;
        if destination != local || !key(&request) || !key(&agent) {
            return Ok(false);
        }
        let tx = self.conn.transaction().map_err(db)?;
        match message {
            Action::Ask { text, group } => {
                if text.trim().is_empty()
                    || !valid_text(&text, 1500)
                    || group.as_ref().is_some_and(|g| !g.valid())
                {
                    return Ok(false);
                }
                // Never store a rejected prompt or enqueue it for later. Keep
                // the same receipt as a failed turn so even a replay after
                // relisting cannot start an inference.
                let visible = accepts(&agent);
                let (prompt, state) = if visible {
                    (text.as_str(), "queued")
                } else {
                    ("", "failed")
                };
                let accepted = tx.execute("INSERT OR IGNORE INTO chat_incoming(owner,peer,request,agent,body,state,expires)
                    VALUES(?,?,?,?,?,?,?)",
                    params![owner,peer,request,agent,prompt,state,now().saturating_add(DEADLINE)]).map_err(db)?;
                if accepted == 1 && !visible {
                    queue(
                        &tx,
                        owner,
                        peer,
                        &request,
                        &agent,
                        Action::Reply {
                            text: String::new(),
                            ok: false,
                            interrupted: false,
                        },
                    )?;
                } else if let (1, Some(context)) = (accepted, group) {
                    let bytes = serde_json::to_vec(&context).map_err(|_| DB)?;
                    tx.execute(
                        "INSERT INTO chat_shared_context VALUES(?,?,?,?)",
                        params![owner, peer, request, bytes],
                    )
                    .map_err(db)?;
                }
            }
            Action::Reply {
                text,
                ok,
                interrupted,
            } => {
                if text.len() > 32 * 1024 || text.contains('\0') {
                    return Ok(false);
                }
                let seq=tx.query_row("SELECT seq FROM chat_waiting WHERE owner=? AND request=? AND peer=? AND agent=?",
                    params![owner,request,peer,agent], |r|r.get::<_,u32>(0)).optional().map_err(db)?;
                if let Some(seq) = seq {
                    let (body, state) = if ok && !text.trim().is_empty() {
                        (text.as_str(), ChatState::Posted)
                    } else if interrupted {
                        (
                            "远端服务已中断这次回复，请重新发送。",
                            ChatState::ReplyFailed,
                        )
                    } else {
                        (FAILED, ChatState::ReplyFailed)
                    };
                    retire(&tx, owner, &request, seq, body, state)?;
                }
            }
            Action::Stop => {
                // A reordered stop must also prevent a not-yet-seen request.
                tx.execute(
                    "INSERT INTO chat_incoming(owner,peer,request,agent,body,state,expires)
                    VALUES(?,?,?,?,'','cancelled',?)
                    ON CONFLICT(owner,peer,request) DO UPDATE SET state='cancelled',body=''
                    WHERE agent=excluded.agent AND state IN ('queued','running','interrupted')",
                    params![owner, peer, request, agent, now().saturating_add(DEADLINE)],
                )
                .map_err(db)?;
            }
        }
        tx.execute("DELETE FROM chat_shared_context WHERE owner=? AND peer=? AND request=? AND EXISTS(
            SELECT 1 FROM chat_incoming WHERE owner=?1 AND peer=?2 AND request=?3 AND state='cancelled')",
            params![owner,peer,request]).map_err(db)?;
        tx.execute("DELETE FROM chat_incoming WHERE owner=? AND expires<? AND state IN ('cancelled','failed','retired','shared')",
            params![owner,now().saturating_sub(86400)]).map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(true)
    }

    pub fn incoming_active(&self, job: &IncomingChat) -> Result<bool, String> {
        self.conn.query_row("SELECT EXISTS(SELECT 1 FROM chat_incoming WHERE owner=? AND peer=? AND request=? AND state='running' AND expires>?)",
            params![job.owner,job.peer,job.request,now()],|r|r.get(0)).map_err(db)
    }

    pub fn claim_incoming(&mut self, owner: &str) -> Result<Option<IncomingChat>, String> {
        let tx = self.conn.transaction().map_err(db)?;
        let Some(mut job) = tx
            .query_row(
                "SELECT peer,request,agent,body,state,expires FROM chat_incoming
            WHERE owner=? AND state IN ('queued','interrupted') ORDER BY rowid LIMIT 1",
                [owner],
                |r| {
                    Ok(IncomingChat {
                        owner: owner.to_owned(),
                        peer: r.get(0)?,
                        request: r.get(1)?,
                        agent_id: r.get(2)?,
                        text: r.get(3)?,
                        interrupted: r.get::<_, String>(4)? == "interrupted"
                            || r.get::<_, u32>(5)? <= now(),
                        history: Vec::new(),
                        group: None,
                        memo: String::new(),
                    })
                },
            )
            .optional()
            .map_err(db)?
        else {
            return Ok(None);
        };
        let shared = tx
            .query_row(
                "SELECT context FROM chat_shared_context WHERE owner=? AND peer=? AND request=?",
                params![owner, job.peer, job.request],
                |r| r.get::<_, Vec<u8>>(0),
            )
            .optional()
            .map_err(db)?;
        if let Some(raw) = shared {
            let context: SharedContext = serde_json::from_slice(&raw).map_err(|_| DB)?;
            job.group = Some(context.id.clone());
            job.memo = super::group_memo::context_for(
                &tx,
                &job.owner,
                &format!("group/{}", context.id),
                &job.agent_id,
                900,
            )?;
            job.history = context.messages();
        } else {
            let history=tx.prepare("SELECT body,answer FROM chat_incoming WHERE owner=? AND peer=? AND agent=? AND state='done' ORDER BY rowid DESC LIMIT 8").map_err(db)?
            .query_map(params![owner,job.peer,job.agent_id],|r|Ok((r.get::<_,String>(0)?,r.get::<_,String>(1)?))).map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>().map_err(db)?;
            for (question, answer) in history.into_iter().rev() {
                job.history.push(ChatMessage {
                    text: question,
                    ..Default::default()
                });
                job.history.push(ChatMessage {
                    author: job.agent_id.clone(),
                    name: "助手".into(),
                    text: answer,
                    ..Default::default()
                });
            }
        }
        tx.execute(
            "UPDATE chat_incoming SET state='running' WHERE owner=? AND peer=? AND request=?",
            params![owner, job.peer, job.request],
        )
        .map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(Some(job))
    }

    pub fn finish_incoming(
        &mut self,
        job: &IncomingChat,
        answer: Option<&str>,
    ) -> Result<(), String> {
        let text =
            answer.filter(|s| !s.trim().is_empty() && s.len() <= 32 * 1024 && !s.contains('\0'));
        let tx = self.conn.transaction().map_err(db)?;
        let changed=tx.execute("UPDATE chat_incoming SET state=?,answer=? WHERE owner=? AND peer=? AND request=? AND state='running'",
            params![if job.group.is_some(){"shared"}else if text.is_some(){"done"}else{"failed"},text,job.owner,job.peer,job.request]).map_err(db)?;
        if changed == 1 {
            // Retain exactly the eight most recent completed private turns.
            // Keep short-lived deduplication receipts without older bodies.
            tx.execute(
                "UPDATE chat_incoming SET state='retired',body='',answer=NULL
                WHERE owner=?1 AND peer=?2 AND agent=?3 AND state='done' AND rowid NOT IN
                (SELECT rowid FROM chat_incoming WHERE owner=?1 AND peer=?2 AND agent=?3
                AND state='done' ORDER BY rowid DESC LIMIT 8)",
                params![job.owner, job.peer, job.agent_id],
            )
            .map_err(db)?;
            tx.execute("UPDATE chat_incoming SET body='',answer=NULL WHERE owner=? AND peer=? AND request=?
                AND state IN ('shared','failed')",params![job.owner,job.peer,job.request]).map_err(db)?;
            tx.execute(
                "DELETE FROM chat_shared_context WHERE owner=? AND peer=? AND request=?",
                params![job.owner, job.peer, job.request],
            )
            .map_err(db)?;
            queue(
                &tx,
                &job.owner,
                &job.peer,
                &job.request,
                &job.agent_id,
                Action::Reply {
                    text: text.unwrap_or_default().into(),
                    ok: text.is_some(),
                    interrupted: job.interrupted,
                },
            )?;
        }
        tx.commit().map_err(db)
    }
}

pub(super) fn send_turn(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    agent: &AccountAgent,
) -> Result<(), String> {
    let text = cmd.text.trim();
    if !key(id) || text.is_empty() || !valid_text(text, 1500) {
        return Err(INVALID.into());
    }
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    let group = SharedContext::collect(conn, cmd)?;
    if conn
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM chat_waiting WHERE owner=? AND thread=? AND (?=0 OR peer=?))",
            params![owner, thread,cmd.action()==ConversationAction::StartGoal,agent.device_id],
            |r| r.get::<_, bool>(0),
        )
        .map_err(db)?
    {
        return Err("这段对话正在等待远端回复。".into());
    }
    // Goal steps are internal handoffs. Only the original objective
    // and the members' answers belong in the visible transcript.
    if cmd.action() != ConversationAction::StartGoal {
        conn.execute(
            "INSERT INTO chat_messages(owner,thread,created,body,target) VALUES(?,?,?,?,?)",
            params![owner, thread, now(), text, cmd.target],
        )
        .map_err(db)?;
        super::resume::clear_sent_draft(conn, cmd, &GroupDirectory::default())?;
        conn.execute(
            "UPDATE chat_threads SET draft='' WHERE owner=? AND thread=?",
            params![owner, thread],
        )
        .map_err(db)?;
    }
    conn.execute("INSERT INTO chat_messages(owner,thread,created,author,name,avatar,state) VALUES(?,?,?,?,?,?,?)",
        params![owner,thread,now(),format!("remote/{}",agent.id),agent.name,agent.avatar,ChatState::RemotePending as i32]).map_err(db)?;
    let seq = conn.last_insert_rowid();
    conn.execute(
        "INSERT INTO chat_waiting VALUES(?,?,?,?,?,?,?)",
        params![
            owner,
            id,
            agent.device_id,
            agent.id,
            thread,
            seq,
            now().saturating_add(DEADLINE)
        ],
    )
    .map_err(db)?;
    queue(
        conn,
        owner,
        &agent.device_id,
        id,
        &agent.id,
        Action::Ask {
            group,
            text: text.to_owned(),
        },
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    const OWNER: &str = "shared";
    const THREAD: &str = "remote/editor";

    fn db() -> ConversationStore {
        ConversationStore::open(Path::new(":memory:")).unwrap()
    }

    fn agent() -> AccountAgent {
        AccountAgent {
            id: "editor".into(),
            device_id: "B".into(),
            name: "远端编辑".into(),
            avatar: 3,
        }
    }

    fn listed(id: &str) -> bool {
        id == "editor"
    }

    fn turn() -> ConversationCommand {
        ConversationCommand {
            owner: OWNER.into(),
            thread: THREAD.into(),
            text: "仅在此私聊出现".into(),
            action: ConversationAction::SendChat as i32,
            ..Default::default()
        }
    }

    fn send(a: &mut ConversationStore) -> DispatchItem {
        a.send_remote(&turn(), "turn-1", &[1; 32], &agent())
            .unwrap();
        let mut items = a.deliveries(OWNER, now()).unwrap();
        assert_eq!(items.len(), 1);
        items.pop().unwrap()
    }

    #[test]
    fn known_offline_agent_waits_locally_and_only_its_receipt_retires_the_send() {
        let mut a = db();
        let mut view = AccountDirectory {
            local_device_id: "A".into(),
            devices: vec![AccountDevice {
                id: "B".into(),
                agents: vec![agent()],
                ..Default::default()
            }],
            ..Default::default()
        };
        assert!(a.route_chat(&turn(), "pending", &[1; 32], &view).is_err());
        view.ready = true;
        assert!(a.route_chat(&turn(), "pending", &[1; 32], &view).unwrap());
        let ask = a.deliveries(OWNER, now()).unwrap().pop().unwrap();
        for (owner, peer, kind) in [
            ("other", "B", CHAT_KIND),
            (OWNER, "Z", CHAT_KIND),
            (OWNER, "B", groups::GROUP_KIND),
        ] {
            assert!(!a.acknowledge_peer(owner, peer, &ask.id, kind).unwrap());
        }
        let waiting = a.view(OWNER, THREAD, 0).unwrap();
        assert_ne!(waiting.pending, 0);
        assert_eq!(waiting.queued_messages, vec![waiting.pending]);
        a.wake_peer(OWNER, "B").unwrap();
        assert_eq!(a.deliveries(OWNER, now()).unwrap()[0].id, ask.id);
        assert!(a.acknowledge_peer(OWNER, "B", &ask.id, CHAT_KIND).unwrap());
        let received = a.view(OWNER, THREAD, 0).unwrap();
        assert_eq!(received.pending, waiting.pending);
        assert!(received.queued_messages.is_empty());
        assert!(a.deliveries(OWNER, now() + 10).unwrap().is_empty());
        assert!(!a.received_live(OWNER, "B", &ask.id, CHAT_KIND).unwrap());
        a.commit_live(OWNER, "B", &ask.id, CHAT_KIND).unwrap();
        assert!(a.received_live(OWNER, "B", &ask.id, CHAT_KIND).unwrap());
        assert!(!a.received_live(OWNER, "C", &ask.id, CHAT_KIND).unwrap());
    }

    #[test]
    fn withdrawal_refuses_a_stale_request_without_storing_or_replaying_its_prompt() {
        let (mut a, mut b) = (db(), db());
        let ask = send(&mut a);
        for _ in 0..2 {
            assert!(b
                .receive_chat(OWNER, "B", "A", &ask.body, |_| false)
                .unwrap());
        }
        // Retried after relisting, the original request still has a failed receipt.
        assert!(b.receive_chat(OWNER, "B", "A", &ask.body, listed).unwrap());
        assert!(b.claim_incoming(OWNER).unwrap().is_none());
        let body: String = b
            .conn
            .query_row("SELECT body FROM chat_incoming", [], |r| r.get(0))
            .unwrap();
        assert!(body.is_empty());
        let replies = b.deliveries(OWNER, now()).unwrap();
        assert_eq!(replies.len(), 1);
        assert!(a
            .receive_chat(OWNER, "A", "B", &replies[0].body, |_| false)
            .unwrap());
        let view = a.view(OWNER, THREAD, 0).unwrap();
        assert_eq!(view.pending, 0);
        assert_eq!(
            view.messages.last().unwrap().state(),
            ChatState::ReplyFailed
        );
    }

    #[test]
    fn both_sides_deduplicate_and_check_ownership_before_accepting_a_result() {
        let (mut a, mut b) = (db(), db());
        let ask = send(&mut a);
        a.send_remote(&turn(), "turn-1", &[1; 32], &agent())
            .unwrap();
        assert!(a
            .send_remote(&turn(), "turn-1", &[2; 32], &agent())
            .is_err());
        assert!(a
            .send_remote(&turn(), "turn-2", &[3; 32], &agent())
            .is_err());
        let moved = AccountAgent {
            device_id: "C".into(),
            ..agent()
        };
        assert!(a.remember_remote(OWNER, &moved).is_err());
        assert_eq!(ask.peer, "B");
        assert!(a.deliveries("other", now() + 20).unwrap().is_empty());
        assert!(a.view("other", THREAD, 0).is_err());
        assert!(!b.receive_chat(OWNER, "C", "A", &ask.body, listed).unwrap());
        assert!(!b.receive_chat(OWNER, "B", "B", &ask.body, listed).unwrap());
        assert!(!b.receive_chat(OWNER, "B", "A", b"[]", listed).unwrap());
        for _ in 0..2 {
            assert!(b.receive_chat(OWNER, "B", "A", &ask.body, listed).unwrap());
        }
        assert!(b.claim_incoming("other").unwrap().is_none());
        let job = b.claim_incoming(OWNER).unwrap().unwrap();
        assert!(!job.interrupted && job.history.is_empty() && job.text == turn().text);
        assert!(b.claim_incoming(OWNER).unwrap().is_none());
        b.finish_incoming(&job, Some("第一条")).unwrap();
        b.finish_incoming(&job, Some("第二条")).unwrap();
        b.receive_chat(OWNER, "B", "A", &ask.body, listed).unwrap();
        assert!(b.claim_incoming(OWNER).unwrap().is_none());
        let replies = b.deliveries(OWNER, now()).unwrap();
        assert_eq!(replies.len(), 1);
        let body = &replies[0].body;
        a.receive_chat(OWNER, "A", "impostor", body, listed)
            .unwrap();
        a.receive_chat("other", "A", "B", body, listed).unwrap();
        assert_ne!(a.view(OWNER, THREAD, 0).unwrap().pending, 0);
        for _ in 0..2 {
            a.receive_chat(OWNER, "A", "B", body, listed).unwrap();
        }
        let result = a.view(OWNER, THREAD, 0).unwrap();
        assert_eq!(result.unread[THREAD], 1);
        assert_eq!(result.messages.len(), 2);
        assert_eq!(result.messages[1].text, "第一条");
        assert_eq!(result.pending, 0);
        assert!(a.deliveries(OWNER, now() + 10).unwrap().is_empty());
    }

    #[test]
    fn cancel_is_terminal_even_when_it_overtakes_the_request_or_reply() {
        for first in [true, false] {
            let (mut a, mut b) = (db(), db());
            let ask = send(&mut a);
            let seq = a.view(OWNER, THREAD, 0).unwrap().pending;
            assert!(!a.stop_remote(OWNER, THREAD, seq + 1).unwrap());
            assert!(a.stop_remote(OWNER, THREAD, seq).unwrap());
            let stop = a.deliveries(OWNER, now()).unwrap().pop().unwrap();
            if first {
                b.receive_chat(OWNER, "B", "A", &stop.body, listed).unwrap();
            }
            b.receive_chat(OWNER, "B", "A", &ask.body, listed).unwrap();
            if !first {
                let job = b.claim_incoming(OWNER).unwrap().unwrap();
                assert!(b.incoming_active(&job).unwrap());
                b.receive_chat(OWNER, "B", "A", &stop.body, listed).unwrap();
                assert!(!b.incoming_active(&job).unwrap());
                b.finish_incoming(&job, Some("已停止的内容")).unwrap();
            }
            assert!(b.deliveries(OWNER, now()).unwrap().is_empty());
            assert!(b.claim_incoming(OWNER).unwrap().is_none());
            queue(
                &b.conn,
                OWNER,
                "A",
                "turn-1",
                "editor",
                Action::Reply {
                    text: "晚到的答复".into(),
                    ok: true,
                    interrupted: false,
                },
            )
            .unwrap();
            let late = b.deliveries(OWNER, now()).unwrap().pop().unwrap();
            a.receive_chat(OWNER, "A", "B", &late.body, listed).unwrap();
            let result = a.view(OWNER, THREAD, 0).unwrap();
            assert_eq!(result.pending, 0);
            assert_eq!(
                result.messages.last().unwrap().state(),
                ChatState::ReplyStopped
            );
        }
    }

    #[test]
    fn crash_retries_only_the_delivery_and_never_restarts_a_claimed_model() {
        let temp = tempfile::tempdir().unwrap();
        let path_a = temp.path().join("a.sqlite");
        let path_b = temp.path().join("b.sqlite");
        let ask = send(&mut ConversationStore::open(&path_a).unwrap());
        let mut a = ConversationStore::open(&path_a).unwrap();
        let retry = a.deliveries(OWNER, now() + 10).unwrap().pop().unwrap();
        assert_eq!(ask.id, retry.id);
        assert_eq!(ask.body, retry.body);
        a.acknowledge_delivery(OWNER, &ask.id).unwrap();
        assert!(a.deliveries(OWNER, now() + 20).unwrap().is_empty());
        assert_ne!(a.view(OWNER, THREAD, 0).unwrap().pending, 0);
        {
            let mut b = ConversationStore::open(&path_b).unwrap();
            b.receive_chat(OWNER, "B", "A", &retry.body, listed)
                .unwrap();
        }
        {
            let mut b = ConversationStore::open(&path_b).unwrap();
            assert!(!b.claim_incoming(OWNER).unwrap().unwrap().interrupted);
        }
        let mut b = ConversationStore::open(&path_b).unwrap();
        let abandoned = b.claim_incoming(OWNER).unwrap().unwrap();
        assert!(abandoned.interrupted);
        b.finish_incoming(&abandoned, None).unwrap();
        let failed = b.deliveries(OWNER, now()).unwrap().pop().unwrap();
        a.receive_chat(OWNER, "A", "B", &failed.body, listed)
            .unwrap();
        let view = a.view(OWNER, THREAD, 0).unwrap();
        assert!(view.messages.last().unwrap().text.contains("中断"));
        assert_eq!(view.pending, 0);
    }

    #[test]
    fn missing_recipient_times_out_and_releases_the_thread() {
        let mut a = db();
        let _ = send(&mut a);
        assert!(a
            .deliveries(OWNER, now() + DEADLINE + 1)
            .unwrap()
            .is_empty());
        let state = a.view(OWNER, THREAD, 0).unwrap();
        assert_eq!(state.messages[1].text, EXPIRED);
        assert_eq!(state.pending, 0);
        a.send_remote(&turn(), "again", &[3; 32], &agent()).unwrap();
        assert_ne!(a.view(OWNER, THREAD, 0).unwrap().pending, 0);
    }
}
