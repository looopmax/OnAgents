//! Deferred payloads and new file approvals never survive a Host restart.
//! The per-task ceiling is attached to the ordinary command receipt, including
//! when the process exits immediately after the task creation transaction.
use super::*;

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("CREATE TABLE IF NOT EXISTS local_inference_controls(id TEXT PRIMARY KEY,scope TEXT NOT NULL,digest BLOB NOT NULL);
        CREATE TABLE IF NOT EXISTS local_inference_queue(
        id TEXT PRIMARY KEY,digest BLOB NOT NULL,scope TEXT NOT NULL,label TEXT NOT NULL,limits BLOB NOT NULL,
        deadline INTEGER NOT NULL,calls INTEGER NOT NULL DEFAULT 0,revision INTEGER NOT NULL DEFAULT 1,
        state INTEGER NOT NULL,reason TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS local_inference_scope ON local_inference_queue(scope,state);
        UPDATE local_inference_queue SET state=3,reason='服务已重启，请重新提交排队任务。',revision=revision+1
        WHERE state IN(0,1) AND id NOT IN (SELECT id FROM receipts);").map_err(db)
}
impl Sqlite {
    pub fn enqueue_workspace(
        &self,
        cmd: &Command,
        digest: &[u8; 32],
        scope: &str,
        limits: &InferenceRunLimits,
    ) -> Result<bool, String> {
        if let Some((prior, owner)) = self
            .conn
            .query_row(
                "SELECT digest,scope FROM local_inference_queue WHERE id=?",
                [&cmd.command_id],
                |r| Ok((r.get::<_, Vec<u8>>(0)?, r.get::<_, String>(1)?)),
            )
            .optional()
            .map_err(db)?
        {
            return if prior == digest && owner == scope {
                Ok(false)
            } else {
                Err("排队回执不匹配。".into())
            };
        }
        if self
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM receipts WHERE id=?)",
                [&cmd.command_id],
                |r| r.get::<_, bool>(0),
            )
            .map_err(db)?
        {
            return Err("命令编号已经使用。".into());
        }
        let count:u32=self.conn.query_row("SELECT count(*) FROM local_inference_queue WHERE state IN(0,1) AND id NOT IN (SELECT id FROM receipts)",[],|r|r.get(0)).map_err(db)?;
        if count >= 16 {
            return Err("本机任务队列已满，请完成或取消一项。".into());
        }
        self.conn.execute("INSERT INTO local_inference_queue(id,digest,scope,label,limits,deadline,state,reason) VALUES(?,?,?,?,?,?,0,'')",
            params![cmd.command_id,digest.as_slice(),scope,cmd.text.chars().take(80).collect::<String>(),limits.encode_to_vec(),now().saturating_add(limits.seconds)]).map_err(db)?;
        Ok(true)
    }
    pub fn queue_selected(&self, id: &str) -> Result<u32, String> {
        Ok(self
            .conn
            .query_row("SELECT selected FROM receipts WHERE id=?", [id], |r| {
                r.get(0)
            })
            .optional()
            .map_err(db)?
            .unwrap_or(0))
    }
    pub fn is_queued_id(&self, id: &str) -> Result<bool, String> {
        self.conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM local_inference_queue WHERE id=?)",
                [id],
                |r| r.get(0),
            )
            .map_err(db)
    }
    pub fn queue_rows(&self, scope: &str, selected: u32) -> Result<LocalInferenceQueue, String> {
        let mut q=self.conn.prepare("SELECT q.id,q.label,q.revision,q.state,q.reason,q.limits,q.calls,coalesce(r.selected,0)
            FROM local_inference_queue q LEFT JOIN receipts r ON r.id=q.id AND r.digest=q.digest WHERE q.scope=? AND
            (q.state IN(0,1) OR (q.state=3 AND q.rowid IN(SELECT rowid FROM local_inference_queue WHERE scope=? AND state=3 ORDER BY rowid DESC LIMIT 4)) OR r.selected=?) ORDER BY q.rowid LIMIT 64").map_err(db)?;
        let mut rows = vec![];
        for item in q
            .query_map(params![scope, scope, selected], |r| {
                Ok((
                    r.get::<_, Vec<u8>>(5)?,
                    InferenceQueueRow {
                        id: r.get(0)?,
                        label: r.get(1)?,
                        revision: r.get(2)?,
                        paused: r.get::<_, u32>(3)? == 1,
                        ended: r.get::<_, u32>(3)? == 3,
                        reason: r.get(4)?,
                        calls: r.get(6)?,
                        task_id: r.get(7)?,
                        ..Default::default()
                    },
                ))
            })
            .map_err(db)?
        {
            let (raw, mut row) = item.map_err(db)?;
            row.limits = Some(InferenceRunLimits::decode(raw.as_slice()).map_err(|_| DB)?);
            rows.push(row);
        }
        Ok(LocalInferenceQueue { rows })
    }
    pub fn workspace_queue_state(&self, id: &str, state: u32, reason: &str) -> Result<(), String> {
        self.conn
            .execute(
                "UPDATE local_inference_queue SET state=?2,reason=?3,revision=revision+1
            WHERE id=?1 AND (state!=?2 OR reason!=?3)",
                params![id, state, reason],
            )
            .map_err(db)?;
        Ok(())
    }
    pub fn control_workspace(
        &self,
        scope: &str,
        control: &InferenceQueueControl,
        id: &str,
        digest: &[u8; 32],
        active_task: Option<u32>,
    ) -> Result<bool, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        if let Some((owner, prior)) = tx
            .query_row(
                "SELECT scope,digest FROM local_inference_controls WHERE id=?",
                [id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Vec<u8>>(1)?)),
            )
            .optional()
            .map_err(db)?
        {
            return if owner == scope && prior == digest {
                Ok(false)
            } else {
                Err("队列操作回执不匹配。".into())
            };
        }
        if let Some(active) = active_task {
            if self.queue_selected(&control.id)? == active {
                return Err("此任务正在执行。请等待本次调用结束后再调整预算。".into());
            }
        }
        self.apply_queue_control(scope, control)?;
        tx.execute(
            "INSERT INTO local_inference_controls VALUES(?,?,?)",
            params![id, scope, digest.as_slice()],
        )
        .map_err(db)?;
        tx.commit().map_err(db)?;
        Ok(true)
    }
    fn apply_queue_control(
        &self,
        scope: &str,
        control: &InferenceQueueControl,
    ) -> Result<(), String> {
        let stale = "排队状态已变化，请刷新后重试。";
        let (state,calls,task):(u32,u32,Option<u32>)=self.conn.query_row("SELECT state,calls,r.selected FROM local_inference_queue q LEFT JOIN receipts r ON r.id=q.id AND r.digest=q.digest WHERE q.id=? AND scope=? AND revision=?",
            params![control.id,scope,control.revision],|r|Ok((r.get(0)?,r.get(1)?,r.get(2)?))).optional().map_err(db)?.ok_or(stale)?;
        if state == 3 {
            return Err(stale.into());
        }
        if control.cancel {
            if task.is_some() || control.limits.is_some() || control.confirm {
                return Err(stale.into());
            }
            return self.workspace_queue_state(&control.id, 3, "已取消排队。");
        }
        let limits = control.limits.as_ref().ok_or(stale)?;
        if !control.confirm || limits.calls <= calls {
            return Err("请核对次数、时间及费用策略后确认。".into());
        }
        self.conn.execute("UPDATE local_inference_queue SET limits=?,deadline=?,state=?,reason='',revision=revision+1 WHERE id=?",
            params![limits.encode_to_vec(),now().saturating_add(limits.seconds),if task.is_some(){2}else{0},control.id]).map_err(db)?;
        Ok(())
    }

    // None means the task came from a legacy client with the existing Harness budget.
    pub fn pause_workspace_timeout(&self, task: u32) -> Result<(), String> {
        self.conn.execute("UPDATE local_inference_queue SET state=1,reason='预算暂停 · 执行时限已到。',revision=revision+1 WHERE id IN (SELECT id FROM receipts WHERE selected=?) AND state=2",[task]).map_err(db)?;
        Ok(())
    }

    pub fn task_allowance(
        &self,
        task: u32,
        scope: &str,
        external: bool,
        reserve: bool,
    ) -> Result<Option<u32>, String> {
        let row=self.conn.query_row("SELECT q.id,q.scope,q.limits,q.calls,q.deadline,q.state,q.reason FROM local_inference_queue q JOIN receipts r ON q.id=r.id AND q.digest=r.digest WHERE r.selected=? AND r.id=q.id ORDER BY q.rowid LIMIT 1",[task],
            |r|Ok((r.get::<_,String>(0)?,r.get::<_,String>(1)?,r.get::<_,Vec<u8>>(2)?,r.get::<_,u32>(3)?,r.get::<_,u32>(4)?,r.get::<_,u32>(5)?,r.get::<_,String>(6)?))).optional().map_err(db)?;
        let Some((id, owner, raw, calls, deadline, state, reason)) = row else {
            return Ok(None);
        };
        if owner != scope {
            return Err("发起任务的账号已经改变。".into());
        }
        if state == 1 {
            return Err(reason);
        }
        let l = InferenceRunLimits::decode(raw.as_slice()).map_err(|_| DB)?;
        let remaining = deadline.saturating_sub(now());
        let reason = if remaining == 0 {
            Some("预算暂停 · 已达到执行时限。")
        } else if calls >= l.calls {
            Some("预算暂停 · 已达到模型调用次数上限。")
        } else if external && l.external_usd_cents.is_some() {
            Some("预算暂停 · 该接口费用未知，无法保证金额上限。")
        } else {
            None
        };
        if let Some(reason) = reason {
            self.workspace_queue_state(&id, 1, reason)?;
            return Err(reason.into());
        }
        if reserve {
            self.conn
                .execute(
                    "UPDATE local_inference_queue SET calls=calls+1,revision=revision+1 WHERE id=?",
                    [id],
                )
                .map_err(db)?;
        }
        Ok(Some(remaining))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded_pending_survives_as_notice_and_admitted_budget_survives_restart() {
        let db = Sqlite::open(Path::new(":memory:")).unwrap();
        let limits = InferenceRunLimits {
            calls: 1,
            seconds: 300,
            ..Default::default()
        };
        for i in 0..16 {
            let cmd = Command {
                command_id: format!("q{i}"),
                text: "scope".into(),
                ..Default::default()
            };
            assert!(db.enqueue_workspace(&cmd, &[0; 32], "A", &limits).unwrap());
            assert!(!db.enqueue_workspace(&cmd, &[0; 32], "A", &limits).unwrap());
            assert!(db.enqueue_workspace(&cmd, &[0; 32], "B", &limits).is_err());
        }
        let full = Command {
            command_id: "full".into(),
            ..Default::default()
        };
        assert!(db.enqueue_workspace(&full, &[0; 32], "A", &limits).is_err());
        assert!(db.queue_rows("B", 0).unwrap().rows.is_empty());
        db.conn
            .execute(
                "INSERT INTO receipts(id,digest,selected) VALUES('q1',?,42)",
                [[0u8; 32].as_slice()],
            )
            .unwrap();
        db.workspace_queue_state("q1", 2, "").unwrap();
        assert!(db.task_allowance(42, "A", true, true).unwrap().is_some());
        initialize(&db.conn).unwrap();
        assert!(db.task_allowance(42, "B", false, false).is_err());
        assert!(db
            .task_allowance(42, "A", true, true)
            .unwrap_err()
            .contains("次数"));
        let view = db.queue_rows("A", 42).unwrap();
        assert!(view
            .rows
            .iter()
            .any(|r| r.paused && r.task_id == 42 && r.calls == 1));
        assert!(view
            .rows
            .iter()
            .filter(|r| r.task_id == 0)
            .all(|r| r.ended && r.reason.contains("重新提交")));
        assert!(db.enqueue_workspace(&full, &[0; 32], "A", &limits).unwrap());
    }
}
