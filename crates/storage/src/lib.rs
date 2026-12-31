//! The single Host writer commits each state transition and its command
//! receipt together. Pending work is never replayed from the database.
mod conversations;
pub use conversations::attachments::{AttachmentPreview, ATTACHMENT_KIND};
pub use conversations::device_name::DEVICE_NAME_KIND;
pub use conversations::groups::{GroupDirectory, GROUP_KIND};
pub use conversations::harnesses::models::{ModelPermit, MODEL_KIND};
pub use conversations::harnesses::{HarnessContext, HARNESS_KIND};
pub use conversations::inspection::INSPECTION_KIND;
pub use conversations::remote::{DispatchItem, IncomingChat, CHAT_KIND};
pub use conversations::resume::RESUME_KIND;
pub use conversations::settings::SETTINGS_KIND;
pub fn account_message(kind: &str) -> bool {
    matches!(
        kind,
        CHAT_KIND
            | GROUP_KIND
            | SETTINGS_KIND
            | INSPECTION_KIND
            | DEVICE_NAME_KIND
            | ATTACHMENT_KIND
            | HARNESS_KIND
            | RESUME_KIND
            | MODEL_KIND
            | AGENT_TOOL_KIND
    )
}
mod device;
pub const AGENT_TOOL_KIND: &str = "agent-tool-v1";
pub use conversations::{ChatJob, ConversationStore, DesignJob};
mod hosts;
pub use hosts::HostStore;
mod inference_queue;
mod inference_usage;
mod lease;
#[cfg(all(test, target_os = "linux", not(target_env = "ohos")))]
mod session_tests;
mod sessions;
mod sync;
#[cfg(test)]
mod sync_tests;
#[cfg(all(test, target_os = "linux", not(target_env = "ohos")))]
mod team_tests;
mod teams;
pub mod workspaces;
use onagents_core::wire::*;
use onagents_memory::Memory;
use onagents_scheduler::{interrupt, Journal, Record, Repository};
use prost::Message;
use rusqlite::{params, Connection, OptionalExtension};
use std::{
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};
pub use sync::peer::{Continuation, TASK_EVENT, TASK_FOLLOWUP};
pub use sync::{PulledSession, PulledSessionEvent};
pub use workspaces::{AgentWorkspaceInfo, AgentWorkspaces, DEFAULT_AGENT};
const HISTORY: u32 = 40;
const DB: &str = "无法读取或保存本机数据，请检查磁盘和文件权限。";

/// One writer per workspace. Pass a database in a private, app-owned directory.
/// The connection is dropped first so the file lease also covers final WAL work.
pub struct Sqlite {
    conn: Connection,
    _lease: Option<std::fs::File>,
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
    record.validate_sources()?;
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
// Keep a standalone, consistent database image including any WAL pages. Never
// replace an older backup. Failure leaves the original schema untouched.
fn backup_before_upgrade(conn: &Connection, path: &Path, version: i32) -> Result<(), String> {
    use std::fs::File;
    const BACKUP: &str = "无法备份旧版数据库，请检查本机可用空间和目录权限。";
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()
        .map_err(|_| BACKUP)?;
    let name = path.file_name().ok_or(BACKUP)?;
    let path = parent
        .join(name)
        .with_extension(format!("v{version}-{stamp}.sqlite3"));
    let mut options = File::options();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let file = options.open(&path).map_err(|_| BACKUP)?;
    conn.execute("VACUUM INTO ?1", [path.to_str().ok_or(BACKUP)?])
        .map_err(|_| BACKUP)?;
    file.sync_all().map_err(|_| BACKUP)?;
    #[cfg(unix)]
    File::open(path.parent().ok_or(BACKUP)?)
        .and_then(|d| d.sync_all())
        .map_err(|_| BACKUP)?;
    Ok(())
}

impl Sqlite {
    /// Only used by trusted embeddings to resolve explicitly published slots.
    pub fn agents(&self) -> Result<(Option<Member>, Vec<Team>), String> {
        Ok((member(&self.conn)?, teams::list(&self.conn)?))
    }

    pub fn device_profile(&self) -> Result<DeviceProfile, String> {
        device::profile(&self.conn)
    }
    pub fn open(path: &Path) -> Result<Self, String> {
        Self::open_with_device_name(path, device::system_name().as_deref())
    }

