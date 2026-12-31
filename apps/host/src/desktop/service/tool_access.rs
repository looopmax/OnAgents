//! A local user grants one action against an immutable target. The database
//! records decisions, never payloads. Capabilities and previews live in RAM.
mod bookmark;
mod command;
mod plan;
mod scoped;
mod share;
mod web;

use super::*;
use onagents_runtime::Repository;
use plan::{Output, Plan};
use scoped::{workspace, MutationError};
use std::{
    collections::BTreeMap,
    time::{SystemTime, UNIX_EPOCH},
};
use AccessAction::*;
use AccessPhase::*;

const INVALID: &str = "工具请求无效，请重新打开审批。";
const STALE: &str = "成员、任务或账号已变化，请刷新后重新选择。";
const GONE: &str = "此授权已结束，请重新申请。";

fn now() -> u32 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as u32
}

#[derive(Default)]
pub(super) struct Tools {
    live: BTreeMap<String, Live>,
}

enum State {
    Pending(Option<Plan>),
    Running(JoinHandle<Result<Output, String>>),
    Preview(Output),
}

struct Live {
    scope: String,
    grant: Option<bookmark::Grant>,
    state: State,
    until: Instant,
    expires: u32,
    seconds: u32,
    revision: u32,
}

impl Drop for Live {
    fn drop(&mut self) {
        if let State::Running(job) = &self.state {
            job.abort();
        }
    }
}

impl Live {
    fn elapsed(&self) -> bool {
        self.until <= Instant::now() || self.expires <= now()
    }
}

struct Scope {
    key: String,
    actor: String,
    workspace: String,
    root: PathBuf,
}

impl Host {
    fn access_scope(&self, cmd: &ToolAccessCommand) -> Result<Scope, String> {
        let current = SessionFile::load(&self.account_path)
            .ok()
            .as_ref()
            .map(session_key);
        if self.stopping() || current != self.account_user_key {
            return Err(STALE.into());
        }
        let profile = current
            .as_ref()
            .map(sync_scope)
            .unwrap_or_else(|| "local".into());
        let (identity, actor) =
            if cmd.task_id > 0 && cmd.agent_id.is_empty() && cmd.owner.is_empty() {
                let record = self
                    .harness
                    .repository()
                    .transaction(|j| j.record(cmd.task_id))?;
                let row = record.row();
                if row.revision != cmd.revision {
                    return Err(STALE.into());
                }
                let member = record.task.member.as_ref().ok_or(STALE)?;
                (
                    format!(
                        "task:{}:{}:{}:{}",
                        row.id, row.created, row.team_id, member.name
                    ),
                    format!("{} · 任务 #{}", member.name, row.id),
                )
            } else if cmd.task_id == 0
                && !cmd.agent_id.is_empty()
                && current.as_ref().is_some_and(|key| key.1 == cmd.owner)
            {
                let agent = self
                    .chats
                    .as_ref()
                    .map_err(Clone::clone)?
                    .view(&cmd.owner, "", 0)?
                    .agents
                    .into_iter()
                    .find(|a| a.id == cmd.agent_id && a.revision == cmd.revision)
                    .ok_or(STALE)?;
                (
                    format!("agent:{}", agent.id),
                    agent.member.ok_or(STALE)?.name,
                )
            } else {
                return Err(STALE.into());
            };
        let key = format!(
            "{:x}",
            Sha256::digest(format!("files-v1:{profile}:{identity}"))
        );
        let root = self.dir.canonicalize().map_err(|_| INVALID)?;
        let path = workspace(&root, &key)?;
        Ok(Scope {
            key,
            actor,
            root,
            workspace: path,
        })
    }

