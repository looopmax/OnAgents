//! Optional LAN membership and direct messaging. Only the authenticated
//! local embedding can publish an agent or authorize use of the model.
mod control;
pub mod mail;
mod mesh;
mod punch;
mod reconcile;
mod recovery;
pub use onagents_cluster::mailbox::Reservation;
mod tls;
mod transport;

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use onagents_cluster::{
    agents::{Catalog, Routes},
    fingerprint,
    mailbox::Mailbox,
    peer, valid_profile, valid_space,
    wire::{
        request::Action, response::Status, Claim, Invitation, Presence, Profile, Request, Response,
    },
    Binding, Book, Repository, INVALID, PROTOCOL,
};
use onagents_core::wire::{
    DeviceProfile, HostAction, HostControl, HostDirectory, HostLinkIssue, HostRole, LinkedHost,
};
use prost::Message;
use std::{
    collections::BTreeMap,
    net::{Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket},
    sync::Weak,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use transport::{Client, Server};

const PORT: u16 = 47719;
const PREFIX: &str = "oa-space-1.";
const MAX_CODE: usize = 2048;
const WINDOW: Duration = Duration::from_secs(120);
const ONLINE: Duration = Duration::from_secs(7);
const BAD_CODE: &str = "邀请无效或已过期，请从管理设备重新获取。";
const NO_ROUTE: &str = "当前没有可用的局域网地址，请检查网络。";
const ROUTE_RETAINED: &str = "未能在新地址验证管理设备，已保留原连接地址。";
const BAD_ADDRESS: &str = "请输入管理设备当前显示的局域网 IPv4 地址。";
const DIRECTORY_ONLY: &str = "当前管理设备仅支持设备目录，请升级后再开放跨设备协作。";
const DELIVERY_VERSION: u32 = 1;
const STALE: &str = "设备关联状态已变化，请刷新后重试。";

fn allowed(ip: Ipv4Addr, loopback: bool) -> bool {
    if loopback {
        ip.is_loopback()
    } else {
        ip.is_private() || ip.is_link_local()
    }
}

fn route() -> Result<SocketAddrV4, String> {
    // The OS picks an interface without sending a datagram.
    let sock = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).map_err(|_| NO_ROUTE)?;
    if sock.connect((super::GROUP, PORT)).is_ok() {
        if let Ok(SocketAddr::V4(local)) = sock.local_addr() {
            if allowed(*local.ip(), false) {
                return Ok(SocketAddrV4::new(*local.ip(), PORT));
            }
        }
        return Err(NO_ROUTE.into());
    }
    // A private LAN may have neither a gateway nor a multicast route.
    // With no OS preference, refuse to guess between multiple interfaces.
    let interfaces = if_addrs::get_if_addrs().map_err(|_| NO_ROUTE)?;
    only_lan(interfaces.into_iter().filter_map(|iface| match iface.ip() {
        std::net::IpAddr::V4(ip) if iface.is_oper_up() && !iface.is_loopback() => Some(ip),
        _ => None,
    }))
}

fn only_lan(ips: impl Iterator<Item = Ipv4Addr>) -> Result<SocketAddrV4, String> {
    let mut candidates = ips.filter(|ip| allowed(*ip, false));
    let selected = candidates.next().ok_or(NO_ROUTE)?;
    if candidates.any(|other| other != selected) {
        return Err("找到多个局域网地址，无法确定要使用的网络。".into());
    }
    Ok(SocketAddrV4::new(selected, PORT))
}

