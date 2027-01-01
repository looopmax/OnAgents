//! Owner-local management. Probing never holds the single Host writer or
//! an open database transaction. Only the original device can start a probe.
use super::super::connectors;
use super::*;
use onagents_storage::HarnessContext;
use HarnessAction::*;
use HarnessState::*;

pub(super) struct Probe {
    id: String,
    op: HarnessCommand,
    digest: [u8; 32],
    handle: JoinHandle<Result<AcpService, String>>,
}

impl Worker {
    pub(super) fn adapter_id(&self) -> Option<&str> {
        let id = match self {
            Worker::Conversation { job, .. } => &job.agent.harness_id,
            Worker::Design { job, .. } => &job.agent.harness_id,
            Worker::Incoming { harness_id, .. } => harness_id,
            _ => return None,
        };
        (!id.is_empty()).then_some(id)
    }

    /// Never send pre-binding private history to the new provider. A design,
    /// group handoff or one-click facts grant gets a separate ACP session.
    pub(super) fn adapter_turn(&self) -> Option<(String, String, String, String)> {
        let id = self.adapter_id()?.to_owned();
        let (owner, agent, thread) = match self {
            Worker::Conversation { job, .. } => {
                let t = if job.private_goal
                    || !job.facts.is_empty()
                    || job.thread.starts_with("group/")
                {
                    format!("{}/turn/{}", job.thread, job.sequence)
                } else {
                    job.thread.clone()
                };
                (
                    &job.owner,
                    format!("{}/{}", job.agent.id, job.agent.revision),
                    t,
                )
            }
            Worker::Design { job, .. } => (
                &job.owner,
                format!("{}/{}", job.agent.id, job.agent.revision),
                format!("design/{}", job.id),
            ),
            Worker::Incoming {
                job,
                member_id,
                revision,
                ..
            } => {
                let t = if job.group.is_some() {
                    format!("group/{}/{}", job.peer, job.request)
                } else {
                    format!("peer/{}", job.peer)
                };
                (&job.owner, format!("{member_id}/{revision}"), t)
            }
            _ => return None,
        };
        Some((id, owner.clone(), agent, thread))
    }
}
impl Host {
    pub(super) fn end_chat_delivery(
        &mut self,
        ticket: TextTicket,
        result: Result<Delivered, String>,
    ) -> Result<String, String> {
        match result {
            Ok(Delivered::Adapter(text)) => self.harness.end_adapter_text(ticket, Ok(text)),
            r => self.harness.end_text(ticket, Delivered::native(r)),
        }
    }
    pub(super) fn clear_adapters(&mut self) {
        if let Some(probe) = self.probe.take() {
            probe.handle.abort();
        }
        if let Some((_, owner)) = &self.account_user_key {
            connectors::stop_all(owner);
        }
    }

    pub(super) fn harness_context(&self) -> HarnessContext {
        HarnessContext {
            builtin: super::super::acp::description(
                &self.model_provider,
                &self.model,
                self.installing.is_some(),
            ),
            installed: connectors::installed(),
            connected: self
                .account_user_key
                .as_ref()
                .map(|(_, owner)| connectors::connected(owner))
                .unwrap_or_default(),
            checked: None,
            active: self
                .running
                .as_ref()
                .map(|run| run.worker.adapter_id().unwrap_or("onagents").to_owned()),
        }
    }
    pub(super) fn agent_recipient(&self, agent: &ChatAgent) -> TaskRecipient {
        if agent.harness_id.is_empty() {
            return self.recipient_for(&self.chat_provider(agent));
        }
        TaskRecipient {
            label: format!("{} · ACP", agent.harness_id),
            binding: format!(
                "{:x}",
                Sha256::digest(format!(
                    "{:?}|{}|{}|{}",
                    self.provider_epoch, agent.harness_id, agent.id, agent.revision
                ))
            ),
            external: true,
        }
    }
    pub(super) fn chat_conditions(
        &mut self,
        owner: &str,
        agent: &ChatAgent,
        provider: &ModelProviderConfig,
    ) -> Environment {
        let mut env = self.provider_conditions(&Command::default(), provider);
        if !agent.harness_id.is_empty() {
            env.can_run = if self
                .chats
                .as_ref()
                .is_ok_and(|s| s.harness_available(owner, &agent.harness_id))
                && connectors::installed().contains(&agent.harness_id)
            {
                Ok(())
            } else {
                Err("该智能体的 Harness 已停用或不可用。".into())
            };
        }
        env
    }
    pub(super) async fn manage_harnesses(
        &mut self,
        cmd: &HarnessCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<Reply, String> {
        let session = SessionFile::load(&self.account_path).map_err(|_| "请先登录。")?;
        if self.stopping()
            || session.user_id != cmd.owner
            || self.account_user_key.as_ref() != Some(&session_key(&session))
        {
            return Err("账号已变化，请重新打开设备。".into());
        }
        let respond = |result| {
            Ok(Reply {
                version: PROTOCOL_VERSION,
                harness: Some(result),
                ..Default::default()
            })
        };
        let pending = |request: &str| {
            respond(HarnessDirectory {
                state: HarnessPending.into(),
                request_id: request.into(),
                ..Default::default()
            })
        };
        let dir = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let mut ctx = self.harness_context();
        let mut op = cmd.clone();
        let mut request = id.to_owned();
        let mut key = *digest;
        if op.device_id.is_empty() && matches!(op.action(), HarnessProbe | HarnessMount) {
            if op.revision == 0
                || !op.host_id.is_empty()
                || !ctx.installed.contains(&op.harness_id)
                || !op.agent_id.is_empty()
                || !op.name.is_empty()
                || !op.grant.is_empty()
                || !op.request_id.is_empty()
            {
                return Err("请从本机已安装的程序中选择。".into());
            }
            if let Some(p) = &self.probe {
                if p.id == id && &p.digest == digest {
                    return pending(id);
                }
                if !p.handle.is_finished() {
                    return Err("已有程序正在检测。".into());
                }
            }
            let name = op.harness_id.clone();
            self.probe = Some(Probe {
                id: request,
                op,
                digest: key,
                handle: tokio::spawn(async move { connectors::probe(&name).await }),
            });
            return pending(id);
        }
        if op.action() == HarnessPoll && op.device_id.is_empty() {
            let Some(p) = self
                .probe
                .as_ref()
                .filter(|p| p.id == op.request_id && p.op.owner == op.owner)
            else {
                return respond(HarnessDirectory {
                    state: HarnessExpired.into(),
                    ..Default::default()
                });
            };
            if !p.handle.is_finished() {
                return pending(&p.id);
            }
            let finished = self.probe.take().ok_or("请重新检测。")?;
            op = finished.op;
            request = finished.id;
            key = finished.digest;
            let service = finished.handle.await.map_err(|_| "ACP 检测已中断。")??;
            ctx.checked = Some((op.harness_id.clone(), service));
        }
        let mut result = self
            .chats
            .as_mut()
            .map_err(|e| e.clone())?
            .manage_harnesses(&op, &request, &key, &dir, Some(&ctx))?;
        if op.device_id.is_empty() && result.state() == HarnessReady {
            if matches!(op.action(), HarnessPause | HarnessRemove) {
                connectors::stop(&op.harness_id, &op.owner);
            }
            if cmd.action() == HarnessPoll {
                result.request_id = request;
            }
            if matches!(
                op.action(),
                HarnessAssign | HarnessCreateAgent | HarnessRenameAgent
            ) {
                self.refresh_catalog();
            }
        }
        self.next_chat_check = Instant::now();
        respond(result)
    }
}
