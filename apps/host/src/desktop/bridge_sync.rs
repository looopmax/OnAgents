//! Quota-frugal session sync and E2E relay envelope transport.
//!
//! All polling and pulls use PostgREST GET/PATCH directly (RLS-scoped, unmetered
//! API requests on Supabase Free). Edge Function calls are reserved for writes:
//! `session.push` (only when local dirty rows exist, backed off on failure) and
//! `relay.push` (only when the caller actually sends an envelope). No server
//! long-polling is used, avoiding function wall-clock quota consumption.

use base64::Engine;
use onagents_network::envelope::{seal_for, EnvelopeReplayGuard, RelayKeyPair, MAX_PLAINTEXT};
use onagents_network::sync::AccountSync;
use onagents_storage::{PulledSession, PulledSessionEvent, SessionPushBatch};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};
use tokio::sync::oneshot;

const FN_PATH: &str = "/functions/v1/coordinator";
const MAX_PENDING: usize = 8;
const TIMEOUT_SECS: u64 = 20;

const SESSION_PUSH_CHECK_SECS: u64 = 1;
const SESSION_PUSH_BACKOFF_SECS: u64 = 30;
const SESSION_PULL_SECS: u64 = 15;
const RELAY_PULL_IDLE_SECS: u64 = 20;
const RELAY_PULL_ACTIVE_SECS: u64 = 4;
const RELAY_BURST_WINDOW_SECS: u64 = 60;
const PEER_DEVICES_SECS: u64 = 30;
const AGENTS_PULL_SECS: u64 = 30;
const PUSH_CHUNK_MAX_EVENTS: usize = 1000;
const PUSH_CHUNK_MAX_SESSIONS: usize = 50;
const SESSION_PULL_BURST_SECS: u64 = 3;

const B64: base64::engine::general_purpose::GeneralPurpose =
    base64::engine::general_purpose::STANDARD;

pub trait SessionStorePort {
    fn pending_push(
        &self,
        origin_device_id: &str,
        max_sessions: usize,
    ) -> Result<SessionPushBatch, String>;
    fn ack_push(&self, batch: &SessionPushBatch) -> Result<usize, String>;
    fn pull_cursor(&self) -> Result<i64, String>;
    fn apply_pull(
        &self,
        sessions: &[PulledSession],
        events: &[PulledSessionEvent],
        next_cursor: i64,
    ) -> Result<usize, String>;
}

