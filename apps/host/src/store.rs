//! The single Host writer commits each state transition and its command
//! receipt together. Pending work is never replayed from the database.
use crate::{engine::Completion, files, wire::*};
use prost::Message;
use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::{
    path::Path,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

pub const LIMIT_MS: u64 = 15 * 60 * 1000;
const MAX_CALLS: u32 = 12;
const HISTORY: u32 = 40;
const CONFLICT: &str = "任务已更新，请查看最新状态再操作。";
const DB: &str = "无法读取或保存本机数据，请检查磁盘和文件权限。";
const INTERRUPTED: &str = "服务在生成期间停止。没有保存未完成的草稿，重试会再次消耗一次调用。";

pub struct Store(Connection);

#[derive(Serialize, Deserialize)]
pub struct Record {
    pub task: Task,
    // Only the record in the Host database contains the bound inode identity.
    pub files: Vec<files::Source>,
    pub spent_ms: u64,
}

impl Record {
    pub fn row(&self) -> &TaskRow {
        self.task.row.as_ref().expect("persisted task row")
    }
    fn transition(&mut self, stage: Stage) {
        let row = self.task.row.as_mut().unwrap();
        row.set_stage(stage);
        row.revision += 1;
    }

    fn check_budget(&self) -> Result<(), String> {
        if self.task.attempts >= MAX_CALLS || self.spent_ms >= LIMIT_MS {
            return Err("已用完 12 次调用或 15 分钟预算，请新建任务。".into());
        }
        Ok(())
    }

    fn verify_sources(&self) -> Result<(), String> {
        if !self.files.is_empty() {
            let paths: Vec<_> = self.files.iter().map(|s| s.path.clone()).collect();
            if files::inspect(&paths)? != self.files {
                return Err("原始资料有变化，请新建任务重新选择。".into());
            }
        }
        Ok(())
    }

    fn schedule(&mut self, approved: bool) -> Result<(), String> {
        self.check_budget()?;
        self.task.error.clear();
        if !self.files.is_empty() && !approved {
            self.transition(Stage::Waiting);
        } else {
            self.task.attempts += 1;
            self.transition(Stage::Running);
        }
        Ok(())
    }
}

pub enum Effect {
    None,
    Run(Box<Record>),
    Cancel,
    Install(Option<String>),
    CancelInstall,
    Stop,
}

pub struct Conditions {
    pub busy: u32,
    pub activity_id: String,
    pub installing: bool,
    pub can_run: Result<(), String>,
    pub can_install: Result<(), String>,
}

fn db(_: rusqlite::Error) -> String {
    DB.into()
}
fn now() -> u32 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as u32
}

fn checked(text: &str, max: usize, label: &str) -> Result<String, String> {
    let text = text.trim();
    if text.is_empty() || text.contains('\0') || text.chars().count() > max {
        return Err(format!("{label}应为 1 至 {max} 个字符。"));
    }
    Ok(text.to_owned())
}

fn member(conn: &Connection) -> Result<Option<Member>, String> {
    let data: Option<Vec<u8>> = conn
        .query_row("SELECT member FROM settings WHERE id=1", [], |r| r.get(0))
        .optional()
        .map_err(db)?;
    data.map(|bytes| Member::decode(bytes.as_slice()).map_err(|_| DB.to_owned()))
        .transpose()
}

fn record(conn: &Connection, id: u32) -> Result<Record, String> {
    let data: Vec<u8> = conn
        .query_row("SELECT data FROM tasks WHERE id=?", [id], |r| r.get(0))
        .optional()
        .map_err(db)?
        .ok_or("找不到这项任务。")?;
    let record: Record = serde_json::from_slice(&data).map_err(|_| DB)?;
    if record.task.row.as_ref().is_none_or(|r| r.id != id) || record.task.member.is_none() {
        return Err(DB.into());
    }
    Ok(record)
}

fn save(conn: &Connection, rec: &Record) -> Result<(), String> {
    let row = rec.row();
    let data = serde_json::to_vec(rec).map_err(|_| DB)?;
    conn.execute("INSERT INTO tasks (id,stage,summary,data) VALUES (?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET stage=excluded.stage,summary=excluded.summary,data=excluded.data",
        params![row.id,row.stage,row.encode_to_vec(),data]).map_err(db)?;
    Ok(())
}

fn interrupt(conn: &Connection, id: u32) -> Result<(), String> {
    let mut rec = record(conn, id)?;
    rec.transition(Stage::Interrupted);
    rec.task.error = INTERRUPTED.into();
    save(conn, &rec)
}

