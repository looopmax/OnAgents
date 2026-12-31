//! The embeddable, single-writer OnAgents Harness.
//!
//! Serialize calls per workspace. Supply a transactional repository and a
//! file capability. Execute returned actions *after* submit returns, drive
//! each model call with advance, and checkpoint during long-running work.
//! The host owns transport, executor, timers, and the exclusive writer lease.
//! There are no background threads in this crate.
#![forbid(unsafe_code)]

mod isolated;
mod run;
pub use isolated::{ChatHistory, TextInvocation, TextTicket, ToolPrompt};

use onagents_core::{wire::*, PROTOCOL_VERSION};
use onagents_models::{Call, Completion};
pub use onagents_scheduler::brief::Selection as GoalSelection;
use onagents_scheduler::{collaboration::Next, Conditions, Effect, Scheduler};
pub use onagents_scheduler::{Journal, Repository};
pub use onagents_tools::FileAccess;
use run::Active;
use std::{
    sync::atomic::{AtomicU64, Ordering},
    time::{Duration, Instant},
};

// A late native callback can outlive an embedded workspace in the same
// process. Even databases with identical task counters need distinct tickets.
static NEXT_INSTANCE: AtomicU64 = AtomicU64::new(1);

/// Captured by the platform at the time of the command. A missing capability
/// rejects the command before it can spend a budget or obtain a receipt.
pub struct Environment {
    /// Echo the Install activity ID while the native job is live.
    pub installing: Option<String>,
    /// Echo the Discover activity ID while listening, or None when idle.
    pub discovery: Result<Option<String>, String>,
    pub can_run: Result<(), String>,
    pub can_install: Result<(), String>,
}

impl Environment {
    /// No system installer or LAN discovery is assumed for an embedded host.
    pub fn embedded(can_run: Result<(), String>) -> Self {
        Self {
            installing: None,
            discovery: Err("此设备未接入附近发现。".into()),
            can_run,
            can_install: Err("此设备未接入模型安装。".into()),
        }
    }
}

/// A new ticket is issued for every committed reservation, even when
/// consecutive roles share the task ID and revision. Echo it exactly once.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Ticket {
    instance: u64,
    task: u32,
    revision: u32,
    attempt: u32,
}

impl Ticket {
    pub fn task_id(self) -> u32 {
        self.task
    }
}

pub struct Invocation {
    pub ticket: Ticket,
    pub call: Call,
    /// Cancel native work at this deadline, including during token streaming.
    pub remaining: Duration,
}

/// No action can appear on a duplicate command, stale completion or rollback.
#[must_use]
pub enum Action {
    None,
    Infer(Invocation),
    Cancel,
    Install {
        activity_id: String,
        source: Option<String>,
    },
    CancelInstall,
    Discover {
        activity_id: String,
        profile: DeviceProfile,
    },
    EndDiscovery,
    Stop,
}

#[must_use]
pub struct Dispatch {
    pub selected: u32,
    pub offset: u32,
    pub action: Action,
}

pub struct Harness<S, F> {
    instance: u64,
    scheduler: Scheduler<S, F>,
    active: Option<Active>,
    isolated: Option<isolated::TextSlot>,
    stopping: bool,
}

impl<S: Repository, F: FileAccess> Harness<S, F> {
    pub fn inspect_goal(&self, paths: &[String]) -> Result<GoalSelection, String> {
        GoalSelection::inspect(self.scheduler.files(), paths)
    }

    /// The trusted embedding has committed a one-use approval.
    pub fn read_goal(&self, files: GoalSelection) -> Result<Vec<String>, String> {
        files.read(self.scheduler.files())
    }

    pub fn new(repository: S, files: F) -> Self {
        Self {
            instance: NEXT_INSTANCE.fetch_add(1, Ordering::Relaxed),
            scheduler: Scheduler::new(repository, files),
            active: None,
            isolated: None,
            stopping: false,
        }
    }

    pub fn repository(&self) -> &S {
        self.scheduler.storage()
    }

    pub fn stopping(&self) -> bool {
        self.stopping
    }

