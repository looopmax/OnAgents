//! The single Host writer commits each state transition and its command
//! receipt together. Pending work is never replayed from the database.
mod device;
#[cfg(test)]
mod session_tests;
mod sessions;
#[cfg(test)]
mod team_tests;
mod teams;
use crate::{
    agent_loop::{self, Decision},
    agent_ui,
    context::Memory,
};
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
    #[serde(skip)]
    pub context: Memory,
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

    fn check_generation_budget(&self) -> Result<(), String> {
        self.check_budget()?;
        let calls = agent_loop::minimum_calls(&self.task);
        if self.task.attempts + calls > MAX_CALLS {
            return Err(format!(
                "这一轮需要 {calls} 次调用，剩余额度不足，请新建任务。"
            ));
        }
        Ok(())
    }

    fn schedule(&mut self, approved: bool) -> Result<(), String> {
        self.check_generation_budget()?;
        self.task.error.clear();
        match agent_loop::decide(&self.task, approved) {
            Decision::WaitForGrant => self.transition(Stage::Waiting),
            Decision::WaitForInput => self.transition(Stage::NeedsInput),
            Decision::Invoke(_) => {
                self.task.attempts += 1;
                self.transition(Stage::Running);
            }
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
    Discover(DeviceProfile),
    EndDiscovery,
    Stop,
}

pub struct Conditions {
    pub busy: u32,
    pub activity_id: String,
    pub discovery_id: String,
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
    let mut record: Record = serde_json::from_slice(&data).map_err(|_| DB)?;
    if record.task.row.as_ref().is_none_or(|r| r.id != id) || record.task.member.is_none() {
        return Err(DB.into());
    }
    if record.row().session_id == 0 {
        record.task.row.as_mut().unwrap().session_id = id;
    }
    Ok(record)
}

fn save(conn: &Connection, rec: &Record) -> Result<(), String> {
    let row = rec.row();
    let data = serde_json::to_vec(rec).map_err(|_| DB)?;
    conn.execute("INSERT INTO tasks (id,stage,summary,data,team_id) VALUES (?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET stage=excluded.stage,summary=excluded.summary,data=excluded.data",
        params![row.id,row.stage,row.encode_to_vec(),data,row.team_id]).map_err(db)?;
    Ok(())
}

fn interrupt(conn: &Connection, id: u32) -> Result<(), String> {
    let mut rec = record(conn, id)?;
    rec.transition(Stage::Interrupted);
    rec.task.error = INTERRUPTED.into();
    sessions::append(conn, &rec, SessionEventKind::Failed, Step::Idle)?;
    save(conn, &rec)
}

// Keep a standalone, consistent database image including any WAL pages. Never
// replace an older backup. Failure leaves the original schema untouched.
fn backup_before_upgrade(conn: &Connection, path: &Path, version: i32) -> Result<(), String> {
    use std::{fs::File, os::unix::fs::OpenOptionsExt};
    const BACKUP: &str = "无法备份旧版数据库，请检查本机可用空间和目录权限。";
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let path = path.with_extension(format!("v{version}-{stamp}.sqlite3"));
    let file = File::options()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&path)
        .map_err(|_| BACKUP)?;
    conn.execute("VACUUM INTO ?1", [path.to_str().ok_or(BACKUP)?])
        .map_err(|_| BACKUP)?;
    file.sync_all().map_err(|_| BACKUP)?;
    File::open(path.parent().ok_or(BACKUP)?)
        .and_then(|d| d.sync_all())
        .map_err(|_| BACKUP)?;
    Ok(())
}

