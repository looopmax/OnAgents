//! The account directory authenticates peers. Supabase Realtime forwards
//! ciphertext to currently connected devices. There is no HTTP send fallback.
#[cfg(target_os = "macos")]
mod nearby;
use onagents_core::wire::AccountDirectory;
use onagents_network::{
    account::SessionFile,
    envelope::RelayKeyPair,
    links::Links,
    live::{Channel, Delivery, Input, Presence, Received},
    realtime::Realtime,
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
    socket: Option<Realtime>,
    keys: BTreeMap<String, String>,
    presence: Presence,
    #[cfg(target_os = "macos")]
    nearby: nearby::Local,
    reconnect: Instant,
    backoff: u64,
    expires: u64,
    pub device_uuid: Option<String>,
    task_sync: bool,
    pub last_error: String,
    pub session_pushes: u64,
    pub session_events_pulled: u64,
    pub relay_sent: u64,
    pub relay_received: u64,
}

impl BridgeSyncRunner {
    pub fn open(dir: &Path) -> Result<Self, String> {
        Ok(Self {
            relay: RelayKeyPair::load_or_create(&dir.join("relay-key.json"))?,
            socket: None,
            keys: BTreeMap::new(),
            presence: Presence::default(),
            #[cfg(target_os = "macos")]
            nearby: nearby::Local::default(),
            reconnect: Instant::now(),
            backoff: 1,
            expires: 0,
            device_uuid: None,
            task_sync: false,
            last_error: String::new(),
            session_pushes: 0,
            session_events_pulled: 0,
            relay_sent: 0,
            relay_received: 0,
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
        #[cfg(target_os = "macos")]
        {
            self.nearby = nearby::Local::default();
        }
        self.socket = None;
        self.presence = Presence::default();
        self.reconnect = Instant::now();
        self.backoff = 1;
    }

    pub fn reset_account(&mut self) {
        self.reconnect();
        self.keys.clear();
        self.device_uuid = None;
        self.task_sync = false;
        self.last_error.clear();
        self.session_pushes = 0;
        self.session_events_pulled = 0;
        self.relay_sent = 0;
        self.relay_received = 0;
    }

    pub fn connected(&self) -> bool {
        #[cfg(target_os = "macos")]
        if self.nearby.active() {
            return true;
        }
        self.socket.as_ref().is_some_and(Realtime::connected)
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
            return;
        }
        if self.device_uuid.as_ref() != Some(&view.local_device_id) {
            self.reconnect();
            self.device_uuid = Some(view.local_device_id);
        }
        if self.keys != keys {
            #[cfg(target_os = "macos")]
            {
                self.nearby = nearby::Local::default();
            }
            self.presence = Presence::default();
        }
        self.keys = keys;
        let at = Instant::now();
        if self
            .socket
            .as_ref()
            .is_some_and(|s| s.closed() || self.expires <= now())
        {
            self.socket = None;
            self.presence = Presence::default();
            self.reconnect = at + Duration::from_secs(self.backoff);
            self.backoff = (self.backoff * 2).min(20);
        }
        if self.connected() {
            self.backoff = 1;
        }
        if self.socket.is_some() || at < self.reconnect {
            return;
        }
        self.reconnect = at + Duration::from_secs(2);
        let Ok(session) = SessionFile::load(path) else {
            return;
        };
        self.expires = u64::try_from(session.expires_at).unwrap_or_default();
        if session.user_id != key.1 || session.supabase_url != key.0 || self.expires <= now() {
            return;
        }
        self.socket = Realtime::open(&session);
    }

    pub fn drain(&mut self, links: &Links, owner: &str, view: &AccountDirectory) -> Vec<Input> {
        let channel = Channel {
            owner,
            directory: view,
            keys: &self.keys,
            local: &self.relay,
            now: now(),
            accepts_tasks: self.task_sync,
        };
        #[cfg(target_os = "macos")]
        let mut received = self.nearby.drain(&channel, links);
        #[cfg(not(target_os = "macos"))]
        let mut received = vec![];
        let Some(socket) = self.socket.as_mut().filter(|s| s.connected()) else {
            return received;
        };

        for _ in 0..8 {
            let Some(bytes) = socket.receive() else { break };
            let Some(input) = channel.incoming(&mut self.presence, &bytes, |r, b, e| {
                links.sign_account_mail(r, b, e)
            }) else {
                continue;
            };
            match input {
                Input::ProbeReply(frame) => {
                    socket.send(frame);
                }
                other => received.push(other),
            }
        }
        received
    }

    pub fn receipt(
        &mut self,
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
        #[cfg(target_os = "macos")]
        if self.nearby.send(&channel, &msg.from, &frame) {
            self.relay_received += 1;
            return Ok(());
        }
        if self
            .socket
            .as_ref()
            .filter(|s| s.connected())
            .is_some_and(|s| s.send(frame))
        {
            self.relay_received += 1
        }
        Ok(())
    }

    pub fn deliver(
        &mut self,
        links: &Links,
        owner: &str,
        view: &AccountDirectory,
        item: &DispatchItem,
    ) -> Result<(), String> {
        let at = now();
        if !self.keys.contains_key(&item.peer) || u64::from(item.expires) <= at {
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
        let delivery = Delivery {
            peer: &item.peer,
            id: &item.id,
            kind: &item.kind,
            body: &item.body,
            expires: u64::from(item.expires).min(at.saturating_add(300)),
        };
        #[cfg(target_os = "macos")]
        if onagents_storage::account_message(&item.kind) {
            if let Some(route) = self.nearby.contact(&channel, &item.peer) {
                let packet = channel
                    .outgoing(route, delivery, |r, b, e| links.sign_account_mail(r, b, e))?;
                if let Some(bytes) = packet {
                    self.nearby.send(&channel, &item.peer, &bytes);
                }
                return Ok(());
            }
        }
        let Some(socket) = self.socket.as_ref().filter(|s| s.connected()) else {
            return Ok(());
        };
        let packet = if onagents_storage::account_message(&item.kind) {
            channel.outgoing(&mut self.presence, delivery, |r, b, e| {
                links.sign_account_mail(r, b, e)
            })?
        } else {
            channel.outgoing_task(&mut self.presence, delivery, |r, b, e| {
                links.sign_account_mail(r, b, e)
            })?
        };
        if let Some(bytes) = packet {
            socket.send(bytes);
        }
        Ok(())
    }
}