    pub(super) async fn reap_tools(&mut self) -> Result<(), String> {
        if self.tools.live.is_empty() {
            return Ok(());
        }
        let mut finished = Vec::new();
        for (id, live) in &self.tools.live {
            if live.elapsed()
                || matches!(&live.state, State::Running(handle) if handle.is_finished())
            {
                finished.push(id.clone());
            }
        }
        for id in finished {
            let live = self.tools.live.get_mut(&id).ok_or(GONE)?;
            let store = self.chats.as_mut().map_err(|e| e.clone())?;
            if live.elapsed() {
                let (phase, issue) = if matches!(live.state, State::Running(_)) {
                    (AccessFailed, "操作超时，已终止。")
                } else {
                    (AccessExpired, "")
                };
                store.move_tool(&live.scope, &id, phase, 0, issue)?;
            } else if let State::Running(handle) = &mut live.state {
                // is_finished() was true. Never await a still-running operation
                // on the Host's single writer.
                let outcome = handle
                    .await
                    .unwrap_or_else(|_| Err("工具进程已退出。".into()));
                let ttl = live.seconds.max(60);
                let expires = now() + ttl;
                let recorded = match &outcome {
                    Ok(_) => store.move_tool(&live.scope, &id, AccessReady, expires, ""),
                    Err(e) => store.move_tool(&live.scope, &id, AccessFailed, 0, e),
                };
                if let Err(error) = recorded {
                    // A completed JoinHandle cannot be polled again.
                    self.tools.live.remove(&id);
                    return Err(error);
                }
                if let Ok(output) = outcome {
                    live.until = Instant::now() + Duration::from_secs(ttl.into());
                    live.expires = expires;
                    live.grant = None;
                    live.state = State::Preview(output);
                    continue;
                }
            }
            self.tools.live.remove(&id);
        }
        Ok(())
    }

    fn prepare_tool(
        &mut self,
        scope: &Scope,
        cmd: &ToolAccessCommand,
        id: &str,
    ) -> Result<(), String> {
        if !cmd.receipt.is_empty() || self.tools.live.len() >= 8 {
            return Err("请先完成或撤销已有审批。".into());
        }
        if self
            .tools
            .live
            .values()
            .any(|live| live.scope == scope.key && !matches!(live.state, State::Preview(_)))
        {
            return Err("请先处理此成员或任务正在进行的操作。".into());
        }
        let (dir, grant) = if cmd.directory_bookmark.is_empty() {
            (std::borrow::Cow::Borrowed(cmd.directory.as_str()), None)
        } else if cmd.directory.is_empty()
            || cmd.kind() == AccessKind::AccessWeb
            || cmd.directory_bookmark.len() > 16 * 1024
        {
            return Err(INVALID.into());
        } else {
            let dir = bookmark::selection_path(&cmd.directory);
            let grant = bookmark::resolve(&cmd.directory_bookmark, &dir)?;
            (dir, Some(grant))
        };
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        let (receipt, plan) = Plan::prepare(scope, cmd, &dir, id, |dir, name| {
            store.check_unreviewed_tool(&scope.key, |old_dir, old_name| {
                plan::same_file_target(dir, name, old_dir, old_name)
            })
        })?;
        store.prepare_tool(&scope.key, &receipt)?;
        self.tools.live.insert(
            id.into(),
            Live {
                scope: scope.key.clone(),
                grant,
                state: State::Pending(Some(plan)),
                seconds: cmd.seconds,
                expires: receipt.expires,
                until: Instant::now() + Duration::from_secs(60),
                revision: cmd.revision,
            },
        );
        Ok(())
    }

    fn approve_tool(&mut self, scope: &Scope, receipt: &AccessReceipt) -> Result<(), String> {
        let id = &receipt.id;
        let live = self
            .tools
            .live
            .get_mut(id)
            .filter(|v| v.scope == scope.key && !v.elapsed())
            .ok_or(GONE)?;
        let State::Pending(Some(_)) = &live.state else {
            return Err(GONE.into());
        };
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        let ttl = receipt.timeout_seconds;
        let expires = now() + ttl;
        if matches!(
            receipt.kind(),
            AccessKind::AccessWrite | AccessKind::AccessRemove
        ) {
            store.check_unreviewed_tool(&scope.key, |dir, name| {
                plan::same_file_target(&receipt.location, &receipt.target, dir, name)
            })?;
        }
        store.move_tool(&scope.key, id, AccessRunning, expires, "")?;
        let State::Pending(plan) = &mut live.state else {
            return Err(GONE.into());
        };
        let plan = plan.take().ok_or(GONE)?;
        // A bounded, atomic file mutation completes under the single writer.
        // It can never be re-issued automatically, even after a crash.
        if plan.mutation() {
            let result = plan.apply(id);
            self.tools.live.remove(id);
            let (phase, issue) = match &result {
                Ok(()) => (AccessReady, ""),
                Err(MutationError::Rejected(reason)) => (AccessFailed, reason.as_str()),
                Err(MutationError::Interrupted(reason)) => (AccessInterrupted, *reason),
            };
            if store.move_tool(&scope.key, id, phase, 0, issue).is_err() {
                return store.move_tool(
                    &scope.key,
                    id,
                    AccessInterrupted,
                    0,
                    "文件操作的完成回执未能保存。请核对目标和副本。",
                );
            }
            return Ok(());
        }
        live.expires = expires;
        live.until = Instant::now() + Duration::from_secs(ttl.into());
        live.state = State::Running(tokio::spawn(async move {
            tokio::time::timeout(Duration::from_secs(ttl.into()), plan.execute())
                .await
                .map_err(|_| "工具超时，已停止。")?
        }));
        Ok(())
    }

