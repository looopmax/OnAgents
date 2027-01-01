//! Foreground account controller. The platform owns session refresh.
//! Android and iOS deliver sealed account frames in Rust. The adapter
//! publishes the signed public binding and never supplies an access token.
//! Neither the Flutter engine nor an incoming envelope can supply a signing
//! request, choose a file, or run a model on this device.
use onagents_core::wire::{
    AccountDirectory, ConversationAction, ConversationCommand, ConversationView, LinkAction,
    LinkDelivery, LinkFrame, LinkState,
};
use onagents_mail::{
    directory::Roster,
    envelope::RelayKeyPair,
    live::{self, Channel, Delivery, Input, Presence},
    AgentRow, DeviceRow, Identity,
};
#[cfg(any(target_os = "ios", target_os = "android", test))]
use onagents_network::{account::iroh_directory, transport::Transport};
use onagents_storage::{account_message, ConversationStore, GroupDirectory, Sqlite, GROUP_KIND};
use serde::Deserialize;
use std::{
    collections::BTreeMap,
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

const INVALID: &str = "无效的账号同步数据。";
const INACTIVE: &str = "账号连接已切换，请重新同步。";
const MAX_BLOCK: usize = 48 * 1024;
const MAX_DIRECTORY: usize = 2 * 1024 * 1024;
fn now() -> u32 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
        .try_into()
        .unwrap_or(u32::MAX)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Catalog {
    devices: Vec<DeviceRow>,
    agents: Vec<AgentRow>,
}

pub(super) struct Controller {
    #[cfg(any(target_os = "ios", target_os = "android", test))]
    network: Transport,
    #[cfg(any(target_os = "ios", target_os = "android", test))]
    versions: BTreeMap<String, i64>,
    owner: String,
    lease: String,
    identity: Identity,
    relay: RelayKeyPair,
    roster: Roster,
    keys: BTreeMap<String, String>,
    partial: Option<(LinkAction, Vec<u8>)>,
    presence: Presence,
    direct: live::nearby::Path,
    tool_root_base: std::path::PathBuf,
    pending_tool_jobs: std::cell::RefCell<std::collections::VecDeque<(String, Vec<u8>)>>,
    tool_jobs_tx: std::sync::mpsc::Sender<(String, String, String)>,
    tool_jobs_rx: std::sync::mpsc::Receiver<(String, String, String)>,
    tool_active: usize,
}

fn plain(frame: &LinkFrame) -> bool {
    frame.block.is_empty() && frame.offset == 0 && !frame.more
}

impl Controller {
    pub(super) fn open(dir: &Path, frame: &LinkFrame) -> Result<Self, String> {
        if frame.action() != LinkAction::LinkOpen
            || !frame.lease.is_empty()
            || !frame.delivery_id.is_empty()
            || !plain(frame)
            || !(1..=64).contains(&frame.owner.len())
            || !frame
                .owner
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_'))
        {
            return Err(INVALID.into());
        }
        let mut random = [0; 16];
        getrandom::getrandom(&mut random).map_err(|_| INACTIVE)?;
        let folder = dir.join(format!("account-{}", frame.owner));
        let tool_root_base = folder.join("agent-tools");
        let (tool_jobs_tx, tool_jobs_rx) = std::sync::mpsc::channel();
        Ok(Self {
            #[cfg(any(target_os = "ios", target_os = "android", test))]
            network: Transport::open_mobile(&folder.join("iroh.key"))?,
            #[cfg(any(target_os = "ios", target_os = "android", test))]
            versions: BTreeMap::new(),
            owner: frame.owner.clone(),
            lease: format!("{:032x}", u128::from_le_bytes(random)),
            identity: Identity::load_or_create(&folder.join("signing.key"))?,
            relay: RelayKeyPair::load_or_create(&folder.join("relay.json"))?,
            roster: Roster::default(),
            keys: BTreeMap::new(),
            partial: None,
            presence: Presence::default(),
            direct: live::nearby::Path::default(),
            tool_root_base,
            pending_tool_jobs: Default::default(),
            tool_jobs_tx,
            tool_jobs_rx,
            tool_active: 0,
        })
    }

    pub(super) fn owner(&self) -> &str {
        &self.owner
    }

    pub(super) fn opening(&self) -> LinkState {
        LinkState {
            lease: self.lease.clone(),
            fingerprint: self.identity.fingerprint(),
            #[cfg(any(target_os = "ios", target_os = "android", test))]
            iroh_endpoint_id: self.network.endpoint_id(),
            public_key: self.relay.public_key_b64(),
            refresh_directory: true,
            ..Default::default()
        }
    }

    pub(super) fn view(&self) -> AccountDirectory {
        self.roster.view(now().into())
    }

    pub(super) fn conversation(
        &self,
        store: &mut ConversationStore,
        op: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<ConversationView, String> {
        if op.owner != self.owner {
            return Err(INACTIVE.into());
        }
        let view = self.view();
        let dir = GroupDirectory::from_roster(&view);
        store.resume_before_send(op)?;
        if op.edit_tuning
            || op
                .agent
                .as_ref()
                .is_some_and(|agent| agent.tuning.is_some())
        {
            return Err("请在智能体的执行设备上修改推理参数。".into());
        }
        if op.action() == ConversationAction::SearchChat {
            return store.search_chat(op, &dir);
        }
        if op.action() == ConversationAction::StartGoal {
            let group = store
                .view(&self.owner, &op.thread, 0)?
                .groups
                .into_iter()
                .find(|g| op.thread == format!("group/{}", g.id))
                .ok_or(INVALID)?;
            if !view.ready
                || group.home_device_id.is_empty()
                || group.agent_ids.iter().any(|a| !a.starts_with("remote/"))
            {
                return Err("这台设备只能调度已连接设备上的智能体。".into());
            }
        }
        if !store.route_chat(op, id, digest, &view)?
            && store
                .apply_with_directory(op, id, digest, false, &dir)?
                .is_some()
        {
            return Err("本机未接入推理执行器。".into());
        }
        let mut result = store.view_for(op)?;
        if op.action() != ConversationAction::SourceFact && op.goal_id.is_empty() {
            result.chat_resume = Some(store.resume_view(&op.owner, &op.thread)?);
        }
        result.supports_search = true;
        result.supports_memo = true;
        result.device_only = true;
        result.supports_remote_settings = true;
        result.account_directory = Some(view);
        Ok(result)
    }

    fn collect(&mut self, frame: &LinkFrame) -> Result<Option<Vec<u8>>, String> {
        let action = frame.action();
        let limit = if action == LinkAction::LinkDirectory {
            MAX_DIRECTORY
        } else {
            live::MAX_SEALED
        };
        let pending = self.partial.take();
        let mut bytes = if frame.offset == 0 {
            Vec::new()
        } else {
            let (kind, bytes) = pending.ok_or(INVALID)?;
            if kind != action || bytes.len() != frame.offset as usize {
                return Err(INVALID.into());
            }
            bytes
        };
        if frame.block.is_empty()
            || frame.block.len() > MAX_BLOCK
            || bytes.len() + frame.block.len() > limit
        {
            return Err(INVALID.into());
        }
        bytes.extend_from_slice(&frame.block);
        if frame.more {
            self.partial = Some((action, bytes));
            Ok(None)
        } else {
            Ok(Some(bytes))
        }
    }

    fn observe(&mut self, bytes: &[u8]) -> Result<LinkState, String> {
        let result = self.install_directory(bytes);
        if result.is_err() {
            self.roster.pause();
            self.keys.clear();
            self.presence = Presence::default();
            self.direct = live::nearby::Path::default();
            #[cfg(any(target_os = "ios", target_os = "android", test))]
            self.network.set_peers(BTreeMap::new());
        }
        result
    }

    fn install_directory(&mut self, bytes: &[u8]) -> Result<LinkState, String> {
        let catalog: Catalog = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
        if catalog.devices.len() > 256 || catalog.agents.len() > 4096 {
            return Err(INVALID.into());
        }
        let cert = self.identity.fingerprint();
        self.roster
            .observe(&self.owner, &cert, &catalog.devices, Some(&catalog.agents));
        let mut keys = self.roster.live_keys();
        let view = self.roster.view(now().into());
        if !view.ready || keys.get(&view.local_device_id) != Some(&self.relay.public_key_b64()) {
            self.roster = Roster::default();
            return Err("本机登记已失效或设备已移除。".into());
        }
        keys.retain(|id, _| view.devices.iter().any(|d| d.id == *id));
        #[cfg(any(target_os = "ios", target_os = "android", test))]
        let mut registration = LinkState::default();
        #[cfg(not(any(target_os = "ios", target_os = "android", test)))]
        let registration = LinkState::default();
        #[cfg(any(target_os = "ios", target_os = "android", test))]
        {
            let mut local = catalog
                .devices
                .iter()
                .find(|d| d.id == view.local_device_id)
                .ok_or(INVALID)?
                .clone();
            let endpoint = self.network.endpoint_id();
            if iroh_directory::ensure_binding(&mut local, &endpoint, |r, b, e| {
                self.identity.sign(r, b, e)
            })? {
                registration.iroh_endpoint_id = endpoint;
                registration.iroh_binding_sig = local.iroh_binding_sig.ok_or(INVALID)?;
                registration.iroh_key_version = local
                    .iroh_key_version
                    .and_then(|v| v.try_into().ok())
                    .ok_or(INVALID)?;
                // Wait for the next authenticated read to confirm publication.
                self.network.set_peers(BTreeMap::new());
            } else {
                let mut peers = BTreeMap::new();
                for device in view
                    .devices
                    .iter()
                    .filter(|d| d.online && keys.contains_key(&d.id))
                {
                    let Some(row) = catalog
                        .devices
                        .iter()
                        .find(|r| r.id == device.id && r.cert_sha256 == device.host_id)
                    else {
                        continue;
                    };
                    let floor = self.versions.get(&device.host_id).copied().unwrap_or(1);
                    if let Some(id) = iroh_directory::verified(row, &self.owner, floor) {
                        self.versions
                            .insert(device.host_id.clone(), row.iroh_key_version.ok_or(INVALID)?);
                        peers.insert(device.host_id.clone(), id.to_owned());
                    }
                }
                self.network.set_peers(peers);
            }
        }
        self.keys = keys;
        Ok(registration)
    }

    fn receive(
        &mut self,
        workspace: &Sqlite,
        store: &mut ConversationStore,
        bytes: &[u8],
        pin: Option<&str>,
        state: &mut LinkState,
    ) -> Result<(), String> {
        let view = self.view();
        if !view.ready {
            state.refresh_directory = true;
            return Ok(());
        }
        let channel = Channel {
            owner: &self.owner,
            directory: &view,
            keys: &self.keys,
            local: &self.relay,
            accepts_tasks: false,
            now: now().into(),
        };
        let input = if pin.is_none() {
            self.direct
                .accept(&channel, bytes, |r, b, e| self.identity.sign(r, b, e))?
        } else {
            let Some(input) = channel.incoming_from(&mut self.presence, bytes, pin, |r, b, e| {
                self.identity.sign(r, b, e)
            }) else {
                return Ok(());
            };
            input
        };
        let sealed = match input {
            Input::ProbeReply(sealed) => sealed,
            Input::PeerReady(peer) => return store.wake_peer(&self.owner, &peer),
            Input::Receipt { from, id, kind } => {
                if account_message(&kind) {
                    store.acknowledge_peer(&self.owner, &from, &id, &kind)?;
                }
                return Ok(());
            }
            Input::Message(msg) => {
                if !account_message(&msg.kind) {
                    return Ok(());
                }
                if !store.received_live(&self.owner, &msg.from, &msg.id, &msg.kind)? {
                    let peer = &msg.from;
                    let body = &msg.body;
                    match msg.kind.as_str() {
                        onagents_storage::MODEL_KIND => {
                            store.receive_models(&self.owner, &view, peer, body, None)?;
                        }
                        onagents_storage::ATTACHMENT_KIND => {
                            store.receive_attachment(&self.owner, &view, peer, body, false)?;
                        }
                        onagents_storage::HARNESS_KIND => {
                            store.receive_harnesses(&self.owner, &view, peer, body, None)?;
                        }
                        onagents_storage::DEVICE_NAME_KIND => {
                            state.renamed_device = store.receive_device_name(
                                &self.owner,
                                &view,
                                peer,
                                body,
                                workspace,
                                true,
                            )?;
                            state.refresh_directory = true;
                        }
                        onagents_storage::INSPECTION_KIND => {
                            store.receive_inspection(&self.owner, &view, peer, body, || None)?;
                        }
                        onagents_storage::SETTINGS_KIND => {
                            store.receive_settings(
                                &self.owner,
                                &GroupDirectory::from_roster(&view),
                                peer,
                                body,
                            )?;
                        }
                        onagents_storage::RESUME_KIND => {
                            store.receive_resume(
                                &self.owner,
                                &GroupDirectory::from_roster(&view),
                                peer,
                                body,
                            )?;
                        }
                        onagents_storage::AGENT_TOOL_KIND => {
                            self.receive_tool_request(peer, body);
                        }
                        GROUP_KIND => {
                            store.receive_group(
                                &self.owner,
                                &GroupDirectory::from_roster(&view),
                                peer,
                                body,
                            )?;
                        }
                        _ => {
                            store.receive_chat(
                                &self.owner,
                                &view.local_device_id,
                                peer,
                                body,
                                |id| self.roster.local_key(id).is_some(),
                            )?;
                        }
                    }
                    store.commit_live(&self.owner, &msg.from, &msg.id, &msg.kind)?;
                }
                channel.receipt(&msg, |r, b, e| self.identity.sign(r, b, e))?
            }
        };
        if let Some(_peer) = pin {
            #[cfg(any(target_os = "ios", target_os = "android", test))]
            self.network.send(_peer, &sealed);
        } else {
            state.outgoing.push(LinkDelivery {
                nearby: true,
                sealed,
                ..Default::default()
            });
        }
        Ok(())
    }

    fn receive_tool_request(&self, peer: &str, body: &[u8]) {
        use onagents_tools::basic::RemoteToolRequest;
        if body.len() > 64 * 1024 || self.pending_tool_jobs.borrow().len() >= 32 {
            return;
        }
        let Ok(req) = serde_json::from_slice::<RemoteToolRequest>(body) else {
            return;
        };
        if req.request_id.is_empty()
            || req.request_id.len() > 64
            || !req
                .request_id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
        {
            return;
        }
        self.pending_tool_jobs
            .borrow_mut()
            .push_back((peer.to_string(), body.to_vec()));
    }

    fn pump_tool_jobs(&mut self, store: &mut ConversationStore) -> Result<(), String> {
        use onagents_tools::basic::{RemoteToolReply, RemoteToolRequest};
        while let Ok((request_id, peer, output)) = self.tool_jobs_rx.try_recv() {
            self.tool_active = self.tool_active.saturating_sub(1);
            if let Ok(body) = serde_json::to_vec(&RemoteToolReply { request_id, output }) {
                store.send_agent_tool_envelope(&self.owner, &peer, &body)?;
            }
        }
        while self.tool_active < 2 {
            let Some((peer, body)) = self.pending_tool_jobs.borrow_mut().pop_front() else {
                break;
            };
            let Ok(req) = serde_json::from_slice::<RemoteToolRequest>(&body) else {
                continue;
            };
            let perm = store
                .device_tool_permission(&self.owner)
                .unwrap_or_default();
            let root = if perm.root_dir.trim().is_empty() {
                self.tool_root_base.clone()
            } else {
                std::path::PathBuf::from(perm.root_dir.trim())
            };
            let tx = self.tool_jobs_tx.clone();
            self.tool_active += 1;
            std::thread::spawn(move || {
                let output = std::panic::catch_unwind(|| {
                    if !perm.allow_remote {
                        "本设备未开启「允许远端工具调用」权限。".to_string()
                    } else {
                        crate::basic_tools::execute_sync(
                            &req.tool,
                            &root,
                            perm.allow_shell,
                            perm.allow_write,
                        )
                    }
                })
                .unwrap_or_else(|_| "工具执行内部异常。".to_string());
                let _ = tx.send((req.request_id, peer, output));
            });
        }
        Ok(())
    }

    fn tick(&mut self, store: &mut ConversationStore, state: &mut LinkState) -> Result<(), String> {
        let view = self.view();
        if !view.ready {
            state.refresh_directory = true;
            return Ok(());
        }
        let dir = GroupDirectory::from_roster(&view);
        let at = now();
        store.poll_resume(&self.owner, &dir, at)?;
        // can_infer=false permits scheduling on a remote Host, never locally.
        if store.poll_goals(&self.owner, &dir, false)?.is_some()
            || store.poll_groups(&self.owner, &dir, false)?.is_some()
        {
            return Err(INVALID.into());
        }
        if let Some(job) = store.claim_incoming(&self.owner)? {
            store.finish_incoming(&job, None)?;
        }
        self.pump_tool_jobs(store)?;
        let mut total = 0;
        let channel = Channel {
            owner: &self.owner,
            directory: &view,
            keys: &self.keys,
            local: &self.relay,
            accepts_tasks: false,
            now: at.into(),
        };
        let mut deliveries = store.deliveries(&self.owner, at)?;
        deliveries.extend(store.attachment_deliveries(&self.owner, &view));
        for item in deliveries {
            if !account_message(&item.kind) || item.expires <= at {
                continue;
            }
            if !self.keys.contains_key(&item.peer) {
                continue;
            }
            let delivery = Delivery {
                peer: &item.peer,
                id: &item.id,
                kind: &item.kind,
                body: &item.body,
                expires: item.expires.into(),
            };
            let nearby = self.direct.peer(&channel) == Some(item.peer.as_str());
            let route = if nearby {
                self.direct.presence()
            } else {
                &mut self.presence
            };
            let Ok(Some(sealed)) =
                channel.outgoing(route, delivery, |r, b, e| self.identity.sign(r, b, e))
            else {
                continue;
            };
            total += sealed.len();
            if total > 720 * 1024 {
                break;
            }
            if nearby {
                state.outgoing.push(LinkDelivery {
                    nearby,
                    sealed,
                    ..Default::default()
                });
            } else {
                // A transport write never acknowledges a message. The durable
                // journal retries until an authenticated business receipt.
                #[cfg(any(target_os = "ios", target_os = "android", test))]
                if let Some(peer) = view.devices.iter().find(|d| d.id == item.peer && d.online) {
                    self.network.send(&peer.host_id, &sealed);
                }
            }
        }
        Ok(())
    }

    pub(super) fn exchange(
        &mut self,
        workspace: &Sqlite,
        store: &mut ConversationStore,
        frame: &LinkFrame,
    ) -> Result<LinkState, String> {
        if frame.owner != self.owner || frame.lease != self.lease {
            return Err(INACTIVE.into());
        }
        let action = frame.action();
        if !frame.delivery_id.is_empty() {
            return Err(INVALID.into());
        }
        let mut state = LinkState {
            lease: self.lease.clone(),
            ..Default::default()
        };
        match action {
            LinkAction::LinkNearMatch | LinkAction::LinkNearOpen
                if frame.offset == 0 && !frame.more && frame.block.len() <= 192 =>
            {
                let view = self.view();
                let name = std::str::from_utf8(&frame.block).map_err(|_| INVALID)?;
                let (name, expected) = name.split_once('/').unwrap_or((name, ""));
                if let Some(peer) =
                    live::nearby::candidate(&view, name).filter(|p| self.keys.contains_key(&p.id))
                {
                    if action == LinkAction::LinkNearOpen {
                        if expected != peer.host_id {
                            return Err(INVALID.into());
                        }
                        let channel = Channel {
                            owner: &self.owner,
                            directory: &view,
                            keys: &self.keys,
                            local: &self.relay,
                            accepts_tasks: false,
                            now: now().into(),
                        };
                        let sealed = self
                            .direct
                            .dial(&channel, &peer.id, |r, b, e| self.identity.sign(r, b, e))?;
                        state.outgoing.push(LinkDelivery {
                            nearby: true,
                            sealed,
                            ..Default::default()
                        });
                    }
                    state.nearby_peer = Some(peer.clone());
                }
            }
            LinkAction::LinkNearStop if plain(frame) => {
                self.direct = live::nearby::Path::default();
                self.partial = None;
            }
            LinkAction::LinkDirectory | LinkAction::LinkNearFrame => {
                if let Some(bytes) = self.collect(frame)? {
                    if action == LinkAction::LinkDirectory {
                        let binding = self.observe(&bytes)?;
                        state.iroh_endpoint_id = binding.iroh_endpoint_id;
                        state.iroh_binding_sig = binding.iroh_binding_sig;
                        state.iroh_key_version = binding.iroh_key_version;
                    } else {
                        self.receive(workspace, store, &bytes, None, &mut state)?;
                    }
                }
            }
            LinkAction::LinkDirectoryPaused if plain(frame) => {
                #[cfg(any(target_os = "ios", target_os = "android", test))]
                self.network.set_peers(BTreeMap::new());
                self.direct = live::nearby::Path::default();
                self.presence = Presence::default();
                self.roster.pause();
                self.partial = None;
                state.refresh_directory = true;
            }
            LinkAction::LinkPollLive if plain(frame) => {
                #[cfg(any(target_os = "ios", target_os = "android", test))]
                for _ in 0..8 {
                    let Some((pin, bytes)) = self.network.receive() else {
                        break;
                    };
                    self.receive(workspace, store, &bytes, Some(&pin), &mut state)?;
                }
                self.tick(store, &mut state)?;
            }
            LinkAction::LinkClose if plain(frame) => {
                store.clear_account_controls()?;
                store.stop_account_goals(&self.owner)?;
                return Ok(LinkState::default());
            }
            _ => return Err(INVALID.into()),
        }
        let view = self.view();
        let channel = Channel {
            owner: &self.owner,
            directory: &view,
            keys: &self.keys,
            local: &self.relay,
            accepts_tasks: false,
            now: now().into(),
        };
        if let Some(id) = self
            .direct
            .peer(&channel)
            .filter(|_| action != LinkAction::LinkNearMatch)
        {
            state.nearby_verified = true;
            state.nearby_peer = view.devices.iter().find(|peer| peer.id == id).cloned();
        }
        state.local_device_id = view.local_device_id;
        Ok(state)
    }
}

#[cfg(test)]
mod tests;
