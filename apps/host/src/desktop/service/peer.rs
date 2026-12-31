//! Dispatch only frames authenticated by the active account's live channel.
//! Receipts follow durable changes, including continuation reservations.
use super::*;
use onagents_network::live::Input;
use onagents_storage::{account_message, TASK_EVENT, TASK_FOLLOWUP};

impl Host {
    pub(super) async fn process_mail(&mut self) -> Result<(), String> {
        let (Some((_, owner)), Some(sync), Ok(links)) =
            (&self.account_user_key, &self.supabase, &self.links)
        else {
            return Ok(());
        };
        #[cfg(not(target_os = "macos"))]
        if !self.bridge_sync.connected() {
            return Ok(());
        }
        let roster = sync.directory();
        if !roster.ready {
            return Ok(());
        }
        let owner = owner.clone();
        let packets = self.bridge_sync.drain(links, &owner, &roster);
        if packets.is_empty() {
            return Ok(());
        }
        if !SessionFile::load(&self.account_path)
            .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
        {
            self.bridge_sync.reconnect();
            return Ok(());
        }
        for packet in packets {
            let store = self.chats.as_ref().map_err(Clone::clone)?;
            let tasks = self.harness.repository();
            let sharing = self.bridge_sync.task_sync_enabled();
            match packet {
                Input::ProbeReply(_) => continue,
                Input::PeerReady(peer) => {
                    store.wake_peer(&owner, &peer)?;
                    if sharing {
                        tasks.wake_task_peer(&peer)?;
                    }
                    self.next_chat_check = Instant::now();
                }
                Input::Receipt { from, id, kind } => {
                    if account_message(&kind) {
                        if store.acknowledge_peer(&owner, &from, &id, &kind)? {
                            self.bridge_sync.relay_sent += 1;
                        }
                    } else if sharing && tasks.acknowledge_task(&from, &id, &kind)? {
                        self.bridge_sync.session_pushes += 1;
                        self.next_chat_check = Instant::now();
                    }
                }
                Input::Message(msg) => {
                    match msg.kind.as_str() {
                        TASK_EVENT if sharing => {
                            if tasks.receive_task_event(&msg.from, &msg.body)? {
                                self.bridge_sync.session_events_pulled += 1;
                            }
                        }
                        TASK_FOLLOWUP if sharing => {
                            tasks.receive_task_followup(&msg.from, &msg.id, &msg.body)?;
                        }
                        kind if account_message(kind) => {
                            if !store.received_live(&owner, &msg.from, &msg.id, kind)? {
                                if kind == onagents_storage::MODEL_KIND {
                                    self.receive_models(&owner, &roster, &msg.from, &msg.body)
                                        .await?;
                                } else {
                                    self.receive_chat(&msg)?;
                                }
                                self.chats
                                    .as_ref()
                                    .map_err(Clone::clone)?
                                    .commit_live(&owner, &msg.from, &msg.id, &msg.kind)?;
                            }
                        }
                        _ => continue,
                    }
                    self.bridge_sync.receipt(
                        self.links.as_ref().map_err(Clone::clone)?,
                        &owner,
                        &roster,
                        &msg,
                    )?;
                }
            }
        }
        Ok(())
    }

    pub(super) fn pump_continuations(&mut self) {
        if self.running.is_some()
            || self.harness.stopping()
            || !self.bridge_sync.task_sync_enabled()
            || !self.effective_model_ready()
        {
            return;
        }
        let Ok(Some(item)) = self.harness.repository().next_followup() else {
            return;
        };
        // Never execute a revoked peer's queued request, including on restart.
        if !item.peer.is_empty() {
            let Some(view) = self
                .supabase
                .as_ref()
                .map(AccountSync::directory)
                .filter(|v| v.ready)
            else {
                return;
            };
            if !view.devices.iter().any(|d| d.id == item.peer) {
                let _ = self.harness.repository().settle_followup(&item, true);
                self.last_continuation_notice = "发送设备已被移除，接续请求已取消。".into();
                return;
            }
        }
        let cmd = Command {
            version: PROTOCOL_VERSION,
            command_id: item.command_id.clone(),
            operation: Operation::Start as i32,
            text: item.text.clone(),
            revision: item.revision,
            continue_from: item.task,
            ..Default::default()
        };
        let digest = Sha256::digest(
            format!(
                "{}|{}|{}|{}|{}",
                cmd.command_id, cmd.text, cmd.revision, cmd.continue_from, cmd.operation
            )
            .as_bytes(),
        )
        .into();
        let env = self.conditions(&cmd);
        let done = match self.harness.submit(&cmd, &digest, env) {
            Ok(dispatch) => {
                if let Action::Infer(inv) = dispatch.action {
                    self.launch(inv)
                }
                self.last_continuation_notice = format!("已在本机接续任务 #{}。", item.task);
                true
            }
            Err(_) if item.attempts >= 4 => {
                self.last_continuation_notice = "未能接续，请核对原任务的最新状态。".into();
                true
            }
            Err(_) => false,
        };
        if self
            .harness
            .repository()
            .settle_followup(&item, done)
            .is_err()
        {
            self.last_continuation_notice = "无法保存接续状态，请检查本地存储。".into();
        }
    }
}
