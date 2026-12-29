//! Non-blocking Supabase account sync, deterministic auto-pairing, and
//! NAT hole-punch coordination. Background tasks perform all HTTP/STUN/UDP
//! waits and communicate with the caller's `Links` over channels only.
use crate::account::{
    plan_auto_pair, DeviceRow, InviteRow, PairAction, PairContext, SessionFile, SupabaseClient,
};
use crate::links::Links;
use crate::punch::{
    discover_stun, local_ipv4_candidates, punch_udp, PunchedSocket, DEFAULT_STUN_SERVERS,
};
use onagents_core::wire::{DeviceProfile, HostAction, HostControl, HostRole};
use std::{
    collections::{BTreeMap, BTreeSet},
    io,
    net::{Ipv4Addr, SocketAddrV4},
    path::{Path, PathBuf},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::net::UdpSocket;
use tokio::sync::mpsc;
use tokio::task::JoinHandle;

const SIGNAL_TTL_SECS: i64 = 30;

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
    pub signal_poll_interval: Duration,
    pub pair_interval: Duration,
    pub punch_cooldown: Duration,
    pub auto_join: bool,
    pub auto_invite: bool,
    pub auto_punch: bool,
    pub bind_ip: Ipv4Addr,
}

impl Default for SyncConfig {
    fn default() -> Self {
        Self {
            stun_servers: DEFAULT_STUN_SERVERS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
            stun_budget: Duration::from_secs(2),
            punch_budget: Duration::from_secs(8),
            heartbeat_interval: Duration::from_secs(15),
            signal_poll_interval: Duration::from_secs(2),
            pair_interval: Duration::from_millis(500),
            punch_cooldown: Duration::from_secs(20),
            auto_join: true,
            auto_invite: true,
            auto_punch: true,
            bind_ip: Ipv4Addr::UNSPECIFIED,
        }
    }
}

struct BgSnapshot {
    space_id: String,
    active_punch_peers: BTreeSet<String>,
    route_peers: BTreeSet<String>,
}

enum MainCmd {
    Bridge {
        method: String,
        path: String,
        body: Option<serde_json::Value>,
        reply: tokio::sync::oneshot::Sender<Result<serde_json::Value, String>>,
    },
    Snapshot(BgSnapshot),
    RequestPunch(String),
    PublishInvite {
        code: String,
        space_id: String,
        expires_in: u32,
    },
    ConsumeInvite(String),
}

enum BgEvent {
    Directory {
        owned_certs: BTreeSet<String>,
        devices: Vec<DeviceRow>,
        invites: Vec<InviteRow>,
    },
    Punched {
        peer_id: String,
        socket: Option<std::net::UdpSocket>,
        peer: Option<SocketAddrV4>,
    },
}

type PunchDone = (String, String, io::Result<PunchedSocket>);

struct PendingOut {
    peer_cert: String,
    socket: Option<UdpSocket>,
    created: Instant,
    answered: bool,
}

