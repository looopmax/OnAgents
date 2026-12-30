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

pub(crate) fn migrate_copy_control(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "ALTER TABLE sync_policy ADD COLUMN copy_generation TEXT NOT NULL DEFAULT '';
         ALTER TABLE sync_policy ADD COLUMN copy_unconfirmed INTEGER NOT NULL DEFAULT 0
           CHECK(copy_unconfirmed IN (0,1) AND (enabled=0 OR copy_unconfirmed=0));
         PRAGMA user_version=7;",
    )
    .map_err(db)?;
    tx.commit().map_err(db)
}

const RECHECK: &str = "请关闭任务同步并重新核对这台设备的云端副本。";

fn unconfirmed(conn: &Connection) -> Result<bool, String> {
    conn.query_row(
        "SELECT copy_unconfirmed FROM sync_policy JOIN temp.sync_context USING(scope)",
        [],
        |r| r.get(0),
    )
    .optional()
    .map(|value| value.unwrap_or(false))
    .map_err(db)
}

fn read(conn: &Connection) -> Result<Option<TaskSyncPolicy>, String> {
    conn.query_row(
        "SELECT binding,revision,enabled FROM sync_policy JOIN temp.sync_context USING(scope)",
        [],
        |r| {
            Ok(TaskSyncPolicy {
                binding: r.get(0)?,
                device_only: true,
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

    pub fn task_copy_unconfirmed(&self) -> Result<bool, String> {
        unconfirmed(&self.conn)
    }

    /// Persist the uncertainty before sending the only destructive RPC. A crash,
    /// account change or missing reply must not replay the operation or silently
    /// resume uploads. Only an explicit new count check can resolve it.
    pub fn begin_task_copy_erasure(&self, shown: &TaskSyncPolicy) -> Result<(), String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        if shown.enabled || read(&tx)?.as_ref() != Some(shown) || unconfirmed(&tx)? {
            return Err(RECHECK.into());
        }
        tx.execute(
            "UPDATE sync_policy SET copy_unconfirmed=1 WHERE scope=(SELECT scope FROM temp.sync_context)",
            [],
        ).map_err(db)?;
        tx.commit().map_err(db)
    }

    /// Accept only the server's namespace for the current, disabled account.
    /// Return a fresh local review handle even for identical counts. This
    /// prevents a repeated check ID from reviving an old confirmation.
    pub fn reconcile_task_copies(
        &self,
        shown: &TaskSyncPolicy,
        generation: &str,
    ) -> Result<String, String> {
        let generation = match generation {
            "initial" => "",
            s if s.len() == 32
                && s.bytes()
                    .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)) =>
            {
                s
            }
            _ => return Err(RECHECK.into()),
        };
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        if shown.enabled || read(&tx)?.as_ref() != Some(shown) {
            return Err(RECHECK.into());
        }
        tx.execute(
            "UPDATE sync_policy SET copy_generation=?1,copy_unconfirmed=0,
               revision=revision+CASE WHEN copy_generation<>?1 OR copy_unconfirmed=1 THEN 1 ELSE 0 END
             WHERE scope=(SELECT scope FROM temp.sync_context)",
            [generation],
        ).map_err(db)?;
        let handle = tx
            .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
            .map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(handle)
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
        if !requested.device_only
            || requested.binding != current.binding
            || command_id.is_empty()
            || command_id.len() > 96
        {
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
        if requested.enabled && unconfirmed(&tx)? {
            return Err("上次删除结果尚未确认，请先查看本机的云端副本。".into());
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
        // Cancel queued deliveries and unscheduled continuations for this
        // account. Never erase local tasks or previously received history.
        tx.execute_batch(
            "DELETE FROM peer_progress WHERE scope=(SELECT scope FROM temp.sync_context);
             DELETE FROM peer_followups WHERE scope=(SELECT scope FROM temp.sync_context);",
        )
        .map_err(db)?;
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
