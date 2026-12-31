//! Only new workspace submissions wait here. No file grant, model prompt or
//! network credential is persisted for replay. The normal Harness validates
//! and commits the original task when a device slot is actually available.
use super::*;
use std::collections::VecDeque;

struct Pending {
    cmd: Command,
    digest: [u8; 32],
    scope: String,
    member: Vec<u8>,
    recipient: String,
    expires: Instant,
}
#[derive(Default)]
pub(super) struct WorkspaceQueue {
    pending: VecDeque<Pending>,
    urgent_streak: u8,
}

impl WorkspaceQueue {
    pub(super) fn is_empty(&self) -> bool {
        self.pending.is_empty()
    }
}

fn limits_ok(l: &InferenceRunLimits) -> Result<(), String> {
    if (1..=48).contains(&l.calls) && (1..=900).contains(&l.seconds) {
        Ok(())
    } else {
        Err("调用次数应为 1～48，执行时限应为 1～900 秒。".into())
    }
}
impl Host {
    fn workspace_scope(&self) -> String {
        SessionFile::load(&self.account_path)
            .ok()
            .map(|s| sync_scope(&session_key(&s)))
            .unwrap_or_default()
    }

    fn queued_member(&self, cmd: &Command) -> Result<Vec<u8>, String> {
        let (member, teams) = self.harness.repository().agents()?;
        let data = if let Some(t) = &cmd.team {
            let team = teams
                .iter()
                .find(|v| v.id == t.id && v.revision == t.revision)
                .ok_or("小组已变化，请重新选择。")?;
            serde_json::to_vec(team)
        } else {
            serde_json::to_vec(&member.ok_or("请先创建本机成员。")?)
        };
        Ok(Sha256::digest(data.map_err(|_| "无法核对成员。")?).to_vec())
    }

    pub(super) fn workspace_queue_view(&self, task: u32) -> Result<LocalInferenceQueue, String> {
        self.harness
            .repository()
            .queue_rows(&self.workspace_scope(), task)
    }

    pub(super) fn enqueue_workspace(&mut self, request: &Request) -> Result<Reply, String> {
        let cmd = request.command();
        let limits = cmd.execution_limits.as_ref().ok_or("需要执行预算。")?;
        limits_ok(limits)?;
        if cmd.operation() != Operation::Start
            || cmd.command_id.is_empty()
            || cmd.command_id.len() > 96
            || cmd.text.trim().is_empty()
            || cmd.text.chars().count() > 1500
            || cmd.paths.len() > 3
            || cmd.queue_control.is_some()
            || cmd.conversation.is_some()
            || cmd.hosts.is_some()
            || cmd.account_link.is_some()
            || cmd.inspection.is_some()
            || cmd.device_name.is_some()
            || cmd.member.is_some()
            || cmd.ui_event.is_some()
            || !cmd.expected_activity.is_empty()
        {
            return Err("仅可将新的本机任务加入队列。".into());
        }
        self.check_task_recipient(cmd)?;
        let recipient = self.task_recipient().binding;
        if cmd.expected_recipient != recipient {
            return Err("请重新核对排队任务的模型接收方。".into());
        }
        let mut clean = cmd.clone();
        clean.execution_limits = None;
        let scope = self.workspace_scope();
        let member = self.queued_member(&clean)?;
        if self
            .harness
            .repository()
            .enqueue_workspace(&clean, request.digest(), &scope, limits)?
        {
            self.workspace_queue.pending.push_back(Pending {
                cmd: clean,
                digest: *request.digest(),
                scope,
                member,
                recipient,
                expires: Instant::now() + Duration::from_secs(limits.seconds.into()),
            });
            self.pump_workspace_queue()?;
        }
        let selected = self.harness.repository().queue_selected(&cmd.command_id)?;
        Ok(Reply {
            version: PROTOCOL_VERSION,
            snapshot: Some(self.snapshot(selected, cmd.offset)?),
            ..Default::default()
        })
    }