    /// Only trusted bindings should supply the digest. For v3 wire commands,
    /// use onagents_bridge::Request::submit to bind it to the received bytes.
    pub fn submit(
        &mut self,
        cmd: &Command,
        digest: &[u8; 32],
        env: Environment,
    ) -> Result<Dispatch, String> {
        if self.stopping {
            return Err("服务正在停止。".into());
        }
        if cmd.version != PROTOCOL_VERSION {
            return Err("客户端和本机服务版本不兼容。".into());
        }
        if cmd.operation() == Operation::StopHost {
            self.checkpoint()?;
        }
        let conditions = Conditions {
            busy: self.active.as_ref().map_or(0, |r| r.ticket.task),
            installing: env.installing.is_some(),
            activity_id: self
                .active
                .as_ref()
                .map(|r| r.id.clone())
                .or_else(|| self.isolated.as_ref().map(|r| r.activity.clone()))
                .or(env.installing)
                .unwrap_or_default(),
            discovery_id: env
                .discovery
                .as_ref()
                .ok()
                .cloned()
                .flatten()
                .unwrap_or_default(),
            can_discover: env.discovery.map(|_| ()),
            can_run: self.capacity(env.can_run),
            can_install: self.capacity(env.can_install),
        };
        let (selected, effect) = self.scheduler.apply(cmd, digest, conditions)?;
        let action = match effect {
            Effect::None => Action::None,
            Effect::Run(record) => {
                let ticket = Ticket {
                    instance: self.instance,
                    task: record.row().id,
                    revision: record.row().revision,
                    attempt: record.task.attempts,
                };
                let spent = Duration::from_millis(record.spent_ms);
                let started = Instant::now();
                match Active::begin(self.scheduler.files(), *record, cmd, ticket, started) {
                    Ok((active, invocation)) => {
                        self.active = Some(active);
                        Action::Infer(invocation)
                    }
                    Err(reason) => {
                        self.finish(ticket, spent.saturating_add(started.elapsed()), Err(reason))?;
                        Action::None
                    }
                }
            }
            Effect::Cancel => {
                self.active = None;
                Action::Cancel
            }
            Effect::Install(source) => Action::Install {
                activity_id: cmd.command_id.clone(),
                source,
            },
            Effect::CancelInstall => Action::CancelInstall,
            Effect::Discover(profile) => Action::Discover {
                activity_id: cmd.command_id.clone(),
                profile,
            },
            Effect::EndDiscovery => Action::EndDiscovery,
            Effect::Stop => {
                self.isolated = None;
                self.active = None;
                self.stopping = true;
                Action::Stop
            }
        };
        let offset = if cmd.operation() == Operation::Start {
            0
        } else {
            cmd.offset
        };
        Ok(Dispatch {
            selected,
            offset,
            action,
        })
    }

    /// Native workers can finish out of order or after cancellation. A late
    /// callback must not advance another role, spend budget or write a draft.
    pub fn advance(
        &mut self,
        ticket: Ticket,
        result: Result<Completion, String>,
    ) -> Result<Option<Invocation>, String> {
        if self.active.as_ref().map(|a| a.ticket) != Some(ticket) {
            return Ok(None);
        }
        let mut active = self.active.take().expect("ticket checked");
        let result = match active.advance(result) {
            Ok(Next::Run(call)) => {
                match self.scheduler.reserve_next(
                    ticket.task,
                    ticket.revision,
                    active.elapsed(),
                    active.flow.step,
                ) {
                    Ok(()) => {
                        let invocation = active.next(call);
                        self.active = Some(active);
                        return Ok(Some(invocation));
                    }
                    Err(reason) => Err(reason),
                }
            }
            Ok(Next::Tool { event, followup }) => {
                match self
                    .scheduler
                    .record_tool(ticket.task, ticket.revision, active.elapsed(), event)
                    .and(followup)
                {
                    Ok(call) => {
                        let invocation = active.next(call);
                        self.active = Some(active);
                        return Ok(Some(invocation));
                    }
                    Err(reason) => Err(reason),
                }
            }
            Ok(Next::Finish(completion)) => Ok(completion),
            Err(reason) => Err(reason),
        };
        self.finish(ticket, active.elapsed(), result)?;
        Ok(None)
    }

    fn finish(
        &mut self,
        ticket: Ticket,
        elapsed: Duration,
        result: Result<Completion, String>,
    ) -> Result<(), String> {
        // Do not accept new work after a failed terminal commit. Opening the
        // writer again recovers the last committed reservation as interrupted.
        self.scheduler
            .complete(ticket.task, ticket.revision, elapsed, result)
            .inspect_err(|_| self.stopping = true)
    }

    /// Called by the trusted owner after cancelling its native workers during
    /// OS shutdown or suspension. User-requested stop still goes through v3
    /// and its expected_activity check. This instance cannot be resumed.
    pub fn shutdown(&mut self) -> Result<(), String> {
        self.isolated = None;
        self.stopping = true;
        if let Some(active) = self.active.take() {
            self.finish(
                active.ticket,
                active.elapsed(),
                Err(onagents_scheduler::INTERRUPTED.into()),
            )?;
        }
        Ok(())
    }

    pub fn checkpoint(&self) -> Result<(), String> {
        if let Some(run) = &self.active {
            self.scheduler
                .checkpoint(run.ticket.task, run.ticket.revision, run.elapsed())?;
        }
        Ok(())
    }

    /// Only a matching, public text call can contribute a transient preview.
    /// Private ranking, question, answer and form JSON never enter that field.
    pub fn snapshot(
        &self,
        selected: u32,
        offset: u32,
        preview: Option<(Ticket, &str)>,
    ) -> Result<Snapshot, String> {
        let mut view = self.scheduler.snapshot(selected, offset)?;
        if let Some(s) = &self.isolated {
            view.activity_id.clone_from(&s.activity);
        }
        if let Some(active) = &self.active {
            view.busy_task = active.ticket.task;
            view.activity_id.clone_from(&active.id);
            if let Some(task) = &mut view.selected {
                if task
                    .row
                    .as_ref()
                    .is_some_and(|row| row.id == active.ticket.task)
                {
                    task.set_step(active.flow.step);
                    task.turns.clone_from(&active.flow.turns);
                    task.partial = active.preview(preview).to_owned();
                }
            }
        }
        Ok(view)
    }
}
