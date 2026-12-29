//! Authenticated account chat. The receiver chooses its own profile, backend
//! and history; no remote command has a path to a filesystem operation.
use super::*;
use onagents_network::directory::chat_key;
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
        if !roster.ready {
            return Ok(GroupDirectory::default());
        }
        let mut directory = GroupDirectory {
            local: roster.local_device_id,
            ..Default::default()
        };
        for d in roster.devices {
            if d.online {
                directory.online.insert(d.id.clone());
            }
            for p in d.agents {
                directory.members.insert(format!("remote/{}", p.id), p);
            }
        }
        for a in self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .view(owner, "", 0)?
            .agents
        {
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
        let provider = self.chat_provider(&job.agent);
        let env = self.provider_conditions(&Command::default(), &provider);
        let activity = format!("chat-{}", job.sequence);
        match self
            .harness
            .begin_chat(&activity, &job.agent, &job.history, &job.text, env)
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
        let mut provider = self.model_provider.clone();
        match agent.backend() {
            ChatBackend::DeviceDefault => {}
            ChatBackend::DeviceApi => provider.mode = "openai".into(),
            ChatBackend::DeviceGguf => provider.mode = "local_gguf".into(),
        }
        provider
    }

    pub(super) fn account_chat(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<bool, String> {
        if cmd.thread.starts_with("group/") && cmd.action() == ConversationAction::CancelReply {
            let stopped = self.chats.as_mut().map_err(|e| e.clone())?.stop_remote(
                &cmd.owner,
                &cmd.thread,
                cmd.pending,
            )?;
            if stopped {
                self.next_chat_check = Instant::now();
            }
            return Ok(stopped);
        }
        let Some(public_id) = cmd.thread.strip_prefix("remote/") else {
            return Ok(false);
        };
        let roster = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let peer = roster.devices.iter().find_map(|device| {
            device
                .agents
                .iter()
                .find(|a| a.id == public_id && a.device_id == device.id)
                .map(|a| (device, a))
        });
        let store = self.chats.as_mut().map_err(|e| e.clone())?;
        match cmd.action() {
            ConversationAction::SendChat => {
                let (device, agent) = peer
                    .filter(|(d, _)| d.online)
                    .ok_or("远端设备暂时不在线，请稍后再试。")?;
                if device.id == roster.local_device_id {
                    return Err("不能向本机发送远端请求。".into());
                }
                store.send_remote(cmd, id, digest, agent)?;
                self.next_chat_check = Instant::now();
                Ok(true)
            }
            ConversationAction::CancelReply => {
                if !store.stop_remote(&cmd.owner, &cmd.thread, cmd.pending)? {
                    return Err("这条回复已结束。".into());
                }
                self.next_chat_check = Instant::now();
                Ok(true)
            }
            ConversationAction::ReadChat
            | ConversationAction::SaveDraft
            | ConversationAction::SavePreferences => {
                if let Some((_, profile)) = peer {
                    store.remember_remote(&cmd.owner, profile)?;
                }
                Ok(false)
            }
            _ => Err("不能在这里修改远端智能体。".into()),
        }
    }

    pub(super) fn receive_chat(
        &mut self,
        msg: &super::super::bridge_sync::RelayMessage,
    ) -> Result<(), String> {
        let (_, owner) = self.account_user_key.as_ref().ok_or("未登录")?;
        let roster = self.supabase.as_ref().ok_or("未登录")?.directory();
        let Some(from) = roster.devices.iter().find(|d| d.id == msg.from_device_id) else {
            // A newly signed-in device can see this Host before the next
            // directory heartbeat here. Bound the wait for a missing peer.
            if (0..25).contains(&(clock_seconds() as i64).saturating_sub(msg.created_at)) {
                return Err("正在确认发送设备。".into());
            }
            return Ok(());
        };
        let route = onagents_network::links::mail::Route {
            owner,
            from: &from.id,
            to: &roster.local_device_id,
            kind: &msg.kind,
            envelope: &msg.envelope_id,
        };
        let Some(body) = route.verify(&from.host_id, &msg.payload, clock_seconds()) else {
            return Ok(());
        };
        let applied = if msg.kind == onagents_storage::GROUP_KIND {
            let directory = self.group_directory()?;
            self.chats
                .as_mut()
                .map_err(|e| e.clone())?
                .receive_group(owner, &directory, &from.id, &body)?
        } else {
            self.chats.as_mut().map_err(|e| e.clone())?.receive_chat(
                owner,
                &roster.local_device_id,
                &from.id,
                &body,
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
        if let (Some((_, owner)), Ok(store)) = (&self.account_user_key, &mut self.chats) {
            if let Some(job) = store.poll_goals(
                owner,
                &directory,
                self.running.is_none() && self.installing.is_none(),
            )? {
                return self.launch_workbench_chat(job);
            }
        }
        self.abort_stopped_chat().await?;
        let (Some((_, owner)), Some(sync), Ok(store)) =
            (&self.account_user_key, &self.supabase, &mut self.chats)
        else {
            return Ok(());
        };
        for id in self.bridge_sync.take_acknowledged() {
            store.acknowledge_delivery(owner, &id)?;
        }
        let roster = sync.directory();
        if roster.ready {
            if let Some(job) = store.poll_groups(
                owner,
                &directory,
                self.running.is_none() && self.installing.is_none(),
            )? {
                return self.launch_workbench_chat(job);
            }
        }
        let time = clock_seconds() as u32;
        for item in store.deliveries(owner, time)? {
            if roster.devices.iter().any(|d| d.id == item.peer)
                && self.bridge_sync.device_uuid.as_deref() == Some(&roster.local_device_id)
            {
                let route = onagents_network::links::mail::Route {
                    owner,
                    from: &roster.local_device_id,
                    to: &item.peer,
                    kind: &item.kind,
                    envelope: &item.id,
                };
                let signed = self
                    .links
                    .as_ref()
                    .map_err(Clone::clone)?
                    .sign_account_mail(route, &item.body, item.expires.into())?;
                if let Err(reason) = self.bridge_sync.queue_delivery(&item, &signed) {
                    self.bridge_sync.last_error = reason;
                    self.bridge_sync.request_peer_keys();
                }
            }
        }
        if !roster.ready || self.running.is_some() || self.installing.is_some() {
            return Ok(());
        }
        let Some(job) = store.claim_incoming(owner)? else {
            return Ok(());
        };
        let agent = if !job.interrupted && roster.devices.iter().any(|d| d.id == job.peer) {
            let book = store.view(owner, "", 0)?;
            sync.local_profile_key(&job.agent_id)
                .and_then(|key| book.agents.into_iter().find(|a| chat_key(&a.id) == key))
        } else {
            None
        };
        let Some(agent) = agent else {
            return store.finish_incoming(&job, None);
        };
        self.launch_incoming(job, agent)
    }

    fn launch_incoming(&mut self, job: IncomingChat, agent: ChatAgent) -> Result<(), String> {
        let provider = self.chat_provider(&agent);
        let env = self.provider_conditions(&Command::default(), &provider);
        let activity = format!("inbox-{}", job.request);
        match self
            .harness
            .begin_chat(&activity, &agent, &job.history, &job.text, env)
        {
            Ok(run) => self.launch_with_provider(
                Worker::Incoming {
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