    pub(super) fn control_workspace_queue(&mut self, request: &Request) -> Result<Reply, String> {
        let cmd = request.command();
        let control = cmd.queue_control.as_ref().ok_or("请选择队列中的任务。")?;
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 96
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    operation: Operation::InferenceQueue.into(),
                    command_id: cmd.command_id.clone(),
                    task_id: cmd.task_id,
                    offset: cmd.offset,
                    queue_control: Some(control.clone()),
                    ..Default::default()
                })
        {
            return Err("队列操作与本机任务不匹配。".into());
        }
        self.refresh_provider(file_stamp(&self.provider_path));
        if let Some(l) = &control.limits {
            limits_ok(l)?;
            if self.task_recipient().binding != control.recipient {
                return Err("模型接收方已改变，请重新核对。".into());
            }
            if self.model_provider.is_openai() && l.external_usd_cents.is_some() {
                return Err(
                    "该接口费用未知，无法保证金额上限。请保留暂停，或明确改为允许未知价格。".into(),
                );
            }
        }
        let scope = self.workspace_scope();
        let active_task = match self.running.as_ref().map(|r| &r.worker) {
            Some(Worker::Workspace(ticket, _)) => Some(ticket.task_id()),
            _ => None,
        };
        if self.harness.repository().control_workspace(
            &scope,
            control,
            &cmd.command_id,
            request.digest(),
            active_task,
        )? {
            if control.cancel {
                self.workspace_queue
                    .pending
                    .retain(|p| p.cmd.command_id != control.id);
            } else if let (Some(l), Some(p)) = (
                &control.limits,
                self.workspace_queue
                    .pending
                    .iter_mut()
                    .find(|p| p.cmd.command_id == control.id),
            ) {
                p.expires = Instant::now() + Duration::from_secs(l.seconds.into());
            }
        }
        Ok(Reply {
            version: PROTOCOL_VERSION,
            snapshot: Some(self.snapshot(cmd.task_id, cmd.offset)?),
            ..Default::default()
        })
    }

    pub(super) fn pump_workspace_queue(&mut self) -> Result<Option<u32>, String> {
        if self.workspace_queue.pending.is_empty() || self.stopping() {
            return Ok(None);
        }
        let scope = self.workspace_scope();
        let rows = self.harness.repository().queue_rows(&scope, 0)?.rows;
        let mut ready = vec![];
        for (i, p) in self.workspace_queue.pending.iter().enumerate() {
            let Some(row) = rows
                .iter()
                .find(|r| r.id == p.cmd.command_id && r.task_id == 0)
            else {
                self.harness.repository().workspace_queue_state(
                    &p.cmd.command_id,
                    3,
                    "账号已变化，请重新提交。",
                )?;
                continue;
            };
            if row.ended || row.paused {
                continue;
            }
            if scope != p.scope || self.queued_member(&p.cmd).as_ref() != Ok(&p.member) {
                self.harness.repository().workspace_queue_state(
                    &row.id,
                    3,
                    "账号或成员已变化，请重新提交。",
                )?;
                continue;
            }
            if Instant::now() >= p.expires {
                self.harness.repository().workspace_queue_state(
                    &row.id,
                    1,
                    "预算暂停 · 排队时限已到。",
                )?;
                continue;
            }
            ready.push((i, row.limits.as_ref().is_some_and(|l| l.urgent)));
        }
        if self.running.is_some() || self.installing.is_some() || ready.is_empty() {
            self.purge_retired_workspace(&scope)?;
            return Ok(None);
        }
        let want_high = self.workspace_queue.urgent_streak < 2;
        let (index, urgent) = ready
            .iter()
            .copied()
            .find(|(_, high)| *high == want_high)
            .unwrap_or(ready[0]);
        let p = self.workspace_queue.pending.remove(index).unwrap();
        self.refresh_provider(file_stamp(&self.provider_path));
        let id = &p.cmd.command_id;
        if p.recipient != self.task_recipient().binding {
            self.harness.repository().workspace_queue_state(
                id,
                3,
                "模型接收方已变化，请重新核对并提交。",
            )?;
            return Ok(None);
        }
        let limits = rows
            .iter()
            .find(|r| r.id == *id)
            .and_then(|r| r.limits.as_ref())
            .ok_or("没有找到预算。")?;
        if self.model_provider.is_openai() && limits.external_usd_cents.is_some() {
            self.harness.repository().workspace_queue_state(
                id,
                1,
                "预算暂停 · 接口价格未知，无法保证金额上限。",
            )?;
            self.workspace_queue.pending.insert(index, p);
            return Ok(None);
        }
        let env = self.conditions(&p.cmd);
        if !self.model_provider.is_openai()
            && self.model.engine
            && self.model.memory_mib < self.model.required_memory_mib
        {
            self.harness
                .repository()
                .workspace_queue_state(id, 0, "正在等待可用内存。")?;
            self.workspace_queue.pending.insert(index, p);
            return Ok(None);
        }
        match self.harness.submit(&p.cmd, &p.digest, env) {
            Ok(dispatch) => {
                self.harness.repository().workspace_queue_state(id, 2, "")?;
                self.workspace_queue.urgent_streak = if urgent {
                    self.workspace_queue.urgent_streak.saturating_add(1).min(2)
                } else {
                    0
                };
                if let Action::Infer(inv) = dispatch.action {
                    self.launch(inv);
                }
                Ok(Some(dispatch.selected))
            }
            Err(reason) => {
                self.harness
                    .repository()
                    .workspace_queue_state(id, 3, &reason)?;
                Ok(None)
            }
        }
    }
    fn purge_retired_workspace(&mut self, scope: &str) -> Result<(), String> {
        let rows = self.harness.repository().queue_rows(scope, 0)?.rows;
        self.workspace_queue
            .pending
            .retain(|p| rows.iter().any(|r| r.id == p.cmd.command_id && !r.ended));
        Ok(())
    }
    pub(super) fn workspace_allowance(
        &self,
        id: u32,
        external: bool,
        reserve: bool,
    ) -> Result<Option<u32>, String> {
        self.harness
            .repository()
            .task_allowance(id, &self.workspace_scope(), external, reserve)
    }
}
