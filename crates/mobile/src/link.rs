//! Foreground account controller. Authenticated HTTPS belongs to the native
//! platform. The only outgoing bodies here come from the durable chat outbox.
//! Neither the Flutter engine nor an incoming envelope can supply a signing
//! request, choose a file, or run a model on this device.
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use onagents_core::wire::{
    AccountDirectory, ConversationAction, ConversationCommand, ConversationView, LinkAction,
    LinkDelivery, LinkFrame, LinkState,
};
use onagents_mail::{
    directory::Roster,
    envelope::{seal_for, RelayKeyPair},
    AgentRow, DeviceRow, Identity, Route,
};
use onagents_storage::{account_message, ConversationStore, GroupDirectory, GROUP_KIND};
use serde::Deserialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

const INVALID: &str = "无效的账号同步数据。";
const INACTIVE: &str = "账号连接已切换，请重新同步。";
const MAX_BLOCK: usize = 48 * 1024;
const MAX_DIRECTORY: usize = 2 * 1024 * 1024;
const MAX_ENVELOPE: usize = 360_000;

fn now() -> u32 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
        .try_into()
        .unwrap_or(u32::MAX)
}

#[derive(Deserialize)]
struct Device {
    #[serde(flatten)]
    row: DeviceRow,
    #[serde(default)]
    relay_pubkey: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Catalog {
    devices: Vec<Device>,
    agents: Vec<AgentRow>,
}

#[derive(Deserialize)]
struct Envelope<'a> {
    id: i64,
    user_id: &'a str,
    from_device_id: &'a str,
    to_device_id: &'a str,
    envelope_id: &'a str,
    kind: &'a str,
    payload_b64: &'a str,
    created_at: i64,
    expires_at: i64,
}

