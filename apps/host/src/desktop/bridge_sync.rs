//! Encrypted account frames travel only through the account's iroh endpoint.
//! A send never settles the outbox. Only a verified receipt can do that.
use onagents_core::wire::AccountDirectory;
use onagents_network::{
    account::SessionFile,
    envelope::RelayKeyPair,
    links::Links,
    live::{Channel, Delivery, Input, Presence, Received},
    sync::AccountSync,
};
use onagents_storage::DispatchItem;
use serde_json::Value;
use std::{
    collections::BTreeMap,
    path::Path,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::oneshot;

/// Sole remaining bridge operation is the explicit, user-reviewed 0009 RPC.
pub trait BridgeTransport {
    fn send(
        &self,
        method: &str,
        path: &str,
        body: Option<Value>,
    ) -> Option<oneshot::Receiver<Result<Value, String>>>;
}

impl BridgeTransport for AccountSync {
    fn send(
        &self,
        method: &str,
        path: &str,
        body: Option<Value>,
    ) -> Option<oneshot::Receiver<Result<Value, String>>> {
        self.bridge(method, path, body)
    }
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

pub struct BridgeSyncRunner {
    relay: RelayKeyPair,
    waiting: (&'static str, &'static str),
    keys: BTreeMap<String, String>,
    presence: Presence,
    routes: BTreeMap<String, (Instant, &'static str)>,
    reconnect: Instant,
    expires: u64,
    pub device_uuid: Option<String>,
    task_sync: bool,
    pub last_error: String,
    pub session_pushes: u64,
    pub session_events_pulled: u64,
}

impl BridgeSyncRunner {
    pub fn open(dir: &Path) -> Result<Self, String> {
        Ok(Self {
            relay: RelayKeyPair::load_or_create(&dir.join("relay-key.json"))?,
            waiting: ("waiting_directory", ""),
            keys: BTreeMap::new(),
            presence: Presence::default(),
            routes: BTreeMap::new(),
            reconnect: Instant::now(),
            expires: 0,
            device_uuid: None,
            task_sync: false,
            last_error: String::new(),
            session_pushes: 0,
            session_events_pulled: 0,
        })
    }

    pub fn relay_public_key_b64(&self) -> String {
        self.relay.public_key_b64()
    }
    pub fn peer_pubkey_snapshot(&self) -> BTreeMap<String, String> {
        self.keys.clone()
    }
    pub fn task_sync_enabled(&self) -> bool {
        self.task_sync
    }

    pub fn set_task_sync(&mut self, enabled: bool) {
        if self.task_sync != enabled {
            self.task_sync = enabled;
            self.reconnect();
        }
    }

    pub fn reconnect(&mut self) {
        self.waiting = ("connecting", "");
        self.expires = 0;
        self.routes.clear();
        self.presence = Presence::default();
        self.reconnect = Instant::now();
    }

    pub fn reset_account(&mut self) {
        self.reconnect();
        self.keys.clear();
        self.device_uuid = None;
        self.task_sync = false;
        self.last_error.clear();
        self.session_pushes = 0;
        self.session_events_pulled = 0;
    }

    /// The route of an authenticated receipt, not simply the presence of a socket.
    pub fn confirmed_routes(&self) -> BTreeMap<String, String> {
        self.routes
            .iter()
            .filter(|(_, (at, _))| at.elapsed() < Duration::from_secs(30))
            .map(|(peer, (_, path))| (peer.clone(), (*path).to_owned()))
            .collect()
    }

    pub fn live_status(&self) -> (&'static str, &'static str) {
        self.waiting
    }

    /// Read the rotating token from the account owner's protected session.
    /// Never refresh it here or keep a second copy of the refresh credential.
    pub fn tick(&mut self, sync: &AccountSync, key: &(String, String), path: &Path) {
        let view = sync.directory();
        let mut keys = sync.live_keys();
        if !view.ready || keys.remove(&view.local_device_id) != Some(self.relay_public_key_b64()) {
            self.keys.clear();
            self.device_uuid = None;
            self.reconnect();
            self.waiting = if view.ready {
                ("waiting_key", "本机实时通信公钥尚未同步")
            } else {
                ("waiting_directory", "设备目录尚未就绪")
            };
            return;
        }
        if self.device_uuid.as_ref() != Some(&view.local_device_id) {
            self.reconnect();
            self.device_uuid = Some(view.local_device_id);
        }
        if self.keys != keys {
            self.routes.clear();
            self.presence = Presence::default();
        }
        self.keys = keys;
        let at = Instant::now();
        if !sync.iroh_registered() || !sync.iroh_bound() {
            self.waiting = if sync.iroh_registered() {
                ("connecting", "等待本机 iroh 端点启动")
            } else {
                ("waiting_key", "等待本机 iroh 公钥登记")
            };
            self.expires = 0;
            self.routes.clear();
            self.presence = Presence::default();
            return;
        }
        if at < self.reconnect && self.expires > now() {
            return;
        }
        self.reconnect = at + Duration::from_secs(2);
        self.expires = 0;
        let Ok(session) = SessionFile::load(path) else {
            self.waiting = ("waiting_session", "无法读取本机登录凭据");
            return;
        };
        if session.user_id != key.1 || session.supabase_url != key.0 {
            self.waiting = ("waiting_session", "本机登录账号或服务已变更");
            return;
        }
        self.expires = u64::try_from(session.expires_at).unwrap_or_default();
        if self.expires <= now() {
            self.waiting = ("waiting_session", "实时连接登录凭据已过期");
            return;
        }
        self.waiting = ("connected", "");
    }

    pub fn confirm(&mut self, peer: &str) {
        self.routes
            .insert(peer.to_owned(), (Instant::now(), "iroh"));
    }

    pub fn drain(
        &mut self,
        sync: &AccountSync,
        links: &Links,
        owner: &str,
        view: &AccountDirectory,
    ) -> Vec<Input> {
        let mut received = vec![];
        if !view.ready
            || view.sync_paused
            || self.expires <= now()
            || self.device_uuid.as_ref() != Some(&view.local_device_id)
        {
            return received;
        }
        let channel = Channel {
            owner,
            directory: view,
            keys: &self.keys,
            local: &self.relay,
            now: now(),
            accepts_tasks: self.task_sync,
        };
        for _ in 0..8 {
            let Some((pin, bytes)) = sync.receive_mail() else {
                break;
            };
            let Some(input) =
                channel.incoming_from(&mut self.presence, &bytes, Some(&pin), |r, b, e| {
                    links.sign_account_mail(r, b, e)
                })
            else {
                continue;
            };
            match input {
                Input::ProbeReply(frame) => {
                    sync.send_mail(&pin, &frame);
                }
                other => received.push(other),
            }
        }
        received
    }

    pub fn receipt(
        &mut self,
        sync: &AccountSync,
        links: &Links,
        owner: &str,
        view: &AccountDirectory,
        msg: &Received,
    ) -> Result<(), String> {
        let channel = Channel {
            owner,
            directory: view,
            keys: &self.keys,
            local: &self.relay,
            now: now(),
            accepts_tasks: self.task_sync,
        };
        let frame = channel.receipt(msg, |r, b, e| links.sign_account_mail(r, b, e))?;
        if let Some(peer) = view.devices.iter().find(|d| d.id == msg.from) {
            sync.send_receipt(&peer.host_id, &msg.id, &frame);
        }
        Ok(())
    }

    pub fn deliver(
        &mut self,
        sync: &AccountSync,
        links: &Links,
        owner: &str,
        view: &AccountDirectory,
        item: &DispatchItem,
    ) -> Result<(), String> {
        let at = now();
        if !view.ready
            || view.sync_paused
            || self.expires <= at
            || self.device_uuid.as_ref() != Some(&view.local_device_id)
            || !self.keys.contains_key(&item.peer)
            || u64::from(item.expires) <= at
        {
            return Ok(());
        }
        let channel = Channel {
            owner,
            directory: view,
            keys: &self.keys,
            local: &self.relay,
            now: at,
            accepts_tasks: self.task_sync,
        };
        let packet = |presence: &mut Presence| {
            let delivery = Delivery {
                peer: &item.peer,
                id: &item.id,
                kind: &item.kind,
                body: &item.body,
                expires: u64::from(item.expires).min(at.saturating_add(300)),
            };
            if onagents_storage::account_message(&item.kind) {
                channel.outgoing(presence, delivery, |r, b, e| {
                    links.sign_account_mail(r, b, e)
                })
            } else {
                channel.outgoing_task(presence, delivery, |r, b, e| {
                    links.sign_account_mail(r, b, e)
                })
            }
        };
        if let Some(peer) = view.devices.iter().find(|d| d.id == item.peer) {
            if let Some(frame) = packet(&mut self.presence)? {
                sync.send_mail(&peer.host_id, &frame);
            }
        }
        Ok(())
    }
}
