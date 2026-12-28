use super::agent_loop::{self, Decision};
use onagents_core::wire::{Stage, Task, TaskRow};
use onagents_memory::Memory;
use onagents_tools::{self as files, FileAccess};
use serde::{Deserialize, Serialize};
pub const LIMIT_MS: u64 = 15 * 60 * 1000;
pub const MAX_CALLS: u32 = 12;
#[derive(Serialize, Deserialize)]
pub struct Record {
    pub task: Task,
    // Private provider bindings never appear in the UI snapshot.
    pub files: Vec<files::Source>,
    pub spent_ms: u64,
    #[serde(skip)]
    pub context: Memory,
}

impl Record {
    pub fn row(&self) -> &TaskRow {
        self.task.row.as_ref().expect("persisted task row")
    }
    pub(super) fn transition(&mut self, stage: Stage) {
        let row = self.task.row.as_mut().unwrap();
        row.set_stage(stage);
        row.revision += 1;
    }

    pub(super) fn check_budget(&self) -> Result<(), String> {
        if self.task.attempts >= MAX_CALLS || self.spent_ms >= LIMIT_MS {
            return Err("已用完 12 次调用或 15 分钟预算，请新建任务。".into());
        }
        Ok(())
    }

    /// Keep the visible selection and the private bindings inseparable,
    /// including after restoring an older database or swapping adapters.
    pub fn validate_sources(&self) -> Result<(), String> {
        if self.task.sources.len() != self.files.len()
            || self.files.len() > files::MAX_FILES
            || self
                .task
                .sources
                .iter()
                .zip(&self.files)
                .any(|(shown, bound)| {
                    shown.path != bound.path
                        || u64::from(shown.bytes) != bound.size
                        || !(1..=files::MAX_TOTAL_BYTES).contains(&bound.size)
                })
            || self.files.iter().map(|s| s.size).sum::<u64>() > files::MAX_TOTAL_BYTES
        {
            return Err("资料清单与原始选择不一致，请新建任务。".into());
        }
        Ok(())
    }

    pub(super) fn verify_sources(&self, access: &dyn FileAccess) -> Result<(), String> {
        if !self.files.is_empty() {
            let paths: Vec<_> = self.files.iter().map(|s| s.path.clone()).collect();
            if files::inspect_selection(access, &paths)? != self.files {
                return Err("原始资料有变化，请新建任务重新选择。".into());
            }
        }
        Ok(())
    }

    pub fn check_generation_budget(&self) -> Result<(), String> {
        self.check_budget()?;
        let calls = agent_loop::minimum_calls(&self.task);
        if self.task.attempts + calls > MAX_CALLS {
            return Err(format!(
                "这一轮需要 {calls} 次调用，剩余额度不足，请新建任务。"
            ));
        }
        Ok(())
    }

    pub(super) fn schedule(&mut self, approved: bool) -> Result<(), String> {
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