impl SessionStorePort for onagents_storage::Sqlite {
    fn pending_push(
        &self,
        origin_device_id: &str,
        max_sessions: usize,
    ) -> Result<SessionPushBatch, String> {
        self.pending_session_push(origin_device_id, max_sessions)
    }
    fn ack_push(&self, batch: &SessionPushBatch) -> Result<usize, String> {
        self.ack_session_push(batch)
    }
    fn pull_cursor(&self) -> Result<i64, String> {
        self.session_pull_cursor()
    }
    fn apply_pull(
        &self,
        sessions: &[PulledSession],
        events: &[PulledSessionEvent],
        next_cursor: i64,
    ) -> Result<usize, String> {
        self.apply_session_pull(sessions, events, next_cursor)
    }
}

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

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RelayMessage {
    pub id: i64,
    pub from_device_id: String,
    pub envelope_id: String,
    pub kind: String,
    pub payload: Vec<u8>,
    pub created_at: i64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum BTag {
    FindDevice,
    UploadRelayKey,
    ListPeerDevices,
    ListAgents,
    InsertAgent(String),
    SessionPush,
    PullSessionEvents,
    PullSessionMeta,
    PullRelay,
    RelayPush(String),
}

struct PendingCall {
    tag: BTag,
    started: Instant,
    rx: oneshot::Receiver<Result<Value, String>>,
}

struct ActivePush {
    full_batch: SessionPushBatch,
    remaining: VecDeque<Value>,
}

pub struct BridgeSyncRunner {
    relay_key: Option<RelayKeyPair>,
    cursor_path: PathBuf,
    relay_cursor: i64,
    cursor_dirty: bool,
    acknowledged: VecDeque<String>,
    pub(crate) device_uuid: Option<String>,
    relay_key_uploaded: bool,
    was_online: bool,
    pending: Vec<PendingCall>,
    queued_out: VecDeque<(OutReq, Option<SessionPushBatch>)>,
    task_sync_enabled: bool,
    next_session_check: Instant,
    next_session_pull: Instant,
    next_relay_pull: Instant,
    next_peer_devices: Instant,
    next_agents_pull: Instant,
    cloud_agent_keys: BTreeSet<String>,
    agents_synced_once: bool,
    desired_agents: BTreeMap<String, String>,
    active_push: Option<ActivePush>,
    last_relay_activity: Option<Instant>,
    replay_guard: EnvelopeReplayGuard,
    inbox: VecDeque<RelayMessage>,
    peer_pubkeys: BTreeMap<String, String>,
    pub session_pushes: u64,
    pub session_events_pulled: u64,
    pub relay_sent: u64,
    pub relay_received: u64,
    pub(crate) last_error: String,
}

struct OutReq {
    method: &'static str,
    path: String,
    body: Option<Value>,
    tag: BTag,
}

impl BridgeSyncRunner {
    pub fn open(dir: &Path) -> Result<Self, String> {
        let key_path = dir.join("relay-key.json");
        let relay_key = RelayKeyPair::load_or_create(&key_path).ok();
        let cursor_path = dir.join("relay-cursor.json");
        let mut relay_cursor = 0i64;
        if let Ok(raw) = fs::read(&cursor_path) {
            if let Ok(v) = serde_json::from_slice::<Value>(&raw) {
                relay_cursor = v.get("cursor").and_then(|x| x.as_i64()).unwrap_or(0).max(0);
            }
        }
        let now = Instant::now();
        Ok(Self {
            relay_key,
            cursor_path,
            relay_cursor,
            cursor_dirty: false,
            acknowledged: VecDeque::new(),
            device_uuid: None,
            relay_key_uploaded: false,
            was_online: false,
            pending: Vec::new(),
            queued_out: VecDeque::new(),
            task_sync_enabled: false,
            next_session_check: now,
            next_session_pull: now,
            next_relay_pull: now,
            next_peer_devices: now,
            next_agents_pull: now,
            cloud_agent_keys: BTreeSet::new(),
            agents_synced_once: false,
            desired_agents: BTreeMap::new(),
            active_push: None,
            last_relay_activity: None,
            replay_guard: EnvelopeReplayGuard::default(),
            inbox: VecDeque::new(),
            peer_pubkeys: BTreeMap::new(),
            session_pushes: 0,
            session_events_pulled: 0,
            relay_sent: 0,
            relay_received: 0,
            last_error: String::new(),
        })
    }

    pub fn relay_public_key_b64(&self) -> Option<String> {
        self.relay_key.as_ref().map(|k| k.public_key_b64())
    }

    #[allow(dead_code)]
    pub fn inbox(&self) -> Vec<RelayMessage> {
        self.inbox.iter().cloned().collect()
    }

    pub fn task_sync_enabled(&self) -> bool {
        self.task_sync_enabled
    }

    pub fn set_task_sync(&mut self, enabled: bool) {
        if self.task_sync_enabled == enabled {
            return;
        }
        self.task_sync_enabled = enabled;
        if enabled {
            self.next_session_check = Instant::now();
            self.next_session_pull = Instant::now();
        } else {
            // A request already sent may still be committed remotely.
            // Retire its reply, subsequent chunks and any queued reads.
            let session = |tag: &BTag| {
                matches!(
                    tag,
                    BTag::SessionPush | BTag::PullSessionEvents | BTag::PullSessionMeta
                )
            };
            self.pending.retain(|p| !session(&p.tag));
            self.queued_out.retain(|(r, _)| !session(&r.tag));
            self.active_push = None;
        }
    }

    pub fn reset_account(&mut self) {
        self.task_sync_enabled = false;
        self.pending.clear();
        self.queued_out.clear();
        self.device_uuid = None;
        self.relay_key_uploaded = false;
        self.was_online = false;
        self.peer_pubkeys.clear();
        self.cloud_agent_keys.clear();
        self.agents_synced_once = false;
        self.desired_agents.clear();
        self.active_push = None;
        self.inbox.clear();
        self.acknowledged.clear();
        self.replay_guard = EnvelopeReplayGuard::default();
        self.relay_cursor = 0;
        self.cursor_dirty = false;
        self.last_relay_activity = None;
        self.last_error.clear();
        self.session_pushes = 0;
        self.session_events_pulled = 0;
        self.relay_sent = 0;
        self.relay_received = 0;
        self.next_agents_pull = Instant::now();
        self.request_immediate_sync();
    }

    pub fn bind_scope(&mut self, scope: &str) {
        self.cursor_path
            .set_file_name(format!("relay-cursor-{scope}.json"));
        self.relay_cursor = fs::read(&self.cursor_path)
            .ok()
            .and_then(|bytes| serde_json::from_slice::<Value>(&bytes).ok())
            .and_then(|row| row["cursor"].as_i64())
            .unwrap_or(0)
            .max(0);
    }

    pub fn peer_pubkey_snapshot(&self) -> BTreeMap<String, String> {
        self.peer_pubkeys.clone()
    }

    pub fn request_peer_keys(&mut self) {
        self.next_peer_devices = Instant::now();
    }

    pub fn has_account_messages(&self) -> bool {
        self.inbox
            .iter()
            .any(|m| onagents_storage::account_message(&m.kind))
    }

    pub fn retry_inbox(&mut self, messages: impl Iterator<Item = RelayMessage>) {
        self.inbox.extend(messages);
    }

    // A crash before the consumer commits must re-fetch the batch. Chat
    // requests are deduplicated in the same transaction as their effects.
    pub fn commit_inbox(&mut self) {
        if self.cursor_dirty && self.inbox.is_empty() {
            self.save_cursor();
            self.cursor_dirty = false;
        }
    }

    pub fn take_inbox(&mut self) -> Vec<RelayMessage> {
        self.inbox.drain(..).collect()
    }

    pub fn ensure_agent_registered(&mut self, agent_key: &str, display_name: &str) {
        if !valid_agent_key(agent_key) || display_name.trim().is_empty() {
            return;
        }
        let name: String = display_name.trim().chars().take(80).collect();
        self.desired_agents
            .entry(agent_key.to_owned())
            .or_insert(name);
    }

    pub fn ensure_default_agent(&mut self) {
        self.desired_agents
            .entry("default_exec".to_owned())
            .or_insert_with(|| "默认执行 Agent".to_owned());
    }

    pub fn request_immediate_sync(&mut self) {
        self.next_session_check = Instant::now();
        self.next_session_pull = Instant::now();
        self.next_relay_pull = Instant::now();
        self.next_peer_devices = Instant::now();
    }

    #[allow(dead_code)]
    pub fn queue_relay_send(
        &mut self,
        to_device_id: &str,
        kind: &str,
        payload: &[u8],
    ) -> Result<String, String> {
        let id = new_envelope_id();
        self.queue_envelope(to_device_id, kind, payload, &id, 60)?;
        Ok(id)
    }

    pub fn take_acknowledged(&mut self) -> Vec<String> {
        self.acknowledged.drain(..).collect()
    }

    pub fn queue_delivery(
        &mut self,
        item: &onagents_storage::DispatchItem,
        signed: &[u8],
    ) -> Result<(), String> {
        // The relay should retain a short-lived control message for no
        // longer than necessary. The signed expiry remains authoritative.
        let ttl = (i64::from(item.expires) - now_secs()).clamp(5, 300) as u32;
        self.queue_envelope(&item.peer, &item.kind, signed, &item.id, ttl)
    }

    fn queue_envelope(
        &mut self,
        to_device_id: &str,
        kind: &str,
        payload: &[u8],
        id: &str,
        ttl: u32,
    ) -> Result<(), String> {
        let tag = BTag::RelayPush(id.into());
        if self.in_flight(&tag) || self.queued_out.iter().any(|(r, _)| r.tag == tag) {
            return Ok(());
        }
        if self.queued_out.len() >= 100 {
            return Err("待投递消息较多，请稍后再试。".into());
        }
        let from_device = self
            .device_uuid
            .clone()
            .ok_or("本机云端设备尚未就绪。".to_string())?;
        if !valid_kind(kind) {
            return Err("信封 kind 格式无效（1-32 位小写字母/数字/._-）。".into());
        }
        if payload.len() > MAX_PLAINTEXT {
            return Err("信封内容过大。".into());
        }
        let pub_b64 = if to_device_id == from_device {
            self.relay_public_key_b64()
                .ok_or("本机中继密钥未加载。".to_string())?
        } else {
            self.peer_pubkeys
                .get(to_device_id)
                .cloned()
                .ok_or("尚未获取收件设备的加密公钥，请等待几秒设备同步后重试。".to_string())?
        };
        let sealed = seal_for(&pub_b64, payload)?;
        let envelope_id = id.to_owned();
        let body = json!({
            "action": "relay.push",
            "from_device_id": from_device,
            "to_device_id": to_device_id,
            "envelope_id": envelope_id,
            "kind": kind,
            "payload_b64": B64.encode(sealed),
            "ttl_secs": ttl,
        });
        self.queued_out.push_back((
            OutReq {
                method: "POST",
                path: FN_PATH.to_owned(),
                body: Some(body),
                tag: BTag::RelayPush(envelope_id.clone()),
            },
            None,
        ));
        self.last_relay_activity = Some(Instant::now());
        self.next_relay_pull = Instant::now();
        Ok(())
    }

    pub fn tick<S: SessionStorePort>(
        &mut self,
        now: Instant,
        store: &S,
        transport: Option<&dyn BridgeTransport>,
        local_cert: &str,
        account_active: bool,
    ) {
        self.drain(now, store, transport);

        if !account_active || transport.is_none() {
            self.pending.clear();
            self.queued_out.clear();
            self.device_uuid = None;
            self.relay_key_uploaded = false;
            self.was_online = false;
            self.active_push = None;
            self.agents_synced_once = false;
            return;
        }
        if !self.was_online {
            self.was_online = true;
            self.request_immediate_sync();
        }

        while !self.queued_out.is_empty() {
            if self.pending.len() >= MAX_PENDING {
                break;
            }
            let Some((req, _)) = self.queued_out.pop_front() else {
                break;
            };
            self.dispatch(transport, req, now);
        }

        if self.device_uuid.is_none() && local_cert.len() == 64 {
            self.push_if_due(
                BTag::FindDevice,
                OutReq {
                    method: "GET",
                    path: format!("/rest/v1/devices?cert_sha256=eq.{local_cert}&revoked_at=is.null&select=id&limit=1"),
                    body: None,
                    tag: BTag::FindDevice,
                },
                now,
                transport,
            );
        }

        let Some(device_uuid) = self.device_uuid.clone() else {
            return;
        };

        if !self.relay_key_uploaded {
            if let Some(pub_b64) = self.relay_public_key_b64() {
                self.push_if_due(
                    BTag::UploadRelayKey,
                    OutReq {
                        method: "PATCH",
                        path: format!("/rest/v1/devices?id=eq.{device_uuid}"),
                        body: Some(json!({ "relay_pubkey": pub_b64 })),
                        tag: BTag::UploadRelayKey,
                    },
                    now,
                    transport,
                );
            }
        }

        if now >= self.next_peer_devices {
            self.next_peer_devices = now + Duration::from_secs(PEER_DEVICES_SECS);
            self.push_if_due(
                BTag::ListPeerDevices,
                OutReq {
                    method: "GET",
                    path: "/rest/v1/devices?revoked_at=is.null&select=id,relay_pubkey&limit=500"
                        .to_owned(),
                    body: None,
                    tag: BTag::ListPeerDevices,
                },
                now,
                transport,
            );
        }

        self.ensure_default_agent();

        if now >= self.next_agents_pull {
            self.next_agents_pull = now + Duration::from_secs(AGENTS_PULL_SECS);
            self.push_if_due(
                BTag::ListAgents,
                OutReq {
                    method: "GET",
                    path: format!(
                        "/rest/v1/agents?device_id=eq.{device_uuid}&select=agent_key&limit=500"
                    ),
                    body: None,
                    tag: BTag::ListAgents,
                },
                now,
                transport,
            );
        }
        if self.agents_synced_once {
            for (key, name) in self.desired_agents.clone() {
                if !self.cloud_agent_keys.contains(&key) {
                    self.push_if_due(
                        BTag::InsertAgent(key.clone()),
                        OutReq {
                            method: "POST",
                            path: "/rest/v1/agents".to_owned(),
                            body: Some(json!({
                                "device_id": device_uuid,
                                "agent_key": key,
                                "name": name,
                                "workspace_id": "default",
                            })),
                            tag: BTag::InsertAgent(key),
                        },
                        now,
                        transport,
                    );
                }
            }
        }

        // Local dirty check runs every second on local SQLite (zero network when clean).
        if self.task_sync_enabled && now >= self.next_session_check {
            self.next_session_check = now + Duration::from_secs(SESSION_PUSH_CHECK_SECS);
            if self.active_push.is_none() && !self.in_flight(&BTag::SessionPush) {
                if let Ok(batch) = store.pending_push(&device_uuid, 10) {
                    let mut bodies: VecDeque<Value> =
                        build_push_bodies(&device_uuid, &batch).into();
                    if let Some(first_body) = bodies.pop_front() {
                        self.active_push = Some(ActivePush {
                            full_batch: batch,
                            remaining: bodies,
                        });
                        self.dispatch(
                            transport,
                            OutReq {
                                method: "POST",
                                path: FN_PATH.to_owned(),
                                body: Some(first_body),
                                tag: BTag::SessionPush,
                            },
                            now,
                        );
                    }
                }
            }
        }

        if self.task_sync_enabled && now >= self.next_session_pull {
            let session_interval = if self.last_relay_activity.is_some_and(|t| {
                now.duration_since(t) < Duration::from_secs(RELAY_BURST_WINDOW_SECS)
            }) {
                SESSION_PULL_BURST_SECS
            } else {
                SESSION_PULL_SECS
            };
            self.next_session_pull = now + Duration::from_secs(session_interval);
            if let Ok(cursor) = store.pull_cursor() {
                self.push_if_due(
                    BTag::PullSessionEvents,
                    OutReq {
                        method: "GET",
                        path: format!(
                            "/rest/v1/agent_session_events?origin_device_id=neq.{device_uuid}&id=gt.{cursor}&order=id.asc&limit=200&select=id,origin_device_id,session_uid,seq,task_id,revision,kind,step,created,attempt,draft,task_data"
                        ),
                        body: None,
                        tag: BTag::PullSessionEvents,
                    },
                    now,                    transport,                    );
            }
            self.push_if_due(
                BTag::PullSessionMeta,
                OutReq {
                    method: "GET",
                    path: format!(
                        "/rest/v1/agent_sessions?origin_device_id=neq.{device_uuid}&order=updated_at.desc&limit=200&select=session_uid,origin_device_id,latest_task,accepted,compacted,sequence,updated_at"
                    ),
                    body: None,
                    tag: BTag::PullSessionMeta,
                },
                now,                transport,                );
        }

        if now >= self.next_relay_pull && !self.cursor_dirty {
            let active_burst = self.last_relay_activity.is_some_and(|t| {
                now.duration_since(t) < Duration::from_secs(RELAY_BURST_WINDOW_SECS)
            });
            let interval = if active_burst || self.peer_pubkeys.len() > 1 {
                RELAY_PULL_ACTIVE_SECS
            } else {
                RELAY_PULL_IDLE_SECS
            };
            self.next_relay_pull = now + Duration::from_secs(interval);
            let now_unix = now_secs();
            self.push_if_due(
                BTag::PullRelay,
                OutReq {
                    method: "GET",
                    path: format!(
                        "/rest/v1/relay_envelopes?to_device_id=eq.{device_uuid}&id=gt.{}&expires_at=gt.{now_unix}&order=id.asc&limit=50&select=id,from_device_id,envelope_id,kind,payload_b64,created_at",
                        self.relay_cursor
                    ),
                    body: None,
                    tag: BTag::PullRelay,
                },
                now,                transport,                );
        }
    }

    fn in_flight(&self, tag: &BTag) -> bool {
        self.pending.iter().any(|p| &p.tag == tag)
    }

    fn push_if_due(
        &mut self,
        tag: BTag,
        req: OutReq,
        now: Instant,
        transport: Option<&dyn BridgeTransport>,
    ) {
        if self.in_flight(&tag) || self.pending.len() >= MAX_PENDING {
            return;
        }
        self.dispatch(transport, req, now);
    }

    fn dispatch(&mut self, transport: Option<&dyn BridgeTransport>, req: OutReq, now: Instant) {
        let Some(t) = transport else { return };
        if let Some(rx) = t.send(req.method, &req.path, req.body) {
            self.pending.push(PendingCall {
                tag: req.tag,
                started: now,
                rx,
            });
        }
    }

    fn drain<S: SessionStorePort>(
        &mut self,
        now: Instant,
        store: &S,
        transport: Option<&dyn BridgeTransport>,
    ) {
        let mut ready = Vec::new();
        let mut failed = Vec::new();
        let mut keep = Vec::new();
        for mut p in std::mem::take(&mut self.pending) {
            if now.duration_since(p.started) > Duration::from_secs(TIMEOUT_SECS) {
                failed.push((p.tag, "请求超时".to_string()));
                continue;
            }
            match p.rx.try_recv() {
                Ok(Ok(v)) => {
                    let status = v.get("http_status").and_then(|x| x.as_u64()).unwrap_or(0) as u16;
                    let data = v.get("data").cloned().unwrap_or(Value::Null);
                    ready.push((p.tag, status, data));
                }
                Ok(Err(err)) => failed.push((p.tag, err)),
                Err(oneshot::error::TryRecvError::Closed) => {
                    failed.push((p.tag, "连接已关闭".to_string()));
                }
                Err(oneshot::error::TryRecvError::Empty) => keep.push(p),
            }
        }
        // Restore unfinished pending BEFORE handle_response can dispatch follow-up chunks.
        self.pending = keep;
        for (tag, err) in failed {
            self.record_failure(&tag, err, now);
        }
        for (tag, status, data) in ready {
            self.handle_response(&tag, status, data, store, transport, now);
        }
    }

    fn record_failure(&mut self, tag: &BTag, err: String, now: Instant) {
        if *tag == BTag::SessionPush {
            self.active_push = None;
            self.next_session_check = now + Duration::from_secs(SESSION_PUSH_BACKOFF_SECS);
        }
        self.last_error = err;
    }

    fn handle_response<S: SessionStorePort>(
        &mut self,
        tag: &BTag,
        status: u16,
        data: Value,
        store: &S,
        transport: Option<&dyn BridgeTransport>,
        now: Instant,
    ) {
        match tag {
            BTag::FindDevice => {
                if status == 200 {
                    if let Some(id) = data
                        .as_array()
                        .and_then(|a| a.first())
                        .and_then(|r| r.get("id"))
                        .and_then(|x| x.as_str())
                    {
                        self.device_uuid = Some(id.to_owned());
                    }
                }
            }
            BTag::UploadRelayKey => {
                if (200..300).contains(&status) {
                    self.relay_key_uploaded = true;
                }
            }
            BTag::ListPeerDevices => {
                if status == 200 {
                    if let Some(arr) = data.as_array() {
                        self.peer_pubkeys.clear();
                        for row in arr {
                            if let (Some(id), Some(key)) = (
                                row.get("id").and_then(|x| x.as_str()),
                                row.get("relay_pubkey").and_then(|x| x.as_str()),
                            ) {
                                if !key.is_empty() {
                                    self.peer_pubkeys.insert(id.to_owned(), key.to_owned());
                                }
                            }
                        }
                    }
                }
            }
            BTag::ListAgents => {
                if status == 200 {
                    self.agents_synced_once = true;
                    if let Some(arr) = data.as_array() {
                        for row in arr {
                            if let Some(key) = row.get("agent_key").and_then(|x| x.as_str()) {
                                self.cloud_agent_keys.insert(key.to_owned());
                            }
                        }
                    }
                }
            }
            BTag::InsertAgent(key) => {
                if (200..300).contains(&status) || status == 409 {
                    self.cloud_agent_keys.insert(key.clone());
                } else {
                    self.last_error = format!("agents insert HTTP {status}");
                }
            }
            BTag::SessionPush => {
                if status == 200 {
                    if let Some(mut active) = self.active_push.take() {
                        if let Some(next_body) = active.remaining.pop_front() {
                            if self.pending.len() < MAX_PENDING {
                                self.dispatch(
                                    transport,
                                    OutReq {
                                        method: "POST",
                                        path: FN_PATH.to_owned(),
                                        body: Some(next_body),
                                        tag: BTag::SessionPush,
                                    },
                                    now,
                                );
                            }
                            self.active_push = Some(active);
                        } else if store.ack_push(&active.full_batch).is_ok() {
                            self.session_pushes += 1;
                            self.last_error.clear();
                            self.next_session_check = now;
                        }
                    }
                } else {
                    self.active_push = None;
                    self.next_session_check = now + Duration::from_secs(SESSION_PUSH_BACKOFF_SECS);
                    self.last_error = format!("session.push HTTP {status}");
                }
            }
            BTag::PullSessionEvents => {
                if status == 200 {
                    if let Ok(events) = serde_json::from_value::<Vec<PulledSessionEvent>>(data) {
                        if !events.is_empty() {
                            if let Ok(cursor) = store.pull_cursor() {
                                let max_id = events.iter().map(|e| e.id).max().unwrap_or(cursor);
                                if let Ok(inserted) =
                                    store.apply_pull(&[], &events, max_id.max(cursor))
                                {
                                    self.session_events_pulled += inserted as u64;
                                }
                            }
                        }
                    }
                }
            }
            BTag::PullSessionMeta => {
                if status == 200 {
                    if let Ok(sessions) = serde_json::from_value::<Vec<PulledSession>>(data) {
                        if !sessions.is_empty() {
                            let cursor = store.pull_cursor().unwrap_or(0);
                            let _ = store.apply_pull(&sessions, &[], cursor);
                        }
                    }
                }
            }
            BTag::PullRelay => {
                if status == 200 {
                    if let Some(arr) = data.as_array() {
                        let mut max_id = self.relay_cursor;
                        for row in arr {
                            let id = row.get("id").and_then(|x| x.as_i64()).unwrap_or(0);
                            max_id = max_id.max(id);
                            let from_device = row
                                .get("from_device_id")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned();
                            let envelope_id = row
                                .get("envelope_id")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned();
                            let kind = row
                                .get("kind")
                                .and_then(|x| x.as_str())
                                .unwrap_or("")
                                .to_owned();
                            let payload_b64 = row
                                .get("payload_b64")
                                .and_then(|x| x.as_str())
                                .unwrap_or("");
                            let created_at =
                                row.get("created_at").and_then(|x| x.as_i64()).unwrap_or(0);
                            if let Some(key) = &self.relay_key {
                                if let Ok(raw) = B64.decode(payload_b64) {
                                    if let Ok(plain) = key.open(&raw) {
                                        if self.replay_guard.accept(&from_device, &envelope_id) {
                                            self.inbox.push_back(RelayMessage {
                                                id,
                                                from_device_id: from_device,
                                                envelope_id,
                                                kind,
                                                payload: plain,
                                                created_at,
                                            });
                                            while self.inbox.len() > 200 {
                                                self.inbox.pop_front();
                                            }
                                            self.relay_received += 1;
                                            self.last_relay_activity = Some(now);
                                        }
                                    }
                                }
                            }
                        }
                        if max_id > self.relay_cursor {
                            self.relay_cursor = max_id;
                            self.cursor_dirty = self.has_account_messages();
                            if !self.cursor_dirty {
                                self.save_cursor();
                            }
                        }
                    }
                }
            }
            BTag::RelayPush(id) => {
                if status == 200 || status == 201 {
                    self.acknowledged.push_back(id.clone());
                    if self.acknowledged.len() > 256 {
                        self.acknowledged.pop_front();
                    }
                    self.relay_sent += 1;
                    self.last_error.clear();
                } else {
                    self.last_error = format!("relay.push HTTP {status}");
                }
            }
        }
    }

    fn save_cursor(&self) {
        let tmp = self
            .cursor_path
            .with_extension(format!("tmp-{}", std::process::id()));
        let body = serde_json::to_vec(&json!({ "cursor": self.relay_cursor })).unwrap_or_default();
        if fs::write(&tmp, body).is_ok() {
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                let _ = fs::set_permissions(&tmp, fs::Permissions::from_mode(0o600));
            }
            let _ = fs::rename(&tmp, &self.cursor_path);
        }
    }
}