pub(super) struct Controller {
    owner: String,
    lease: String,
    identity: Identity,
    relay: RelayKeyPair,
    roster: Roster,
    keys: BTreeMap<String, String>,
    partial: Option<(LinkAction, Vec<u8>)>,
    sent: BTreeSet<String>,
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
        Ok(Self {
            owner: frame.owner.clone(),
            lease: format!("{:032x}", u128::from_le_bytes(random)),
            identity: Identity::load_or_create(&folder.join("signing.key"))?,
            relay: RelayKeyPair::load_or_create(&folder.join("relay.json"))?,
            roster: Roster::default(),
            keys: BTreeMap::new(),
            partial: None,
            sent: BTreeSet::new(),
        })
    }

    pub(super) fn owner(&self) -> &str {
        &self.owner
    }

    pub(super) fn opening(&self) -> LinkState {
        LinkState {
            lease: self.lease.clone(),
            fingerprint: self.identity.fingerprint(),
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
        result.supports_search = true;
        result.supports_remote_settings = true;
        result.account_directory = Some(view);
        Ok(result)
    }

    fn collect(&mut self, frame: &LinkFrame) -> Result<Option<Vec<u8>>, String> {
        let action = frame.action();
        let limit = if action == LinkAction::LinkDirectory {
            MAX_DIRECTORY
        } else {
            MAX_ENVELOPE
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

    fn observe(&mut self, bytes: &[u8]) -> Result<(), String> {
        self.roster.pause();
        self.keys.clear();
        let catalog: Catalog = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
        if catalog.devices.len() > 256 || catalog.agents.len() > 4096 {
            return Err(INVALID.into());
        }
        let mut rows = Vec::with_capacity(catalog.devices.len());
        let mut keys = BTreeMap::new();
        let mut ids = BTreeSet::new();
        for entry in catalog.devices {
            if !ids.insert(entry.row.id.clone()) {
                return Err(INVALID.into());
            }
            if let Some(key) = entry.relay_pubkey.filter(|s| s.len() == 44) {
                keys.insert(entry.row.id.clone(), key);
            }
            rows.push(entry.row);
        }
        let cert = self.identity.fingerprint();
        self.roster
            .observe(&self.owner, &cert, &rows, Some(&catalog.agents));
        let view = self.roster.view(now().into());
        if !view.ready || keys.get(&view.local_device_id) != Some(&self.relay.public_key_b64()) {
            self.roster = Roster::default();
            return Err("本机登记已失效或设备已移除。".into());
        }
        keys.retain(|id, _| view.devices.iter().any(|d| d.id == *id));
        self.keys = keys;
        Ok(())
    }

    /// Return true when a newly registered peer needs another directory read.
    /// Never move the high water mark past a row that may still be consumed.
    fn receive(&self, store: &mut ConversationStore, bytes: &[u8]) -> Result<bool, String> {
        let view = self.view();
        if !view.ready {
            return Ok(true);
        }
        let row: Envelope<'_> = serde_json::from_slice(bytes).map_err(|_| INVALID)?;
        if row.user_id != self.owner || row.to_device_id != view.local_device_id || row.id <= 0 {
            return Err(INVALID.into());
        }
        if row.id <= store.link_cursor(&self.owner, &view.local_device_id)? {
            return Ok(false);
        }
        let time = i64::from(now());
        if account_message(row.kind) && row.expires_at > time && row.envelope_id.len() <= 80 {
            if let Some(peer) = view.devices.iter().find(|d| d.id == row.from_device_id) {
                let route = Route {
                    owner: &self.owner,
                    from: &peer.id,
                    to: &view.local_device_id,
                    kind: row.kind,
                    envelope: row.envelope_id,
                };
                let plaintext = B64
                    .decode(row.payload_b64)
                    .ok()
                    .and_then(|cipher| self.relay.open(&cipher).ok())
                    .and_then(|proof| route.verify(&peer.host_id, &proof, time as u64));
                if let Some(body) = plaintext {
                    if row.kind == onagents_storage::INSPECTION_KIND {
                        store.receive_inspection(&self.owner, &view, &peer.id, &body, || None)?;
                    } else if row.kind == onagents_storage::SETTINGS_KIND {
                        let directory = GroupDirectory::from_roster(&view);
                        store.receive_settings(&self.owner, &directory, &peer.id, &body)?;
                    } else if row.kind == GROUP_KIND {
                        store.receive_group(
                            &self.owner,
                            &GroupDirectory::from_roster(&view),
                            &peer.id,
                            &body,
                        )?;
                    } else {
                        store.receive_chat(
                            &self.owner,
                            &view.local_device_id,
                            &peer.id,
                            &body,
                            |id| self.roster.local_key(id).is_some(),
                        )?;
                    }
                }
            } else if (-10..25).contains(&time.saturating_sub(row.created_at)) {
                return Ok(true);
            }
        }
        // Invalid signatures, stale ciphertext and unsupported kinds cannot
        // block the entire ordered mailbox. Only committed input advances.
        store.advance_link(&self.owner, &view.local_device_id, row.id)?;
        Ok(false)
    }

    fn tick(&mut self, store: &mut ConversationStore, state: &mut LinkState) -> Result<(), String> {
        let view = self.view();
        if !view.ready {
            state.refresh_directory = true;
            return Ok(());
        }
        let dir = GroupDirectory::from_roster(&view);
        let at = now();
        // can_infer=false permits scheduling on a remote Host, never locally.
        if store.poll_goals(&self.owner, &dir, false)?.is_some()
            || store.poll_groups(&self.owner, &dir, false)?.is_some()
        {
            return Err(INVALID.into());
        }
        if let Some(job) = store.claim_incoming(&self.owner)? {
            store.finish_incoming(&job, None)?;
        }
        let mut total = 0;
        self.sent.clear();
        for item in store.deliveries(&self.owner, at)? {
            let Some(key) = self.keys.get(&item.peer) else {
                state.refresh_directory = true;
                continue;
            };
            if !account_message(&item.kind) || item.expires <= at {
                continue;
            }
            let route = Route {
                owner: &self.owner,
                from: &dir.local,
                to: &item.peer,
                kind: &item.kind,
                envelope: &item.id,
            };
            let proof = self.identity.sign(route, &item.body, item.expires.into())?;
            let Ok(sealed) = seal_for(key, &proof) else {
                state.refresh_directory = true;
                continue;
            };
            total += sealed.len();
            if total > 720 * 1024 {
                break;
            } // Leave space for IPC framing and Binder.
            self.sent.insert(item.id.clone());
            state.outgoing.push(LinkDelivery {
                delivery_id: item.id,
                to_device_id: item.peer,
                kind: item.kind,
                sealed,
                ttl: (item.expires - at).clamp(5, 300),
            });
        }
        Ok(())
    }

    pub(super) fn exchange(
        &mut self,
        store: &mut ConversationStore,
        frame: &LinkFrame,
    ) -> Result<LinkState, String> {
        if frame.owner != self.owner || frame.lease != self.lease {
            return Err(INACTIVE.into());
        }
        let action = frame.action();
        if (action == LinkAction::LinkSent) == frame.delivery_id.is_empty() {
            return Err(INVALID.into());
        }
        let mut state = LinkState {
            lease: self.lease.clone(),
            ..Default::default()
        };
        match action {
            LinkAction::LinkDirectory | LinkAction::LinkReceive => {
                if let Some(bytes) = self.collect(frame)? {
                    if action == LinkAction::LinkDirectory {
                        self.observe(&bytes)?;
                    } else {
                        state.refresh_directory = self.receive(store, &bytes)?;
                    }
                }
            }
            LinkAction::LinkSent if plain(frame) && self.sent.contains(&frame.delivery_id) => {
                store.acknowledge_delivery(&self.owner, &frame.delivery_id)?;
                self.sent.remove(&frame.delivery_id);
            }
            LinkAction::LinkDirectoryPaused if plain(frame) => {
                self.roster.pause();
                self.partial = None;
                state.refresh_directory = true;
            }
            LinkAction::LinkTick if plain(frame) => self.tick(store, &mut state)?,
            LinkAction::LinkClose if plain(frame) => {
                store.clear_account_controls()?;
                store.stop_account_goals(&self.owner)?;
                return Ok(LinkState::default());
            }
            _ => return Err(INVALID.into()),
        }
        let view = self.view();
        state.local_device_id = view.local_device_id;
        if !state.local_device_id.is_empty() {
            state.cursor = store
                .link_cursor(&self.owner, &state.local_device_id)?
                .to_string();
        }
        Ok(state)
    }
}

#[cfg(test)]
mod tests;
