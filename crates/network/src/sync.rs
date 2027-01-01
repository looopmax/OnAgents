//! Non-blocking Supabase account sync, deterministic auto-pairing, and
//! NAT hole-punch coordination. Background tasks perform all HTTP/STUN/UDP
//! waits and communicate with the caller's `Links` over channels only.
mod connection;
mod mail;
use crate::account::{
    plan_auto_pair, DeviceRow, InviteRow, PairAction, PairContext, SessionFile, SupabaseClient,
};
use crate::directory::{active_device, changed_profiles, PublishedProfile, Roster};
use crate::links::Links;
use crate::punch::{discover_stun, local_ipv4_candidates, punch_udp, PunchedSocket};
use onagents_core::wire::{DeviceActivity, DeviceProfile, HostAction, HostControl, HostRole};
use std::{
    collections::{BTreeMap, BTreeSet},
    io,
    net::{Ipv4Addr, SocketAddrV4},
    path::{Path, PathBuf},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::net::UdpSocket;
use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;

const SIGNAL_TTL_SECS: i64 = 30;
const MAX_EXPANDED_CANDIDATES: usize = 512;

/// Keep exact advertised candidates first, then append neighboring public IPv4
/// ports to survive port-non-preserving NAT mappings. LAN/loopback candidates
/// are never expanded, and the result is deduplicated and bounded.
pub(crate) fn expand_peer_candidates(
    peer_cands: &[SocketAddrV4],
    window: u16,
) -> Vec<SocketAddrV4> {
    let mut out = Vec::new();
    let mut seen = BTreeSet::new();
    for addr in peer_cands {
        if addr.port() == 0 || out.len() >= MAX_EXPANDED_CANDIDATES {
            continue;
        }
        let norm = SocketAddrV4::new(*addr.ip(), addr.port());
        if seen.insert(norm) {
            out.push(norm);
        }
    }
    let exact = out.clone();
    for base in exact {
        if out.len() >= MAX_EXPANDED_CANDIDATES {
            break;
        }
        let ip = *base.ip();
        if ip.is_private()
            || ip.is_loopback()
            || ip.is_link_local()
            || ip.is_unspecified()
            || ip.is_multicast()
        {
            continue;
        }
        let port = u32::from(base.port());
        for delta in 1..=u32::from(window) {
            for candidate in [port.checked_sub(delta), port.checked_add(delta)] {
                let Some(p) = candidate else { continue };
                if !(1..=65535).contains(&p) {
                    continue;
                }
                let next = SocketAddrV4::new(ip, p as u16);
                if out.len() < MAX_EXPANDED_CANDIDATES && seen.insert(next) {
                    out.push(next);
                }
            }
        }
    }
    out
}

fn now_unix() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn session_id() -> String {
    let mut bytes = [0u8; 16];
    if getrandom::getrandom(&mut bytes).is_err() {
        return format!("{:032x}", now_unix() as u128);
    }
    format!("{:032x}", u128::from_be_bytes(bytes))
}

fn valid_session(s: &str) -> bool {
    s.len() == 32
        && s.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn parse_candidates(value: Option<&serde_json::Value>) -> Vec<SocketAddrV4> {
    let mut out = Vec::new();
    if let Some(list) = value.and_then(|v| v.as_array()) {
        for item in list.iter().take(32) {
            if let Some(addr) = item
                .as_str()
                .and_then(|s| s.parse::<SocketAddrV4>().ok())
                .filter(|a| a.port() != 0)
            {
                if !out.contains(&addr) {
                    out.push(addr);
                }
            }
        }
    }
    out
}

#[derive(Clone, Debug)]
pub struct SyncConfig {
    pub stun_servers: Vec<String>,
    pub stun_budget: Duration,
    pub punch_budget: Duration,
    pub heartbeat_interval: Duration,
    pub relay_pubkey: Option<String>,
    pub signal_poll_interval: Duration,
    pub pair_interval: Duration,
    pub punch_cooldown: Duration,
    pub auto_join: bool,
    pub auto_invite: bool,
    pub auto_punch: bool,
    pub bind_ip: Ipv4Addr,
    pub edge_whoami: bool,
    pub candidate_port_window: u16,
}

impl Default for SyncConfig {
    fn default() -> Self {
        Self {
            stun_servers: Vec::new(),
            stun_budget: Duration::from_secs(2),
            punch_budget: Duration::from_secs(8),
            heartbeat_interval: Duration::from_secs(15),
            relay_pubkey: None,
            signal_poll_interval: Duration::from_secs(2),
            pair_interval: Duration::from_millis(500),
            punch_cooldown: Duration::from_secs(20),
            auto_join: true,
            auto_invite: true,
            auto_punch: true,
            bind_ip: Ipv4Addr::UNSPECIFIED,
            edge_whoami: true,
            candidate_port_window: 16,
        }
    }
}

struct BgSnapshot {
    paused: bool,
    space_id: String,
    active_punch_peers: BTreeSet<String>,
}

enum MainCmd {
    Profiles {
        name: String,
        profiles: Vec<PublishedProfile>,
    },
    Bridge {
        method: String,
        path: String,
        body: Option<serde_json::Value>,
        reply: tokio::sync::oneshot::Sender<Result<serde_json::Value, String>>,
    },
    Snapshot(BgSnapshot),
    PublishEndpoint(Box<DeviceRow>),
    RequestPunch(String),
    PublishInvite {
        code: String,
        space_id: String,
        expires_in: u32,
    },
    ConsumeInvite(String),
}

enum BgEvent {
    DirectoryPaused,
    Directory {
        owner: String,
        local_cert: String,
        profiles: Option<Vec<crate::account::AgentRow>>,
        owned_certs: BTreeSet<String>,
        devices: Vec<DeviceRow>,
        invites: Vec<InviteRow>,
    },
    Punched {
        peer_id: String,
        result: io::Result<PunchedSocket>,
    },
}

type PunchDone = (String, String, io::Result<PunchedSocket>);

struct PendingOut {
    peer_cert: String,
    socket: Option<UdpSocket>,
    created: Instant,
    answered: bool,
}

struct JoinPunch {
    code: String,
    manager_cert: String,
    invite_id: String,
    started: Instant,
    last_retry: Instant,
}

pub struct AccountSync {
    activity: watch::Sender<DeviceActivity>,
    roster: Roster,
    mail: mail::Endpoint,
    advertised: Option<(String, Vec<PublishedProfile>)>,
    instance_id: u64,
    main_tx: mpsc::UnboundedSender<MainCmd>,
    event_rx: mpsc::UnboundedReceiver<BgEvent>,
    worker: Option<JoinHandle<()>>,
    pair_interval: Duration,
    auto_join: bool,
    auto_invite: bool,
    owned_certs: BTreeSet<String>,
    devices: Vec<DeviceRow>,
    invites: Vec<InviteRow>,
    consumed: BTreeSet<String>,
    manual_punch: BTreeSet<String>,
    join_punch: Option<JoinPunch>,
    pending_consume: Option<(String, String)>,
    last_invite_publish: Option<Instant>,
    join_punch_timeout: Duration,
    next_pair: Instant,
    retry_after: Option<Instant>,
    last_attempt: Option<connection::Attempt>,
    pub punched_attached: u64,
    pub last_notice: String,
}

impl BgState {
    #[allow(clippy::too_many_arguments)]
    fn new(
        client: SupabaseClient,
        session: SessionFile,
        session_path: &Path,
        config: &SyncConfig,
        local_cert: &str,
        profile: &DeviceProfile,
        updates: watch::Receiver<DeviceActivity>,
    ) -> Self {
        Self {
            activity: ActivityReporter::new(updates),
            profiles: None,
            client,
            session,
            path: session_path.to_path_buf(),
            config: config.clone(),
            local_cert: local_cert.to_owned(),
            name: profile.name.clone(),
            platform: profile.platform.clone(),
            snapshot: BgSnapshot {
                paused: false,
                space_id: String::new(),
                active_punch_peers: BTreeSet::new(),
            },
            owned_certs: BTreeSet::new(),
            account_certs: BTreeSet::from([local_cert.to_owned()]),
            published_codes: BTreeSet::new(),
            pending_out: BTreeMap::new(),
            answered_offers: BTreeSet::new(),
            last_punch: BTreeMap::new(),
            last_heartbeat: None,
            last_signal_read: None,
            public_ip_cache: std::sync::Arc::new(std::sync::Mutex::new(PublicIpState::default())),
        }
    }
}

impl AccountSync {
    pub fn open(
        links: &Links,
        profile: &DeviceProfile,
        session: SessionFile,
        session_path: &Path,
        config: SyncConfig,
    ) -> Result<Self, String> {
        let client = SupabaseClient::new(&session.supabase_url, &session.anon_key)?;
        let local_cert = links.view().host_id;
        let (main_tx, main_rx) = mpsc::unbounded_channel();
        let (event_tx, event_rx) = mpsc::unbounded_channel();
        let (activity, updates) = watch::channel(DeviceActivity::ActivityUnknown);
        let mail = mail::Endpoint::open(session_path, &session, config.relay_pubkey.clone())?;
        let state = BgState::new(
            client,
            session,
            session_path,
            &config,
            &local_cert,
            profile,
            updates,
        );
        let worker = tokio::spawn(run_bg(state, main_rx, event_tx));
        static NEXT_SYNC_INSTANCE: std::sync::atomic::AtomicU64 =
            std::sync::atomic::AtomicU64::new(1);
        Ok(Self {
            activity,
            roster: Roster::default(),
            mail,
            advertised: None,
            instance_id: NEXT_SYNC_INSTANCE.fetch_add(1, std::sync::atomic::Ordering::Relaxed),
            main_tx,
            event_rx,
            worker: Some(worker),
            pair_interval: config.pair_interval,
            auto_join: config.auto_join,
            auto_invite: config.auto_invite,
            owned_certs: BTreeSet::new(),
            devices: Vec::new(),
            invites: Vec::new(),
            consumed: BTreeSet::new(),
            manual_punch: BTreeSet::new(),
            join_punch: None,
            pending_consume: None,
            last_invite_publish: None,
            join_punch_timeout: config.punch_budget + Duration::from_secs(3),
            next_pair: Instant::now(),
            retry_after: None,
            last_attempt: None,
            punched_attached: 0,
            last_notice: String::new(),
        })
    }

    pub fn owned_cert_set(&self) -> &BTreeSet<String> {
        &self.owned_certs
    }

    /// Only the latest state is useful if the HTTP worker is temporarily busy.
    pub fn update_activity(&self, current: DeviceActivity) {
        self.activity.send_if_modified(|activity| {
            if *activity == current {
                return false;
            }
            *activity = current;
            true
        });
    }

    pub fn directory(&self) -> onagents_core::wire::AccountDirectory {
        self.roster.view(now_unix())
    }

    /// Use keys and signing pins from the same authenticated directory snapshot.
    pub fn live_keys(&self) -> BTreeMap<String, String> {
        self.roster.live_keys()
    }

    pub fn local_profile_id(&self, agent_key: &str) -> Option<&str> {
        self.roster.local_id(agent_key)
    }

    pub fn local_profile_key(&self, agent_id: &str) -> Option<&str> {
        // The server snapshot may predate a local visibility change. An
        // incoming request must also target a currently advertised profile.
        let key = self.roster.local_key(agent_id)?;
        let (_, profiles) = self.advertised.as_ref()?;
        profiles.iter().any(|p| p.key == key).then_some(key)
    }

    pub fn update_profiles(&mut self, name: &str, profiles: Vec<PublishedProfile>) {
        let next = (name.to_owned(), profiles);
        if self.advertised.as_ref() != Some(&next) {
            let _ = self.main_tx.send(MainCmd::Profiles {
                name: next.0.clone(),
                profiles: next.1.clone(),
            });
            self.advertised = Some(next);
        }
    }

    pub fn request_punch(&mut self, peer_cert: &str) {
        self.manual_punch.insert(peer_cert.to_owned());
    }

    /// Non-blocking authenticated bridge through the single background session
    /// owner. Shares token refresh with AccountSync so refresh tokens never race.
    pub fn instance_id(&self) -> u64 {
        self.instance_id
    }

    pub fn bridge(
        &self,
        method: &str,
        path: &str,
        body: Option<serde_json::Value>,
    ) -> Option<tokio::sync::oneshot::Receiver<Result<serde_json::Value, String>>> {
        let (tx, rx) = tokio::sync::oneshot::channel();
        self.main_tx
            .send(MainCmd::Bridge {
                method: method.to_owned(),
                path: path.to_owned(),
                body,
                reply: tx,
            })
            .ok()?;
        Some(rx)
    }

    pub fn tick(&mut self, links: &mut Links) {
        if links.requires_manual_pairing() {
            // Late NAT events cannot complete an automatic membership request
            // after the owner retired a lost manager.
            self.join_punch = None;
            self.pending_consume = None;
        }
        while let Ok(event) = self.event_rx.try_recv() {
            match event {
                BgEvent::DirectoryPaused => self.roster.pause(),
                BgEvent::Directory {
                    owner,
                    local_cert,
                    profiles,
                    owned_certs,
                    devices,
                    invites,
                } => {
                    self.roster
                        .observe(&owner, &local_cert, &devices, profiles.as_deref());
                    self.mail
                        .observe(&owner, &local_cert, &devices, links, &self.main_tx);
                    self.owned_certs = owned_certs;
                    self.devices = devices;
                    self.invites = invites;
                }
                BgEvent::Punched { peer_id, result } => {
                    if let Err(reason) = &result {
                        if peer_id == links.view().manager_id {
                            self.last_attempt =
                                Some(connection::Attempt::failed(peer_id.clone(), reason.kind()));
                        }
                    } else if self
                        .last_attempt
                        .as_ref()
                        .is_some_and(|a| a.peer == peer_id)
                    {
                        self.last_attempt = None;
                    }
                    if let Ok(PunchedSocket { socket, peer, .. }) = result {
                        if self
                            .join_punch
                            .as_ref()
                            .is_some_and(|jp| jp.manager_cert == peer_id)
                        {
                            let jp = self.join_punch.take().unwrap();
                            match links.join_space_via_punched(&jp.code, peer, socket) {
                                Ok(()) => {
                                    self.punched_attached += 1;
                                    if !jp.invite_id.is_empty() {
                                        self.pending_consume =
                                            Some((jp.invite_id, jp.manager_cert));
                                    }
                                    self.last_notice.clear();
                                }
                                Err(err) => {
                                    self.last_notice = err;
                                    self.retry_after =
                                        Some(Instant::now() + Duration::from_secs(5));
                                }
                            }
                        } else if !links.view().paused {
                            match links.attach_punched_for_account(socket, peer, &peer_id) {
                                Ok(()) => self.punched_attached += 1,
                                Err(err) => self.last_notice = err,
                            }
                        }
                    } else if self
                        .join_punch
                        .as_ref()
                        .is_some_and(|jp| jp.manager_cert == peer_id)
                    {
                        self.join_punch = None;
                        self.retry_after = Some(Instant::now() + Duration::from_secs(2));
                        self.last_notice = "NAT 打洞超时，稍后回退或重试局域网关联。".into();
                    } else {
                        self.last_notice = "NAT 打洞超时，已保留局域网直连路径。".into();
                    }
                }
            }
        }
        self.mail.authorize(&self.roster, links);
        for peer in std::mem::take(&mut self.manual_punch) {
            let _ = self.main_tx.send(MainCmd::RequestPunch(peer));
        }
        if let Some((id, manager)) = &self.pending_consume {
            let view = links.view();
            if view.role() == HostRole::Participant && &view.manager_id == manager {
                let id = id.clone();
                if self.consumed.insert(id.clone()) {
                    let _ = self.main_tx.send(MainCmd::ConsumeInvite(id));
                }
                self.pending_consume = None;
            } else if view.role() == HostRole::Standalone && self.join_punch.is_none() {
                self.pending_consume = None;
            }
        }
        let now = Instant::now();
        if now < self.next_pair {
            return;
        }
        self.next_pair = now + self.pair_interval;
        let view = links.view();
        let _ = self.main_tx.send(MainCmd::Snapshot(BgSnapshot {
            paused: view.paused,
            space_id: view.space_id.clone(),
            active_punch_peers: links.active_punch_peers(),
        }));
        if self.retry_after.is_some_and(|at| now < at) || view.paused {
            return;
        }
        if links.needs_lan_hint() {
            // Join raw endpoint text back to the fresh, validated device ID.
            // Hints never add members or turn a paused Host back on.
            let directory = self.directory();
            if let Some(peer) = directory.devices.iter().find(|d| {
                directory.ready
                    && !directory.sync_paused
                    && d.online
                    && d.host_id == view.manager_id
            }) {
                if let Some(row) = self.devices.iter().find(|row| {
                    row.id == peer.id
                        && row.cert_sha256 == peer.host_id
                        && row.revoked_at.is_none()
                        && row.space_id == view.space_id
                }) {
                    links.suggest_manager_addresses(&peer.host_id, &row.space_id, &row.endpoints);
                }
            }
        }

        if view.requires_manual_pairing {
            // A fresh address hint above is for the already-pinned manager.
            // Directory, chat and established links still work. This local
            // pairing invitation stays private and admission is owner-only.
            return;
        }
        if let Some(jp) = self.join_punch.as_mut() {
            if jp.started.elapsed() > self.join_punch_timeout {
                let jp = self.join_punch.take().unwrap();
                // Punch timed out: fall back to strict LAN JoinSpace, which still
                // refuses public or foreign invitation endpoints.
                let cmd = HostControl {
                    action: HostAction::JoinSpace.into(),
                    invitation: jp.code,
                    expected_change: view.change.clone(),
                    ..Default::default()
                };
                if links.control(&cmd).is_ok() {
                    if !jp.invite_id.is_empty() && self.consumed.insert(jp.invite_id.clone()) {
                        let _ = self.main_tx.send(MainCmd::ConsumeInvite(jp.invite_id));
                    }
                } else {
                    self.retry_after = Some(Instant::now() + Duration::from_secs(2));
                }
                return;
            }
            // Re-request while no punch has completed; start_outgoing dedupes
            // an in-flight offer and retries offers whose signal POST failed.
            if jp.last_retry.elapsed() >= Duration::from_secs(2) {
                jp.last_retry = Instant::now();
                let _ = self
                    .main_tx
                    .send(MainCmd::RequestPunch(jp.manager_cert.clone()));
            }
        }

        let linked: BTreeSet<&str> = view.peers.iter().map(|p| p.host_id.as_str()).collect();
        // Only devices that publish P2P candidate endpoints participate in
        // Host space pairing; pure-client directory rows must not steal the
        // deterministic manager tie-break or block ConfirmHost.
        let mut all_owned: BTreeSet<String> = self
            .devices
            .iter()
            .filter(|d| {
                d.revoked_at.is_none() && d.cert_sha256.len() == 64 && !d.endpoints.is_empty()
            })
            .map(|d| d.cert_sha256.clone())
            .collect();
        all_owned.insert(view.host_id.clone());
        let unlinked_other = all_owned
            .iter()
            .any(|id| id != &view.host_id && !linked.contains(id.as_str()));
        let invites: Vec<InviteRow> = self
            .invites
            .iter()
            .filter(|inv| !self.consumed.contains(&inv.id))
            .cloned()
            .collect();
        let role = view.role();
        let pending_id = view.pending.as_ref().map(|p| p.host_id.as_str());
        let ctx = PairContext {
            role,
            paused: view.paused,
            joining_in_progress: role == HostRole::Joining,
            offer_waiting_for_peer: !view.invitation.is_empty()
                || (role == HostRole::Manager && view.seconds_left > 0),
            local_host_id: &view.host_id,
            auto_join: self.auto_join,
            auto_invite: self.auto_invite,
            needs_invite: unlinked_other,
            pending_candidate_id: pending_id,
            owned_certs: &all_owned,
            available_invites: &invites,
            now_epoch: now_unix(),
        };
        if role == HostRole::Manager
            && !view.invitation.is_empty()
            && self
                .last_invite_publish
                .is_none_or(|at| at.elapsed() >= Duration::from_secs(1))
        {
            // Re-assert publication until BgState confirms it via published_codes;
            // a single failed invite POST otherwise stranded local-only invites.
            self.last_invite_publish = Some(Instant::now());
            let _ = self.main_tx.send(MainCmd::PublishInvite {
                code: view.invitation.clone(),
                space_id: view.space_id.clone(),
                expires_in: view.seconds_left.max(15),
            });
        }
        let plan = plan_auto_pair(&ctx).or_else(|| {
            // Deterministic tie-break when both devices are fresh Standalone:
            // only the smallest cert_sha256 bootstraps a space as Manager.
            if role == HostRole::Standalone
                && self.auto_invite
                && unlinked_other
                && view.invitation.is_empty()
                && all_owned.iter().next() == Some(&view.host_id)
            {
                Some(PairAction::CreateInvite)
            } else {
                None
            }
        });
        match plan {
            Some(PairAction::CreateInvite) => {
                let cmd = HostControl {
                    action: HostAction::CreateInvite.into(),
                    expected_change: view.change.clone(),
                    ..Default::default()
                };
                if let Err(err) = links.control(&cmd) {
                    self.retry_after = Some(Instant::now() + Duration::from_secs(10));
                    self.last_notice = err;
                    return;
                }
                let next = links.view();
                if !next.invitation.is_empty() {
                    let _ = self.main_tx.send(MainCmd::PublishInvite {
                        code: next.invitation,
                        space_id: next.space_id,
                        expires_in: next.seconds_left.max(30),
                    });
                }
            }
            Some(PairAction::Join(code)) => {
                if self.join_punch.is_some() {
                    return;
                }
                let target = self
                    .invites
                    .iter()
                    .find(|inv| {
                        inv.code == code
                            && !self.consumed.contains(&inv.id)
                            && inv.manager_host_id != view.host_id
                            && inv.manager_host_id.len() == 64
                            && inv.manager_host_id.bytes().all(|b| b.is_ascii_hexdigit())
                    })
                    .cloned();
                if let Some(inv) = target {
                    // Cross-NAT initial pairing: punch to the invite manager
                    // (identified by manager_host_id = manager cert sha256)
                    // over Supabase signaling before running Claim. Punched
                    // completion attaches the socket via join_space_via_punched.
                    let _ = self
                        .main_tx
                        .send(MainCmd::RequestPunch(inv.manager_host_id.clone()));
                    self.join_punch = Some(JoinPunch {
                        code,
                        manager_cert: inv.manager_host_id,
                        invite_id: inv.id,
                        started: Instant::now(),
                        last_retry: Instant::now(),
                    });
                    return;
                }
                let cmd = HostControl {
                    action: HostAction::JoinSpace.into(),
                    invitation: code,
                    expected_change: view.change,
                    ..Default::default()
                };
                if let Err(err) = links.control(&cmd) {
                    self.retry_after = Some(Instant::now() + Duration::from_secs(5));
                    self.last_notice = err;
                }
            }
            Some(PairAction::Confirm(id)) => {
                let cmd = HostControl {
                    action: HostAction::ConfirmHost.into(),
                    host_id: id,
                    expected_change: view.change,
                    ..Default::default()
                };
                if let Err(err) = links.control(&cmd) {
                    self.retry_after = Some(Instant::now() + Duration::from_secs(10));
                    self.last_notice = err;
                }
            }
            None => {}
        }
    }
}

impl Drop for AccountSync {
    fn drop(&mut self) {
        if let Some(worker) = self.worker.take() {
            worker.abort();
        }
    }
}

struct ActivityReporter {
    updates: watch::Receiver<DeviceActivity>,
    supported: bool,
    last: Option<(DeviceActivity, Instant)>,
}

impl ActivityReporter {
    fn new(updates: watch::Receiver<DeviceActivity>) -> Self {
        Self {
            updates,
            supported: false,
            last: None,
        }
    }

    fn observe(&mut self, local: Option<&DeviceRow>) {
        // Discover the columns from the ordinary select=* response before
        // writing anything the previous schema does not understand.
        self.supported = local.is_some_and(|d| d.activity.is_some() && d.activity_at.is_some());
        if !self.supported {
            self.last = None;
        }
    }

    fn due(&self, now: Instant) -> bool {
        if !self.supported {
            return false;
        }
        let current = *self.updates.borrow();
        self.last.is_none_or(|(last, at)| {
            // Coalesce short runs. Never delay sleep or wake behind a busy update.
            current != last
                && (current == DeviceActivity::ActivitySuspending
                    || last == DeviceActivity::ActivitySuspending
                    || now.saturating_duration_since(at) >= Duration::from_secs(2))
        })
    }

    fn stamp(&mut self, row: &mut DeviceRow, now: Instant) {
        if self.supported {
            let current = *self.updates.borrow();
            let label = match current {
                DeviceActivity::ActivityIdle => "idle",
                DeviceActivity::ActivityBusy => "busy",
                DeviceActivity::ActivitySuspending => "suspending",
                DeviceActivity::ActivityUnknown => "unknown",
            };
            row.activity = Some(label.into());
            row.activity_at = Some(row.last_seen_at);
            self.last = Some((current, now));
        }
    }
}

struct BgState {
    activity: ActivityReporter,
    profiles: Option<Vec<PublishedProfile>>,
    client: SupabaseClient,
    session: SessionFile,
    path: PathBuf,
    config: SyncConfig,
    local_cert: String,
    name: String,
    platform: String,
    snapshot: BgSnapshot,
    owned_certs: BTreeSet<String>,
    account_certs: BTreeSet<String>,
    published_codes: BTreeSet<String>,
    pending_out: BTreeMap<String, PendingOut>,
    answered_offers: BTreeSet<String>,
    last_punch: BTreeMap<String, Instant>,
    last_heartbeat: Option<Instant>,
    last_signal_read: Option<Instant>,
    public_ip_cache: std::sync::Arc<std::sync::Mutex<PublicIpState>>,
}

#[derive(Default)]
struct PublicIpState {
    ip: Option<Ipv4Addr>,
    last_try: Option<Instant>,
    in_flight: bool,
}

fn maybe_refresh_public_ip(st: &BgState) {
    if !st.config.edge_whoami {
        return;
    }
    let token = st.session.access_token.clone();
    if token.is_empty() || st.session.expires_at <= now_unix() + 120 {
        return;
    }
    {
        let mut guard = match st.public_ip_cache.lock() {
            Ok(g) => g,
            Err(_) => return,
        };
        if guard.in_flight {
            return;
        }
        let min_gap = if guard.ip.is_some() {
            Duration::from_secs(1500)
        } else {
            Duration::from_secs(25)
        };
        if guard.last_try.is_some_and(|t| t.elapsed() < min_gap) {
            return;
        }
        guard.in_flight = true;
        guard.last_try = Some(Instant::now());
    }
    let cache = std::sync::Arc::clone(&st.public_ip_cache);
    let url = st.session.supabase_url.clone();
    let anon_key = st.session.anon_key.clone();
    tokio::spawn(async move {
        let result = crate::direct::fetch_public_ip_direct(&url, &anon_key, &token).await;
        if let Ok(mut guard) = cache.lock() {
            if let Ok(ip) = result {
                guard.ip = Some(ip);
            }
            guard.in_flight = false;
        }
    });
}

fn cached_public_ip(
    config: &SyncConfig,
    cache: &std::sync::Arc<std::sync::Mutex<PublicIpState>>,
) -> Option<Ipv4Addr> {
    if !config.edge_whoami {
        return None;
    }
    cache.lock().ok().and_then(|g| g.ip)
}

async fn bind_punch_socket(config: &SyncConfig) -> Option<UdpSocket> {
    if config.edge_whoami {
        if let Ok(std_sock) = crate::direct::bind_punch_udp(0) {
            if let Ok(tokio_sock) = UdpSocket::from_std(std_sock) {
                return Some(tokio_sock);
            }
        }
    }
    UdpSocket::bind((config.bind_ip, 0)).await.ok()
}

async fn own_candidates(
    sock: &UdpSocket,
    config: &SyncConfig,
    public_ip: Option<Ipv4Addr>,
) -> Vec<SocketAddrV4> {
    let Ok(local) = sock.local_addr() else {
        return Vec::new();
    };
    let mut out: Vec<SocketAddrV4> = Vec::new();
    if !config.stun_servers.is_empty() {
        for addr in discover_stun(sock, &config.stun_servers, config.stun_budget).await {
            if !out.contains(&addr) {
                out.push(addr);
            }
        }
    }
    // HTTP only observes the egress IP. Prefer measured UDP mappings.
    if let Some(ip) = public_ip {
        let guess = SocketAddrV4::new(ip, local.port());
        if !out.contains(&guess) {
            out.push(guess);
        }
    }
    for addr in local_ipv4_candidates(local.port()) {
        if !out.contains(&addr) {
            out.push(addr);
        }
    }
    if local.ip().is_loopback() {
        let loop_addr = SocketAddrV4::new(Ipv4Addr::LOCALHOST, local.port());
        if !out.contains(&loop_addr) {
            out.push(loop_addr);
        }
    }
    out.truncate(32);
    out
}

fn spawn_punch(
    socket: UdpSocket,
    candidates: Vec<SocketAddrV4>,
    window: u16,
    budget: Duration,
    tag: String,
    peer: String,
    done_tx: &mpsc::UnboundedSender<PunchDone>,
) {
    let done_tx = done_tx.clone();
    tokio::spawn(async move {
        let expanded = expand_peer_candidates(&candidates, window);
        let result = punch_udp(socket, &expanded, budget).await;
        let _ = done_tx.send((tag, peer, result));
    });
}

impl BgState {
    async fn refresh_roster(
        &mut self,
        devices: &[DeviceRow],
    ) -> Option<Vec<crate::account::AgentRow>> {
        let owner = self.session.user_id.clone();
        let local = devices
            .iter()
            .find(|row| active_device(row, &owner) && row.cert_sha256 == self.local_cert);
        let mut agents = if local.is_some() {
            self.client
                .list_agents(&mut self.session, &self.path)
                .await
                .ok()
        } else {
            None
        };
        if let (Some(local), Some(profiles), Some(current)) =
            (local, self.profiles.as_deref(), agents.as_mut())
        {
            let changes = changed_profiles(profiles, current, &owner, &local.id);
            if !changes.is_empty() {
                if let Ok(saved) = self
                    .client
                    .register_profiles(&mut self.session, &self.path, &changes)
                    .await
                {
                    for row in saved {
                        current.retain(|r| {
                            r.device_id != row.device_id || r.agent_key != row.agent_key
                        });
                        current.push(row);
                    }
                }
            }
        }
        agents
    }
    fn set_account_devices(&mut self, devices: &[DeviceRow]) {
        self.account_certs = devices
            .iter()
            .filter(|d| {
                d.revoked_at.is_none()
                    && d.cert_sha256.len() == 64
                    && d.cert_sha256.bytes().all(|b| b.is_ascii_hexdigit())
            })
            .map(|d| d.cert_sha256.clone())
            .collect();
        self.account_certs.insert(self.local_cert.clone());
    }

    fn in_cooldown(&self, peer: &str) -> bool {
        let now = Instant::now();
        self.last_punch
            .get(peer)
            .is_some_and(|at| now.duration_since(*at) < self.config.punch_cooldown)
            || self.pending_out.values().any(|p| {
                p.peer_cert == peer && now.duration_since(p.created) < self.config.punch_cooldown
            })
    }

    fn recent_offer(&self, peer: &str) -> bool {
        self.pending_out
            .values()
            .any(|p| p.peer_cert == peer && p.created.elapsed() < Duration::from_secs(10))
    }

    async fn start_outgoing(&mut self, peer: &str, force: bool) {
        let allowed = self.owned_certs.contains(peer)
            || self.account_certs.contains(peer)
            || (force && peer.len() == 64 && peer.bytes().all(|b| b.is_ascii_hexdigit()));
        if self.snapshot.paused || peer == self.local_cert.as_str() || !allowed {
            return;
        }
        if self.recent_offer(peer) || (self.in_cooldown(peer) && !force) {
            return;
        }
        let Some(sock) = bind_punch_socket(&self.config).await else {
            return;
        };
        let pub_ip = cached_public_ip(&self.config, &self.public_ip_cache);
        let cands = own_candidates(&sock, &self.config, pub_ip).await;
        if cands.is_empty() {
            return;
        }
        let sid = session_id();
        let list: Vec<String> = cands.iter().map(|c| c.to_string()).collect();
        if self
            .client
            .send_signal(
                &mut self.session,
                &self.path,
                &self.local_cert,
                peer,
                "punch-offer",
                serde_json::json!({"session": sid, "candidates": list}),
                SIGNAL_TTL_SECS,
            )
            .await
            .is_err()
        {
            return;
        }
        self.last_punch.insert(peer.to_owned(), Instant::now());
        self.pending_out.insert(
            sid,
            PendingOut {
                peer_cert: peer.to_owned(),
                socket: Some(sock),
                created: Instant::now(),
                answered: false,
            },
        );
    }

    async fn handle_signal(
        &mut self,
        row: &crate::account::SignalRow,
        done_tx: &mpsc::UnboundedSender<PunchDone>,
    ) {
        if self.snapshot.paused || row.expires_at <= now_unix() || row.to_cert != self.local_cert {
            return;
        }
        if !self.account_certs.contains(&row.from_cert)
            && !self.owned_certs.contains(&row.from_cert)
        {
            // A peer may punch before our cached device list includes its
            // freshly upserted row. Refresh once before dropping the offer.
            if let Ok(devices) = self
                .client
                .list_devices(&mut self.session, &self.path)
                .await
            {
                self.set_account_devices(&devices);
            }
        }
        if !self.account_certs.contains(&row.from_cert)
            && !self.owned_certs.contains(&row.from_cert)
        {
            return;
        }
        let Some(sid) = row.body.get("session").and_then(|v| v.as_str()) else {
            return;
        };
        if !valid_session(sid) {
            return;
        }
        let peer_cands = parse_candidates(row.body.get("candidates"));
        if peer_cands.is_empty() {
            return;
        }
        match row.kind.as_str() {
            "punch-offer" => {
                // Simultaneous offers create two independent UDP socket pairs.
                // Both sides must keep the same pair, not whichever wins the
                // local race. The lower certificate keeps its outgoing offer.
                if self.local_cert < row.from_cert && self.recent_offer(&row.from_cert) {
                    return;
                }
                let dedupe = format!("{}:{sid}", row.from_cert);
                if self.answered_offers.contains(&dedupe) {
                    return;
                }
                if self.answered_offers.len() >= 1024 {
                    self.answered_offers.clear();
                }
                self.answered_offers.insert(dedupe);
                let Some(sock) = bind_punch_socket(&self.config).await else {
                    return;
                };
                let pub_ip = cached_public_ip(&self.config, &self.public_ip_cache);
                let my_cands = own_candidates(&sock, &self.config, pub_ip).await;
                if my_cands.is_empty() {
                    return;
                }
                let list: Vec<String> = my_cands.iter().map(|c| c.to_string()).collect();
                if self
                    .client
                    .send_signal(
                        &mut self.session,
                        &self.path,
                        &self.local_cert,
                        &row.from_cert,
                        "punch-answer",
                        serde_json::json!({"session": sid, "candidates": list}),
                        SIGNAL_TTL_SECS,
                    )
                    .await
                    .is_err()
                {
                    return;
                }
                // Delayed answers to the superseded offer must not replace
                // this lane. Keep existing attempts if publishing failed.
                self.pending_out
                    .retain(|_, pending| pending.peer_cert != row.from_cert);
                self.last_punch
                    .insert(row.from_cert.clone(), Instant::now());
                spawn_punch(
                    sock,
                    peer_cands,
                    self.config.candidate_port_window,
                    self.config.punch_budget,
                    format!("in:{sid}"),
                    row.from_cert.clone(),
                    done_tx,
                );
            }
            "punch-answer" => {
                let Some(entry) = self.pending_out.get_mut(sid) else {
                    return;
                };
                if entry.answered || entry.peer_cert != row.from_cert {
                    return;
                }
                let Some(socket) = entry.socket.take() else {
                    return;
                };
                entry.answered = true;
                spawn_punch(
                    socket,
                    peer_cands,
                    self.config.candidate_port_window,
                    self.config.punch_budget,
                    sid.to_owned(),
                    row.from_cert.clone(),
                    done_tx,
                );
            }
            _ => {}
        }
    }
}

async fn publish_invite(st: &mut BgState, code: String, space_id: String, expires_in: u32) -> bool {
    if st.published_codes.contains(&code) {
        return true;
    }
    let row = InviteRow {
        id: String::new(),
        user_id: String::new(),
        manager_host_id: st.local_cert.clone(),
        space_id,
        code: code.clone(),
        expires_at: now_unix() + i64::from(expires_in.max(15)),
        consumed_at: None,
        created_at: 0,
    };
    if st
        .client
        .publish_invite(&mut st.session, &st.path, &row)
        .await
        .is_ok()
    {
        if st.published_codes.len() >= 64 {
            st.published_codes.retain(|c| c == &code);
        }
        st.published_codes.insert(code);
        true
    } else {
        false
    }
}

async fn periodic(
    st: &mut BgState,
    bg_tx: &mpsc::UnboundedSender<BgEvent>,
    done_tx: &mpsc::UnboundedSender<PunchDone>,
) {
    maybe_refresh_public_ip(st);
    if st
        .client
        .access_token(&mut st.session, &st.path)
        .await
        .is_err()
    {
        let _ = bg_tx.send(BgEvent::DirectoryPaused);
        return;
    }
    let now = Instant::now();
    let refresh = st
        .last_heartbeat
        .is_none_or(|at| now.duration_since(at) >= st.config.heartbeat_interval);
    if refresh || st.activity.due(now) {
        let mut endpoints: Vec<String> = local_ipv4_candidates(47719)
            .into_iter()
            .map(|a| a.to_string())
            .collect();
        if st.config.bind_ip.is_loopback() {
            endpoints.push("127.0.0.1:47719".into());
        }
        let mut row = DeviceRow {
            cert_sha256: st.local_cert.clone(),
            relay_pubkey: st.config.relay_pubkey.clone(),
            name: st.name.clone(),
            platform: st.platform.clone(),
            endpoints,
            space_id: st.snapshot.space_id.clone(),
            last_seen_at: now_unix(),
            ..Default::default()
        };
        st.activity.stamp(&mut row, now);
        let _ = st
            .client
            .upsert_device(&mut st.session, &st.path, &row)
            .await;
    }
    if refresh {
        st.last_heartbeat = Some(now);
        let devices = st.client.list_devices(&mut st.session, &st.path).await;
        let invites = st.client.list_invites(&mut st.session, &st.path).await;
        if let Ok(devices) = devices {
            st.activity.observe(
                devices.iter().find(|d| {
                    d.cert_sha256 == st.local_cert && active_device(d, &st.session.user_id)
                }),
            );
            st.owned_certs = devices
                .iter()
                .filter(|d| d.revoked_at.is_none() && d.cert_sha256.len() == 64)
                .map(|d| d.cert_sha256.clone())
                .collect();
            st.owned_certs.insert(st.local_cert.clone());
            st.set_account_devices(&devices);
            let profiles = st.refresh_roster(&devices).await;
            let invites = invites.unwrap_or_default();
            let _ = bg_tx.send(BgEvent::Directory {
                profiles,
                owner: st.session.user_id.clone(),
                local_cert: st.local_cert.clone(),
                owned_certs: st.owned_certs.clone(),
                devices: devices.clone(),
                invites: invites.clone(),
            });
            if !st.snapshot.paused && st.config.auto_punch && !st.snapshot.space_id.is_empty() {
                // Cross-NAT paired peers share the account space before any LAN
                // route exists; cooldown and active punch sockets bound retries.
                let targets: Vec<String> = devices
                    .iter()
                    .filter(|d| {
                        d.revoked_at.is_none()
                            && d.cert_sha256 != st.local_cert
                            && d.space_id == st.snapshot.space_id
                            && st.owned_certs.contains(&d.cert_sha256)
                            && !st.snapshot.active_punch_peers.contains(&d.cert_sha256)
                    })
                    .map(|d| d.cert_sha256.clone())
                    .collect();
                for peer in targets {
                    if !st.in_cooldown(&peer) {
                        st.start_outgoing(&peer, false).await;
                    }
                }
            }
        } else {
            let _ = bg_tx.send(BgEvent::DirectoryPaused);
        }
    }
    if st.snapshot.paused {
        return;
    }
    signal_tick(st, done_tx).await;
}

async fn signal_tick(st: &mut BgState, done_tx: &mpsc::UnboundedSender<PunchDone>) {
    // Only legacy space membership uses the SQL inbox. Account messages
    // never publish or poll for candidates and never open a push socket.
    let now = Instant::now();
    let interval = if st.pending_out.is_empty() && st.snapshot.space_id.is_empty() {
        st.config.heartbeat_interval
    } else {
        st.config.signal_poll_interval
    };
    if st
        .last_signal_read
        .is_none_or(|last| now.duration_since(last) >= interval)
    {
        st.last_signal_read = Some(now);
        if let Ok(rows) = st
            .client
            .poll_signals(&mut st.session, &st.path, &st.local_cert)
            .await
        {
            let ids: Vec<i64> = rows.iter().map(|r| r.id).filter(|id| *id > 0).collect();
            for row in &rows {
                st.handle_signal(row, done_tx).await;
            }
            let _ = st
                .client
                .delete_signals(&mut st.session, &st.path, &ids)
                .await;
        }
    }
    st.pending_out
        .retain(|_, p| now.duration_since(p.created) < Duration::from_secs(30));
}

async fn run_bg(
    mut st: BgState,
    mut main_rx: mpsc::UnboundedReceiver<MainCmd>,
    bg_tx: mpsc::UnboundedSender<BgEvent>,
) {
    let (done_tx, mut done_rx) = mpsc::unbounded_channel::<PunchDone>();
    let mut ticker = tokio::time::interval(Duration::from_millis(150));
    ticker.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    loop {
        tokio::select! {
            biased;
            cmd = main_rx.recv() => {
                let Some(cmd) = cmd else { break; };
                match cmd {
                    MainCmd::Bridge { method, path, body, reply } => {
                        // Logout cancels a queued legacy-copy review.
                        if reply.is_closed() {
                            continue;
                        }
                        let res = st.client.bridge_request(&method, &path, body, &mut st.session, &st.path).await;
                        let _ = reply.send(res);
                    }
                    MainCmd::Snapshot(snap) => {
                        if snap.paused {
                            st.pending_out.clear();
                        }
                        st.snapshot = snap;
                    },
                    MainCmd::PublishEndpoint(row) => {
                        if st.client.publish_iroh(&mut st.session, &st.path, &row).await.is_ok() {
                            st.last_heartbeat = None;
                        }
                    }
                    MainCmd::Profiles { name, profiles } => {
                        st.name=name;
                        st.profiles=Some(profiles);
                        st.last_heartbeat=None;
                    }
                    MainCmd::RequestPunch(peer) => {
                        st.start_outgoing(&peer, true).await;
                    }
                    MainCmd::PublishInvite { code, space_id, expires_in } => {
                        for attempt in 0..4 {
                            if publish_invite(&mut st, code.clone(), space_id.clone(), expires_in).await {
                                break;
                            }
                            if attempt < 3 {
                                tokio::time::sleep(Duration::from_millis(150)).await;
                            }
                        }
                    }
                    MainCmd::ConsumeInvite(id) => {
                        for attempt in 0..5 {
                            if st.client.consume_invite(&mut st.session, &st.path, &id).await.is_ok() {
                                break;
                            }
                            if attempt < 4 {
                                tokio::time::sleep(Duration::from_millis(150)).await;
                            }
                        }
                    }
                }
            }
            done = done_rx.recv() => {
                let Some((tag, peer_id, result)) = done else { break; };
                st.pending_out.remove(&tag);
                let event = BgEvent::Punched {peer_id,result};
                if bg_tx.send(event).is_err() {
                    break;
                }
            }
            _ = ticker.tick() => {
                periodic(&mut st, &bg_tx, &done_tx).await;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::account::SignalRow;
    use onagents_core::wire::{
        CollaborationAction as Act, CollaborationControl as Control, HostRole,
    };
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::thread;

    #[derive(Default)]
    struct MockState {
        devices: BTreeMap<String, DeviceRow>,
        invites: Vec<InviteRow>,
        signals: Vec<SignalRow>,
        signal_posts: Vec<String>,
        wait_for_crossed_offers: bool,
        refresh_count: usize,
        consume_count: usize,
    }

    struct MockSupabase {
        url: String,
        state: Arc<Mutex<MockState>>,
        stop: Arc<AtomicBool>,
        handle: Option<thread::JoinHandle<()>>,
    }

    impl MockSupabase {
        fn start() -> Self {
            let listener = TcpListener::bind("127.0.0.1:0").unwrap();
            listener.set_nonblocking(true).unwrap();
            let url = format!("http://{}", listener.local_addr().unwrap());
            let state = Arc::new(Mutex::new(MockState::default()));
            let stop = Arc::new(AtomicBool::new(false));
            let st = state.clone();
            let sp = stop.clone();
            let handle = thread::spawn(move || {
                while !sp.load(Ordering::SeqCst) {
                    match listener.accept() {
                        Ok((stream, _)) => {
                            let st = st.clone();
                            thread::spawn(move || serve_conn(stream, st));
                        }
                        Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                            thread::sleep(Duration::from_millis(5));
                        }
                        Err(_) => break,
                    }
                }
            });
            Self {
                url,
                state,
                stop,
                handle: Some(handle),
            }
        }
    }

    impl Drop for MockSupabase {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::SeqCst);
            if let Some(h) = self.handle.take() {
                let _ = h.join();
            }
        }
    }

    fn http_reply(stream: &mut std::net::TcpStream, status: u16, body: &str) {
        let reason = match status {
            200 => "OK",
            201 => "Created",
            _ => "Bad Request",
        };
        let resp = format!(
            "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        let _ = stream.write_all(resp.as_bytes());
    }

    fn query_val<'a>(path: &'a str, key: &str) -> Option<&'a str> {
        let marker = format!("{key}=");
        let start = path.find(&marker)? + marker.len();
        let rest = &path[start..];
        Some(rest.split('&').next().unwrap_or(rest))
    }

    fn serve_conn(mut stream: std::net::TcpStream, state: Arc<Mutex<MockState>>) {
        // The listener polls for shutdown, the HTTP reader waits for data.
        stream.set_nonblocking(false).unwrap();
        let _ = stream.set_read_timeout(Some(Duration::from_secs(3)));
        let mut data = Vec::new();
        let mut buf = [0u8; 2048];
        let header_end = loop {
            if let Some(pos) = data.windows(4).position(|w| w == b"\r\n\r\n") {
                break pos + 4;
            }
            let Ok(n) = stream.read(&mut buf) else { return };
            if n == 0 {
                return;
            }
            data.extend_from_slice(&buf[..n]);
            if data.len() > 256 * 1024 {
                return;
            }
        };
        let head = String::from_utf8_lossy(&data[..header_end]).to_string();
        let mut lines = head.split("\r\n");
        let request_line = lines.next().unwrap_or("").to_owned();
        let mut content_len = 0usize;
        for line in lines {
            if let Some(v) = line
                .strip_prefix("Content-Length:")
                .or_else(|| line.strip_prefix("content-length:"))
            {
                content_len = v.trim().parse().unwrap_or(0);
            }
        }
        while data.len() < header_end + content_len {
            let Ok(n) = stream.read(&mut buf) else { break };
            if n == 0 {
                break;
            }
            data.extend_from_slice(&buf[..n]);
        }
        let body = &data[header_end..data.len().min(header_end + content_len)];
        let mut parts = request_line.split_whitespace();
        let method = parts.next().unwrap_or("");
        let path = parts.next().unwrap_or("");
        let mut st = state.lock().unwrap();
        if path.starts_with("/auth/v1/token") {
            st.refresh_count += 1;
            let out = serde_json::json!({
                "access_token": "at-refreshed",
                "refresh_token": "rt-rotated",
                "expires_in": 3600,
                "token_type": "bearer",
                "user": {"id": "user-1", "identities": [{"provider": "github"}]}
            })
            .to_string();
            drop(st);
            http_reply(&mut stream, 200, &out);
            return;
        }
        if path.starts_with("/rest/v1/agents") {
            drop(st);
            http_reply(&mut stream, 200, "[]");
            return;
        }
        if path.starts_with("/rest/v1/devices") {
            match method {
                "POST" => {
                    if let Ok(mut row) = serde_json::from_slice::<DeviceRow>(body) {
                        row.user_id = "user-1".into();
                        row.id = row.cert_sha256.clone();
                        if let Some(old) = st.devices.get(&row.id) {
                            row.iroh_endpoint_id = old.iroh_endpoint_id.clone();
                            row.iroh_binding_sig = old.iroh_binding_sig.clone();
                            row.iroh_key_version = old.iroh_key_version;
                        }
                        st.devices.insert(row.cert_sha256.clone(), row);
                    }
                    drop(st);
                    http_reply(&mut stream, 201, "");
                }
                "PATCH" => {
                    let id = query_val(path, "id").unwrap().trim_start_matches("eq.");
                    let row = st.devices.get_mut(id).unwrap();
                    let update: DeviceRow = serde_json::from_slice(body).unwrap();
                    row.iroh_binding_sig = update.iroh_binding_sig;
                    row.iroh_key_version = update.iroh_key_version;
                    row.iroh_endpoint_id = update.iroh_endpoint_id;
                    let out = serde_json::json!([{"id":id}]).to_string();
                    drop(st);
                    http_reply(&mut stream, 200, &out);
                }
                _ => {
                    let rows: Vec<&DeviceRow> = st.devices.values().collect();
                    let out = serde_json::to_string(&rows).unwrap();
                    drop(st);
                    http_reply(&mut stream, 200, &out);
                }
            }
            return;
        }
        if path.starts_with("/rest/v1/pairing_invites") {
            match method {
                "POST" => {
                    if let Ok(mut row) = serde_json::from_slice::<InviteRow>(body) {
                        row.id = format!("inv-{}", st.invites.len() + 1);
                        row.user_id = "user-1".into();
                        row.created_at = now_unix();
                        st.invites.push(row);
                    }
                    drop(st);
                    http_reply(&mut stream, 201, "");
                }
                "GET" => {
                    let rows: Vec<InviteRow> = st
                        .invites
                        .iter()
                        .filter(|i| i.consumed_at.is_none())
                        .cloned()
                        .collect();
                    let out = serde_json::to_string(&rows).unwrap();
                    drop(st);
                    http_reply(&mut stream, 200, &out);
                }
                "PATCH" => {
                    if let Some(target) = query_val(path, "id").and_then(|v| v.strip_prefix("eq."))
                    {
                        for inv in &mut st.invites {
                            if inv.id == target {
                                inv.consumed_at = Some(now_unix());
                            }
                        }
                        st.consume_count += 1;
                    }
                    drop(st);
                    http_reply(&mut stream, 200, "");
                }
                _ => {
                    drop(st);
                    http_reply(&mut stream, 400, "{}");
                }
            }
            return;
        }
        if path.starts_with("/rest/v1/punch_signals") {
            match method {
                "POST" => {
                    if let Ok(mut row) = serde_json::from_slice::<SignalRow>(body) {
                        let next = st.signals.iter().map(|r| r.id).max().unwrap_or(0) + 1;
                        row.id = next;
                        row.created_at = now_unix();
                        st.signal_posts.push(row.kind.clone());
                        st.signals.push(row);
                    }
                    drop(st);
                    http_reply(&mut stream, 201, "");
                }
                "GET" => {
                    if st.wait_for_crossed_offers && st.signal_posts.len() < 2 {
                        drop(st);
                        http_reply(&mut stream, 200, "[]");
                        return;
                    }
                    let target = query_val(path, "to_cert")
                        .and_then(|v| v.strip_prefix("eq."))
                        .unwrap_or("");
                    let now = now_unix();
                    let rows: Vec<SignalRow> = st
                        .signals
                        .iter()
                        .filter(|r| r.to_cert == target && r.expires_at > now)
                        .cloned()
                        .collect();
                    let out = serde_json::to_string(&rows).unwrap();
                    drop(st);
                    http_reply(&mut stream, 200, &out);
                }
                "DELETE" => {
                    if let Some(start) = path.find("id=in.(") {
                        let rest = &path[start + 7..];
                        let inner = rest.split(')').next().unwrap_or("");
                        let ids: BTreeSet<i64> =
                            inner.split(',').filter_map(|s| s.parse().ok()).collect();
                        st.signals.retain(|r| !ids.contains(&r.id));
                    }
                    drop(st);
                    http_reply(&mut stream, 200, "");
                }
                _ => {
                    drop(st);
                    http_reply(&mut stream, 400, "{}");
                }
            }
            return;
        }
        drop(st);
        http_reply(&mut stream, 404, "{}");
    }

    fn test_node(name: &str, tmp: &tempfile::TempDir) -> Links {
        let store = onagents_storage::HostStore::open(&tmp.path().join(name)).unwrap();
        let profile = DeviceProfile {
            name: name.into(),
            platform: "Linux".into(),
            ..Default::default()
        };
        let mut links = Links::open(Box::new(store), &profile).unwrap();
        links.set_test_bind("127.0.0.1:0".parse().unwrap());
        links
    }

    fn test_profile(name: &str) -> DeviceProfile {
        DeviceProfile {
            name: name.into(),
            platform: "Linux".into(),
            ..Default::default()
        }
    }

    fn test_session(
        mock: &MockSupabase,
        tag: &str,
        expired: bool,
    ) -> (SessionFile, PathBuf, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(format!("session-{tag}.json"));
        let now = now_unix();
        let session = SessionFile {
            provider: crate::account::LoginProvider::Github,
            supabase_url: mock.url.clone(),
            anon_key: "anon-test-key".into(),
            refresh_token: format!("rt-{tag}"),
            access_token: if expired {
                "stale-token".into()
            } else {
                "at-valid".into()
            },
            expires_at: if expired { now - 10 } else { now + 3600 },
            user_id: "user-1".into(),
        };
        session.save(&path).unwrap();
        (session, path, dir)
    }

    fn fast_config() -> SyncConfig {
        SyncConfig {
            stun_servers: Vec::new(),
            edge_whoami: false,
            stun_budget: Duration::from_millis(50),
            punch_budget: Duration::from_secs(3),
            heartbeat_interval: Duration::from_millis(200),
            signal_poll_interval: Duration::from_millis(80),
            pair_interval: Duration::from_millis(80),
            punch_cooldown: Duration::from_secs(2),
            bind_ip: Ipv4Addr::LOCALHOST,
            ..Default::default()
        }
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn expired_token_refreshes_and_persists_rotated_session_0600() {
        let mock = MockSupabase::start();
        let tmp_a = tempfile::tempdir().unwrap();
        let host = test_node("刷新设备", &tmp_a);
        let (session, path, _dir) = test_session(&mock, "refresh", true);
        let mut sync = AccountSync::open(
            &host,
            &test_profile("刷新设备"),
            session,
            &path,
            fast_config(),
        )
        .unwrap();
        let mut host = host;
        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            sync.tick(&mut host);
            if mock.state.lock().unwrap().refresh_count > 0 {
                tokio::time::sleep(Duration::from_millis(60)).await;
                sync.tick(&mut host);
            }
            if let Ok(loaded) = SessionFile::load(&path) {
                if loaded.access_token == "at-refreshed" {
                    assert_eq!(loaded.refresh_token, "rt-rotated");
                    #[cfg(unix)]
                    {
                        use std::os::unix::fs::PermissionsExt;
                        let mode = std::fs::metadata(&path).unwrap().permissions().mode();
                        assert_eq!(mode & 0o777, 0o600);
                    }
                    assert!(mock.state.lock().unwrap().refresh_count >= 1);
                    return;
                }
            }
            tokio::time::sleep(Duration::from_millis(30)).await;
        }
        panic!("session token refresh did not persist");
    }

    #[test]
    fn endpoint_key_is_scoped_to_account_and_project_not_token() {
        let mock = MockSupabase::start();
        let (mut session, path, _dir) = test_session(&mock, "desktop", false);
        let key = AccountSync::iroh_key_path(&path, &session);
        session.access_token = "rotated".into();
        assert_eq!(AccountSync::iroh_key_path(&path, &session), key);
        session.user_id = "different-account".into();
        assert_ne!(AccountSync::iroh_key_path(&path, &session), key);
        session.user_id = "user-1".into();
        session.supabase_url = "https://other.invalid".into();
        assert_ne!(AccountSync::iroh_key_path(&path, &session), key);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn iroh_mail_without_membership_respects_directory_pause() {
        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let account_node = |name: &str| {
            let db =
                onagents_storage::HostStore::open_account(&tmp.path().join(name), "owner").unwrap();
            let mut links = Links::open(Box::new(db), &test_profile(name)).unwrap();
            links.set_test_bind("127.0.0.1:0".parse().unwrap());
            links
        };
        let mut a = account_node("甲设备");
        let mut b = account_node("乙设备");
        let (sa, pa, _da) = test_session(&mock, "a", false);
        let (sb, pb, _db) = test_session(&mock, "b", false);

        use crate::{
            envelope::RelayKeyPair,
            live::{Channel, Delivery, Input, Presence},
        };
        let key_a = RelayKeyPair::generate().unwrap();
        let key_b = RelayKeyPair::generate().unwrap();
        let cfg = |key: &RelayKeyPair| SyncConfig {
            auto_join: false,
            auto_invite: false,
            relay_pubkey: Some(key.public_key_b64()),
            ..fast_config()
        };
        let mut sync_a =
            AccountSync::open(&a, &test_profile("甲设备"), sa, &pa, cfg(&key_a)).unwrap();
        let mut sync_b =
            AccountSync::open(&b, &test_profile("乙设备"), sb, &pb, cfg(&key_b)).unwrap();
        let first = a.view().host_id;
        let second = b.view().host_id;
        sync_a
            .mail
            .transport
            .as_ref()
            .unwrap()
            .test_route(sync_b.mail.transport.as_ref().unwrap());
        let deadline = Instant::now() + Duration::from_secs(12);
        while !sync_a.mail.allowed.contains_key(&second)
            || !sync_b.mail.allowed.contains_key(&first)
        {
            assert!(Instant::now() < deadline, "signed registration timeout");
            sync_a.tick(&mut a);
            sync_b.tick(&mut b);
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        async fn transfer(
            from: &AccountSync,
            to: &AccountSync,
            pin: &str,
            expected: &str,
            bytes: Vec<u8>,
        ) -> Vec<u8> {
            assert!(from.send_mail(pin, &bytes));
            let (sender, frame) = tokio::time::timeout(Duration::from_secs(4), async {
                loop {
                    if let Some(message) = to.receive_mail() {
                        break message;
                    }
                    tokio::time::sleep(Duration::from_millis(5)).await;
                }
            })
            .await
            .unwrap();
            assert_eq!(sender, expected);
            assert_eq!(bytes, frame);
            frame
        }
        let now = now_unix() as u64;
        let left = Channel {
            owner: "user-1",
            directory: &sync_a.directory(),
            keys: &sync_a.live_keys(),
            local: &key_a,
            now,
            accepts_tasks: false,
        };
        let right = Channel {
            owner: "user-1",
            directory: &sync_b.directory(),
            keys: &sync_b.live_keys(),
            local: &key_b,
            now,
            accepts_tasks: false,
        };
        let (mut sender, mut receiver) = (Presence::default(), Presence::default());
        let item = || Delivery {
            peer: &second,
            id: "91ee0000000000000000000000000000",
            kind: "agent-chat-v1",
            body: b"secret payload",
            expires: now + 120,
        };
        let probe = left
            .outgoing(&mut sender, item(), |r, b, e| a.sign_account_mail(r, b, e))
            .unwrap()
            .unwrap();
        let packet = transfer(&sync_a, &sync_b, &second, &first, probe).await;
        let Some(Input::ProbeReply(reply)) =
            right.incoming_from(&mut receiver, &packet, Some(&first), |r, d, e| {
                b.sign_account_mail(r, d, e)
            })
        else {
            panic!("expected signed reply")
        };
        let packet = transfer(&sync_b, &sync_a, &first, &second, reply).await;
        assert!(
            matches!(left.incoming_from(&mut sender,&packet,Some(&second),|r,d,e|a.sign_account_mail(r,d,e)),Some(Input::PeerReady(id)) if id==second)
        );
        let sealed = left
            .outgoing(&mut sender, item(), |r, d, e| a.sign_account_mail(r, d, e))
            .unwrap()
            .unwrap();
        assert!(!sealed.windows(item().body.len()).any(|w| w == item().body));
        let packet = transfer(&sync_a, &sync_b, &second, &first, sealed).await;
        assert!(right
            .incoming_from(&mut receiver, &packet, Some(&second), |r, d, e| b
                .sign_account_mail(r, d, e))
            .is_none());
        let Some(Input::Message(message)) =
            right.incoming_from(&mut receiver, &packet, Some(&first), |r, d, e| {
                b.sign_account_mail(r, d, e)
            })
        else {
            panic!("expected mail")
        };
        assert_eq!(message.body, item().body);
        let ack = right
            .receipt(&message, |r, d, e| b.sign_account_mail(r, d, e))
            .unwrap();
        let packet = transfer(&sync_b, &sync_a, &first, &second, ack).await;
        assert!(
            matches!(left.incoming_from(&mut sender,&packet,Some(&second),|r,d,e|a.sign_account_mail(r,d,e)),Some(Input::Receipt{from,id,kind}) if from==second && id==item().id && kind==item().kind)
        );
        assert_eq!(a.view().role(), HostRole::Standalone);
        assert_eq!(b.view().role(), HostRole::Standalone);
        assert!(mock.state.lock().unwrap().signal_posts.is_empty());
        sync_a.roster.pause();
        sync_a.mail.authorize(&sync_a.roster, &a);
        assert!(!sync_a.iroh_ready(&second));
        assert!(!sync_a.send_mail(&second, b"paused"));
    }
    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn two_standalone_devices_auto_pair_consume_invite_and_punch() {
        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let account_node = |name: &str| {
            let db =
                onagents_storage::HostStore::open_account(&tmp.path().join(name), "owner").unwrap();
            let mut links = Links::open(Box::new(db), &test_profile(name)).unwrap();
            links.set_test_bind("127.0.0.1:0".parse().unwrap());
            links
        };
        let mut a = account_node("甲设备");
        let mut b = account_node("乙设备");
        let (sa, pa, _da) = test_session(&mock, "a", false);
        let (sb, pb, _db) = test_session(&mock, "b", false);
        let pairing_cfg = || SyncConfig {
            punch_budget: Duration::from_secs(12),
            ..fast_config()
        };
        let mut sync_a =
            AccountSync::open(&a, &test_profile("甲设备"), sa, &pa, pairing_cfg()).unwrap();
        let mut sync_b =
            AccountSync::open(&b, &test_profile("乙设备"), sb, &pb, pairing_cfg()).unwrap();

        let deadline = Instant::now() + Duration::from_secs(60);
        let mut converged = false;
        while Instant::now() < deadline {
            sync_a.tick(&mut a);
            sync_b.tick(&mut b);
            a.tick().await;
            b.tick().await;
            tokio::time::sleep(Duration::from_millis(15)).await;
            let ra = a.view().role();
            let rb = b.view().role();
            let roles_ok = (ra == HostRole::Manager && rb == HostRole::Participant)
                || (ra == HostRole::Participant && rb == HostRole::Manager);
            if roles_ok
                && !a.view().space_id.is_empty()
                && a.view().space_id == b.view().space_id
                && sync_a.punched_attached > 0
                && sync_b.punched_attached > 0
                && sync_a.owned_cert_set().contains(&a.view().host_id)
                && sync_a.owned_cert_set().contains(&b.view().host_id)
                && mock.state.lock().unwrap().consume_count >= 1
            {
                converged = true;
                break;
            }
        }
        assert!(
            converged,
            "auto-pair/punch timed out: a={:?} b={:?} sa_notice={} sb_notice={} sa_att={} sb_att={} inv={:?}",
            a.view().role(),
            b.view().role(),
            sync_a.last_notice,
            sync_b.last_notice,
            sync_a.punched_attached,
            sync_b.punched_attached,
            mock.state.lock().unwrap().invites,
        );
        assert_ne!(a.view().space_id, "");
        assert_eq!(a.view().space_id, b.view().space_id);
        assert!(sync_a.owned_cert_set().contains(&a.view().host_id));
        assert!(sync_a.owned_cert_set().contains(&b.view().host_id));
        assert!(mock.state.lock().unwrap().consume_count >= 1);
        assert!(!a.punched_peer_ids().is_empty() || !b.punched_peer_ids().is_empty());
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn retirement_keeps_pairing_manual_with_account_discovery_active() {
        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let mut new = test_node("new", &tmp);
        let other = test_node("other", &tmp);
        let lost_id = other.view().host_id;
        new.control(&HostControl {
            expected_change: new.view().change,
            action: HostAction::RetireLostManager.into(),
            host_id: lost_id.clone(),
            ..Default::default()
        })
        .unwrap();
        let (session, path, _dir) = test_session(&mock, "new", false);
        let mut sync =
            AccountSync::open(&new, &test_profile("new"), session, &path, fast_config()).unwrap();
        assert!(sync.auto_join && sync.auto_invite);
        // A punch completion or account invite from before local retirement
        // must not re-establish the old relationship on the next tick.
        sync.join_punch = Some(JoinPunch {
            code: "old-offer".into(),
            manager_cert: lost_id.clone(),
            invite_id: "old-id".into(),
            started: Instant::now(),
            last_retry: Instant::now(),
        });
        sync.pending_consume = Some(("old-id".into(), lost_id.clone()));
        sync.tick(&mut new);
        assert!(sync.join_punch.is_none() && sync.pending_consume.is_none());
        let offer = HostControl {
            action: HostAction::CreateInvite.into(),
            expected_change: new.view().change,
            ..Default::default()
        };
        new.control(&offer).unwrap();
        let code = new.view().invitation;
        assert!(!code.is_empty());
        // The account heartbeat still registers this Host. Its local offer
        // must stay private throughout subsequent scheduling cycles.
        let end = Instant::now() + Duration::from_secs(2);
        while Instant::now() < end {
            sync.tick(&mut new);
            new.tick().await;
            tokio::time::sleep(Duration::from_millis(30)).await;
        }
        let st = mock.state.lock().unwrap();
        assert!(!st.devices.is_empty());
        assert!(st.invites.is_empty() && st.consume_count == 0);
        assert_eq!(new.view().invitation, code);
        assert!(new.view().pending.is_none() && new.view().peers.is_empty());
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn forged_signal_from_unknown_cert_is_dropped_without_punch_answer() {
        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let mut host = test_node("单机设备", &tmp);
        let (session, path, _dir) = test_session(&mock, "solo", false);
        let mut sync = AccountSync::open(
            &host,
            &test_profile("单机设备"),
            session,
            &path,
            fast_config(),
        )
        .unwrap();
        let local_id = host.view().host_id;
        {
            let mut st = mock.state.lock().unwrap();
            st.signals.push(SignalRow {
                id: 99,
                user_id: "user-1".into(),
                from_cert: "ab".repeat(32),
                to_cert: local_id,
                kind: "punch-offer".into(),
                body: serde_json::json!({
                    "session": "1".repeat(32),
                    "candidates": ["127.0.0.1:39999"]
                }),
                created_at: now_unix(),
                expires_at: now_unix() + 60,
            });
        }
        let deadline = Instant::now() + Duration::from_millis(1800);
        while Instant::now() < deadline {
            sync.tick(&mut host);
            host.tick().await;
            tokio::time::sleep(Duration::from_millis(30)).await;
        }
        let st = mock.state.lock().unwrap();
        assert!(!st.signal_posts.iter().any(|k| k == "punch-answer"));
        assert!(
            st.signals.iter().all(|r| r.id != 99),
            "forged signal was not cleaned up"
        );
        assert_eq!(sync.punched_attached, 0);
    }

    #[test]
    fn candidate_port_window_expands_only_public_ipv4_and_bounds_total() {
        let public: SocketAddrV4 = "203.0.113.7:5000".parse().unwrap();
        let private: SocketAddrV4 = "192.168.1.4:7000".parse().unwrap();
        let loopback: SocketAddrV4 = "127.0.0.1:8000".parse().unwrap();
        let expanded = expand_peer_candidates(&[public, private, loopback, public], 3);
        assert_eq!(&expanded[..3], &[public, private, loopback]);
        assert_eq!(expanded.iter().filter(|a| a.ip() == public.ip()).count(), 7);
        assert!(expanded.contains(&"203.0.113.7:4997".parse().unwrap()));
        assert!(expanded.contains(&"203.0.113.7:5003".parse().unwrap()));
        assert_eq!(
            expanded.iter().filter(|a| a.ip() == private.ip()).count(),
            1
        );

        let low: SocketAddrV4 = "203.0.113.9:1".parse().unwrap();
        let edge = expand_peer_candidates(&[low], 5);
        assert_eq!(edge.len(), 6);
        assert!(edge.iter().all(|a| a.port() != 0));
        let many: Vec<SocketAddrV4> = (0..64u16)
            .map(|i| SocketAddrV4::new(Ipv4Addr::new(203, 0, 113, 10), 10000 + i))
            .collect();
        assert!(expand_peer_candidates(&many, 16).len() <= MAX_EXPANDED_CANDIDATES);
    }

    #[test]
    fn activity_is_optional_coalesced_and_wakes_immediately() {
        use DeviceActivity::*;
        let (tx, rx) = watch::channel(ActivityIdle);
        let mut report = ActivityReporter::new(rx);
        let mut row = DeviceRow {
            last_seen_at: 100,
            ..Default::default()
        };
        let now = Instant::now();
        report.observe(Some(&row));
        assert!(!report.due(now));
        report.stamp(&mut row, now);
        let old = serde_json::to_value(&row).unwrap();
        assert!(old.get("activity").is_none() && old.get("activity_at").is_none());
        row.activity = Some("unknown".into());
        row.activity_at = Some(0);
        report.observe(Some(&row));
        assert!(report.due(now));
        report.stamp(&mut row, now);
        assert_eq!(row.activity.as_deref(), Some("idle"));
        assert_eq!(row.activity_at, Some(100));
        tx.send(ActivityBusy).unwrap();
        assert!(!report.due(now));
        let later = now + Duration::from_secs(2);
        assert!(report.due(later));
        report.stamp(&mut row, later);
        assert_eq!(row.activity.as_deref(), Some("busy"));
        tx.send(ActivitySuspending).unwrap();
        assert!(report.due(later));
        report.stamp(&mut row, later);
        assert_eq!(row.activity.as_deref(), Some("suspending"));
        tx.send(ActivityIdle).unwrap();
        assert!(report.due(later));
        report.stamp(&mut row, later);
        assert!(!report.due(later));
        report.observe(None);
        tx.send(ActivityBusy).unwrap();
        assert!(!report.due(later + Duration::from_secs(10)));
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn auto_punch_triggers_for_same_space_peer_without_lan_route() {
        let mock = MockSupabase::start();
        let local_cert = "11".repeat(32);
        let peer_cert = "22".repeat(32);
        {
            let mut m = mock.state.lock().unwrap();
            m.devices.insert(
                peer_cert.clone(),
                DeviceRow {
                    cert_sha256: peer_cert.clone(),
                    name: "跨网对端".into(),
                    platform: "Linux".into(),
                    endpoints: vec!["192.168.77.2:47719".into()],
                    space_id: "space-cross".into(),
                    last_seen_at: now_unix(),
                    revoked_at: None,
                    ..Default::default()
                },
            );
        }
        let client = SupabaseClient::new(&mock.url, "anon-test-key").unwrap();
        let (session, path, _dir) = test_session(&mock, "auto-cross", false);
        let mut st = BgState {
            activity: ActivityReporter::new(watch::channel(DeviceActivity::ActivityUnknown).1),
            profiles: None,
            client,
            session,
            path,
            config: fast_config(),
            local_cert: local_cert.clone(),
            name: "本端".into(),
            platform: "Linux".into(),
            snapshot: BgSnapshot {
                paused: false,
                space_id: "space-cross".into(),
                active_punch_peers: BTreeSet::new(),
            },
            owned_certs: BTreeSet::from([local_cert.clone(), peer_cert.clone()]),
            account_certs: BTreeSet::from([local_cert.clone(), peer_cert.clone()]),
            published_codes: BTreeSet::new(),
            pending_out: BTreeMap::new(),
            answered_offers: BTreeSet::new(),
            last_punch: BTreeMap::new(),
            last_heartbeat: None,
            last_signal_read: None,
            public_ip_cache: std::sync::Arc::new(std::sync::Mutex::new(PublicIpState::default())),
        };
        let (bg_tx, _bg_rx) = mpsc::unbounded_channel();
        let (done_tx, _done_rx) = mpsc::unbounded_channel();
        // `route_peers` does not exist on BgSnapshot: auto-punch must fire solely
        // from same-account same-space membership plus cooldown state.
        periodic(&mut st, &bg_tx, &done_tx).await;
        {
            let m = mock.state.lock().unwrap();
            let offers: Vec<_> = m
                .signals
                .iter()
                .filter(|s| s.kind == "punch-offer" && s.to_cert == peer_cert)
                .collect();
            assert_eq!(offers.len(), 1);
            assert_eq!(offers[0].from_cert, local_cert);
        }
        assert!(st.in_cooldown(&peer_cert));
        st.last_heartbeat = None;
        periodic(&mut st, &bg_tx, &done_tx).await;
        let m = mock.state.lock().unwrap();
        assert_eq!(
            m.signal_posts
                .iter()
                .filter(|k| *k == "punch-offer")
                .count(),
            1,
            "cooldown must prevent re-punching every heartbeat"
        );
    }

    #[tokio::test]
    async fn actual_udp_mapping_precedes_http_port_guess() {
        let server = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let sock = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let config = SyncConfig {
            stun_servers: vec![server.local_addr().unwrap().to_string()],
            ..SyncConfig::default()
        };
        let mapped: SocketAddrV4 = "198.51.100.4:41000".parse().unwrap();
        let echo = tokio::spawn(async move {
            let mut buf = [0u8; 128];
            let (len, from) = server.recv_from(&mut buf).await.unwrap();
            assert!(crate::punch::is_binding_request(&buf[..len]));
            let response = crate::punch::binding_response(mapped, buf[8..20].try_into().unwrap());
            server.send_to(&response, from).await.unwrap();
            from
        });
        let ip = Ipv4Addr::new(203, 0, 113, 8);
        let candidates = own_candidates(&sock, &config, Some(ip)).await;
        assert_eq!(candidates.first(), Some(&mapped));
        assert_eq!(echo.await.unwrap(), sock.local_addr().unwrap());
        assert!(candidates.contains(&SocketAddrV4::new(ip, sock.local_addr().unwrap().port())));
    }

    #[tokio::test]
    async fn crossed_punch_offers_select_one_socket_pair() {
        let mock = MockSupabase::start();
        // Deliver neither offer until both peers have sent one.
        mock.state.lock().unwrap().wait_for_crossed_offers = true;
        let tmp = tempfile::tempdir().unwrap();
        let mut first = test_node("甲设备", &tmp);
        let mut second = test_node("乙设备", &tmp);
        let (a, b) = (first.view().host_id, second.view().host_id);
        let mut cfg = fast_config();
        cfg.auto_invite = false;
        cfg.auto_join = false;
        cfg.auto_punch = false;
        let (sa, pa, _da) = test_session(&mock, "first", false);
        let (sb, pb, _db) = test_session(&mock, "second", false);
        let mut left =
            AccountSync::open(&first, &test_profile("甲设备"), sa, &pa, cfg.clone()).unwrap();
        let mut right = AccountSync::open(&second, &test_profile("乙设备"), sb, &pb, cfg).unwrap();
        let deadline = Instant::now() + Duration::from_secs(6);
        while !left.owned_cert_set().contains(&b) || !right.owned_cert_set().contains(&a) {
            assert!(Instant::now() < deadline);
            left.tick(&mut first);
            right.tick(&mut second);
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        left.request_punch(&b);
        right.request_punch(&a);
        while left.punched_attached == 0 || right.punched_attached == 0 {
            assert!(Instant::now() < deadline);
            left.tick(&mut first);
            right.tick(&mut second);
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        let state = mock.state.lock().unwrap();
        assert_eq!(
            state.signal_posts,
            ["punch-offer", "punch-offer", "punch-answer"]
        );
        assert_eq!(first.view().role(), HostRole::Standalone);
        assert_eq!(second.view().role(), HostRole::Standalone);
    }

    fn pub_agent(h: &mut Links) {
        let member = onagents_core::wire::Member {
            name: "余白".into(),
            instructions: "跨网私有协作指令".into(),
            avatar: 1,
        };
        h.update_agents(onagents_core::agents::workspace_agents(Some(&member), &[]))
            .unwrap();
        h.manage(&HostControl {
            action: HostAction::Collaborate.into(),
            expected_change: h.view().change,
            collaboration: Some(Control {
                action: Act::PublishAgent.into(),
                slot: "primary".into(),
                ..Default::default()
            }),
            ..Default::default()
        })
        .unwrap();
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn cross_nat_initial_pairing_and_exchange_over_punched_socket() {
        use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
        use onagents_cluster::wire::Invitation;
        use onagents_core::wire::DeliveryPhase;
        use prost::Message;

        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let mut a = test_node("跨网管理", &tmp);
        let mut b = test_node("跨网成员", &tmp);

        a.control(&HostControl {
            action: HostAction::CreateInvite.into(),
            expected_change: a.view().change,
            ..Default::default()
        })
        .unwrap();
        let orig = a.view().invitation.clone();
        let raw = URL_SAFE_NO_PAD
            .decode(orig.trim_start_matches("oa-space-1."))
            .unwrap();
        let mut invitation = Invitation::decode(raw.as_slice()).unwrap();
        // Unroutable public test-net address: strict LAN JoinSpace must refuse
        // it, so pairing and Exchange can only succeed via the punched socket.
        invitation.endpoint = "192.0.2.1:47719".into();
        let cross_code = format!(
            "oa-space-1.{}",
            URL_SAFE_NO_PAD.encode(invitation.encode_to_vec())
        );

        assert!(b
            .control(&HostControl {
                action: HostAction::JoinSpace.into(),
                invitation: cross_code.clone(),
                expected_change: b.view().change,
                ..Default::default()
            })
            .is_err());
        assert_eq!(b.view().role(), HostRole::Standalone);

        pub_agent(&mut a);

        let aid = a.view().host_id.clone();
        let bid = b.view().host_id.clone();
        let space = a.view().space_id.clone();
        {
            let mut m = mock.state.lock().unwrap();
            m.invites.push(InviteRow {
                id: "inv-cross".into(),
                user_id: "user-1".into(),
                manager_host_id: aid.clone(),
                space_id: space.clone(),
                code: cross_code.clone(),
                expires_at: now_unix() + 120,
                consumed_at: None,
                created_at: now_unix(),
            });
        }

        let (sa, pa, _da) = test_session(&mock, "cross-a", false);
        let (sb, pb, _db) = test_session(&mock, "cross-b", false);
        let cfg_a = SyncConfig {
            auto_join: false,
            auto_invite: false,
            punch_budget: Duration::from_secs(12),
            ..fast_config()
        };
        let cfg_b = SyncConfig {
            auto_join: true,
            auto_invite: false,
            punch_budget: Duration::from_secs(12),
            ..fast_config()
        };
        let mut sync_a = AccountSync::open(&a, &test_profile("跨网管理"), sa, &pa, cfg_a).unwrap();
        let mut sync_b = AccountSync::open(&b, &test_profile("跨网成员"), sb, &pb, cfg_b).unwrap();

        let deadline = Instant::now() + Duration::from_secs(60);
        let mut b_agent_published = false;
        let mut paired = false;
        while Instant::now() < deadline {
            sync_a.tick(&mut a);
            sync_b.tick(&mut b);
            a.tick().await;
            b.tick().await;
            if !b_agent_published && b.view().role() == HostRole::Participant {
                pub_agent(&mut b);
                b_agent_published = true;
            }
            if a.view().role() == HostRole::Manager
                && b.view().role() == HostRole::Participant
                && !a.view().space_id.is_empty()
                && a.view().space_id == b.view().space_id
                && a.route_peer_ids().contains(&bid)
                && b.route_peer_ids().contains(&aid)
                && sync_a.punched_attached > 0
                && sync_b.punched_attached > 0
                && mock.state.lock().unwrap().consume_count >= 1
            {
                paired = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        assert!(
            paired,
            "cross-NAT pairing timed out: a_role={:?} b_role={:?} a_space={} b_space={} a_routes={:?} b_routes={:?} a_att={} b_att={} a_notice={} b_notice={} sa_notice={} sb_notice={}",
            a.view().role(),
            b.view().role(),
            a.view().space_id,
            b.view().space_id,
            a.route_peer_ids(),
            b.route_peer_ids(),
            sync_a.punched_attached,
            sync_b.punched_attached,
            a.view().notice,
            b.view().notice,
            sync_a.last_notice,
            sync_b.last_notice,
        );
        assert!(mock.state.lock().unwrap().consume_count >= 1);

        // Deliver a real Exchange request from B to A; start_flight prefers the
        // punched endpoint for A's peer id and A's route for B is the punched
        // socket, so receipt on A proves the punched transport carries data.
        let view_b = b.view().collaboration.unwrap();
        let target_a = view_b.peers.iter().find(|p| p.host_id == aid).unwrap();
        let before: Vec<String> = view_b.entries.iter().map(|e| e.id.clone()).collect();
        let updated = b
            .manage(&HostControl {
                action: HostAction::Collaborate.into(),
                expected_change: b.view().change,
                collaboration: Some(Control {
                    action: Act::RequestWork.into(),
                    origin: view_b.local[0].address.clone(),
                    target: target_a.address.clone(),
                    text: "跨 NAT 打洞首次配对后的投递".into(),
                    ..Default::default()
                }),
                ..Default::default()
            })
            .unwrap();
        let entry_id = updated
            .collaboration
            .unwrap()
            .entries
            .into_iter()
            .find(|e| !before.contains(&e.id))
            .unwrap()
            .id;

        let exchange_deadline = Instant::now() + Duration::from_secs(45);
        let mut delivered = false;
        while Instant::now() < exchange_deadline {
            sync_a.tick(&mut a);
            sync_b.tick(&mut b);
            a.tick().await;
            b.tick().await;
            let on_a = a
                .view()
                .collaboration
                .and_then(|v| v.entries.into_iter().find(|e| e.id == entry_id))
                .is_some_and(|e| e.phase() == DeliveryPhase::AwaitingApproval);
            let on_b = b
                .view()
                .collaboration
                .and_then(|v| v.entries.into_iter().find(|e| e.id == entry_id))
                .is_some_and(|e| e.phase() == DeliveryPhase::AwaitingApproval);
            if on_a && on_b {
                delivered = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(15)).await;
        }
        assert!(delivered, "Exchange did not complete over punched route");
    }
}
