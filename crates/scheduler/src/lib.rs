//! Durable command decisions. The scheduler has no operating system,
//! database engine, network or async runtime dependency.
#![forbid(unsafe_code)]
pub mod agent_loop;
pub mod brief;
pub mod collaboration;
pub mod goals;
pub mod profiles;
mod record;
mod repository;
pub mod session;
mod task;
mod tools;
use onagents_core::{agent_ui, wire};
use onagents_models::{self as engine, Completion};
use onagents_tools::FileAccess;
pub use record::{Record, LIMIT_MS, MAX_CALLS};
pub use repository::{Journal, Repository};
use std::time::Duration;
use wire::*;
const CONFLICT: &str = "任务已更新，请查看最新状态再操作。";
const DB: &str = "无法读取或保存本机数据，请检查磁盘和文件权限。";
pub const INTERRUPTED: &str = "服务在生成期间停止。没有保存未完成的草稿，重试会再次消耗一次调用。";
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
    pub can_discover: Result<(), String>,
    pub can_run: Result<(), String>,
    pub can_install: Result<(), String>,
}

fn checked(text: &str, max: usize, label: &str) -> Result<String, String> {
    let text = text.trim();
    if text.is_empty() || text.contains('\0') || text.chars().count() > max {
        return Err(format!("{label}应为 1 至 {max} 个字符。"));
    }
    Ok(text.to_owned())
}

pub fn interrupt(tx: &dyn Journal, id: u32) -> Result<(), String> {
    let mut rec = tx.record(id)?;
    rec.transition(Stage::Interrupted);
    rec.task.error = INTERRUPTED.into();
    tx.append(&rec, SessionEventKind::Failed, Step::Idle)?;
    tx.save(&rec)
}

pub struct Scheduler<S, F> {
    storage: S,
    files: F,
}

impl<S: Repository, F: FileAccess> Scheduler<S, F> {
    pub fn new(storage: S, files: F) -> Self {
        Self { storage, files }
    }
    pub fn storage(&self) -> &S {
        &self.storage
    }
    pub fn files(&self) -> &F {
        &self.files
    }
    pub fn snapshot(&self, id: u32, offset: u32) -> Result<Snapshot, String> {
        self.storage.snapshot(id, offset)
    }

    /// Only the returned, committed effect may be executed by the Harness.
    pub fn apply(
        &mut self,
        cmd: &Command,
        digest: &[u8],
        env: Conditions,
    ) -> Result<(u32, Effect), String> {
        if cmd.version != onagents_core::PROTOCOL_VERSION {
            return Err("客户端和本机服务版本不兼容。".into());
        }
        let op = Operation::try_from(cmd.operation).map_err(|_| "无法识别的操作。")?;
        if op == Operation::InferenceQueue
            || cmd.queue_control.is_some()
            || cmd.execution_limits.is_some()
        {
            return Err("该执行预算需要支持队列的本机桌面服务。".into());
        }
        if op == Operation::AccountBackup || cmd.archive.is_some() {
            return Err("备份只能由本机桌面账号服务操作。".into());
        }
        if op == Operation::DeviceName || cmd.device_name.is_some() {
            return Err("同账号设备改名须由本机账号适配器处理。".into());
        }
        if op == Operation::InspectHost || cmd.inspection.is_some() {
            return Err("查看设备状态只能由本机账号适配器处理。".into());
        }
        if op == Operation::AccountLink || cmd.account_link.is_some() {
            return Err("账号同步只能由本机连接适配器处理。".into());
        }
        if op == Operation::Conversation || cmd.conversation.is_some() {
            return Err("会话命令不能作为工作台任务执行。".into());
        }
        if op == Operation::ManageHosts || cmd.hosts.is_some() {
            return Err("设备关联仅由本机网络宿主管理。".into());
        }
        if (cmd.request_input || cmd.continue_from != 0 || cmd.tools.is_some())
            && op != Operation::Start
            || (!cmd.expected_recipient.is_empty()
                && (!op.may_run_task() || cmd.expected_recipient.len() > 96))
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
        self.storage.transaction(|tx| {
            let previous = tx.receipt(&cmd.command_id)?;
            if let Some((previous, selected)) = previous {
                if previous != digest {
                    return Err("命令标识已用于其他操作。".into());
                }
                // A committed request is not a promise of an active socket.
                // A failed/expired discovery must never reopen on replay.
                if op == Operation::DiscoverDevices && env.discovery_id != cmd.command_id {
                    return Err("本次附近发现未启动或已结束，请重新开启。".into());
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
                Operation::RenameDevice => tx.rename_device(
                    &cmd.device_id,
                    cmd.revision,
                    &profiles::device_name(&cmd.text)?,
                )?,
                Operation::DiscoverDevices => {
                    env.can_discover?;
                    let profile = tx.device()?;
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
                    if tx.member()?.is_none() {
                        return Err("请先创建本机成员。".into());
                    }
                    tx.save_team(&profiles::team(cmd.team.as_ref().ok_or("请先配置小组。")?)?)?;
                }
                Operation::SaveMember => {
                    let mut m = cmd.member.clone().ok_or("请填写成员资料。")?;
                    m.name = checked(&m.name, 24, "名字")?;
                    if m.name.chars().any(char::is_control) || m.avatar > 4 {
                        return Err("请检查成员名字和头像。".into());
                    }
                    m.instructions = checked(&m.instructions, 800, "职责")?;
                    tx.save_member(&m)?;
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
                        interrupt(tx, env.busy)?;
                    }
                    effect = Effect::Stop;
                }
                Operation::Sync | Operation::CancelInstall | Operation::ManageHosts => {
                    return Err(CONFLICT.into())
                }
                _ => (selected, effect) = task::apply(tx, &self.files, cmd, op, env)?,
            }
            tx.remember(&cmd.command_id, digest, selected)?;
            Ok((selected, effect))
        })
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
        self.storage.transaction(|tx| {
            let mut rec = tx.record(id)?;
            if rec.row().stage() != Stage::Running
                || rec.row().revision != revision
                || rec.task.team.is_none()
            {
                return Err(CONFLICT.into());
            }
            rec.spent_ms = elapsed.as_millis() as u64;
            rec.check_budget()?;
            rec.task.attempts += 1;
            tx.save(&rec)?;
            tx.append(&rec, SessionEventKind::Invoked, step)?;
            Ok(())
        })
    }