fn valid_kind(kind: &str) -> bool {
    !kind.is_empty()
        && kind.len() <= 32
        && kind.bytes().all(|b| {
            b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'_' | b'.' | b'-')
        })
}

fn valid_agent_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= 64
        && key
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}

fn build_push_bodies(device_uuid: &str, batch: &SessionPushBatch) -> Vec<Value> {
    let mut events_by_session: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    for ev in &batch.events {
        if let Ok(v) = serde_json::to_value(ev) {
            events_by_session
                .entry(ev.session_uid.clone())
                .or_default()
                .push(v);
        }
    }
    let mut out: Vec<(Vec<Value>, Vec<Value>)> = Vec::new();
    for session in &batch.sessions {
        let Ok(sv) = serde_json::to_value(session) else {
            continue;
        };
        let evs = events_by_session
            .remove(&session.session_uid)
            .unwrap_or_default();
        if evs.len() > PUSH_CHUNK_MAX_EVENTS {
            for slice in evs.chunks(PUSH_CHUNK_MAX_EVENTS) {
                out.push((vec![sv.clone()], slice.to_vec()));
            }
            continue;
        }
        let fits = out.last().is_some_and(|(ss, es)| {
            ss.len() < PUSH_CHUNK_MAX_SESSIONS && es.len() + evs.len() <= PUSH_CHUNK_MAX_EVENTS
        });
        if !fits {
            out.push((Vec::new(), Vec::new()));
        }
        let last = out.last_mut().unwrap();
        last.0.push(sv);
        last.1.extend(evs);
    }
    for remaining in events_by_session.into_values() {
        for slice in remaining.chunks(PUSH_CHUNK_MAX_EVENTS) {
            out.push((Vec::new(), slice.to_vec()));
        }
    }
    out.into_iter()
        .map(|(sessions, events)| {
            json!({
                "action": "session.push",
                "device_id": device_uuid,
                "sessions": sessions,
                "events": events,
            })
        })
        .collect()
}