impl Store {
    pub fn open(path: &Path) -> Result<Self, String> {
        let conn = Connection::open(path).map_err(db)?;
        let version: i32 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .map_err(db)?;
        if !(0..=3).contains(&version) {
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
        if version == 1 || version == 2 {
            backup_before_upgrade(&conn, path, version)?;
        }
        if version < 2 {
            teams::migrate(&conn)?;
        }
        if version < 3 {
            sessions::migrate(&conn)?;
        }
        device::ensure(&conn)?;
        // Crashes leave the attempt charged. Never infer or access files on boot.
        let mut query = conn
            .prepare("SELECT id FROM tasks WHERE stage=?")
            .map_err(db)?;
        let rows = query
            .query_map([Stage::Running as i32], |r| r.get::<_, u32>(0))
            .map_err(db)?;
        let ids: Vec<_> = rows.collect::<rusqlite::Result<_>>().map_err(db)?;
        drop(query);
        let tx = conn.unchecked_transaction().map_err(db)?;
        for id in ids {
            interrupt(&tx, id)?;
        }
        tx.commit().map_err(db)?;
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
        let mut history = query
            .query_map([HISTORY, offset], |r| r.get::<_, Vec<u8>>(0))
            .map_err(db)?
            .map(|b| TaskRow::decode(b.map_err(db)?.as_slice()).map_err(|_| DB.to_owned()))
            .collect::<Result<Vec<_>, _>>()?;
        for row in &mut history {
            if row.session_id == 0 {
                row.session_id = row.id;
            }
        }
        let selected = if selected == 0 {
            history.first().map_or(0, |r| r.id)
        } else {
            selected
        };
        let task = if selected == 0 {
            None
        } else {
            let mut rec = record(&self.0, selected)?;
            rec.task.budget_exhausted = rec.check_generation_budget().is_err();
            Some(rec.task)
        };
        Ok(Snapshot {
            device: Some(device::profile(&self.0)?),
            member: member(&self.0)?,
            teams: teams::list(&self.0)?,
            pending_by_team: teams::pending(&self.0)?,
            history,
            total,
            session: task
                .as_ref()
                .map(|t| sessions::view(&self.0, t))
                .transpose()?,
            selected: task,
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
        if (cmd.request_input || cmd.continue_from != 0) && op != Operation::Start
            || (!cmd.device_id.is_empty()
                && !matches!(op, Operation::RenameDevice | Operation::DiscoverDevices))
            || cmd.ui_event.is_some() != (op == Operation::SubmitInput)
        {
            return Err("命令与交互内容不匹配。".into());
        }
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
        // A dialog may outlive the job it described. A previous confirmation
        // cannot abort a different job.
        if matches!(op, Operation::StopHost | Operation::CancelInstall)
            && cmd.expected_activity != env.activity_id
        {
            return Err("本机正在执行的工作已变化，请查看最新状态后重新确认。".into());
        }
        match op {
            Operation::RenameDevice | Operation::DiscoverDevices
                if !env.discovery_id.is_empty() =>
            {
                return Err("请先关闭附近发现。".into());
            }
            Operation::RenameDevice => device::rename(&tx, cmd)?,
            Operation::DiscoverDevices => {
                let profile = device::profile(&tx)?;
                if profile.id != cmd.device_id || profile.revision != cmd.revision {
                    return Err("本机资料已变化，请刷新后重试。".into());
                }
                effect = Effect::Discover(profile);
            }
            Operation::EndDiscovery => {
                if env.discovery_id.is_empty() || cmd.expected_activity != env.discovery_id {
                    return Err("附近发现状态已变化，请刷新后重试。".into());
                }
                effect = Effect::EndDiscovery;
            }
            Operation::SaveTeam => {
                if member(&tx)?.is_none() {
                    return Err("请先创建本机成员。".into());
                }
                teams::save_team(&tx, cmd.team.as_ref().ok_or("请先配置小组。")?)?;
            }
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
                    let team = cmd
                        .team
                        .as_ref()
                        .map(|t| teams::resolve(&tx, t))
                        .transpose()?;
                    if let Some(t) = &team {
                        teams::require_idle(&tx, t.id)?;
                    }
                    if team.is_some() && cmd.paths.is_empty() {
                        return Err("请为小组选择需要核对的资料。".into());
                    }
                    let default_member = match &team {
                        Some(t) => t.editor.clone().ok_or(DB)?,
                        None => member(&tx)?.ok_or("请先创建本机成员。")?,
                    };
                    let paths = if cmd.paths.is_empty() {
                        vec![]
                    } else {
                        files::inspect(&cmd.paths)?
                    };
                    selected = tx
                        .query_row("SELECT COALESCE(MAX(id),0)+1 FROM tasks", [], |r| r.get(0))
                        .map_err(db)?;
                    let (session_id, previous) = sessions::start(&tx, cmd, selected)?;
                    let member = previous.unwrap_or(default_member);
                    let task = Task {
                        execution_device: Some(device::profile(&tx)?),
                        interaction: cmd.request_input.then(Interaction::default),
                        row: Some(TaskRow {
                            id: selected,
                            session_id,
                            goal: checked(&cmd.text, 1500, "任务目标")?,
                            created: now(),
                            member_name: member.name.clone(),
                            team_id: team.as_ref().map_or(0, |t| t.id),
                            team_name: team.as_ref().map(|t| t.name.clone()).unwrap_or_default(),
                            ..Default::default()
                        }),
                        member: Some(member),
                        team,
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
                        context: Memory::default(),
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
                    Operation::SubmitInput if stage == Stage::NeedsInput => {
                        let interaction = rec.task.interaction.as_mut().ok_or(DB)?;
                        if interaction.response.is_some() {
                            return Err(CONFLICT.into());
                        }
                        let surface = interaction.surface.as_ref().ok_or(DB)?;
                        let event = cmd.ui_event.as_ref().ok_or(CONFLICT)?;
                        interaction.response = Some(agent_ui::validate(surface, event)?);
                        rec.verify_sources()?;
                        rec.schedule(false)?;
                    }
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
                                | Stage::NeedsInput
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
                sessions::applied(&tx, &rec, op)?;
                if rec.row().stage() == Stage::Running {
                    env.can_run?;
                    if env.busy != 0 || env.installing {
                        return Err("本机正在工作，请稍后再试。".into());
                    }
                    rec.context = sessions::memory(&tx, rec.row().session_id)?;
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

    // The coordinator must durably reserve each subsequent call before it
    // hands work to the next role. The first reservation is part of APPROVE.
    pub fn reserve_next(
        &self,
        id: u32,
        revision: u32,
        elapsed: Duration,
        step: Step,
    ) -> Result<(), String> {
        let tx = self.0.unchecked_transaction().map_err(db)?;
        let mut rec = record(&tx, id)?;
        if rec.row().stage() != Stage::Running
            || rec.row().revision != revision
            || rec.task.team.is_none()
        {
            return Err(CONFLICT.into());
        }
        rec.spent_ms = elapsed.as_millis() as u64;
        rec.check_budget()?;
        rec.task.attempts += 1;
        save(&tx, &rec)?;
        sessions::append(&tx, &rec, SessionEventKind::Invoked, step)?;
        tx.commit().map_err(db)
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
        let tx = self.0.unchecked_transaction().map_err(db)?;
        let mut rec = record(&tx, id)?;
        if rec.row().stage() != Stage::Running || rec.row().revision != revision {
            return Ok(());
        }
        rec.spent_ms = elapsed.as_millis() as u64;
        use SessionEventKind as K;
        let result = result.and_then(|c| {
            let surface = if agent_loop::designing(&rec.task) {
                let key = format!("{}-{id}-{revision}", rec.row().session_id);
                Some(agent_ui::parse(key, &c.text)?)
            } else {
                None
            };
            Ok((c, surface))
        });
        let kind = match result {
            Ok((c, Some(surface))) => {
                rec.task.interaction = Some(Interaction {
                    surface: Some(surface),
                    response: None,
                    input_tokens: c.input_tokens,
                    output_tokens: c.output_tokens,
                });
                rec.transition(Stage::NeedsInput);
                K::Asked
            }
            Ok((c, None))
                if rec.task.drafts.last().is_some_and(|old| {
                    old.text.split_whitespace().eq(c.text.split_whitespace())
                }) =>
            {
                rec.task.error = "模型未改动正文，已保留上一版。可以换一种说法要求修改。".into();
                rec.task.instruction.clear();
                rec.transition(Stage::Review);
                K::Unchanged
            }
            Ok((c, None)) => {
                rec.task.drafts.push(Draft {
                    version: rec.task.drafts.len() as u32 + 1,
                    text: c.text,
                    instruction: std::mem::take(&mut rec.task.instruction),
                    input_tokens: c.input_tokens,
                    output_tokens: c.output_tokens,
                    created: now(),
                    turns: c.turns,
                });
                rec.transition(Stage::Review);
                K::DraftSaved
            }
            Err(reason) => {
                rec.task.error = reason;
                rec.transition(Stage::Interrupted);
                K::Failed
            }
        };
        save(&tx, &rec)?;
        sessions::append(&tx, &rec, kind, Step::Idle)?;
        tx.commit().map_err(db)
    }
}

#[cfg(test)]
mod tests;
