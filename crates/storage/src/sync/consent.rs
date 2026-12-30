//! Consent is attached to the local workspace and the signed-in project/user.
//! A session can only join the upload set at its creation. Changing the
//! policy cannot silently backfill a session, including its later turns.
use super::*;

pub(crate) fn migrate(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "CREATE TABLE sync_policy(
            scope TEXT PRIMARY KEY CHECK(scope<>''),
            binding TEXT NOT NULL UNIQUE,
            revision INTEGER NOT NULL DEFAULT 1 CHECK(revision BETWEEN 1 AND 4294967295),
            enabled INTEGER NOT NULL DEFAULT 0 CHECK(enabled IN (0,1)));
         CREATE TABLE sync_policy_receipts(
            scope TEXT NOT NULL, command_id TEXT NOT NULL, digest BLOB NOT NULL,
            PRIMARY KEY(scope,command_id));
         ALTER TABLE sync_session_owners ADD COLUMN consent_revision INTEGER NOT NULL DEFAULT 0;
         CREATE VIEW sync_allowed AS
            SELECT o.session_id,o.scope FROM sync_session_owners o JOIN sync_policy p USING(scope)
            WHERE p.enabled=1 AND o.consent_revision=p.revision;
         DELETE FROM sync_dirty;
         PRAGMA user_version=6;",
    )
    .map_err(db)?;
    tx.commit().map_err(db)
}

fn read(conn: &Connection) -> Result<Option<TaskSyncPolicy>, String> {
    conn.query_row(
        "SELECT binding,revision,enabled FROM sync_policy JOIN temp.sync_context USING(scope)",
        [],
        |r| {
            Ok(TaskSyncPolicy {
                binding: r.get(0)?,
                revision: r.get(1)?,
                enabled: r.get(2)?,
            })
        },
    )
    .optional()
    .map_err(db)
}

impl Sqlite {
    pub fn task_sync_policy(&self) -> Result<Option<TaskSyncPolicy>, String> {
        read(&self.conn)
    }

    /// Compare and swap on the exact local policy displayed at confirmation.
    /// Replaying a receipt never restores a previously revoked permission.
    pub fn set_task_sync(
        &self,
        requested: &TaskSyncPolicy,
        command_id: &str,
        digest: &[u8; 32],
    ) -> Result<TaskSyncPolicy, String> {
        const STALE: &str = "本机任务同步设置已变化，请重新查看后再操作。";
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let current = read(&tx)?.ok_or(STALE)?;
        if requested.binding != current.binding || command_id.is_empty() || command_id.len() > 96 {
            return Err(STALE.into());
        }
        let old: Option<Vec<u8>> = tx
            .query_row(
                "SELECT digest FROM sync_policy_receipts JOIN temp.sync_context USING(scope)
             WHERE command_id=?1",
                [command_id],
                |r| r.get(0),
            )
            .optional()
            .map_err(db)?;
        if let Some(old) = old {
            return if old == digest {
                Ok(current)
            } else {
                Err(STALE.into())
            };
        }
        if current.revision != requested.revision || current.enabled == requested.enabled {
            return Err(STALE.into());
        }
        tx.execute(
            "UPDATE sync_policy SET enabled=?1,revision=revision+1
             WHERE scope=(SELECT scope FROM temp.sync_context)",
            [requested.enabled],
        )
        .map_err(db)?;
        // Discard upload work only. Neither local tasks nor remote mirrors
        // are erased when a person turns off synchronization.
        tx.execute(
            "DELETE FROM sync_dirty WHERE session_id IN (
             SELECT session_id FROM sync_session_owners JOIN temp.sync_context USING(scope))",
            [],
        )
        .map_err(db)?;
        tx.execute(
            "INSERT INTO sync_policy_receipts SELECT scope,?1,?2 FROM temp.sync_context",
            params![command_id, digest],
        )
        .map_err(db)?;
        let result = read(&tx)?.ok_or(STALE)?;
        tx.commit().map_err(db)?;
        Ok(result)
    }
}