impl Store {
    pub fn open(path: &Path) -> Result<Self, String> {
        let conn = Connection::open(path).map_err(db)?;
        let version: i32 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .map_err(db)?;
        if version > 1 {
            return Err("数据来自更高版本，请更新 OnAgents。".into());
        }
        conn.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;")
            .map_err(db)?;
        if version == 0 {
            conn.execute_batch("BEGIN;
                CREATE TABLE tasks(id INTEGER PRIMARY KEY, stage INTEGER NOT NULL, summary BLOB NOT NULL, data BLOB NOT NULL);
                CREATE TABLE settings(id INTEGER PRIMARY KEY CHECK(id=1),member BLOB NOT NULL);
                CREATE TABLE receipts(id TEXT PRIMARY KEY, digest BLOB NOT NULL, selected INTEGER NOT NULL);
                PRAGMA user_version=1;
                COMMIT;").map_err(db)?;
        }
        // Crashes leave the attempt charged. Never infer or access files on boot.
        let mut query = conn
            .prepare("SELECT id FROM tasks WHERE stage=?")
            .map_err(db)?;
        let rows = query
            .query_map([Stage::Running as i32], |r| r.get::<_, u32>(0))
            .map_err(db)?;
        let ids: Vec<_> = rows.collect::<rusqlite::Result<_>>().map_err(db)?;
        drop(query);
        for id in ids {
            interrupt(&conn, id)?;
        }
        Ok(Self(conn))
    }

    pub fn snapshot(&self, selected: u32, offset: u32) -> Result<Snapshot, String> {
        let total: u32 = self
            .0
            .query_row("SELECT COUNT(*) FROM tasks", [], |r| r.get(0))
            .map_err(db)?;
        let mut query = self
            .0
            .prepare("SELECT summary FROM tasks ORDER BY id DESC LIMIT ? OFFSET ?")
            .map_err(db)?;
        let history = query
            .query_map([HISTORY, offset], |r| r.get::<_, Vec<u8>>(0))
            .map_err(db)?
            .map(|b| TaskRow::decode(b.map_err(db)?.as_slice()).map_err(|_| DB.to_owned()))
            .collect::<Result<Vec<_>, _>>()?;
        let selected = if selected == 0 {
            history.first().map_or(0, |r| r.id)
        } else {
            selected
        };
        Ok(Snapshot {
            member: member(&self.0)?,
            history,
            total,
            selected: if selected == 0 {
                None
            } else {
                Some(record(&self.0, selected)?.task)
            },
            ..Default::default()
        })
    }

    pub fn apply(
        &mut self,
        cmd: &Command,
        digest: &[u8],
        env: Conditions,
    ) -> Result<(u32, Effect), String> {
        let op = Operation::try_from(cmd.operation).map_err(|_| "无法识别的操作。")?;
        if op == Operation::Sync {
            return Ok((cmd.task_id, Effect::None));
        }
        if cmd.command_id.is_empty() || cmd.command_id.len() > 96 {
            return Err("命令标识无效。".into());
        }
        let tx = self.0.transaction().map_err(db)?;
        let previous: Option<(Vec<u8>, u32)> = tx
            .query_row(
                "SELECT digest,selected FROM receipts WHERE id=?",
                [&cmd.command_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(db)?;
        if let Some((previous, selected)) = previous {
            if previous != digest {
                return Err("命令标识已用于其他操作。".into());
            }
            return Ok((selected, Effect::None));
        }
        let mut selected = cmd.task_id;
        let mut effect = Effect::None;
        // A dialog may outlive the job it described, especially with two
        // windows open. A previous confirmation cannot abort a different job.
        if matches!(op, Operation::StopHost | Operation::CancelInstall)
            && cmd.expected_activity != env.activity_id
        {
            return Err("本机正在执行的工作已变化，请查看最新状态后重新确认。".into());
        }
        match op {
            Operation::SaveMember => {
                let mut m = cmd.member.clone().ok_or("请填写成员资料。")?;
                m.name = checked(&m.name, 24, "名字")?;
                if m.name.chars().any(char::is_control) || m.avatar > 4 {
                    return Err("请检查成员名字和头像。".into());
                }
                m.instructions = checked(&m.instructions, 800, "职责")?;
                tx.execute(
                    "INSERT OR REPLACE INTO settings(id,member) VALUES (1,?)",
                    [m.encode_to_vec()],
                )
                .map_err(db)?;
            }
            Operation::ImportModel | Operation::DownloadModel => {
                if env.busy != 0 || env.installing {
                    return Err("请先等待当前工作结束。".into());
                }
                env.can_install?;
                effect = Effect::Install(if op == Operation::ImportModel {
                    Some(cmd.text.clone())
                } else {
                    None
                });
            }
            Operation::CancelInstall if env.installing => effect = Effect::CancelInstall,
            Operation::StopHost => {
                if env.busy != 0 {
                    interrupt(&tx, env.busy)?;
                }
                effect = Effect::Stop;
            }
            Operation::Sync | Operation::CancelInstall => return Err(CONFLICT.into()),
            _ => {
                let mut rec = if op == Operation::Start {
                    env.can_run.clone()?;
                    let member = member(&tx)?.ok_or("请先创建本机成员。")?;
                    let paths = if cmd.paths.is_empty() {
                        vec![]
                    } else {
                        files::inspect(&cmd.paths)?
                    };
                    selected = tx
                        .query_row("SELECT COALESCE(MAX(id),0)+1 FROM tasks", [], |r| r.get(0))
                        .map_err(db)?;
                    let task = Task {
                        row: Some(TaskRow {
                            id: selected,
                            goal: checked(&cmd.text, 1500, "任务目标")?,
                            created: now(),
                            member_name: member.name.clone(),
                            ..Default::default()
                        }),
                        member: Some(member),
                        sources: paths
                            .iter()
                            .map(|s| Source {
                                path: s.path.clone(),
                                bytes: s.size as u32,
                            })
                            .collect(),
                        ..Default::default()
                    };
                    Record {
                        task,
                        files: paths,
                        spent_ms: 0,
                    }
                } else {
                    let current = record(&tx, selected)?;
                    if cmd.revision != current.row().revision {
                        return Err(CONFLICT.into());
                    }
                    current
                };
                let stage = rec.row().stage();
                match op {
                    Operation::Start => rec.schedule(false)?,
                    Operation::Decline if stage == Stage::Waiting => {
                        rec.transition(Stage::Declined)
                    }
                    Operation::Approve if stage == Stage::Waiting => rec.schedule(true)?,
                    Operation::Retry if matches!(stage, Stage::Interrupted | Stage::Declined) => {
                        rec.verify_sources()?;
                        rec.schedule(false)?;
                    }
                    Operation::Revise | Operation::Accept if stage == Stage::Review => {
                        if cmd.draft_version != rec.task.drafts.len() as u32 {
                            return Err("只能修改或验收最新版本。".into());
                        }
                        if op == Operation::Accept {
                            rec.task.error.clear();
                            rec.transition(Stage::Accepted);
                        } else {
                            rec.verify_sources()?;
                            rec.task.instruction = checked(&cmd.text, 800, "修改意见")?;
                            rec.schedule(false)?;
                        }
                    }
                    Operation::Cancel
                        if matches!(
                            stage,
                            Stage::Waiting
                                | Stage::Running
                                | Stage::Review
                                | Stage::Interrupted
                                | Stage::Declined
                        ) =>
                    {
                        rec.transition(Stage::Cancelled);
                        if stage == Stage::Running {
                            effect = Effect::Cancel;
                        }
                    }
                    _ => return Err(CONFLICT.into()),
                }
                save(&tx, &rec)?;
                if rec.row().stage() == Stage::Running {
                    env.can_run?;
                    if env.busy != 0 || env.installing {
                        return Err("本机正在工作，请稍后再试。".into());
                    }
                    effect = Effect::Run(Box::new(rec));
                }
            }
        }
        tx.execute(
            "INSERT INTO receipts (id,digest,selected) VALUES (?,?,?)",
            params![cmd.command_id, digest, selected],
        )
        .map_err(db)?;
        tx.commit().map_err(db)?;
        Ok((selected, effect))
    }

    // Persist a small active-time checkpoint. Offline time is not charged.
    pub fn checkpoint(&self, id: u32, revision: u32, elapsed: Duration) -> Result<(), String> {
        let mut rec = record(&self.0, id)?;
        if rec.row().stage() == Stage::Running && rec.row().revision == revision {
            rec.spent_ms = elapsed.as_millis() as u64;
            save(&self.0, &rec)?;
        }
        Ok(())
    }

    pub fn complete(
        &self,
        id: u32,
        revision: u32,
        elapsed: Duration,
        result: Result<Completion, String>,
    ) -> Result<(), String> {
        let mut rec = record(&self.0, id)?;
        if rec.row().stage() != Stage::Running || rec.row().revision != revision {
            return Ok(());
        }
        rec.spent_ms = elapsed.as_millis() as u64;
        match result {
            Ok(c)
                if rec.task.drafts.last().is_some_and(|old| {
                    old.text.split_whitespace().eq(c.text.split_whitespace())
                }) =>
            {
                rec.task.error = "模型未改动正文，已保留上一版。可以换一种说法要求修改。".into();
                rec.task.instruction.clear();
                rec.transition(Stage::Review);
            }
            Ok(c) => {
                rec.task.drafts.push(Draft {
                    version: rec.task.drafts.len() as u32 + 1,
                    text: c.text,
                    instruction: std::mem::take(&mut rec.task.instruction),
                    input_tokens: c.input_tokens,
                    output_tokens: c.output_tokens,
                    created: now(),
                });
                rec.transition(Stage::Review);
            }
            Err(reason) => {
                rec.task.error = reason;
                rec.transition(Stage::Interrupted);
            }
        }
        save(&self.0, &rec)
    }
}

#[cfg(test)]
mod tests;
