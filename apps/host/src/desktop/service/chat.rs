//! Authenticated account chat. The receiver chooses its own profile, backend
//! and history; no remote command has a path to a filesystem operation.
use super::*;
use onagents_network::directory::chat_key;
use onagents_runtime::ChatHistory;
use onagents_storage::{GroupDirectory, IncomingChat};

fn clock_seconds() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

impl Host {
    pub(super) fn group_directory(&self) -> Result<GroupDirectory, String> {
        let (Some((_, owner)), Some(sync)) = (&self.account_user_key, &self.supabase) else {
            return Ok(GroupDirectory::default());
        };
        let roster = sync.directory();
        let mut directory = GroupDirectory::from_roster(&roster);
        let mut local_model = self.model.clone();
        model::resources(&self.dir, &mut local_model);
        for a in self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .view(owner, "", 0)?
            .agents
        {
            let provider = self.chat_provider(&a);
            let options = provider.model_options();
            let identity = (if provider.is_openai() {
                options.api
            } else {
                options.local
            })
            .and_then(|m| m.initial)
            .map(|t| t.model_id)
            .unwrap_or_default();
            let native = a.harness_id.is_empty();
            let identity = if native {
                identity
            } else {
                format!("acp/{}", a.harness_id)
            };
            directory
                .model_bindings
                .insert(a.id.clone(), format!("{}:{}", a.revision, identity));
            if native
                && !provider.is_openai()
                && local_model.engine
                && local_model.memory_mib < local_model.required_memory_mib
            {
                directory.memory_waiting.insert(a.id.clone());
            }
            if native && !provider.is_openai() {
                directory.free_local_agents.insert(a.id.clone());
            }
            if !roster.ready || !a.account_visible() {
                continue;
            }
            if let (Some(id), Some(member)) = (sync.local_profile_id(&chat_key(&a.id)), a.member) {
                directory.members.insert(
                    a.id,
                    AccountAgent {
                        id: id.to_owned(),
                        device_id: directory.local.clone(),
                        name: member.name,
                        avatar: member.avatar,
                    },
                );
            }
        }
        Ok(directory)
    }

    pub(super) fn launch_workbench_chat(&mut self, job: ChatJob) -> Result<(), String> {
        if self.try_launch_tool_loop(&job) {
            return Ok(());
        }
        let provider = self.chat_provider(&job.agent);
        let env = self.chat_conditions(&job.owner, &job.agent, &provider);
        let activity = format!("chat-{}", job.sequence);
        let direct = if job.agent.harness_id.is_empty() {
            job.history.as_slice()
        } else {
            &[]
        };
        let history = if job.thread.starts_with("group/") {
            ChatHistory::Group(&job.history, &job.memo)
        } else if !job.facts.is_empty() {
            ChatHistory::DirectWithFacts(direct, &job.facts)
        } else {
            ChatHistory::Direct(direct)
        };
        match self
            .harness
            .begin_chat(&activity, &job.agent, history, &job.text, env)
        {
            Ok(run) => self.launch_with_provider(
                Worker::Conversation {
                    job: Box::new(job),
                    ticket: run.ticket,
                },
                run.call,
                run.remaining,
                provider,
            ),
            Err(error) => self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .finish(&job, Err(error))?,
        }

        Ok(())
    }

    pub(super) fn chat_provider(&self, agent: &ChatAgent) -> ModelProviderConfig {
        self.model_provider.for_chat(agent)
    }

