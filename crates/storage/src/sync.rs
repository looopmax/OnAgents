//! Local event tracking and the per-account mirror received from peers.
//! Historical rows are readable but cannot re-enter an outbound stream.
use super::*;
pub(crate) mod consent;
pub(crate) mod peer;

// Only upgrade tests can create or consume the obsolete server format.
#[cfg(test)]
mod legacy_fixture;

#[derive(Debug, Clone, serde::Deserialize, serde::Serialize, PartialEq)]
pub struct PulledSession {
    pub session_uid: String,
    pub origin_device_id: String,
    pub latest_task: i64,
    pub accepted: i64,
    pub compacted: i64,
    pub sequence: i64,
    pub memory: Option<String>,
    pub updated_at: i64,
}

#[derive(Debug, Clone, serde::Deserialize, serde::Serialize, PartialEq)]
pub struct PulledSessionEvent {
    pub id: i64,
    pub session_uid: String,
    pub origin_device_id: String,
    pub seq: i64,
    pub task_id: i64,
    pub revision: i64,
    pub kind: i64,
    pub step: i64,
    pub created: i64,
    pub attempt: i64,
    pub draft: i64,
    pub task_data: serde_json::Value,
}

pub(crate) fn migrate(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "CREATE TABLE sync_session_uids(
           session_id INTEGER PRIMARY KEY, session_uid TEXT NOT NULL UNIQUE);
         CREATE TABLE sync_dirty(
           session_id INTEGER PRIMARY KEY, generation INTEGER NOT NULL);
         CREATE TABLE sync_clock(
           id INTEGER PRIMARY KEY CHECK(id=1), value INTEGER NOT NULL DEFAULT 0);
         INSERT OR IGNORE INTO sync_clock(id,value) VALUES(1,0);
         CREATE TABLE sync_remote_sessions(
           session_uid TEXT PRIMARY KEY, origin_device_id TEXT NOT NULL,
           latest_task INTEGER NOT NULL, accepted INTEGER NOT NULL,
           compacted INTEGER NOT NULL, sequence INTEGER NOT NULL,
           memory TEXT, updated_at INTEGER NOT NULL);
         CREATE TABLE sync_remote_events(
           session_uid TEXT NOT NULL, seq INTEGER NOT NULL,
           origin_device_id TEXT NOT NULL, task_id INTEGER NOT NULL,
           revision INTEGER NOT NULL, kind INTEGER NOT NULL,
           step INTEGER NOT NULL, created INTEGER NOT NULL,
           attempt INTEGER NOT NULL, draft INTEGER NOT NULL,
           task_data TEXT NOT NULL, remote_id INTEGER NOT NULL DEFAULT 0,
           PRIMARY KEY(session_uid, seq)) WITHOUT ROWID;
         CREATE TABLE sync_pull_state(
           id INTEGER PRIMARY KEY CHECK(id=1), cursor INTEGER NOT NULL DEFAULT 0);
         INSERT OR IGNORE INTO sync_pull_state(id,cursor) VALUES(1,0);
         PRAGMA user_version=4;",
    )
    .map_err(db)?;
    let mut query = tx
        .prepare("SELECT id FROM sessions ORDER BY id")
        .map_err(db)?;
    let ids: Vec<i64> = query
        .query_map([], |r| r.get(0))
        .map_err(db)?
        .collect::<rusqlite::Result<_>>()
        .map_err(db)?;
    drop(query);
    for id in ids {
        ensure_session_uid(&tx, id)?;
    }
    tx.commit().map_err(db)
}

// Older rows carry no reliable account identity. Retain them under the local
// namespace. A newly authenticated account starts at cursor zero and re-pulls
// only the data allowed by its own RLS policy.
pub(crate) fn migrate_scopes(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "CREATE TABLE sync_session_owners(
           session_id INTEGER PRIMARY KEY, scope TEXT NOT NULL);
         INSERT INTO sync_session_owners SELECT session_id,'' FROM sync_session_uids;
         ALTER TABLE sync_remote_sessions RENAME TO unscoped_sessions;
         CREATE TABLE sync_remote_sessions(
           scope TEXT NOT NULL,session_uid TEXT NOT NULL,origin_device_id TEXT NOT NULL,
           latest_task INTEGER NOT NULL,accepted INTEGER NOT NULL,compacted INTEGER NOT NULL,
           sequence INTEGER NOT NULL,memory TEXT,updated_at INTEGER NOT NULL,
           PRIMARY KEY(scope,session_uid));
         INSERT INTO sync_remote_sessions SELECT '',* FROM unscoped_sessions;
         DROP TABLE unscoped_sessions;
         ALTER TABLE sync_remote_events RENAME TO unscoped_events;
         CREATE TABLE sync_remote_events(
           scope TEXT NOT NULL,session_uid TEXT NOT NULL,seq INTEGER NOT NULL,
           origin_device_id TEXT NOT NULL,task_id INTEGER NOT NULL,revision INTEGER NOT NULL,
           kind INTEGER NOT NULL,step INTEGER NOT NULL,created INTEGER NOT NULL,
           attempt INTEGER NOT NULL,draft INTEGER NOT NULL,task_data TEXT NOT NULL,
           remote_id INTEGER NOT NULL DEFAULT 0,
           PRIMARY KEY(scope,session_uid,seq)) WITHOUT ROWID;
         INSERT INTO sync_remote_events SELECT '',* FROM unscoped_events;
         DROP TABLE unscoped_events;
         ALTER TABLE sync_pull_state RENAME TO unscoped_cursor;
         CREATE TABLE sync_pull_state(scope TEXT PRIMARY KEY,cursor INTEGER NOT NULL DEFAULT 0);
         INSERT INTO sync_pull_state SELECT '',cursor FROM unscoped_cursor;
         DROP TABLE unscoped_cursor;
         PRAGMA user_version=5;",
    )
    .map_err(db)?;
    tx.commit().map_err(db)
}