    /// Save the redacted tool receipt and reserve any continuation in the
    /// same transaction. A crash can never turn this into uncharged inference.
    pub fn record_tool(
        &self,
        id: u32,
        revision: u32,
        elapsed: Duration,
        mut event: ToolEvent,
    ) -> Result<(), String> {
        let blocked = self.storage.transaction(|tx| {
            let mut rec = tx.record(id)?;
            let policy = rec.task.tools.as_ref().ok_or(CONFLICT)?;
            if rec.row().stage() != Stage::Running
                || rec.row().revision != revision
                || rec.task.team.is_some()
                || rec.task.attempts != event.attempt
                || rec
                    .task
                    .tool_events
                    .last()
                    .is_some_and(|e| e.attempt >= event.attempt)
                || event.outcome() == ToolOutcome::ToolUnspecified
                || event.attempt > MAX_CALLS
            {
                return Err(CONFLICT.into());
            }
            let mut resume = event.outcome() == ToolOutcome::ToolSucceeded;
            if resume
                && !match event.kind() {
                    ToolKind::Calculate => policy.calculation && event.document == 0,
                    ToolKind::FindInDocument | ToolKind::ReadLines => {
                        policy.documents
                            && event.document > 0
                            && event.document as usize <= rec.task.sources.len()
                    }
                    ToolKind::UnknownTool => false,
                }
            {
                return Err(CONFLICT.into());
            }
            rec.spent_ms = elapsed.as_millis() as u64;
            let mut blocked = None;
            if resume {
                if let Err(reason) = rec.check_budget() {
                    event.set_outcome(ToolOutcome::ToolBudget);
                    blocked = Some(reason);
                    resume = false;
                }
            }
            event.created = tx.now();
            event.revision = revision;
            rec.task.tool_events.push(event);
            if resume {
                rec.task.attempts += 1;
            }
            tx.save(&rec)?;
            if resume {
                tx.append(&rec, SessionEventKind::Invoked, Step::Idle)?;
            }
            Ok(blocked)
        })?;
        blocked.map_or(Ok(()), Err)
    }

    // Persist a small active-time checkpoint. Offline time is not charged.
    pub fn checkpoint(&self, id: u32, revision: u32, elapsed: Duration) -> Result<(), String> {
        self.storage.transaction(|tx| {
            let mut rec = tx.record(id)?;
            if rec.row().stage() == Stage::Running && rec.row().revision == revision {
                rec.spent_ms = elapsed.as_millis() as u64;
                tx.save(&rec)?;
            }
            Ok(())
        })
    }

    pub fn complete(
        &self,
        id: u32,
        revision: u32,
        elapsed: Duration,
        result: Result<Completion, String>,
    ) -> Result<(), String> {
        self.storage.transaction(|tx| {
            let mut rec = tx.record(id)?;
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
                    rec.task.error =
                        "模型未改动正文，已保留上一版。可以换一种说法要求修改。".into();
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
                        created: tx.now(),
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
            tx.save(&rec)?;
            tx.append(&rec, kind, Step::Idle)?;
            Ok(())
        })
    }
}
