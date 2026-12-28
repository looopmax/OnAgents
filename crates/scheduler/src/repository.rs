//! The adapter owns the commit boundary. An error rolls back all writes,
//! including a provisional ID, a session cursor, a budget debit or a receipt.
use crate::{wire::*, Record};
use onagents_memory::Memory;

pub trait Repository {
    fn snapshot(&self, selected: u32, offset: u32) -> Result<Snapshot, String>;
    /// Call once, under the single writer; return its result *after* commit.
    fn transaction<T>(
        &self,
        write: impl FnOnce(&dyn Journal) -> Result<T, String>,
    ) -> Result<T, String>;
}

/// Operations on one transaction. No model launch or file read occurs here.
/// Revision checks and unique constraints must be performed within this view.
pub trait Journal {
    fn now(&self) -> u32;
    fn receipt(&self, key: &str) -> Result<Option<(Vec<u8>, u32)>, String>;
    fn remember(&self, key: &str, digest: &[u8], selected: u32) -> Result<(), String>;
    fn device(&self) -> Result<DeviceProfile, String>;
    fn rename_device(&self, id: &str, revision: u32, name: &str) -> Result<(), String>;
    fn member(&self) -> Result<Option<Member>, String>;
    fn save_member(&self, member: &Member) -> Result<(), String>;
    fn save_team(&self, team: &Team) -> Result<(), String>;
    fn idle_team(&self, team: &Team) -> Result<Team, String>;
    fn next_id(&self) -> Result<u32, String>;
    /// Create a session or atomically advance (session, expected latest task).
    fn start_session(&self, id: u32, previous: Option<(u32, u32)>) -> Result<(), String>;
    fn record(&self, id: u32) -> Result<Record, String>;
    fn save(&self, record: &Record) -> Result<(), String>;
    fn append(&self, record: &Record, kind: SessionEventKind, step: Step) -> Result<(), String>;
    /// Increment accepted count, saving a new projection only for eligible turns.
    fn accept(&self, session: u32, memory: Option<&Memory>) -> Result<(), String>;
    fn memory(&self, session: u32) -> Result<Memory, String>;
}