pub(crate) fn ensure_session_uid(conn: &Connection, session_id: i64) -> Result<String, String> {
    if let Some(uid) = conn
        .query_row(
            "SELECT session_uid FROM sync_session_uids WHERE session_id=?1",
            [session_id],
            |r| r.get(0),
        )
        .optional()
        .map_err(db)?
    {
        return Ok(uid);
    }
    loop {
        let hex: String = conn
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        let uid = format!("s_{hex}");
        let inserted = conn
            .execute(
                "INSERT OR IGNORE INTO sync_session_uids(session_id,session_uid) VALUES(?1,?2)",
                params![session_id, uid],
            )
            .map_err(db)?;
        if inserted == 1 {
            return Ok(uid);
        }
    }
}

pub(crate) fn mark_dirty(conn: &Connection, session_id: i64) -> Result<(), String> {
    ensure_session_uid(conn, session_id)?;
    // Bind on creation, never at upload time. Late completions retain their
    // original owner even if the UI has logged in as somebody else.
    let created = conn
        .execute(
            "INSERT OR IGNORE INTO sync_session_owners(session_id,scope,consent_revision)
         SELECT ?1,c.scope,coalesce(p.revision,0) FROM temp.sync_context c
         LEFT JOIN sync_policy p ON c.scope=p.scope AND p.enabled=1",
            [session_id],
        )
        .map_err(db)?;
    let allowed: bool = conn
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM sync_allowed WHERE session_id=?1)",
            [session_id],
            |r| r.get(0),
        )
        .map_err(db)?;
    if !allowed {
        return Ok(());
    }
    // Only a new, explicitly shared session can enter a post-erasure
    // generation. Do not rename existing sessions, even when continued.
    if created == 1 {
        conn.execute(
            "UPDATE sync_session_uids AS u
             SET session_uid='s_' || p.copy_generation || '_' || substr(u.session_uid,3)
             FROM sync_policy p JOIN temp.sync_context USING(scope)
             WHERE u.session_id=?1 AND p.copy_generation<>''",
            [session_id],
        )
        .map_err(db)?;
    }
    conn.execute("UPDATE sync_clock SET value=value+1 WHERE id=1", [])
        .map_err(db)?;
    conn.execute(
        "INSERT INTO sync_dirty(session_id,generation)
         VALUES(?1,(SELECT value FROM sync_clock WHERE id=1))
         ON CONFLICT(session_id) DO UPDATE SET generation=excluded.generation",
        [session_id],
    )
    .map_err(db)?;
    Ok(())
}

// Project only the two strings the remote history UI can display. The
// stored Record also holds file bindings, prompts, private drafts, turns and
// tools. Never serialize it or use it as a fallback for malformed input.
fn task_data(conn: &Connection, task_id: i64) -> Result<serde_json::Value, String> {
    let data: Vec<u8> = conn
        .query_row("SELECT data FROM tasks WHERE id=?1", [task_id], |r| {
            r.get(0)
        })
        .map_err(db)?;
    let record: Record = serde_json::from_slice(&data).map_err(|_| DB)?;
    let task = record.task;
    let row = task.row.ok_or(DB)?;
    if i64::from(row.id) != task_id {
        return Err(DB.into());
    }
    let drafts = if row.stage() == Stage::Accepted {
        task.drafts
            .last()
            .map(|draft| serde_json::json!({"text": draft.text}))
    } else {
        None
    };
    Ok(serde_json::json!({"task": {
        "row": {"goal": row.goal},
        "drafts": drafts.into_iter().collect::<Vec<_>>(),
    }}))
}

