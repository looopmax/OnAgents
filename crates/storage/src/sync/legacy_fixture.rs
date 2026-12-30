//! Pre-v8 fixtures for compatibility, isolation and migration tests.
use super::*;

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, PartialEq)]
pub struct SessionSummaryForPush {
    pub session_uid: String,
    pub origin_device_id: String,
    pub latest_task: i64,
    pub accepted: i64,
    pub compacted: i64,
    pub sequence: i64,
    pub memory: Option<String>,
    pub updated_at: i64,
}

#[derive(Debug, Clone, serde::Serialize, serde::Deserialize, PartialEq)]
pub struct SessionEventForPush {
    pub session_uid: String,
    pub seq: i64,
    pub task_id: i64,
    pub revision: i64,
    pub kind: i32,
    pub step: i32,
    pub created: i64,
    pub attempt: i64,
    pub draft: i64,
    pub task_data: serde_json::Value,
}

#[derive(Debug, Clone, Default, serde::Serialize, serde::Deserialize)]
pub struct SessionPushBatch {
    pub sessions: Vec<SessionSummaryForPush>,
    pub events: Vec<SessionEventForPush>,
    #[serde(skip)]
    pub(crate) marks: Vec<(i64, i64)>,
}

impl Sqlite {
    pub(crate) fn session_uid(&self, session_id: u32) -> Result<String, String> {
        ensure_session_uid(&self.conn, session_id as i64)
    }

    pub(crate) fn pending_session_push(
        &self,
        origin_device_id: &str,
        max_sessions: usize,
    ) -> Result<SessionPushBatch, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let mut stmt = tx
            .prepare(
                "SELECT session_id,generation FROM sync_dirty JOIN sync_allowed USING(session_id)
                 WHERE scope=(SELECT scope FROM temp.sync_context) ORDER BY generation ASC LIMIT ?1",
            )
            .map_err(db)?;
        let dirty: Vec<(i64, i64)> = stmt
            .query_map([max_sessions.max(1) as i64], |r| Ok((r.get(0)?, r.get(1)?)))
            .map_err(db)?
            .collect::<rusqlite::Result<_>>()
            .map_err(db)?;
        drop(stmt);

        let mut batch = SessionPushBatch::default();
        let mut task_cache = std::collections::HashMap::<i64, serde_json::Value>::new();
        for (session_id, generation) in dirty {
            let row = tx
                .query_row(
                    "SELECT latest_task,accepted,compacted,sequence FROM sessions WHERE id=?1",
                    [session_id],
                    |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, i64>(1)?,
                            r.get::<_, i64>(2)?,
                            r.get::<_, i64>(3)?,
                        ))
                    },
                )
                .optional()
                .map_err(db)?;
            let Some((latest_task, accepted, compacted, sequence)) = row else {
                continue;
            };
            let session_uid = ensure_session_uid(&tx, session_id)?;
            batch.marks.push((session_id, generation));
            batch.sessions.push(SessionSummaryForPush {
                session_uid: session_uid.clone(),
                origin_device_id: origin_device_id.to_owned(),
                latest_task,
                accepted,
                compacted,
                sequence,
                memory: None,
                updated_at: now() as i64,
            });

            let mut events_stmt = tx
                .prepare(
                    "SELECT seq,task_id,revision,kind,step,created,attempt,draft
                     FROM session_events WHERE session_id=?1 ORDER BY seq ASC",
                )
                .map_err(db)?;
            let events = events_stmt
                .query_map([session_id], |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, i64>(2)?,
                        r.get::<_, i32>(3)?,
                        r.get::<_, i32>(4)?,
                        r.get::<_, i64>(5)?,
                        r.get::<_, i64>(6)?,
                        r.get::<_, i64>(7)?,
                    ))
                })
                .map_err(db)?;
            for event in events {
                let (seq, task_id, revision, kind, step, created, attempt, draft) =
                    event.map_err(db)?;
                let task_data = if let Some(cached) = task_cache.get(&task_id) {
                    cached.clone()
                } else {
                    let data = task_data(&tx, task_id)?;
                    task_cache.insert(task_id, data.clone());
                    data
                };
                batch.events.push(SessionEventForPush {
                    session_uid: session_uid.clone(),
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
        }
        tx.commit().map_err(db)?;
        Ok(batch)
    }

    pub(crate) fn ack_session_push(&self, batch: &SessionPushBatch) -> Result<usize, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let mut deleted = 0;
        for (session_id, generation) in &batch.marks {
            deleted += tx
                .execute(
                    "DELETE FROM sync_dirty WHERE session_id=?1 AND generation=?2 AND EXISTS(
                        SELECT 1 FROM sync_allowed WHERE session_id=?1
                        AND scope=(SELECT scope FROM temp.sync_context))",
                    params![session_id, generation],
                )
                .map_err(db)?;
        }
        tx.commit().map_err(db)?;
        Ok(deleted)
    }

    pub(crate) fn session_pull_cursor(&self) -> Result<i64, String> {
        self.conn
            .query_row("SELECT cursor FROM sync_pull_state WHERE scope=(SELECT scope FROM temp.sync_context)", [], |r| {
                r.get(0)
            })
            .map_err(db)
    }

    pub(crate) fn apply_session_pull(
        &self,
        sessions: &[PulledSession],
        events: &[PulledSessionEvent],
        next_cursor: i64,
    ) -> Result<usize, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        for s in sessions {
            tx.execute(
                "INSERT INTO sync_remote_sessions(
                   scope,session_uid,origin_device_id,latest_task,accepted,compacted,sequence,memory,updated_at)
                 VALUES((SELECT scope FROM temp.sync_context),?1,?2,?3,?4,?5,?6,?7,?8)
                 ON CONFLICT(scope,session_uid) DO UPDATE SET
                   origin_device_id=excluded.origin_device_id,
                   latest_task=excluded.latest_task,
                   accepted=excluded.accepted,
                   compacted=excluded.compacted,
                   sequence=excluded.sequence,
                   memory=excluded.memory,
                   updated_at=excluded.updated_at",
                params![
                    s.session_uid,
                    s.origin_device_id,
                    s.latest_task,
                    s.accepted,
                    s.compacted,
                    s.sequence,
                    s.memory,
                    s.updated_at
                ],
            )
            .map_err(db)?;
        }
        let mut inserted = 0;
        for e in events {
            let task_data = serde_json::to_string(&e.task_data).map_err(|_| DB)?;
            inserted += tx
                .execute(
                    "INSERT OR IGNORE INTO sync_remote_events(
                       scope,session_uid,seq,origin_device_id,task_id,revision,kind,step,created,attempt,draft,task_data,remote_id)
                     VALUES((SELECT scope FROM temp.sync_context),?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12)",
                    params![
                        e.session_uid,
                        e.seq,
                        e.origin_device_id,
                        e.task_id,
                        e.revision,
                        e.kind,
                        e.step,
                        e.created,
                        e.attempt,
                        e.draft,
                        task_data,
                        e.id
                    ],
                )
                .map_err(db)?;
        }
        tx.execute(
            "UPDATE sync_pull_state SET cursor=MAX(cursor,?1) WHERE scope=(SELECT scope FROM temp.sync_context)",
            [next_cursor],
        )
        .map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(inserted)
    }
}
