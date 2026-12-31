//! Only local audit metadata is durable. A pending capability cannot survive
//! a restart or account change. Running mutations require manual reconciliation.
use super::*;
use AccessPhase::*;

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
       "CREATE TABLE IF NOT EXISTS tool_access(
           seq INTEGER PRIMARY KEY, scope TEXT NOT NULL, id TEXT NOT NULL UNIQUE,
           phase INTEGER NOT NULL, expires INTEGER NOT NULL, metadata BLOB NOT NULL);
        CREATE INDEX IF NOT EXISTS tool_scope ON tool_access(scope, seq);
        CREATE TABLE IF NOT EXISTS tool_shares(
           id TEXT PRIMARY KEY,receipt TEXT NOT NULL,peer TEXT NOT NULL,pin TEXT NOT NULL,
           created INTEGER NOT NULL,expires INTEGER NOT NULL,withdrawn INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS tool_decisions(
           seq INTEGER PRIMARY KEY, id TEXT NOT NULL, phase INTEGER NOT NULL, created INTEGER NOT NULL);
        CREATE INDEX IF NOT EXISTS tool_history ON tool_decisions(id,seq);"
    ).map_err(db)?;
    let tx = conn.unchecked_transaction().map_err(db)?;
    retire(&tx)?;
    tx.commit().map_err(db)
}

pub(super) fn retire(conn: &Connection) -> Result<(), String> {
    for (before, after) in [
        (AccessPending, AccessExpired),
        (AccessRunning, AccessInterrupted),
        (AccessReady, AccessExpired),
    ] {
        conn.execute("INSERT INTO tool_decisions(id,phase,created) SELECT id,?,? FROM tool_access WHERE phase=? AND expires>0",
            params![after as i32,now(),before as i32]).map_err(db)?;
        conn.execute(
            "UPDATE tool_access SET phase=?,expires=0 WHERE phase=? AND expires>0",
            params![after as i32, before as i32],
        )
        .map_err(db)?;
    }
    Ok(())
}

fn item(row: &rusqlite::Row<'_>) -> rusqlite::Result<AccessReceipt> {
    let body: Vec<u8> = row.get(0)?;
    let mut receipt =
        AccessReceipt::decode(body.as_slice()).map_err(|_| rusqlite::Error::InvalidQuery)?;
    receipt.phase = row.get(1)?;
    receipt.expires = row.get(2)?;
    if receipt.phase() == AccessInterrupted {
        receipt.issue = "操作期间服务已中断。请核对目标和副本，确认后再决定是否另行申请。".into();
    }
    Ok(receipt)
}

impl ConversationStore {
    pub fn tool_receipts(&self, scope: &str) -> Result<Vec<AccessReceipt>, String> {
        let mut query=self.conn.prepare(
            "SELECT metadata,phase,expires FROM tool_access WHERE scope=? ORDER BY seq DESC LIMIT 24"
        ).map_err(db)?;
        let rows = query.query_map([scope], item).map_err(db)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(db)
    }

    pub fn tool_receipt(&self, scope: &str, id: &str) -> Result<AccessReceipt, String> {
        self.conn
            .query_row(
                "SELECT metadata,phase,expires FROM tool_access WHERE scope=? AND id=?",
                params![scope, id],
                item,
            )
            .optional()
            .map_err(db)?
            .ok_or("找不到此成员或任务的审批记录。".into())
    }

    pub fn prepare_tool(&mut self, scope: &str, r: &AccessReceipt) -> Result<(), String> {
        if r.phase() != AccessPending
            || r.expires <= now()
            || r.id.len() != 32
            || !r.id.bytes().all(|b| b.is_ascii_hexdigit())
            || r.encoded_len() > 12288
        {
            return Err(INVALID.into());
        }
        let tx = self.conn.transaction().map_err(db)?;
        let inserted=tx.execute("INSERT OR IGNORE INTO tool_access(scope,id,phase,expires,metadata) VALUES(?,?,?,?,?)",
            params![scope,r.id,r.phase,r.expires,r.encode_to_vec()]).map_err(db)?;
        if inserted != 1 {
            return Err("此操作已经登记，请核对原回执。".into());
        }
        tx.execute(
            "INSERT INTO tool_decisions(id,phase,created) VALUES(?,?,?)",
            params![r.id, r.phase, now()],
        )
        .map_err(db)?;
        tx.commit().map_err(db)
    }