fn random<const N: usize>() -> Result<[u8; N], String> {
    let mut bytes = [0; N];
    getrandom::getrandom(&mut bytes).map_err(|_| "无法生成安全的设备凭据。")?;
    Ok(bytes)
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

struct Report {
    at: Instant,
    profile: Profile,
    session: Weak<()>,
    route: Option<onagents_cluster::wire::Route>,
}

impl Report {
    fn fresh(&self) -> bool {
        self.session.strong_count() != 0 && self.at.elapsed() < ONLINE
    }
}

struct Offer {
    invitation: Invitation,
    candidate: Option<Binding>,
    proof: Option<Report>,
    deadline: Instant,
}

struct Joining {
    owner: Binding,
    retired_manager_id: String,
    space: String,
    endpoint: String,
    // Authenticated NAT-punched peer address. When set, Claim and Presence
    // bypass LAN address validation and use the punched QUIC endpoint keyed
    // by the manager's certificate fingerprint in `punch_endpoints`.
    punch_remote: Option<SocketAddrV4>,
    ticket: Option<Vec<u8>>,
    deadline: Instant,
}

struct RouteProbe {
    endpoint: String,
    deadline: Instant,
}

pub struct Links {
    key: tls::Key,
    store: Box<dyn Repository>,
    book: Book,
    mailbox: Mailbox,
    retirement: Option<reconcile::Retirement>,
    catalog: Option<Catalog>,
    mesh: mesh::Mesh,
    directory_only: bool,
    profile: Profile,
    session: String,
    change: u64,
    offer: Option<Offer>,
    joining: Option<Joining>,
    server: Option<Server>,
    punch_endpoints: BTreeMap<String, punch::Lane>,
    #[cfg(test)]
    punched_received: usize,
    client: Client,
    live: BTreeMap<String, Report>,
    last_sync: Option<Instant>,
    directory: Vec<LinkedHost>,
    next: Instant,
    next_route_check: Instant,
    route_probe: Option<RouteProbe>,
    last_hint: Option<(Instant, usize)>,
    failures: u32,
    issue: HostLinkIssue,
    notice: String,
    // Test networks may explicitly select a loopback interface. Production
    // never accepts loopback or a public address from an invitation.
    bind: Option<SocketAddrV4>,
}

impl Links {
    pub fn open(mut store: Box<dyn Repository>, device: &DeviceProfile) -> Result<Self, String> {
        let registration = match store.load()? {
            Some(saved) => saved,
            None => {
                let reg = tls::generate()?;
                store.initialize(&reg)?;
                reg
            }
        };
        let (key, book) = tls::Key::from_registration(registration)?;
        let mut mailbox = store.read_mailbox()?.unwrap_or_default();
        mailbox.validate(&book)?;
        let original = mailbox.clone();
        mailbox.reconcile(&book, None, &Routes::default(), mesh::now(), true);
        if mailbox != original {
            store.save_mailbox(None, &mailbox)?;
        }
        let profile = Profile {
            name: device.name.clone(),
            platform: device.platform.clone(),
            model_ready: false,
        };
        if !valid_profile(&profile) {
            return Err(INVALID.into());
        }
        Ok(Self {
            key,
            mailbox,
            retirement: None,
            catalog: None,
            mesh: mesh::Mesh::default(),
            directory_only: false,
            store,
            book,
            profile,
            session: format!("{:032x}", u128::from_be_bytes(random()?)),
            change: 0,
            offer: None,
            joining: None,
            server: None,
            punch_endpoints: BTreeMap::new(),
            #[cfg(test)]
            punched_received: 0,
            client: Client::default(),
            live: BTreeMap::new(),
            last_sync: None,
            directory: Vec::new(),
            next: Instant::now(),
            next_route_check: Instant::now(),
            route_probe: None,
            last_hint: None,
            failures: 0,
            issue: HostLinkIssue::NoLinkIssue,
            notice: String::new(),
            bind: None,
        })
    }

    pub fn update_device(&mut self, device: &DeviceProfile) {
        let profile = Profile {
            name: device.name.clone(),
            platform: device.platform.clone(),
            model_ready: self.profile.model_ready,
        };
        if valid_profile(&profile) {
            self.profile = profile
        }
    }

    pub fn set_model_ready(&mut self, ready: bool) {
        self.profile.model_ready = ready;
    }

    fn token(&self) -> String {
        format!("{}-{}", self.session, self.change)
    }

    fn remote(&self, value: &str) -> Result<SocketAddrV4, String> {
        let addr = value.parse::<SocketAddrV4>().map_err(|_| BAD_CODE)?;
        let local = self.bind.is_some_and(|a| a.ip().is_loopback());
        if !allowed(*addr.ip(), local) || (addr.port() != PORT && !local) || addr.port() == 0 {
            return Err(BAD_CODE.into());
        }
        Ok(addr)
    }

    fn manager_address(&self) -> Option<String> {
        match self.book.role() {
            HostRole::Manager => self.server.as_ref()?.address().ok(),
            HostRole::Participant => Some(self.book.endpoint.clone()),
            _ => None,
        }
    }

    fn endpoint(&self) -> &str {
        self.route_probe
            .as_ref()
            .map_or(&self.book.endpoint, |probe| &probe.endpoint)
    }

    // A changing IP is not a new identity. Never keep listening on a stale
    // interface or reuse an invitation for a different local address.
    fn refresh_listener(&mut self) {
        if self.bind.is_some() || self.server.is_none() || Instant::now() < self.next_route_check {
            return;
        }
        self.next_route_check = Instant::now() + Duration::from_secs(3);
        if let Ok(addr) = self.listen_address() {
            if self.server.as_ref().and_then(|s| s.address().ok()).as_ref()
                == Some(&addr.to_string())
            {
                return;
            }
        }
        self.stop_transient();
        self.change += 1;
        if self.book.role() == HostRole::Manager {
            self.notice = "局域网地址已变更，请在其他设备上更新地址。".into();
        }
    }

    fn server_config(&self) -> Result<quinn::ServerConfig, String> {
        if self.book.role() == HostRole::Manager {
            self.key.server(
                &self.book,
                self.offer.is_some(),
                self.offer.as_ref().and_then(|o| o.candidate.as_ref()),
            )
        } else {
            let manager = &self
                .book
                .binding(&self.book.manager_id)
                .ok_or(INVALID)?
                .certificate;
            self.key.listener(
                std::iter::once(manager.as_slice()).chain(
                    self.mesh
                        .routes
                        .live()
                        .filter(|(id, _)| *id != &self.book.manager_id)
                        .map(|(_, r)| r.certificate.as_slice()),
                ),
                false,
            )
        }
    }

    fn configure(&mut self) -> Result<(), String> {
        if !self.needs_listener() {
            self.server = None;
            if let Ok(config) = self.server_config() {
                for lane in self.punch_endpoints.values() {
                    lane.server.configure(config.clone());
                }
            }
            return Ok(());
        }
        let config = self.server_config()?;
        for lane in self.punch_endpoints.values() {
            lane.server.configure(config.clone());
        }
        if let Some(server) = &self.server {
            server.configure(config)
        } else {
            match self.listen_address() {
                Ok(addr) => self.server = Some(Server::bind(addr, config)?),
                Err(_err)
                    if self.book.role() == HostRole::Participant
                        && self.punch_endpoints.contains_key(&self.book.manager_id) =>
                {
                    self.server = None;
                    return Ok(());
                }
                Err(err) => return Err(err),
            }
        }
        Ok(())
    }

    fn local_issue(reason: &str) -> HostLinkIssue {
        match reason {
            NO_ROUTE => HostLinkIssue::LinkNoRoute,
            transport::UDP_DENIED => HostLinkIssue::LinkUdpDenied,
            _ => HostLinkIssue::NoLinkIssue,
        }
    }

    fn reconfigure(&mut self) {
        if let Err(message) = self.configure() {
            self.server = None;
            self.issue = Self::local_issue(&message);
            self.notice = message;
            self.next_route_check = Instant::now() + Duration::from_secs(3);
        }
    }

    fn fresh(&self, id: &str) -> Option<Profile> {
        self.live
            .get(id)
            .filter(|report| report.fresh())
            .map(|report| report.profile.clone())
    }

    pub(crate) fn requires_manual_pairing(&self) -> bool {
        self.book.requires_manual_pairing()
    }

    pub fn view(&self) -> HostDirectory {
        let ip = |endpoint: Option<&str>| {
            endpoint
                .and_then(|s| self.remote(s).ok())
                .map(|addr| addr.ip().to_string())
                .unwrap_or_default()
        };
        let mut view = HostDirectory {
            manager_address: ip(self.manager_address().as_deref()),
            checking_address: ip(self
                .route_probe
                .as_ref()
                .map(|probe| probe.endpoint.as_str())),
            host_id: self.book.local_id.clone(),
            role: self.book.role() as i32,
            space_id: self.book.space_id.clone(),
            manager_id: self.book.manager_id.clone(),
            trust_version: self.book.trust_version,
            paused: self.book.paused,
            change: self.token(),
            notice: if self.retirement.is_some() {
                format!("{} 已停止失效任务，正在重试保存。", self.notice)
            } else if self.directory_only && self.notice.is_empty() && !self.book.paused {
                DIRECTORY_ONLY.into()
            } else {
                self.notice.clone()
            },
            supports_link_retry: true,
            supports_manager_retirement: true,
            supports_manager_recovery: true,
            recovery_manager_id: self.book.recovery_manager_id().into(),
            requires_manual_pairing: self.book.requires_manual_pairing(),
            retired_manager_id: self.book.latest_retired_manager().into(),
            link_issue: if self.book.paused || self.notice.is_empty() || self.retirement.is_some() {
                HostLinkIssue::NoLinkIssue
            } else {
                self.issue
            } as i32,
            collaboration: self.collaboration_view(),
            ..Default::default()
        };
        if self.book.role() == HostRole::Participant
            && !self.book.paused
            && self.last_sync.is_some_and(|t| t.elapsed() < ONLINE)
        {
            view.peers = self.directory.clone();
        } else {
            view.peers = self
                .book
                .cached()
                .map(|row| {
                    self.fresh(&row.host_id)
                        .map(|p| peer(&row.host_id, &p, true))
                        .unwrap_or_else(|| row.clone())
                })
                .collect();
        }
        view.peers.sort_by_key(|p| {
            (
                p.host_id != view.manager_id,
                !p.online,
                p.name.clone(),
                p.host_id.clone(),
            )
        });
        let seconds = |end: Instant| {
            end.saturating_duration_since(Instant::now())
                .as_secs()
                .saturating_add(1)
                .min(120) as u32
        };
        if let Some(offer) = &self.offer {
            view.seconds_left = seconds(offer.deadline);
            if offer.candidate.is_none() {
                view.invitation = format!(
                    "{PREFIX}{}",
                    URL_SAFE_NO_PAD.encode(offer.invitation.encode_to_vec())
                );
            } else if let (Some(b), Some(proof)) = (&offer.candidate, &offer.proof) {
                if proof.fresh() {
                    view.pending = Some(peer(&b.id(), &proof.profile, true))
                }
            }
        }
        if let Some(join) = &self.joining {
            view.role = HostRole::Joining.into();
            view.manager_id = join.owner.id();
            view.space_id.clone_from(&join.space);
            view.seconds_left = seconds(join.deadline);
        }
        view
    }

    fn expire(&mut self) {
        if let Some(offer) = &mut self.offer {
            if offer.proof.as_ref().is_some_and(|proof| !proof.fresh()) {
                offer.proof = None;
                self.change += 1;
            }
        }
        if self
            .offer
            .as_ref()
            .is_some_and(|o| Instant::now() >= o.deadline)
        {
            self.offer = None;
            self.change += 1;
            self.reconfigure();
        }
        if self
            .joining
            .as_ref()
            .is_some_and(|j| Instant::now() >= j.deadline)
        {
            self.stop_transient();
            self.change += 1;
            self.notice = "邀请已过期，请重新关联。".into();
        }
        if self
            .route_probe
            .as_ref()
            .is_some_and(|probe| Instant::now() >= probe.deadline)
        {
            self.failed(NO_ROUTE.into());
        }
    }

    fn stop_transient(&mut self) {
        self.offer = None;
        self.joining = None;
        self.route_probe = None;
        self.server = None;
        self.live.clear();
        self.reset_connection();
    }

    fn reset_connection(&mut self) {
        self.client = Client::default();
        self.punch_endpoints.clear();
        self.last_sync = None;
        self.directory.clear();
        self.mesh = mesh::Mesh::default();
        self.failures = 0;
        self.issue = HostLinkIssue::NoLinkIssue;
        self.next = Instant::now();
        self.next_route_check = Instant::now();
    }

    /// Network waits run in separate bounded tasks. This poll only processes
    /// completed work and never waits for a member or a manager to be online.
    pub async fn tick(&mut self) {
        if !self.retry_retirement() {
            return;
        }
        self.expire();
        self.mesh.verified = None;
        self.maintain_mailbox(mesh::now());
        if self.book.paused || self.retirement.is_some() {
            return;
        }
        if self.book.role() == HostRole::Participant
            && self.last_sync.is_some_and(|at| at.elapsed() >= ONLINE)
        {
            // A suspended process must not reuse a directory or a heartbeat
            // that was already outstanding when the process went to sleep.
            self.last_sync = None;
            self.punch_endpoints.remove(&self.book.manager_id);
            self.client = Client::default();
            self.reset_routes();
            self.next = Instant::now();
        }
        self.refresh_listener();
        if self.server.is_none()
            && self.needs_listener()
            && !self.punch_endpoints.contains_key(&self.book.manager_id)
        {
            // Binding and heartbeats have independent retry clocks. Never
            // advertise a missing route as an intentional withdrawal.
            if Instant::now() < self.next_route_check {
                return;
            }
            self.reconfigure();
            if self.server.is_none() {
                return;
            }
            self.notice.clear();
            self.next = Instant::now();
        }
        self.drain_server();
        if self.book.role() == HostRole::Manager {
            self.verify_manager_routes();
        } else if self.joining.is_some() || self.book.role() == HostRole::Participant {
            if let Some(result) = self.client.poll().await {
                match result {
                    Ok(response) => {
                        if let Err(reason) = self.receive(response) {
                            self.failed(reason)
                        }
                    }
                    Err(issue) => {
                        self.failed(tls::TLS.into());
                        self.issue = issue;
                    }
                }
            }
        }
        self.drive_mesh().await;
        if self.retirement.is_some() {
            return;
        }
        if (self.joining.is_some() || self.book.role() == HostRole::Participant)
            && !self.client.busy()
            && Instant::now() >= self.next
        {
            if let Err(reason) = self.dial() {
                self.failed(reason);
            }
        }
    }

    fn failed(&mut self, reason: String) {
        if self.retirement.is_some() {
            return;
        }
        if self.joining.is_none()
            && self.client.is_shared()
            && self
                .punch_endpoints
                .get(&self.book.manager_id)
                .is_some_and(|lane| self.client.uses_endpoint(&lane.server.endpoint))
        {
            // The old NAT mapping may be gone. Release both halves together
            // so a saved LAN route or a fresh negotiation can take over.
            self.punch_endpoints.remove(&self.book.manager_id);
        }
        self.issue = Self::local_issue(&reason);
        let probing = self.route_probe.take().is_some();
        if probing {
            // Re-evaluate the listener against the last authenticated route.
            self.next_route_check = Instant::now();
            self.refresh_listener();
        }
        self.reset_routes();
        self.client = Client::default();
        self.failures = self.failures.saturating_add(1);
        self.next = Instant::now() + Duration::from_secs(1u64 << self.failures.min(3));
        self.last_sync = None;
        self.notice = if probing {
            self.change += 1;
            ROUTE_RETAINED.into()
        } else {
            reason
        };
    }

    fn dial(&mut self) -> Result<(), String> {
        let punched = if let Some(j) = &self.joining {
            j.punch_remote.and_then(|addr| {
                self.punch_endpoints
                    .get(&j.owner.id())
                    .map(|lane| (addr, lane.server.endpoint.clone()))
            })
        } else if self.book.role() == HostRole::Participant && self.route_probe.is_none() {
            self.punch_endpoints
                .get(&self.book.manager_id)
                .map(|lane| (lane.remote, lane.server.endpoint.clone()))
        } else {
            None
        };
        let (owner, space, endpoint, ticket) = if let Some(j) = &self.joining {
            (&j.owner, &j.space, j.endpoint.as_str(), j.ticket.as_ref())
        } else {
            (
                self.book.binding(&self.book.manager_id).ok_or(INVALID)?,
                &self.book.space_id,
                self.endpoint(),
                None,
            )
        };
        let (remote, punched_port) = if let Some((addr, ep)) = &punched {
            (*addr, Some(ep.local_addr().map_err(|_| NO_ROUTE)?.port()))
        } else {
            (self.remote(endpoint)?, None)
        };
        if let Some((_, ep)) = &punched {
            if !self.client.uses_endpoint(ep) {
                self.client = Client::with_endpoint(ep.clone());
            }
        } else if self.client.is_shared() {
            self.client = Client::default();
        }
        let config = self.key.client(&owner.certificate, ticket.is_none())?;
        let action = match ticket {
            Some(ticket) => Action::Claim(Claim {
                ticket: ticket.clone(),
                certificate: self.key.cert.clone(),
                retired_manager_id: self
                    .joining
                    .as_ref()
                    .ok_or(INVALID)?
                    .retired_manager_id
                    .clone(),
            }),
            None => {
                let listen_port = if !self.participating() {
                    0
                } else if let Some(port) = punched_port {
                    u32::from(port)
                } else {
                    self.agent_port()?
                };
                Action::Presence(Presence {
                    membership_id: owner.membership_id.clone(),
                    profile: Some(self.profile.clone()),
                    listen_port,
                    agents: self.adverts(),
                })
            }
        };
        self.mesh.dialed = Some(Instant::now());
        self.client.request(
            remote,
            &owner.certificate,
            config,
            Request {
                version: PROTOCOL,
                space_id: space.clone(),
                action: Some(action),
            },
        )
    }

    fn receive(&mut self, response: Response) -> Result<(), String> {
        if self.mesh.dialed.is_some_and(|at| at.elapsed() >= ONLINE) {
            return Err(INVALID.into());
        }
        let space = self
            .joining
            .as_ref()
            .map(|j| &j.space)
            .unwrap_or(&self.book.space_id);
        if response.version != PROTOCOL || &response.space_id != space {
            return Err(INVALID.into());
        }
        let mut next = Instant::now() + Duration::from_secs(2);
        match response.status() {
            Status::Claimed if self.joining.as_ref().is_some_and(|j| j.ticket.is_some()) => {
                self.joining.as_mut().unwrap().ticket = None;
                self.client = Client::default();
                next = Instant::now();
            }
            Status::Pending if self.joining.as_ref().is_some_and(|j| j.ticket.is_none()) => {
                next = Instant::now() + Duration::from_secs(1);
            }
            Status::Admitted => {
                let (binding, endpoint) = match &self.joining {
                    Some(j) if j.ticket.is_none() => (
                        &j.owner,
                        j.punch_remote
                            .map(|addr| addr.to_string())
                            .unwrap_or_else(|| j.endpoint.clone()),
                    ),
                    Some(_) => return Err(INVALID.into()),
                    None => (
                        self.book.binding(&self.book.manager_id).ok_or(INVALID)?,
                        self.endpoint().to_owned(),
                    ),
                };
                let mut book = self.book.clone();
                let rows = book.receive(
                    binding,
                    space,
                    &endpoint,
                    response.roster.as_ref().ok_or(INVALID)?,
                )?;
                let roster = response.roster.as_ref().ok_or(INVALID)?;
                let routes = self.validate_routes(&book, roster)?;
                self.commit_directory(book, Some(&routes))?;
                let directory_only = roster.delivery_version != DELIVERY_VERSION;
                if directory_only != self.directory_only {
                    self.directory_only = directory_only;
                    self.change += 1;
                    self.reset_routes();
                    if !directory_only {
                        next = Instant::now();
                    }
                }
                self.install_routes(routes)?;
                self.mesh.verified = self.mesh.dialed.take().filter(|at| at.elapsed() < ONLINE);
                self.joining = None;
                if self.route_probe.take().is_some() {
                    self.change += 1;
                }
                self.last_hint = None;
                self.directory = rows;
                self.last_sync = Some(Instant::now());
            }
            _ => {
                if self.joining.is_some() {
                    self.stop_transient();
                    self.change += 1;
                    return Err(BAD_CODE.into());
                }
                return Err(INVALID.into());
            }
        }
        self.failures = 0;
        self.notice.clear();
        self.next = next;
        Ok(())
    }

    #[cfg(test)]
    fn handle(&mut self, session: Weak<()>, identity: Option<&[u8]>, request: Request) -> Response {
        self.membership(session, identity, request, Ipv4Addr::LOCALHOST)
    }

    fn membership(
        &mut self,
        session: Weak<()>,
        identity: Option<&[u8]>,
        request: Request,
        remote: Ipv4Addr,
    ) -> Response {
        let mut reply = Response {
            version: PROTOCOL,
            space_id: request.space_id.clone(),
            ..Default::default()
        };
        if self.book.role() != HostRole::Manager
            || session.strong_count() == 0
            || request.version != PROTOCOL
            || request.space_id != self.book.space_id
            || self.book.paused
        {
            return reply;
        }
        match (identity, request.action) {
            (None, Some(Action::Claim(claim))) => {
                if self.claim(claim) {
                    reply.status = Status::Claimed.into()
                }
            }
            (Some(cert), Some(Action::Presence(p))) => {
                let Some(profile) = p.profile.filter(valid_profile) else {
                    return reply;
                };
                let id = fingerprint(cert);
                if self.book.permits(&request.space_id, cert, &p.membership_id) {
                    let Ok(route) = self.reported_route(remote, cert, p.listen_port, p.agents)
                    else {
                        return reply;
                    };
                    let participates = route.is_some();
                    let mut updated = self.book.clone();
                    if updated.update_name(&id, &profile).is_err() || self.commit(updated).is_err()
                    {
                        return reply;
                    }
                    self.live.insert(
                        id,
                        Report {
                            at: Instant::now(),
                            profile,
                            session,
                            route,
                        },
                    );
                    reply.status = Status::Admitted.into();
                    reply.roster = Some(self.roster(participates));
                } else if let Some(offer) = &mut self.offer {
                    if offer.deadline > Instant::now()
                        && offer.candidate.as_ref().is_some_and(|b| {
                            b.certificate == cert && b.membership_id == p.membership_id
                        })
                    {
                        if offer.proof.as_ref().is_none_or(|prev| {
                            !prev.fresh()
                                || !prev.session.ptr_eq(&session)
                                || prev.profile.name != profile.name
                                || prev.profile.platform != profile.platform
                        }) {
                            self.change += 1;
                        }
                        offer.proof = Some(Report {
                            at: Instant::now(),
                            profile,
                            session,
                            route: None,
                        });
                        reply.status = Status::Pending.into();
                    }
                }
            }
            _ => {}
        }
        reply
    }

    fn claim(&mut self, claim: Claim) -> bool {
        let Some(offer) = &mut self.offer else {
            return false;
        };
        if Instant::now() >= offer.deadline
            || claim.retired_manager_id != offer.invitation.retired_manager_id
            || claim.ticket.len() != 32
            || claim.ticket != offer.invitation.ticket
            || self.book.retired(&fingerprint(&claim.certificate))
            || self.key.cert == claim.certificate
            || self.book.contains(&fingerprint(&claim.certificate))
            || !tls::valid_cert(&claim.certificate)
        {
            return false;
        }
        let binding = Binding {
            certificate: claim.certificate,
            membership_id: fingerprint(&claim.ticket),
        };
        if let Some(current) = &offer.candidate {
            return *current == binding;
        }
        let Ok(config) = self.key.server(&self.book, true, Some(&binding)) else {
            return false;
        };
        let Some(server) = &self.server else {
            return false;
        };
        server.configure(config.clone());
        for punched in self.punch_endpoints.values() {
            punched.server.configure(config.clone());
        }
        offer.candidate = Some(binding);
        self.change += 1;
        true
    }
}

#[cfg(test)]
mod tests;