pub struct AccountSync {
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
    next_pair: Instant,
    retry_after: Option<Instant>,
    pub punched_attached: u64,
    pub last_notice: String,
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
        let state = BgState {
            client,
            session,
            path: session_path.to_path_buf(),
            config: config.clone(),
            local_cert: local_cert.clone(),
            name: profile.name.clone(),
            platform: profile.platform.clone(),
            snapshot: BgSnapshot {
                space_id: String::new(),
                active_punch_peers: BTreeSet::new(),
                route_peers: BTreeSet::new(),
            },
            owned_certs: BTreeSet::new(),
            published_codes: BTreeSet::new(),
            pending_out: BTreeMap::new(),
            answered_offers: BTreeSet::new(),
            last_punch: BTreeMap::new(),
            last_heartbeat: None,
            last_poll: None,
        };
        let worker = tokio::spawn(run_bg(state, main_rx, event_tx));
        Ok(Self {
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
            next_pair: Instant::now(),
            retry_after: None,
            punched_attached: 0,
            last_notice: String::new(),
        })
    }

    pub fn owned_cert_set(&self) -> &BTreeSet<String> {
        &self.owned_certs
    }

    pub fn request_punch(&mut self, peer_cert: &str) {
        self.manual_punch.insert(peer_cert.to_owned());
    }

    /// Non-blocking authenticated bridge through the single background session
    /// owner. Shares token refresh with AccountSync so refresh tokens never race.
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
        while let Ok(event) = self.event_rx.try_recv() {
            match event {
                BgEvent::Directory {
                    owned_certs,
                    devices,
                    invites,
                } => {
                    self.owned_certs = owned_certs;
                    self.devices = devices;
                    self.invites = invites;
                }
                BgEvent::Punched {
                    peer_id,
                    socket,
                    peer,
                } => {
                    if let (Some(socket), Some(peer)) = (socket, peer) {
                        match links.attach_punched_by_id(socket, peer, &peer_id) {
                            Ok(()) => self.punched_attached += 1,
                            Err(err) => self.last_notice = err,
                        }
                    } else {
                        self.last_notice = "NAT 打洞超时，已保留局域网直连路径。".into();
                    }
                }
            }
        }
        for peer in std::mem::take(&mut self.manual_punch) {
            let _ = self.main_tx.send(MainCmd::RequestPunch(peer));
        }
        let now = Instant::now();
        if now < self.next_pair || self.retry_after.is_some_and(|at| now < at) {
            return;
        }
        self.next_pair = now + self.pair_interval;
        self.sync_pairs(links);
    }

    fn sync_pairs(&mut self, links: &mut Links) {
        let view = links.view();
        let _ = self.main_tx.send(MainCmd::Snapshot(BgSnapshot {
            space_id: view.space_id.clone(),
            active_punch_peers: links.punched_peer_ids().into_iter().collect(),
            route_peers: links.route_peer_ids(),
        }));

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
            offer_waiting_for_peer: !view.invitation.is_empty(),
            local_host_id: &view.host_id,
            auto_join: self.auto_join,
            auto_invite: self.auto_invite,
            needs_invite: unlinked_other,
            pending_candidate_id: pending_id,
            owned_certs: &all_owned,
            available_invites: &invites,
            now_epoch: now_unix(),
        };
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
                let cmd = HostControl {
                    action: HostAction::JoinSpace.into(),
                    invitation: code.clone(),
                    expected_change: view.change.clone(),
                    ..Default::default()
                };
                if let Err(err) = links.control(&cmd) {
                    self.retry_after = Some(Instant::now() + Duration::from_secs(5));
                    self.last_notice = err;
                    return;
                }
                if let Some(inv) = self.invites.iter().find(|inv| inv.code == code) {
                    if !inv.id.is_empty() && self.consumed.insert(inv.id.clone()) {
                        let _ = self.main_tx.send(MainCmd::ConsumeInvite(inv.id.clone()));
                    }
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

struct BgState {
    client: SupabaseClient,
    session: SessionFile,
    path: PathBuf,
    config: SyncConfig,
    local_cert: String,
    name: String,
    platform: String,
    snapshot: BgSnapshot,
    owned_certs: BTreeSet<String>,
    published_codes: BTreeSet<String>,
    pending_out: BTreeMap<String, PendingOut>,
    answered_offers: BTreeSet<String>,
    last_punch: BTreeMap<String, Instant>,
    last_heartbeat: Option<Instant>,
    last_poll: Option<Instant>,
}

async fn own_candidates(sock: &UdpSocket, config: &SyncConfig) -> Vec<SocketAddrV4> {
    let Ok(local) = sock.local_addr() else {
        return Vec::new();
    };
    let stun = if config.stun_servers.is_empty() {
        Vec::new()
    } else {
        discover_stun(sock, &config.stun_servers, config.stun_budget).await
    };
    let mut out = stun;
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
    budget: Duration,
    tag: String,
    peer: String,
    done_tx: &mpsc::UnboundedSender<PunchDone>,
) {
    let done_tx = done_tx.clone();
    tokio::spawn(async move {
        let result = punch_udp(socket, &candidates, budget).await;
        let _ = done_tx.send((tag, peer, result));
    });
}

impl BgState {
    fn in_cooldown(&self, peer: &str) -> bool {
        let now = Instant::now();
        self.last_punch
            .get(peer)
            .is_some_and(|at| now.duration_since(*at) < self.config.punch_cooldown)
            || self.pending_out.values().any(|p| {
                p.peer_cert == peer && now.duration_since(p.created) < self.config.punch_cooldown
            })
    }

    async fn start_outgoing(&mut self, peer: &str) {
        if peer == self.local_cert.as_str()
            || !self.owned_certs.contains(peer)
            || self.in_cooldown(peer)
        {
            return;
        }
        let Ok(sock) = UdpSocket::bind((self.config.bind_ip, 0)).await else {
            return;
        };
        let cands = own_candidates(&sock, &self.config).await;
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
        if row.expires_at <= now_unix()
            || row.to_cert != self.local_cert
            || !self.owned_certs.contains(&row.from_cert)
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
                let dedupe = format!("{}:{sid}", row.from_cert);
                if self.answered_offers.contains(&dedupe) {
                    return;
                }
                if self.answered_offers.len() >= 1024 {
                    self.answered_offers.clear();
                }
                self.answered_offers.insert(dedupe);
                let Ok(sock) = UdpSocket::bind((self.config.bind_ip, 0)).await else {
                    return;
                };
                let my_cands = own_candidates(&sock, &self.config).await;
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
                spawn_punch(
                    sock,
                    peer_cands,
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

async fn publish_invite(st: &mut BgState, code: String, space_id: String, expires_in: u32) {
    if !st.published_codes.insert(code.clone()) {
        return;
    }
    let row = InviteRow {
        id: String::new(),
        user_id: String::new(),
        manager_host_id: st.local_cert.clone(),
        space_id,
        code,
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
        if st.published_codes.len() > 64 {
            st.published_codes.clear();
        }
    } else {
        st.published_codes.remove(&row.code);
    }
}

async fn periodic(
    st: &mut BgState,
    bg_tx: &mpsc::UnboundedSender<BgEvent>,
    done_tx: &mpsc::UnboundedSender<PunchDone>,
) {
    if st
        .client
        .access_token(&mut st.session, &st.path)
        .await
        .is_err()
    {
        return;
    }
    let now = Instant::now();
    if st
        .last_heartbeat
        .is_none_or(|at| now.duration_since(at) >= st.config.heartbeat_interval)
    {
        st.last_heartbeat = Some(now);
        let mut endpoints: Vec<String> = local_ipv4_candidates(47719)
            .into_iter()
            .map(|a| a.to_string())
            .collect();
        if st.config.bind_ip.is_loopback() {
            endpoints.push("127.0.0.1:47719".into());
        }
        let row = DeviceRow {
            cert_sha256: st.local_cert.clone(),
            name: st.name.clone(),
            platform: st.platform.clone(),
            endpoints,
            space_id: st.snapshot.space_id.clone(),
            last_seen_at: now_unix(),
            ..Default::default()
        };
        let _ = st
            .client
            .upsert_device(&mut st.session, &st.path, &row)
            .await;
        let devices = st.client.list_devices(&mut st.session, &st.path).await;
        let invites = st.client.list_invites(&mut st.session, &st.path).await;
        if let Ok(devices) = devices {
            st.owned_certs = devices
                .iter()
                .filter(|d| d.revoked_at.is_none() && d.cert_sha256.len() == 64)
                .map(|d| d.cert_sha256.clone())
                .collect();
            st.owned_certs.insert(st.local_cert.clone());
            let invites = invites.unwrap_or_default();
            let _ = bg_tx.send(BgEvent::Directory {
                owned_certs: st.owned_certs.clone(),
                devices: devices.clone(),
                invites: invites.clone(),
            });
            if st.config.auto_punch && !st.snapshot.space_id.is_empty() {
                let targets: Vec<String> = devices
                    .iter()
                    .filter(|d| {
                        d.revoked_at.is_none()
                            && d.cert_sha256 != st.local_cert
                            && d.space_id == st.snapshot.space_id
                            && st.owned_certs.contains(&d.cert_sha256)
                            && st.snapshot.route_peers.contains(&d.cert_sha256)
                            && !st.snapshot.active_punch_peers.contains(&d.cert_sha256)
                    })
                    .map(|d| d.cert_sha256.clone())
                    .collect();
                for peer in targets {
                    if !st.in_cooldown(&peer) {
                        st.start_outgoing(&peer).await;
                    }
                }
            }
        }
    }
    if st
        .last_poll
        .is_none_or(|at| now.duration_since(at) >= st.config.signal_poll_interval)
    {
        st.last_poll = Some(now);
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
                        let res = st.client.bridge_request(&method, &path, body, &mut st.session, &st.path).await;
                        let _ = reply.send(res);
                    }
                    MainCmd::Snapshot(snap) => st.snapshot = snap,
                    MainCmd::RequestPunch(peer) => {
                        if st.owned_certs.contains(&peer) {
                            st.start_outgoing(&peer).await;
                        }
                    }
                    MainCmd::PublishInvite { code, space_id, expires_in } => {
                        publish_invite(&mut st, code, space_id, expires_in).await;
                    }
                    MainCmd::ConsumeInvite(id) => {
                        let _ = st.client.consume_invite(&mut st.session, &st.path, &id).await;
                    }
                }
            }
            done = done_rx.recv() => {
                let Some((tag, peer_id, result)) = done else { break; };
                st.pending_out.remove(&tag);
                let event = match result {
                    Ok(punched) => BgEvent::Punched {
                        peer_id,
                        socket: Some(punched.socket),
                        peer: Some(punched.peer),
                    },
                    Err(_) => BgEvent::Punched {
                        peer_id,
                        socket: None,
                        peer: None,
                    },
                };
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
        if path.starts_with("/rest/v1/devices") {
            match method {
                "POST" => {
                    if let Ok(mut row) = serde_json::from_slice::<DeviceRow>(body) {
                        row.user_id = "user-1".into();
                        st.devices.insert(row.cert_sha256.clone(), row);
                    }
                    drop(st);
                    http_reply(&mut stream, 201, "");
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

    #[tokio::test(flavor = "multi_thread", worker_threads = 4)]
    async fn two_standalone_devices_auto_pair_consume_invite_and_punch() {
        let mock = MockSupabase::start();
        let tmp = tempfile::tempdir().unwrap();
        let mut a = test_node("甲设备", &tmp);
        let mut b = test_node("乙设备", &tmp);
        let mut published: BTreeSet<String> = BTreeSet::new();
        let (sa, pa, _da) = test_session(&mock, "a", false);
        let (sb, pb, _db) = test_session(&mock, "b", false);
        let mut sync_a =
            AccountSync::open(&a, &test_profile("甲设备"), sa, &pa, fast_config()).unwrap();
        let mut sync_b =
            AccountSync::open(&b, &test_profile("乙设备"), sb, &pb, fast_config()).unwrap();

        let deadline = Instant::now() + Duration::from_secs(25);
        let mut converged = false;
        while Instant::now() < deadline {
            for h in [&mut a, &mut b] {
                let hid = h.view().host_id;
                if h.view().role() != HostRole::Standalone && !published.contains(&hid) {
                    let member = onagents_core::wire::Member {
                        name: "余白".into(),
                        instructions: "协作".into(),
                        avatar: 1,
                    };
                    if h.update_agents(onagents_core::agents::workspace_agents(Some(&member), &[]))
                        .is_ok()
                    {
                        let change = h.view().change;
                        if h.manage(&HostControl {
                            action: HostAction::Collaborate.into(),
                            expected_change: change,
                            collaboration: Some(Control {
                                action: Act::PublishAgent.into(),
                                slot: "primary".into(),
                                ..Default::default()
                            }),
                            ..Default::default()
                        })
                        .is_ok()
                        {
                            published.insert(hid);
                        }
                    }
                }
            }
            for _ in 0..4 {
                sync_a.tick(&mut a);
                sync_b.tick(&mut b);
                a.tick().await;
                b.tick().await;
                tokio::time::sleep(Duration::from_millis(15)).await;
            }
            let ra = a.view().role();
            let rb = b.view().role();
            let roles_ok = (ra == HostRole::Manager && rb == HostRole::Participant)
                || (ra == HostRole::Participant && rb == HostRole::Manager);
            if roles_ok
                && !a.view().space_id.is_empty()
                && a.view().space_id == b.view().space_id
                && sync_a.punched_attached > 0
                && sync_b.punched_attached > 0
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
}