impl Sqlite {
    /// An opaque project + account identifier, never a token. The empty scope
    /// is local-only and the Host never dispatches network work under it.
    pub fn set_sync_scope(&self, scope: &str) -> Result<(), String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        tx.execute(
            "INSERT OR IGNORE INTO sync_pull_state(scope) VALUES(?1)",
            [scope],
        )
        .map_err(db)?;
        if !scope.is_empty() {
            tx.execute(
                "INSERT OR IGNORE INTO sync_policy(scope,binding) VALUES(?1,lower(hex(randomblob(16))))",
                [scope],
            ).map_err(db)?;
        }
        tx.execute("UPDATE temp.sync_context SET scope=?1 WHERE id=1", [scope])
            .map_err(db)?;
        tx.commit().map_err(db)
    }

    /// Resolve a local session's latest continuable turn for follow-up continuation.
    /// Returns `(latest_task_id, revision)` only when locally owned and continuable.
    pub fn local_session_continuation(
        &self,
        session_uid: &str,
    ) -> Result<Option<(u32, u32)>, String> {
        let session_id: Option<i64> = self
            .conn
            .query_row(
                "SELECT session_id FROM sync_session_uids JOIN sync_allowed USING(session_id)
                 WHERE session_uid=?1 AND scope=(SELECT scope FROM temp.sync_context)",
                params![session_uid],
                |r| r.get(0),
            )
            .optional()
            .map_err(db)?;
        let Some(session_id) = session_id else {
            return Ok(None);
        };
        let latest: i64 = self
            .conn
            .query_row(
                "SELECT latest_task FROM sessions WHERE id=?1",
                params![session_id],
                |r| r.get(0),
            )
            .map_err(db)?;
        if latest <= 0 || latest > u32::MAX as i64 {
            return Ok(None);
        }
        let rec = super::record(&self.conn, latest as u32)?;
        if !onagents_scheduler::session::eligible(&rec.task)
            || !onagents_scheduler::session::continuable(rec.row())
        {
            return Ok(None);
        }
        Ok(Some((latest as u32, rec.row().revision)))
    }

    pub fn list_remote_sessions(&self, limit: usize) -> Result<Vec<PulledSession>, String> {
        let mut query = self
            .conn
            .prepare(
                "SELECT session_uid,origin_device_id,latest_task,accepted,compacted,sequence,memory,updated_at
                 FROM sync_remote_sessions WHERE scope=(SELECT scope FROM temp.sync_context)
                 ORDER BY updated_at DESC, session_uid ASC LIMIT ?1",
            )
            .map_err(db)?;
        let rows = query
            .query_map([limit.clamp(1, 500) as i64], |r| {
                Ok(PulledSession {
                    session_uid: r.get(0)?,
                    origin_device_id: r.get(1)?,
                    latest_task: r.get(2)?,
                    accepted: r.get(3)?,
                    compacted: r.get(4)?,
                    sequence: r.get(5)?,
                    memory: r.get(6)?,
                    updated_at: r.get(7)?,
                })
            })
            .map_err(db)?;
        rows.collect::<rusqlite::Result<_>>().map_err(db)
    }

    pub fn list_remote_session_events(
        &self,
        session_uid: &str,
        limit: usize,
    ) -> Result<Vec<PulledSessionEvent>, String> {
        let mut query = self
            .conn
            .prepare(
                "SELECT remote_id,session_uid,origin_device_id,seq,task_id,revision,kind,step,created,attempt,draft,task_data
                 FROM sync_remote_events WHERE session_uid=?1 AND scope=(SELECT scope FROM temp.sync_context)
                 ORDER BY seq ASC LIMIT ?2",
            )
            .map_err(db)?;
        let rows = query
            .query_map(params![session_uid, limit.clamp(1, 2000) as i64], |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, i64>(3)?,
                    r.get::<_, i64>(4)?,
                    r.get::<_, i64>(5)?,
                    r.get::<_, i64>(6)?,
                    r.get::<_, i64>(7)?,
                    r.get::<_, i64>(8)?,
                    r.get::<_, i64>(9)?,
                    r.get::<_, i64>(10)?,
                    r.get::<_, String>(11)?,
                ))
            })
            .map_err(db)?;
        let mut out = Vec::new();
        for row in rows {
            let (
                id,
                session_uid,
                origin_device_id,
                seq,
                task_id,
                revision,
                kind,
                step,
                created,
                attempt,
                draft,
                task_data,
            ) = row.map_err(db)?;
            let task_data = serde_json::from_str(&task_data).map_err(|_| DB.to_owned())?;
            out.push(PulledSessionEvent {
                id,
                session_uid,
                origin_device_id,
                seq,
                task_id,
                revision,
                kind,
                step,
                created,
                attempt,
                draft,
                task_data,
            });
        }
        Ok(out)
    }
}