    /// A native UI can supply a name captured on its main thread. Only the
    /// automatic display name follows the system, never a user override.
    pub fn open_with_device_name(path: &Path, system_name: Option<&str>) -> Result<Self, String> {
        let (conn, lease) = lease::open(path)?;
        let version: i32 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .map_err(db)?;
        if !(0..=8).contains(&version) {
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
        if (1..=7).contains(&version) {
            backup_before_upgrade(&conn, path, version)?;
        }
        if version < 2 {
            teams::migrate(&conn)?;
        }
        if version < 3 {
            sessions::migrate(&conn)?;
        }
        if version < 4 {
            sync::migrate(&conn)?;
        }
        if version < 5 {
            sync::migrate_scopes(&conn)?;
        }
        if version < 6 {
            sync::consent::migrate(&conn)?;
        }
        if version < 7 {
            sync::consent::migrate_copy_control(&conn)?;
        }
        if version < 8 {
            sync::peer::migrate(&conn)?;
        }
        // A process restart must never silently select the previous account.
        conn.execute_batch(
            "CREATE TEMP TABLE sync_context(id INTEGER PRIMARY KEY CHECK(id=1),scope TEXT NOT NULL);
             INSERT INTO sync_context VALUES(1,'');",
        )
        .map_err(db)?;
        inference_usage::initialize(&conn)?;
        inference_queue::initialize(&conn)?;
        device::ensure(&conn, system_name)?;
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
            interrupt(&Writer(&tx), id)?;
        }
        tx.commit().map_err(db)?;
        Ok(Self {
            conn,
            _lease: lease,
        })
    }
}
impl Repository for Sqlite {
    fn transaction<T>(
        &self,
        write: impl FnOnce(&dyn Journal) -> Result<T, String>,
    ) -> Result<T, String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let result = write(&Writer(&tx))?;
        tx.commit().map_err(db)?;
        Ok(result)
    }
    fn snapshot(&self, selected: u32, offset: u32) -> Result<Snapshot, String> {
        let total: u32 = self
            .conn
            .query_row("SELECT COUNT(*) FROM tasks", [], |r| r.get(0))
            .map_err(db)?;
        let mut query = self
            .conn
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
            let mut rec = record(&self.conn, selected)?;
            rec.task.budget_exhausted = rec.check_generation_budget().is_err();
            Some(rec.task)
        };
        Ok(Snapshot {
            device: Some(device::profile(&self.conn)?),
            member: member(&self.conn)?,
            teams: teams::list(&self.conn)?,
            pending_by_team: teams::pending(&self.conn)?,
            history,
            total,
            session: task
                .as_ref()
                .map(|t| sessions::view(&self.conn, t))
                .transpose()?,
            selected: task,
            ..Default::default()
        })
    }
}

struct Writer<'a>(&'a Connection);

impl Journal for Writer<'_> {
    fn now(&self) -> u32 {
        now()
    }
    fn receipt(&self, key: &str) -> Result<Option<(Vec<u8>, u32)>, String> {
        self.0
            .query_row(
                "SELECT digest,selected FROM receipts WHERE id=?",
                [key],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(db)
    }
    fn remember(&self, key: &str, digest: &[u8], selected: u32) -> Result<(), String> {
        self.0
            .execute(
                "INSERT INTO receipts (id,digest,selected) VALUES (?,?,?)",
                params![key, digest, selected],
            )
            .map_err(db)?;
        Ok(())
    }
    fn device(&self) -> Result<DeviceProfile, String> {
        device::profile(self.0)
    }
    fn rename_device(&self, id: &str, revision: u32, name: &str) -> Result<(), String> {
        device::rename(self.0, id, revision, name)
    }
    fn member(&self) -> Result<Option<Member>, String> {
        member(self.0)
    }
    fn save_member(&self, member: &Member) -> Result<(), String> {
        self.0
            .execute(
                "INSERT OR REPLACE INTO settings(id,member) VALUES (1,?)",
                [member.encode_to_vec()],
            )
            .map_err(db)?;
        Ok(())
    }
    fn save_team(&self, team: &Team) -> Result<(), String> {
        teams::save_team(self.0, team)
    }
    fn idle_team(&self, team: &Team) -> Result<Team, String> {
        let resolved = teams::resolve(self.0, team)?;
        teams::require_idle(self.0, resolved.id)?;
        Ok(resolved)
    }
    fn next_id(&self) -> Result<u32, String> {
        self.0
            .query_row("SELECT COALESCE(MAX(id),0)+1 FROM tasks", [], |r| r.get(0))
            .map_err(db)
    }
    fn start_session(&self, id: u32, previous: Option<(u32, u32)>) -> Result<(), String> {
        sessions::start(self.0, id, previous)
    }
    fn record(&self, id: u32) -> Result<Record, String> {
        record(self.0, id)
    }
    fn save(&self, record: &Record) -> Result<(), String> {
        save(self.0, record)
    }
    fn append(&self, record: &Record, kind: SessionEventKind, step: Step) -> Result<(), String> {
        sessions::append(self.0, record, kind, step)
    }
    fn accept(&self, session: u32, memory: Option<&Memory>) -> Result<(), String> {
        sessions::accept(self.0, session, memory)
    }
    fn memory(&self, session: u32) -> Result<Memory, String> {
        sessions::memory(self.0, session)
    }
}

#[cfg(all(test, target_os = "linux", not(target_env = "ohos")))]
mod support {
    use super::*;
    use onagents_tools::linux::LinuxFiles;
    pub(super) type Store = onagents_scheduler::Scheduler<Sqlite, LinuxFiles>;
    pub(super) fn open(path: &Path) -> Result<Store, String> {
        Ok(Store::new(Sqlite::open(path)?, LinuxFiles))
    }
}
#[cfg(all(test, target_os = "linux", not(target_env = "ohos")))]
mod tests;
