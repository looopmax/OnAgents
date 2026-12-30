//! The sender keeps a per-device sequence number, not a second copy of task
//! history. Each verified receipt releases exactly one immutable local event.
//! Continuations are a separate bounded, durable queue in the same workspace.
use super::*;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const TASK_EVENT: &str = "session-event-v1";
pub const TASK_FOLLOWUP: &str = "session-continue-v1";
const INVALID: &str = "无法核对这条设备间任务。";
const STALE: &str = "会话已变化或不支持接续，请查看最新任务。";

pub(crate) fn migrate(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    // Prior consent described a different destination. Rotate the binding
    // and exclude *all* existing sessions even when sharing is re-enabled.
    tx.execute_batch(
        "UPDATE sync_policy SET enabled=0,revision=1,binding=lower(hex(randomblob(16)));
         UPDATE sync_session_owners SET consent_revision=0;
         DELETE FROM sync_policy_receipts;
         DELETE FROM sync_dirty;
         CREATE TABLE peer_progress(
             scope TEXT NOT NULL,peer TEXT NOT NULL,session_id INTEGER NOT NULL,
             sent INTEGER NOT NULL DEFAULT 0,id TEXT UNIQUE NOT NULL,retry_at INTEGER NOT NULL DEFAULT 0,
             PRIMARY KEY(scope,peer,session_id));
         CREATE TABLE peer_followups(
             scope TEXT NOT NULL,peer TEXT NOT NULL,id TEXT NOT NULL,session_uid TEXT NOT NULL,
             task INTEGER NOT NULL,revision INTEGER NOT NULL,body TEXT NOT NULL,
             direction TEXT NOT NULL CHECK(direction IN('send','run','done')),
             expires INTEGER NOT NULL,retry_at INTEGER NOT NULL DEFAULT 0,attempts INTEGER NOT NULL DEFAULT 0,
             PRIMARY KEY(scope,peer,id));
         CREATE INDEX followup_due ON peer_followups(scope,direction,retry_at);
         PRAGMA user_version=8;"
    ).map_err(db)?;
    tx.commit().map_err(db)
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Event {
    uid: String,
    seq: u32,
    task: u32,
    revision: u32,
    kind: i32,
    step: i32,
    created: u32,
    attempt: u32,
    draft: u32,
    goal: String,
    answer: Option<String>,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Request {
    uid: String,
    task: u32,
    text: String,
}

pub struct Continuation {
    pub id: String,
    pub peer: String,
    pub uid: String,
    pub task: u32,
    pub revision: u32,
    pub text: String,
    pub command_id: String,
    pub attempts: u32,
}

fn valid_uid(uid: &str) -> bool {
    uid.starts_with("s_")
        && (3..=128).contains(&uid.len())
        && uid
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}

fn sharing(conn: &Connection) -> Result<String, String> {
    conn.query_row(
        "SELECT scope FROM sync_policy JOIN temp.sync_context USING(scope) WHERE enabled=1",
        [],
        |r| r.get(0),
    )
    .optional()
    .map_err(db)?
    .ok_or("本机已关闭设备间任务共享。".into())
}

fn valid_text(text: &str) -> bool {
    !text.trim().is_empty() && text.chars().count() <= 2000 && !text.contains('\0')
}

impl Sqlite {
    /// Called only with a freshly verified directory. Unavailable devices
    /// retain their place locally. Revoked devices can never consume frames.
    pub fn task_deliveries(&self, peers: &[String], at: u32) -> Result<Vec<DispatchItem>, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let scope = sharing(&tx)?;
        tx.execute("DELETE FROM peer_followups WHERE expires<=?", [at])
            .map_err(db)?;
        let mut list = Vec::new();
        if !peers.is_empty() {
            for peer in peers {
                tx.execute(
                    "INSERT OR IGNORE INTO peer_progress(scope,peer,session_id,id)
                    SELECT scope,?1,session_id,lower(hex(randomblob(16)))
                    FROM sync_dirty JOIN sync_allowed USING(session_id) WHERE scope=?2",
                    params![peer, scope],
                )
                .map_err(db)?;
            }
            tx.execute(
                "DELETE FROM sync_dirty WHERE session_id IN (
                SELECT session_id FROM sync_allowed WHERE scope=?)",
                [&scope],
            )
            .map_err(db)?;
        }
        {
            let mut stmt = tx
                .prepare(
                    "SELECT peer,id,session_uid,task,body,expires FROM peer_followups
                WHERE scope=? AND direction='send' AND retry_at<=? ORDER BY retry_at,rowid LIMIT 8",
                )
                .map_err(db)?;
            let rows = stmt
                .query_map(params![scope, at], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        Request {
                            uid: r.get(2)?,
                            task: r.get(3)?,
                            text: r.get(4)?,
                        },
                        r.get::<_, u32>(5)?,
                    ))
                })
                .map_err(db)?;
            for row in rows {
                let (peer, id, msg, expires) = row.map_err(db)?;
                tx.execute(
                    "UPDATE peer_followups SET retry_at=? WHERE scope=? AND peer=? AND id=?",
                    params![at.saturating_add(3), scope, peer, id],
                )
                .map_err(db)?;
                if peers.contains(&peer) {
                    list.push(DispatchItem {
                        id,
                        peer,
                        kind: TASK_FOLLOWUP.into(),
                        expires,
                        body: serde_json::to_vec(&msg).map_err(|_| INVALID)?,
                    });
                }
            }
        }
        {
            let mut stmt=tx.prepare("SELECT p.peer,p.id,u.session_uid,e.seq,e.task_id,e.revision,e.kind,e.step,e.created,e.attempt,e.draft
                FROM peer_progress p JOIN sync_session_uids u USING(session_id)
                JOIN sync_allowed a ON a.session_id=p.session_id AND p.scope=a.scope
                JOIN session_events e ON e.session_id=p.session_id AND e.seq=p.sent+1
                WHERE p.scope=? AND retry_at<=? ORDER BY retry_at,p.rowid LIMIT 8").map_err(db)?;
            let rows = stmt
                .query_map(params![scope, at], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        Event {
                            uid: r.get(2)?,
                            seq: r.get(3)?,
                            task: r.get(4)?,
                            revision: r.get(5)?,
                            kind: r.get(6)?,
                            step: r.get(7)?,
                            created: r.get(8)?,
                            attempt: r.get(9)?,
                            draft: r.get(10)?,
                            goal: String::new(),
                            answer: None,
                        },
                    ))
                })
                .map_err(db)?;
            for row in rows {
                let (peer, id, mut event) = row.map_err(db)?;
                tx.execute(
                    "UPDATE peer_progress SET retry_at=? WHERE id=?",
                    params![at.saturating_add(3), id],
                )
                .map_err(db)?;
                if !peers.contains(&peer) {
                    continue;
                }
                let task = task_data(&tx, i64::from(event.task))?;
                event.goal = task["task"]["row"]["goal"]
                    .as_str()
                    .ok_or(INVALID)?
                    .to_owned();
                if event.kind == SessionEventKind::Finished as i32 {
                    event.answer = task["task"]["drafts"][0]["text"]
                        .as_str()
                        .map(str::to_owned);
                }
                list.push(DispatchItem {
                    id,
                    peer,
                    kind: TASK_EVENT.into(),
                    expires: at.saturating_add(300),
                    body: serde_json::to_vec(&event).map_err(|_| INVALID)?,
                });
            }
        }
        tx.commit().map_err(db)?;
        Ok(list)
    }

    pub fn wake_task_peer(&self, peer: &str) -> Result<(), String> {
        let scope = sharing(&self.conn)?;
        self.conn
            .execute(
                "UPDATE peer_progress SET retry_at=0 WHERE scope=? AND peer=? AND retry_at>0",
                params![scope, peer],
            )
            .map_err(db)?;
        self.conn.execute("UPDATE peer_followups SET retry_at=0 WHERE scope=? AND peer=? AND direction='send'",params![scope,peer]).map_err(db)?;
        Ok(())
    }

    pub fn acknowledge_task(&self, peer: &str, id: &str, kind: &str) -> Result<bool, String> {
        let scope = sharing(&self.conn)?;
        let sql=match kind{
            TASK_EVENT=>"UPDATE peer_progress SET sent=sent+1,id=lower(hex(randomblob(16))),retry_at=0
                WHERE scope=? AND peer=? AND id=? AND sent<(SELECT sequence FROM sessions WHERE id=peer_progress.session_id)",
            TASK_FOLLOWUP=>"DELETE FROM peer_followups WHERE scope=? AND peer=? AND id=? AND direction='send'",
            _=>return Ok(false)
        };
        self.conn
            .execute(sql, params![scope, peer, id])
            .map(|n| n == 1)
            .map_err(db)
    }

    /// Reject an out-of-order frame or a peer attempting to overwrite another
    /// device's session. A lost receipt is safe to re-issue after a restart.
    pub fn receive_task_event(&self, peer: &str, body: &[u8]) -> Result<bool, String> {
        let e: Event = serde_json::from_slice(body).map_err(|_| INVALID)?;
        if !valid_uid(&e.uid)
            || e.seq == 0
            || e.task == 0
            || e.goal.len() > 32768
            || e.goal.contains('\0')
            || SessionEventKind::try_from(e.kind).is_err()
            || Step::try_from(e.step).is_err()
            || e.answer.as_ref().is_some_and(|t| {
                e.kind != SessionEventKind::Finished as i32 || t.len() > 131072 || t.contains('\0')
            })
        {
            return Err(INVALID.into());
        }
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let scope = sharing(&tx)?;
        let previous:Option<(String,u32)>=tx.query_row(
            "SELECT origin_device_id,sequence FROM sync_remote_sessions WHERE scope=? AND session_uid=?",
            params![scope,e.uid],|r|Ok((r.get(0)?,r.get(1)?))).optional().map_err(db)?;
        if previous.as_ref().is_some_and(|(owner, _)| owner != peer)
            || tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM sync_session_uids WHERE session_uid=?)",
                    [&e.uid],
                    |r| r.get::<_, bool>(0),
                )
                .map_err(db)?
        {
            return Err(INVALID.into());
        }
        let last = previous.map(|(_, s)| s).unwrap_or_default();
        if e.seq <= last {
            return Ok(false);
        }
        if last.checked_add(1) != Some(e.seq) {
            return Err(INVALID.into());
        }
        let finished = e.kind == SessionEventKind::Finished as i32;
        let compacted = e.kind == SessionEventKind::Compacted as i32;
        let drafts = e
            .answer
            .into_iter()
            .map(|text| serde_json::json!({"text":text}))
            .collect::<Vec<_>>();
        let task = serde_json::json!({"task":{"row":{"goal":e.goal},"drafts":drafts}}).to_string();
        tx.execute("INSERT INTO sync_remote_sessions(scope,session_uid,origin_device_id,latest_task,accepted,compacted,sequence,memory,updated_at)
           VALUES(?,?,?,?,?,?,?,NULL,?) ON CONFLICT(scope,session_uid) DO UPDATE SET latest_task=excluded.latest_task,
           accepted=accepted+excluded.accepted,compacted=compacted+excluded.compacted,
           sequence=excluded.sequence,updated_at=excluded.updated_at",
           params![scope,e.uid,peer,e.task,finished,compacted,e.seq,e.created]).map_err(db)?;
        tx.execute("INSERT INTO sync_remote_events(scope,session_uid,seq,origin_device_id,task_id,revision,kind,step,created,attempt,draft,task_data)
           VALUES(?,?,?,?,?,?,?,?,?,?,?,?)",params![scope,e.uid,e.seq,peer,e.task,e.revision,e.kind,e.step,e.created,e.attempt,e.draft,task]).map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(true)
    }

    pub fn queue_task_followup(&self, uid: &str, peer: &str, text: &str) -> Result<String, String> {
        if !valid_text(text) || !valid_uid(uid) {
            return Err(INVALID.into());
        }
        let scope = sharing(&self.conn)?;
        let task: u32 = self
            .conn
            .query_row(
                "SELECT latest_task FROM sync_remote_sessions
            WHERE scope=? AND session_uid=? AND origin_device_id=?",
                params![scope, uid, peer],
                |r| r.get(0),
            )
            .optional()
            .map_err(db)?
            .ok_or(STALE)?;
        self.conn.query_row("INSERT INTO peer_followups(scope,peer,id,session_uid,task,revision,body,direction,expires)
            SELECT ?1,?2,lower(hex(randomblob(16))),?3,?4,0,?5,'send',?6 WHERE
            (SELECT count(*) FROM peer_followups WHERE scope=?1 AND direction='send')<32 RETURNING id",
            params![scope,peer,uid,task,text,now().saturating_add(300)],|r|r.get(0)).optional().map_err(db)?.ok_or("等待发送的接续请求较多，请稍后再试。".into())
    }

    pub fn receive_task_followup(&self, peer: &str, id: &str, body: &[u8]) -> Result<(), String> {
        let msg: Request = serde_json::from_slice(body).map_err(|_| INVALID)?;
        if !valid_text(&msg.text) || !valid_uid(&msg.uid) {
            return Err(INVALID.into());
        }
        let scope = sharing(&self.conn)?;
        if self.conn.query_row("SELECT EXISTS(SELECT 1 FROM peer_followups WHERE scope=? AND peer=? AND id=? AND direction IN ('run','done'))",
            params![scope,peer,id],|r|r.get::<_,bool>(0)).map_err(db)?{return Ok(())}
        let (task, revision) = self.local_session_continuation(&msg.uid)?.ok_or(STALE)?;
        // The sender must have received this session through the current
        // sharing grant. An old mirror does not authorize remote execution.
        if task != msg.task
            || !self
                .conn
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM peer_progress p
            JOIN sync_session_uids u USING(session_id) JOIN session_events e USING(session_id)
            WHERE scope=? AND peer=? AND u.session_uid=? AND e.task_id=? AND e.seq<=p.sent)",
                    params![scope, peer, msg.uid, task],
                    |r| r.get::<_, bool>(0),
                )
                .map_err(db)?
        {
            return Err(STALE.into());
        }
        self.persist_followup(&scope, peer, id, &msg, revision)
    }

    fn persist_followup(
        &self,
        scope: &str,
        peer: &str,
        id: &str,
        msg: &Request,
        revision: u32,
    ) -> Result<(), String> {
        let changed=self.conn.execute("INSERT INTO peer_followups(scope,peer,id,session_uid,task,revision,body,direction,expires)
            SELECT ?1,?2,?3,?4,?5,?6,?7,'run',?8 WHERE
            (SELECT count(*) FROM peer_followups WHERE scope=?1 AND direction='run')<32",
            params![scope,peer,id,msg.uid,msg.task,revision,msg.text,now().saturating_add(300)]).map_err(db)?;
        if changed == 0 {
            return Err("待执行的接续请求较多，请稍后再试。".into());
        }
        Ok(())
    }

    pub fn queue_local_followup(&self, uid: &str, text: &str) -> Result<(), String> {
        if !valid_text(text) {
            return Err(INVALID.into());
        }
        let scope = sharing(&self.conn)?;
        let (task, revision) = self.local_session_continuation(uid)?.ok_or(STALE)?;
        let id: String = self
            .conn
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        self.persist_followup(
            &scope,
            "",
            &id,
            &Request {
                uid: uid.into(),
                task,
                text: text.into(),
            },
            revision,
        )
    }

    pub fn pending_followups(&self) -> Result<u32, String> {
        self.conn
            .query_row(
                "SELECT count(*) FROM peer_followups JOIN temp.sync_context USING(scope)
            WHERE direction='run' AND expires>?",
                [now()],
                |r| r.get(0),
            )
            .map_err(db)
    }

    pub fn next_followup(&self) -> Result<Option<Continuation>, String> {
        let scope = sharing(&self.conn)?;
        let at = now();
        self.conn.query_row("SELECT peer,id,session_uid,task,revision,body,attempts FROM peer_followups
            WHERE scope=?1 AND direction='run' AND expires>?2 AND retry_at<=?2 ORDER BY rowid LIMIT 1",
            params![scope,at],|r|{
                let peer:String=r.get(0)?;
                let id:String=r.get(1)?;
                let hash=format!("{:x}",Sha256::digest(format!("{scope}\0{peer}\0{id}").as_bytes()));
                Ok(Continuation{peer,id,uid:r.get(2)?,task:r.get(3)?,revision:r.get(4)?,text:r.get(5)?,
                    attempts:r.get(6)?,command_id:format!("cont-{}",&hash[..32])})
            }).optional().map_err(db)
    }

    pub fn settle_followup(&self, item: &Continuation, done: bool) -> Result<(), String> {
        let scope = sharing(&self.conn)?;
        let at = now();
        // Retain just a tombstone past the signed lifetime. The Harness
        // journals the deterministic command ID with its task as well.
        self.conn
            .execute(
                "UPDATE peer_followups SET attempts=attempts+1,retry_at=?1,
             direction=CASE WHEN ?2 THEN 'done' ELSE direction END,
             body=CASE WHEN ?2 THEN '' ELSE body END,expires=CASE WHEN ?2 THEN ?3 ELSE expires END
             WHERE scope=?4 AND peer=?5 AND id=?6 AND direction='run'",
                params![
                    at.saturating_add(1),
                    done,
                    at.saturating_add(420),
                    scope,
                    item.peer,
                    item.id
                ],
            )
            .map_err(db)?;
        Ok(())
    }
}