    pub(super) fn account_chat(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<bool, String> {
        if !cmd.thread.starts_with("remote/") && cmd.action() != ConversationAction::CancelReply {
            return Ok(false);
        }
        let roster = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        let handled = store.route_chat(cmd, id, digest, &roster)?;
        if handled {
            self.next_chat_check = Instant::now();
        }
        Ok(handled)
    }

    pub(super) fn receive_chat(
        &mut self,
        msg: &onagents_network::live::Received,
    ) -> Result<(), String> {
        let (_, owner) = self.account_user_key.as_ref().ok_or("未登录")?;
        let sync = self.supabase.as_ref().ok_or("未登录")?;
        let roster = sync.directory();
        let from = roster
            .devices
            .iter()
            .find(|d| d.id == msg.from)
            .ok_or("发送设备已移除。")?;
        let body = &msg.body;
        // Resolve local recipients against this Host, even if the sender has
        // not yet observed a directory withdrawal.
        if msg.kind == onagents_storage::AGENT_TOOL_KIND {
            if self.stopping()
                || !SessionFile::load(&self.account_path)
                    .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                return Ok(());
            }
            self.receive_tool_envelope(&from.id, body);
            return Ok(());
        }
        if msg.kind == onagents_storage::ATTACHMENT_KIND {
            if self.stopping()
                || !SessionFile::load(&self.account_path)
                    .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                return Ok(());
            }
            self.prune_attachments();
            self.chats
                .as_ref()
                .map_err(Clone::clone)?
                .receive_attachment(owner, &roster, &from.id, body, true)?;
            self.next_chat_check = Instant::now();
            return Ok(());
        }
        if msg.kind == onagents_storage::HARNESS_KIND {
            if self.stopping()
                || !SessionFile::load(&self.account_path)
                    .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                return Ok(());
            }
            let ctx = self.harness_context();
            let stopped = self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_harnesses(owner, &roster, &from.id, body, Some(&ctx))?;
            if let Some(id) = stopped {
                super::super::connectors::stop(&id, owner);
            }
            self.refresh_catalog();
            self.next_chat_check = Instant::now();
            return Ok(());
        }
        if msg.kind == onagents_storage::RESUME_KIND {
            if SessionFile::load(&self.account_path)
                .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                let dir = self.group_directory()?;
                self.chats
                    .as_mut()
                    .map_err(|e| e.clone())?
                    .receive_resume(owner, &dir, &from.id, body)?;
                self.next_chat_check = Instant::now();
            }
            return Ok(());
        }
        if msg.kind == onagents_storage::DEVICE_NAME_KIND {
            if self.stopping()
                || !SessionFile::load(&self.account_path)
                    .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                return Ok(());
            }
            let changed = self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_device_name(
                    owner,
                    &roster,
                    &from.id,
                    body,
                    self.harness.repository(),
                    self.discovery.is_none(),
                )?;
            if let Some(device) = changed {
                self.publish_device(&device);
            }
            self.next_chat_check = Instant::now();
            return Ok(());
        }
        if msg.kind == onagents_storage::INSPECTION_KIND {
            if !SessionFile::load(&self.account_path)
                .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
            {
                return Ok(());
            }
            self.chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_inspection(owner, &roster, &from.id, body, || {
                    Some(inspection::report(
                        &self.model,
                        &self.model_provider,
                        self.running.as_ref().map(|r| &r.worker),
                        self.installing.is_some(),
                    ))
                })?;
            self.next_chat_check = Instant::now();
            return Ok(());
        }
        if msg.kind == onagents_storage::SETTINGS_KIND {
            let directory = self.group_directory()?;
            let changed = self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_settings(owner, &directory, &from.id, body)?;
            self.next_chat_check = Instant::now();
            if changed {
                self.refresh_catalog();
            }
            return Ok(());
        }
        let applied = if msg.kind == onagents_storage::GROUP_KIND {
            let directory = self.group_directory()?;
            self.chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_group(owner, &directory, &from.id, body)?
        } else {
            self.chats.as_mut().map_err(|e| e.clone())?.receive_chat(
                owner,
                &roster.local_device_id,
                &from.id,
                body,
                |id| sync.local_profile_key(id).is_some(),
            )?
        };
        if applied {
            self.next_chat_check = Instant::now();
        }
        Ok(())
    }

    // A goal stop first commits the stopped row and terminal state. Do
    // not call ConversationStore::cancel twice for the same reservation.
    pub(super) async fn abort_stopped_chat(&mut self) -> Result<(), String> {
        self.abort_cancelled_tool_loops()?;
        if let Some(Worker::Conversation { job, .. }) = self.running.as_ref().map(|r| &r.worker) {
            if self
                .chats
                .as_ref()
                .map_err(Clone::clone)?
                .chat_cancelled(job)?
            {
                if let Some(Run {
                    worker: Worker::Conversation { ticket, .. },
                    handle,
                    ..
                }) = self.running.take()
                {
                    handle.abort();
                    let _ = handle.await;
                    let _ = self.harness.end_text(ticket, Err("协作已停止。".into()));
                }
            }
        }
        Ok(())
    }

    pub(super) async fn pump_account_chat(&mut self) -> Result<(), String> {
        let now = Instant::now();
        if now < self.next_chat_check || self.stopping() {
            return Ok(());
        }
        self.next_chat_check = now + Duration::from_millis(750);
        self.prune_attachments();
        if let Some(Worker::Incoming { job, .. }) = self.running.as_ref().map(|r| &r.worker) {
            let active = self
                .account_user_key
                .as_ref()
                .is_some_and(|k| k.1 == job.owner)
                && self
                    .chats
                    .as_ref()
                    .is_ok_and(|s| s.incoming_active(job) == Ok(true))
                && self
                    .supabase
                    .as_ref()
                    .is_some_and(|s| s.directory().devices.iter().any(|d| d.id == job.peer));
            if !active {
                self.cancel_run().await;
            }
        }
        let directory = self.group_directory()?;
        self.abort_stopped_chat().await?;
        let (Some((_, owner)), Ok(store)) = (&self.account_user_key, &mut self.chats) else {
            return Ok(());
        };
        let Some(sync) = &self.supabase else {
            if let Some(job) = store.poll_goals(
                owner,
                &directory,
                self.running.is_none() && self.installing.is_none() && self.tool_loops.is_empty(),
            )? {
                return self.launch_workbench_chat(job);
            }
            return Ok(());
        };
        let roster = sync.directory();
        let time = clock_seconds() as u32;
        let resume_bound = roster.ready
            && SessionFile::load(&self.account_path)
                .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)));
        if resume_bound {
            store.poll_resume(owner, &directory, time)?;
        }
        let mut outgoing = store.deliveries(owner, time)?;
        if resume_bound {
            outgoing.extend(store.attachment_deliveries(owner, &roster));
        }
        if roster.ready && self.bridge_sync.connected() {
            let links = self.links.as_ref().map_err(Clone::clone)?;
            for item in outgoing {
                if onagents_storage::account_message(&item.kind)
                    && (item.kind != onagents_storage::RESUME_KIND || resume_bound)
                {
                    self.bridge_sync.deliver(links, owner, &roster, &item)?;
                }
            }
            if self.bridge_sync.task_sync_enabled() {
                let peers = roster
                    .devices
                    .iter()
                    .filter(|d| {
                        matches!(d.platform.to_ascii_lowercase().as_str(), "linux" | "macos")
                    })
                    .map(|d| d.id.clone())
                    .collect::<Vec<_>>();
                for item in self.harness.repository().task_deliveries(&peers, time)? {
                    self.bridge_sync.deliver(links, owner, &roster, &item)?;
                }
            }
        }
        let first = self.next_account_source;
        for offset in 0..3 {
            let source = (first + offset) % 3;
            let free =
                self.running.is_none() && self.installing.is_none() && self.tool_loops.is_empty();
            let job = match source {
                0 => store.poll_goals(owner, &directory, free)?,
                1 if roster.ready => store.poll_groups(owner, &directory, free)?,
                2 if roster.ready && free => {
                    if let Some(job) = store.claim_incoming(owner)? {
                        self.next_account_source = 0;
                        let agent = if !job.interrupted
                            && roster.devices.iter().any(|d| d.id == job.peer)
                        {
                            let book = store.view(owner, "", 0)?;
                            sync.local_profile_key(&job.agent_id).and_then(|key| {
                                book.agents
                                    .into_iter()
                                    .find(|a| a.account_visible() && chat_key(&a.id) == key)
                            })
                        } else {
                            None
                        };
                        return match agent {
                            Some(agent) => self.launch_incoming(job, agent),
                            None => store.finish_incoming(&job, None),
                        };
                    }
                    None
                }
                _ => None,
            };
            if let Some(job) = job {
                self.next_account_source = (source + 1) % 3;
                return self.launch_workbench_chat(job);
            }
        }
        Ok(())
    }

    fn launch_incoming(&mut self, job: IncomingChat, agent: ChatAgent) -> Result<(), String> {
        if self.try_launch_incoming_tool_loop(&job, &agent) {
            return Ok(());
        }
        let provider = self.chat_provider(&agent);
        let env = self.chat_conditions(&job.owner, &agent, &provider);
        let activity = format!("inbox-{}", job.request);
        let history = if job.group.is_some() {
            ChatHistory::Group(&job.history, &job.memo)
        } else {
            ChatHistory::Direct(if agent.harness_id.is_empty() {
                &job.history
            } else {
                &[]
            })
        };
        match self
            .harness
            .begin_chat(&activity, &agent, history, &job.text, env)
        {
            Ok(run) => self.launch_with_provider(
                Worker::Incoming {
                    harness_id: agent.harness_id.clone(),
                    revision: agent.revision,
                    member_id: agent.id.clone(),
                    name: agent
                        .member
                        .as_ref()
                        .map(|m| m.name.clone())
                        .unwrap_or_default(),
                    job: Box::new(job),
                    ticket: run.ticket,
                },
                run.call,
                run.remaining.min(Duration::from_secs(240)),
                provider,
            ),
            Err(_) => self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .finish_incoming(&job, None)?,
        }
        Ok(())
    }
}