fn now_secs() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs() as i64
}

fn new_envelope_id() -> String {
    static SEQ: AtomicU64 = AtomicU64::new(1);
    let seq = SEQ.fetch_add(1, Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    {
        let h = format!("{:x}", Sha256::digest(format!("{nanos}-{seq}").as_bytes()));
        format!("e-{}", &h[..32])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_network::envelope::seal_for;
    use onagents_storage::SessionSummaryForPush;
    use std::cell::RefCell;

    struct FakeStore {
        batch: SessionPushBatch,
        cursor: i64,
        applied_events: RefCell<Vec<PulledSessionEvent>>,
    }

    impl SessionStorePort for FakeStore {
        fn pending_push(&self, _origin: &str, _max: usize) -> Result<SessionPushBatch, String> {
            Ok(self.batch.clone())
        }
        fn ack_push(&self, _batch: &SessionPushBatch) -> Result<usize, String> {
            Ok(self.batch.sessions.len())
        }
        fn pull_cursor(&self) -> Result<i64, String> {
            Ok(self.cursor)
        }
        fn apply_pull(
            &self,
            _sessions: &[PulledSession],
            events: &[PulledSessionEvent],
            _next_cursor: i64,
        ) -> Result<usize, String> {
            let mut added = 0;
            let mut guard = self.applied_events.borrow_mut();
            for e in events {
                if !guard
                    .iter()
                    .any(|old| old.session_uid == e.session_uid && old.seq == e.seq)
                {
                    guard.push(e.clone());
                    added += 1;
                }
            }
            Ok(added)
        }
    }

    fn clean_store() -> FakeStore {
        FakeStore {
            batch: SessionPushBatch::default(),
            cursor: 0,
            applied_events: RefCell::new(Vec::new()),
        }
    }

    struct Sent {
        method: String,
        path: String,
        body: Option<Value>,
        tx: oneshot::Sender<Result<Value, String>>,
    }

    #[derive(Default)]
    struct MockBridge {
        sent: RefCell<Vec<Sent>>,
    }

    impl BridgeTransport for MockBridge {
        fn send(
            &self,
            method: &str,
            path: &str,
            body: Option<Value>,
        ) -> Option<oneshot::Receiver<Result<Value, String>>> {
            let (tx, rx) = oneshot::channel();
            self.sent.borrow_mut().push(Sent {
                method: method.to_owned(),
                path: path.to_owned(),
                body,
                tx,
            });
            Some(rx)
        }
    }

    impl MockBridge {
        fn take_matching(&self, pred: impl Fn(&Sent) -> bool) -> Vec<Sent> {
            let mut all = std::mem::take(&mut *self.sent.borrow_mut());
            let mut matched = Vec::new();
            let mut rest = Vec::new();
            for s in all.drain(..) {
                if pred(&s) {
                    matched.push(s);
                } else {
                    rest.push(s);
                }
            }
            *self.sent.borrow_mut() = rest;
            matched
        }
    }

    fn sample_batch() -> SessionPushBatch {
        let mut b = SessionPushBatch::default();
        b.sessions = vec![SessionSummaryForPush {
            session_uid: "s_test1".into(),
            origin_device_id: "dev-a".into(),
            latest_task: 1,
            accepted: 1,
            compacted: 0,
            sequence: 2,
            memory: None,
            updated_at: 1700000000,
        }];
        b
    }

    fn online_runner(dir: &Path, bridge: &MockBridge) -> BridgeSyncRunner {
        let mut r = BridgeSyncRunner::open(dir).unwrap();
        r.set_task_sync(true);
        r.tick(
            Instant::now(),
            &clean_store(),
            Some(bridge),
            &"a".repeat(64),
            true,
        );
        for s in bridge.take_matching(|s| s.path.contains("cert_sha256=eq.")) {
            let _ =
                s.tx.send(Ok(json!({"http_status": 200, "data": [{"id": "dev-a"}]})));
        }
        r.tick(
            Instant::now(),
            &clean_store(),
            Some(bridge),
            &"a".repeat(64),
            true,
        );
        assert_eq!(r.device_uuid.as_deref(), Some("dev-a"));
        r
    }

    #[test]
    fn polling_uses_only_postgrest_and_empty_outbox_emits_zero_fn_calls() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = online_runner(dir.path(), &bridge);
        bridge.sent.borrow_mut().clear();
        for i in 1..40 {
            r.tick(
                Instant::now() + Duration::from_secs(i * 5),
                &clean_store(),
                Some(&bridge),
                &"a".repeat(64),
                true,
            );
        }
        let fn_calls = bridge
            .sent
            .borrow()
            .iter()
            .filter(|s| s.path.starts_with("/functions/"))
            .count();
        assert_eq!(
            fn_calls, 0,
            "idle BridgeSyncRunner must not call Edge Function for polling"
        );
        assert!(bridge
            .sent
            .borrow()
            .iter()
            .any(|s| s.path.starts_with("/rest/v1/relay_envelopes")));
        assert!(bridge
            .sent
            .borrow()
            .iter()
            .any(|s| s.path.starts_with("/rest/v1/agent_session_events")));
    }

    #[test]
    fn task_sync_defaults_off_and_revocation_retires_only_task_requests() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = BridgeSyncRunner::open(dir.path()).unwrap();
        assert!(!r.task_sync_enabled());
        r.device_uuid = Some("dev-a".into());
        let dirty = FakeStore {
            batch: sample_batch(),
            ..clean_store()
        };
        let cert = "a".repeat(64);
        let tick = |r: &mut BridgeSyncRunner| {
            r.tick(
                Instant::now() + Duration::from_secs(1),
                &dirty,
                Some(&bridge),
                &cert,
                true,
            );
        };
        let is_task = |s: &Sent| {
            s.path.starts_with("/rest/v1/agent_session")
                || s.body
                    .as_ref()
                    .is_some_and(|b| b["action"] == "session.push")
        };
        tick(&mut r);
        assert!(bridge.take_matching(is_task).is_empty());
        assert!(r.in_flight(&BTag::PullRelay));
        r.set_task_sync(true);
        tick(&mut r);
        let calls = bridge.take_matching(is_task);
        assert_eq!(calls.len(), 3);
        assert!(r.active_push.is_some());
        assert!(calls.iter().all(|s| !s.tx.is_closed()));
        r.set_task_sync(false);
        assert!(calls.iter().all(|s| s.tx.is_closed()));
        assert!(r.active_push.is_none());
        assert!(r.in_flight(&BTag::PullRelay));
        r.request_immediate_sync();
        tick(&mut r);
        assert!(bridge.take_matching(is_task).is_empty());
        assert_eq!(r.session_pushes, 0);
        r.set_task_sync(true);
        r.reset_account();
        assert!(!r.task_sync_enabled());
    }

    #[test]
    fn session_push_on_dirty_and_backoff_on_failure() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = online_runner(dir.path(), &bridge);
        bridge.sent.borrow_mut().clear();
        let dirty = FakeStore {
            batch: sample_batch(),
            cursor: 0,
            applied_events: RefCell::new(Vec::new()),
        };
        let t0 = Instant::now() + Duration::from_secs(10);
        r.next_session_check = t0;
        r.tick(t0, &dirty, Some(&bridge), &"a".repeat(64), true);
        let mut pushes = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(pushes.len(), 1);
        assert_eq!(pushes[0].method, "POST");
        assert_eq!(pushes[0].body.as_ref().unwrap()["action"], "session.push");
        let p = pushes.pop().unwrap();
        let _ =
            p.tx.send(Ok(json!({"http_status": 200, "data": {"ok": true}})));
        r.tick(t0, &clean_store(), Some(&bridge), &"a".repeat(64), true);
        assert_eq!(r.session_pushes, 1);
        assert!(r.last_error.is_empty());

        // Failure triggers 30s backoff: no immediate retry storm.
        r.next_session_check = t0;
        r.tick(
            t0 + Duration::from_secs(1),
            &dirty,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let mut retry = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(retry.len(), 1);
        let _ = retry
            .pop()
            .unwrap()
            .tx
            .send(Ok(json!({"http_status": 500, "data": {"ok": false}})));
        r.tick(
            t0 + Duration::from_secs(1),
            &dirty,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        r.tick(
            t0 + Duration::from_secs(20),
            &dirty,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        assert!(bridge.sent.borrow().iter().all(|s| s.path != FN_PATH));
        assert!(!r.last_error.is_empty());
    }

    #[test]
    fn chat_cursor_follows_the_consumer_commit_even_after_a_retry() {
        let dir = tempfile::tempdir().unwrap();
        let mut receiver = BridgeSyncRunner::open(dir.path()).unwrap();
        let cipher = seal_for(&receiver.relay_public_key_b64().unwrap(), b"chat").unwrap();
        let row = json!([{
            "id":42,"from_device_id":"dev-a","envelope_id":"delivery",
            "kind":onagents_storage::CHAT_KIND,"payload_b64":B64.encode(cipher),"created_at":now_secs(),
        }]);
        receiver.handle_response(
            &BTag::PullRelay,
            200,
            row,
            &clean_store(),
            None,
            Instant::now(),
        );
        let messages = receiver.take_inbox();
        assert_eq!(messages.len(), 1);
        receiver.retry_inbox(messages.into_iter());
        receiver.commit_inbox();
        assert_eq!(BridgeSyncRunner::open(dir.path()).unwrap().relay_cursor, 0);
        let messages = receiver.take_inbox();
        assert_eq!(messages[0].payload, b"chat");
        receiver.commit_inbox();
        assert_eq!(BridgeSyncRunner::open(dir.path()).unwrap().relay_cursor, 42);
    }

    #[test]
    fn e2e_relay_send_and_receive_between_two_devices() {
        let dir_a = tempfile::tempdir().unwrap();
        let dir_b = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut ra = online_runner(dir_a.path(), &bridge);
        let mut rb = online_runner(dir_b.path(), &bridge);
        rb.device_uuid = Some("dev-b".into());

        ra.peer_pubkeys
            .insert("dev-b".into(), rb.relay_public_key_b64().unwrap());

        let msg = b"secret cross-nat payload";
        ra.queue_relay_send("dev-b", "msg", msg).unwrap();
        bridge.sent.borrow_mut().clear();
        ra.tick(
            Instant::now(),
            &clean_store(),
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let pushes = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(pushes.len(), 1);
        let body = pushes[0].body.clone().unwrap();
        assert_eq!(body["action"], "relay.push");
        let raw = B64.decode(body["payload_b64"].as_str().unwrap()).unwrap();
        assert_eq!(rb.relay_key.as_ref().unwrap().open(&raw).unwrap(), msg);

        let row = json!([{
            "id": 42,
            "from_device_id": "dev-a",
            "envelope_id": body["envelope_id"],
            "kind": "msg",
            "payload_b64": body["payload_b64"],
            "created_at": now_secs(),
        }]);
        rb.next_relay_pull = Instant::now() - Duration::from_secs(1);
        rb.tick(
            Instant::now(),
            &clean_store(),
            Some(&bridge),
            &"b".repeat(64),
            true,
        );
        let mut got_pull = 0;
        for s in bridge.take_matching(|s| {
            s.path.contains("/rest/v1/relay_envelopes") && s.path.contains("to_device_id=eq.dev-b")
        }) {
            got_pull += 1;
            let _ = s.tx.send(Ok(json!({"http_status": 200, "data": row})));
        }
        assert!(got_pull > 0);
        rb.tick(
            Instant::now(),
            &clean_store(),
            Some(&bridge),
            &"b".repeat(64),
            true,
        );
        assert_eq!(rb.inbox().len(), 1);
        assert_eq!(rb.inbox()[0].payload, msg);
        assert_eq!(rb.relay_received, 1);
        assert!(!rb
            .replay_guard
            .accept("dev-a", body["envelope_id"].as_str().unwrap()));
        // Cursor persisted across restart.
        let rb2 = BridgeSyncRunner::open(dir_b.path()).unwrap();
        assert_eq!(rb2.relay_cursor, 42);
    }

    #[test]
    fn pulled_session_events_applied_via_postgrest_response() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = online_runner(dir.path(), &bridge);
        let store = clean_store();
        bridge.sent.borrow_mut().clear();
        r.next_session_pull = Instant::now() - Duration::from_secs(1);
        r.tick(Instant::now(), &store, Some(&bridge), &"a".repeat(64), true);
        for s in bridge.take_matching(|s| s.path.contains("/rest/v1/agent_session_events")) {
            let _ = s.tx.send(Ok(json!({"http_status": 200, "data": [{
                "id": 7, "origin_device_id": "dev-b", "session_uid": "s_remote", "seq": 1,
                "task_id": 3, "revision": 1, "kind": 2, "step": 1, "created": 1700000001,
                "attempt": 1, "draft": 0, "task_data": {"goal": "hello"}
            }]})));
        }
        r.tick(Instant::now(), &store, Some(&bridge), &"a".repeat(64), true);
        assert_eq!(r.session_events_pulled, 1);
        assert_eq!(store.applied_events.borrow()[0].task_data["goal"], "hello");
    }

    #[test]
    fn large_session_events_chunked_and_ack_only_after_all_chunks_succeed() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = online_runner(dir.path(), &bridge);
        bridge.sent.borrow_mut().clear();
        let mut big = SessionPushBatch::default();
        big.sessions = vec![sample_batch().sessions.remove(0)];
        for seq in 1..=2305i64 {
            big.events.push(onagents_storage::SessionEventForPush {
                session_uid: "s_test1".into(),
                seq,
                task_id: 1,
                revision: 1,
                kind: 2,
                step: 1,
                created: 1700000000,
                attempt: 1,
                draft: 0,
                task_data: json!({"seq": seq}),
            });
        }
        let store = FakeStore {
            batch: big,
            cursor: 0,
            applied_events: RefCell::new(Vec::new()),
        };
        let t0 = Instant::now();
        r.next_session_check = t0;
        r.tick(t0, &store, Some(&bridge), &"a".repeat(64), true);

        // Chunk 1 emitted (1000 events), no ack yet.
        let mut c1 = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(c1.len(), 1);
        assert_eq!(
            c1[0].body.as_ref().unwrap()["events"]
                .as_array()
                .unwrap()
                .len(),
            1000
        );
        assert_eq!(r.session_pushes, 0);
        let _ = c1
            .pop()
            .unwrap()
            .tx
            .send(Ok(json!({"http_status": 200, "data": {"ok": true}})));

        r.tick(
            t0 + Duration::from_millis(10),
            &store,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let mut c2 = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(c2.len(), 1);
        assert_eq!(
            c2[0].body.as_ref().unwrap()["events"]
                .as_array()
                .unwrap()
                .len(),
            1000
        );
        assert_eq!(r.session_pushes, 0);
        let _ = c2
            .pop()
            .unwrap()
            .tx
            .send(Ok(json!({"http_status": 200, "data": {"ok": true}})));

        r.tick(
            t0 + Duration::from_millis(20),
            &store,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let mut c3 = bridge.take_matching(|s| s.path == FN_PATH);
        assert_eq!(c3.len(), 1);
        assert_eq!(
            c3[0].body.as_ref().unwrap()["events"]
                .as_array()
                .unwrap()
                .len(),
            305
        );
        let _ = c3
            .pop()
            .unwrap()
            .tx
            .send(Ok(json!({"http_status": 200, "data": {"ok": true}})));

        r.tick(
            t0 + Duration::from_millis(30),
            &store,
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        assert_eq!(
            r.session_pushes, 1,
            "ack happens once after all chunks succeed"
        );
    }

    #[test]
    fn agent_auto_registration_uses_only_postgrest() {
        let dir = tempfile::tempdir().unwrap();
        let bridge = MockBridge::default();
        let mut r = online_runner(dir.path(), &bridge);
        r.ensure_agent_registered("mac_exec_agent", "Mac 执行 Agent");
        r.ensure_agent_registered("bad key!", "无效");
        bridge.sent.borrow_mut().clear();
        r.next_agents_pull = Instant::now() - Duration::from_secs(1);
        r.tick(
            Instant::now(),
            &clean_store(),
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let mut gets =
            bridge.take_matching(|s| s.method == "GET" && s.path.starts_with("/rest/v1/agents?"));
        assert_eq!(gets.len(), 1);
        let _ = gets.pop().unwrap().tx.send(Ok(
            json!({"http_status": 200, "data": [{"agent_key": "default_exec"}]}),
        ));
        r.tick(
            Instant::now() + Duration::from_millis(10),
            &clean_store(),
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        let mut posts = bridge.take_matching(|s| s.method == "POST" && s.path == "/rest/v1/agents");
        assert_eq!(posts.len(), 1);
        assert_eq!(
            posts[0].body.as_ref().unwrap()["agent_key"],
            "mac_exec_agent"
        );
        assert!(bridge
            .sent
            .borrow()
            .iter()
            .all(|s| !s.path.starts_with("/functions/")));
        let _ = posts
            .pop()
            .unwrap()
            .tx
            .send(Ok(json!({"http_status": 201, "data": null})));
        r.tick(
            Instant::now() + Duration::from_millis(20),
            &clean_store(),
            Some(&bridge),
            &"a".repeat(64),
            true,
        );
        // No duplicate insert once acknowledged.
        assert!(bridge.sent.borrow().iter().all(|s| s.method != "POST"));
    }

    #[test]
    fn crypto_helper_sanity() {
        let k = RelayKeyPair::generate().unwrap();
        let sealed = seal_for(&k.public_key_b64(), b"ping").unwrap();
        assert_eq!(k.open(&sealed).unwrap(), b"ping");
    }
}

#[cfg(test)]
mod live_tests {
    use super::*;
    use onagents_core::wire::*;
    use onagents_network::account::{SessionFile, SupabaseClient};
    use onagents_runtime::{Journal, Repository};
    use onagents_storage::Sqlite;
    use std::sync::{Arc, Mutex};

    type LiveRequest = (
        String,
        String,
        Option<Value>,
        oneshot::Sender<Result<Value, String>>,
    );

    struct LiveBridge {
        tx: tokio::sync::mpsc::UnboundedSender<LiveRequest>,
    }

    impl BridgeTransport for LiveBridge {
        fn send(
            &self,
            method: &str,
            path: &str,
            body: Option<Value>,
        ) -> Option<oneshot::Receiver<Result<Value, String>>> {
            let (tx, rx) = oneshot::channel();
            if self
                .tx
                .send((method.to_owned(), path.to_owned(), body, tx))
                .is_err()
            {
                return None;
            }
            Some(rx)
        }
    }

    fn append_turn(db: &Sqlite, id: u32, session_id: u32, goal: &str) {
        let previous = (id != session_id).then_some((session_id, id - 1));
        let task = Task {
            row: Some(TaskRow {
                id,
                session_id,
                goal: goal.to_owned(),
                stage: Stage::Running as i32,
                revision: 1,
                ..Default::default()
            }),
            ..Default::default()
        };
        let v = json!({
            "task": serde_json::to_value(&task).unwrap(),
            "files": [],
            "spent_ms": 0,
        });
        fn typed<T: serde::de::DeserializeOwned>(v: Value) -> T {
            serde_json::from_value(v).unwrap()
        }
        let rec = typed(v);
        db.transaction(|j: &dyn Journal| {
            j.start_session(id, previous)?;
            j.save(&rec)?;
            j.append(&rec, SessionEventKind::Started, Step::Collect)?;
            Ok(())
        })
        .unwrap();
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    #[ignore = "live Supabase E2E; requires ONAGENTS_LIVE_SESSION and active devices"]
    async fn live_cloud_two_device_session_sync_and_e2e_relay() {
        let src_path = std::path::PathBuf::from(std::env::var("ONAGENTS_LIVE_SESSION").unwrap());
        let session = SessionFile::load(&src_path).unwrap();
        assert!(
            session.expires_at > now_secs() + 180,
            "test session access token must have >180s remaining"
        );
        let tmp_dir = tempfile::tempdir().unwrap();
        let session_path = tmp_dir.path().join("live-session.json");
        session.save(&session_path).unwrap();

        let client = SupabaseClient::new(&session.supabase_url, &session.anon_key).unwrap();
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel::<LiveRequest>();
        let rest_paths = Arc::new(Mutex::new(Vec::<String>::new()));
        let rest_paths_worker = Arc::clone(&rest_paths);
        let session_path_w = session_path.clone();
        let worker = tokio::spawn(async move {
            let mut session = session;
            while let Some((method, path, body, reply)) = rx.recv().await {
                rest_paths_worker
                    .lock()
                    .unwrap()
                    .push(format!("{method} {path}"));
                let res = client
                    .bridge_request(&method, &path, body, &mut session, &session_path_w)
                    .await;
                let _ = reply.send(res);
            }
        });

        let bridge = LiveBridge { tx };
        let mut r_a = BridgeSyncRunner::open(&tmp_dir.path().join("a")).unwrap();
        let mut r_b = BridgeSyncRunner::open(&tmp_dir.path().join("b")).unwrap();

        // Discover real devices of this user via PostgREST.
        let (dtx, drx) = oneshot::channel();
        bridge.tx.send(("GET".into(), "/rest/v1/devices?revoked_at=is.null&select=id,cert_sha256,name&order=last_seen_at.desc".into(), None, dtx)).unwrap();
        let resp = drx.await.unwrap().unwrap();
        assert_eq!(resp["http_status"], 200, "{resp}");
        let rows = resp["data"].as_array().unwrap();
        assert!(
            rows.len() >= 2,
            "need at least 2 active devices for two-device E2E, got {}",
            rows.len()
        );
        let (cert_a, id_a) = (
            rows[0]["cert_sha256"].as_str().unwrap().to_owned(),
            rows[0]["id"].as_str().unwrap().to_owned(),
        );
        let (cert_b, id_b) = (
            rows[1]["cert_sha256"].as_str().unwrap().to_owned(),
            rows[1]["id"].as_str().unwrap().to_owned(),
        );

        // Local SQLite databases with real local session writes on device A.
        let db_a_dir = tempfile::tempdir().unwrap();
        let db_b_dir = tempfile::tempdir().unwrap();
        let db_a = Sqlite::open(&db_a_dir.path().join("ws.sqlite3")).unwrap();
        let db_b = Sqlite::open(&db_b_dir.path().join("ws.sqlite3")).unwrap();
        for (db, runner) in [(&db_a, &mut r_a), (&db_b, &mut r_b)] {
            db.set_sync_scope("isolated-live-test").unwrap();
            let mut policy = db.task_sync_policy().unwrap().unwrap();
            policy.enabled = true;
            db.set_task_sync(&policy, "enable", &[0; 32]).unwrap();
            runner.set_task_sync(true);
        }
        append_turn(&db_a, 1, 1, "来自A设备的跨内网同步目标");
        append_turn(&db_a, 2, 1, "第二轮对话内容");

        let mut remote_found = false;
        let mut relay_received = false;
        let mut relay_queued = false;

        for step in 0..160u64 {
            let now = Instant::now();
            r_a.tick(now, &db_a, Some(&bridge), &cert_a, true);
            r_b.tick(now, &db_b, Some(&bridge), &cert_b, true);
            if r_a.device_uuid.is_some()
                && r_b.device_uuid.is_some()
                && !relay_queued
                && r_a.session_pushes >= 1
            {
                relay_queued = r_a
                    .queue_relay_send(&id_b, "e2e-test", b"hello from A over supabase relay")
                    .is_ok();
            }
            if !remote_found {
                let sessions = db_b.list_remote_sessions(50).unwrap();
                for s in &sessions {
                    if s.origin_device_id == id_a && s.sequence >= 2 {
                        let evs = db_b.list_remote_session_events(&s.session_uid, 50).unwrap();
                        if evs.len() >= 2
                            && evs.iter().any(|e| {
                                serde_json::to_string(&e.task_data)
                                    .unwrap()
                                    .contains("来自A设备的跨内网同步目标")
                            })
                        {
                            remote_found = true;
                        }
                    }
                }
            }
            if !relay_received {
                relay_received = r_b.inbox().iter().any(|m| {
                    m.from_device_id == id_a && m.payload == b"hello from A over supabase relay"
                });
            }
            if remote_found && relay_received && step > 30 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(500)).await;
        }

        let fn_paths: Vec<String> = rest_paths
            .lock()
            .unwrap()
            .iter()
            .filter(|p| p.contains("/functions/"))
            .cloned()
            .collect();
        let postgrest_paths = rest_paths
            .lock()
            .unwrap()
            .iter()
            .filter(|p| p.contains("/rest/v1/"))
            .count();
        println!("LIVE_E2E remote_found={remote_found} relay_received={relay_received} fn_calls={} rest_calls={postgrest_paths}", fn_paths.len());
        println!("LIVE_E2E fn call breakdown: {:?}", {
            let mut counts = std::collections::BTreeMap::new();
            for p in &fn_paths {
                let k = p.split_whitespace().nth(1).unwrap_or(p).to_owned();
                *counts.entry(k).or_insert(0u32) += 1;
            }
            counts
        });
        assert!(
            remote_found,
            "remote session events must reach B mirror SQLite"
        );
        assert!(
            relay_received,
            "encrypted relay envelope must be decrypted by B"
        );
        worker.abort();
    }
}