    fn review_tool(
        &mut self,
        scope: &Scope,
        cmd: &ToolAccessCommand,
        reply: &mut ToolAccessReply,
    ) -> Result<(), String> {
        let id = &cmd.receipt;
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        let receipt = store.tool_receipt(&scope.key, id)?;
        let action = cmd.action();
        if action == AccessAcknowledge {
            return store.move_tool(&scope.key, id, AccessReconciled, 0, "");
        }
        let live = self
            .tools
            .live
            .get(id)
            .filter(|v| v.scope == scope.key && !v.elapsed())
            .ok_or(GONE)?;
        if live.revision != cmd.revision || receipt.revision != cmd.revision {
            return Err(STALE.into());
        }
        match action {
            AccessAllow => return self.approve_tool(scope, &receipt),
            AccessReveal => {
                let State::Preview(output) = &live.state else {
                    return Err(GONE.into());
                };
                if receipt.phase() != AccessReady || receipt.expires <= now() {
                    return Err(GONE.into());
                }
                if receipt.seconds == 0 {
                    store.move_tool(&scope.key, id, AccessConsumed, 0, "")?;
                }
                reply.media_type = output.media_type.into();
                reply.content.clone_from(&output.bytes);
                if receipt.seconds > 0 {
                    return Ok(());
                }
            }
            AccessRefuse | AccessCancel | AccessRevoke => {
                let phase = match action {
                    AccessRefuse => AccessRefused,
                    AccessCancel => AccessCancelled,
                    _ => AccessRevoked,
                };
                store.move_tool(&scope.key, id, phase, 0, "")?;
            }
            _ => return Err(INVALID.into()),
        }
        self.tools.live.remove(id);
        Ok(())
    }

    pub(super) async fn tool_request(
        &mut self,
        cmd: &ToolAccessCommand,
        id: &str,
    ) -> Result<Reply, String> {
        if !cfg!(target_os = "macos") {
            return Err("请在执行任务的 Mac 上操作。".into());
        }
        let scope = self.access_scope(cmd)?;
        self.reap_tools().await?;
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        store.interrupt_unfinished_mutations(&scope.key)?;
        // A changed member or task must never inherit an outstanding grant.
        let stale: Vec<_> = self
            .tools
            .live
            .iter()
            .filter(|(_, v)| v.scope == scope.key && v.revision != cmd.revision)
            .map(|(id, _)| id.clone())
            .collect();
        for old in stale {
            store.move_tool(&scope.key, &old, AccessRevoked, 0, STALE)?;
            self.tools.live.remove(&old);
        }
        let action = cmd.action();
        if action != AccessPrepare
            && (cmd.kind != 0
                || !cmd.target.is_empty()
                || !cmd.directory_bookmark.is_empty()
                || !cmd.directory.is_empty()
                || !cmd.text.is_empty()
                || cmd.seconds != 0)
        {
            return Err(INVALID.into());
        }
        let mut result = ToolAccessReply {
            receipt: cmd.receipt.clone(),
            ..Default::default()
        };
        match action {
            AccessList => {}
            AccessPrepare => {
                self.prepare_tool(&scope, cmd, id)?;
                result.receipt = id.into();
            }
            AccessUnknown => return Err(INVALID.into()),
            _ => self.review_tool(&scope, cmd, &mut result)?,
        }
        let store = self.chats.as_ref().map_err(Clone::clone)?;
        result.items = store.tool_receipts(&scope.key)?;
        if !result.receipt.is_empty() && !result.items.iter().any(|r| r.id == result.receipt) {
            result
                .items
                .insert(0, store.tool_receipt(&scope.key, &result.receipt)?);
            result.items.truncate(24);
        }
        result.workspace = scope.workspace;
        Ok(Reply {
            version: PROTOCOL_VERSION,
            tool_access: Some(result),
            ..Default::default()
        })
    }
}