    /// A compare-and-swap commits the approval before an operation can run.
    /// Only the same scope may consume, revoke or reconcile its receipt.
    pub fn move_tool(
        &mut self,
        scope: &str,
        id: &str,
        phase: AccessPhase,
        expires: u32,
        issue: &str,
    ) -> Result<(), String> {
        let mut r = self.tool_receipt(scope, id)?;
        let before = r.phase();
        let at = now();
        let valid = match (before, phase) {
            (AccessPending, AccessRunning) => r.expires > at && expires > at,
            (AccessPending, AccessRefused | AccessCancelled | AccessRevoked | AccessExpired)
            | (AccessRunning, AccessFailed | AccessCancelled | AccessRevoked | AccessInterrupted)
            | (AccessReady, AccessExpired | AccessRevoked)
            | (AccessInterrupted, AccessReconciled) => expires == 0,
            (AccessRunning, AccessReady) => r.expires > at && (expires == 0 || expires > at),
            (AccessReady, AccessConsumed) => r.expires > at && expires == 0,
            _ => false,
        };
        if !valid || issue.len() > 1024 {
            return Err("该审批已处理、已过期或不能执行此操作。".into());
        }
        r.phase = phase as i32;
        r.expires = expires;
        r.issue = issue.into();
        let tx = self.conn.transaction().map_err(db)?;
        if tx.execute("UPDATE tool_access SET phase=?,expires=?,metadata=? WHERE scope=? AND id=? AND phase=?",
           params![r.phase,expires,r.encode_to_vec(),scope,id,before as i32]).map_err(db)?!=1 {return Err(INVALID.into());}
        tx.execute(
            "INSERT INTO tool_decisions(id,phase,created) VALUES(?,?,?)",
            params![id, r.phase, at],
        )
        .map_err(db)?;
        tx.commit().map_err(db)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn receipt(id: &str) -> AccessReceipt {
        AccessReceipt {
            id: id.to_owned(),
            phase: AccessPending.into(),
            expires: now() + 90,
            actor: "owner".into(),
            ..Default::default()
        }
    }
    #[test]
    fn scope_revision_and_decisions_cannot_be_replayed() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        let id = &"d".repeat(32);
        db.prepare_tool("a", &receipt(id)).unwrap();
        assert!(db.prepare_tool("a", &receipt(id)).is_err());
        assert!(db
            .move_tool("b", id, AccessRunning, now() + 45, "")
            .is_err());
        assert!(db.tool_receipts("b").unwrap().is_empty());
        db.move_tool("a", id, AccessRunning, now() + 45, "")
            .unwrap();
        assert!(db
            .move_tool("a", id, AccessRunning, now() + 45, "")
            .is_err());
        db.move_tool("a", id, AccessReady, now() + 300, "").unwrap();
        db.move_tool("a", id, AccessRevoked, 0, "").unwrap();
        assert!(db.move_tool("a", id, AccessConsumed, 0, "").is_err());
        let n: i32 = db
            .conn
            .query_row(
                "SELECT COUNT(*) FROM tool_decisions WHERE id=?",
                [id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(n, 4);
    }
    #[test]
    fn crash_never_repeats_inflight_or_completed_side_effects() {
        let tmp = tempfile::tempdir().unwrap();
        let file = tmp.path().join("host.sqlite");
        let a = &"a".repeat(32);
        let b = &"b".repeat(32);
        let c = &"c".repeat(32);
        {
            let mut db = ConversationStore::open(&file).unwrap();
            for id in [a, b, c] {
                db.prepare_tool("a", &receipt(id)).unwrap();
            }
            db.move_tool("a", a, AccessRunning, now() + 45, "").unwrap();
            db.move_tool("a", b, AccessRunning, now() + 45, "").unwrap();
            db.move_tool("a", b, AccessReady, 0, "").unwrap();
        }
        let mut db = ConversationStore::open(&file).unwrap();
        assert_eq!(db.tool_receipt("a", a).unwrap().phase(), AccessInterrupted);
        assert_eq!(db.tool_receipt("a", b).unwrap().phase(), AccessReady);
        assert_eq!(db.tool_receipt("a", c).unwrap().phase(), AccessExpired);
        for id in [a, b, c] {
            assert!(db
                .move_tool("a", id, AccessRunning, now() + 45, "")
                .is_err());
        }
        db.move_tool("a", a, AccessReconciled, 0, "").unwrap();
        assert!(db.prepare_tool("a", &receipt(a)).is_err());
    }
}
