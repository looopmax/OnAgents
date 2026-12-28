//! Optional LAN control plane. The only remote operations are claiming a
//! one-time invitation and reporting presence. Local decisions arrive solely
//! from the embedding Host, never through a QUIC stream.
mod control;
mod tls;
mod transport;

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use onagents_cluster::{
    fingerprint, peer, valid_profile, valid_space,
    wire::{
        request::Action, response::Status, Claim, Invitation, Presence, Profile, Request, Response,
    },
    Binding, Book, Repository, INVALID, PROTOCOL,
};
use onagents_core::wire::{
    DeviceProfile, HostAction, HostControl, HostDirectory, HostRole, LinkedHost,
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
const BAD_ADDRESS: &str = "请输入管理设备当前显示的局域网 IPv4 地址。";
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
    space: String,
    endpoint: String,
    ticket: Option<Vec<u8>>,
    deadline: Instant,
}

pub struct Links {
    key: tls::Key,
    store: Box<dyn Repository>,
    book: Book,
    profile: Profile,
    session: String,
    change: u64,
    offer: Option<Offer>,
    joining: Option<Joining>,
    server: Option<Server>,
    client: Client,
    live: BTreeMap<String, Report>,
    last_sync: Option<Instant>,
    directory: Vec<LinkedHost>,
    next: Instant,
    next_route_check: Instant,
    route_probe: Option<String>,
    failures: u32,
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
            store,
            book,
            profile,
            session: format!("{:032x}", u128::from_be_bytes(random()?)),
            change: 0,
            offer: None,
            joining: None,
            server: None,
            client: Client::default(),
            live: BTreeMap::new(),
            last_sync: None,
            directory: Vec::new(),
            next: Instant::now(),
            next_route_check: Instant::now(),
            route_probe: None,
            failures: 0,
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

    // A changing IP is not a new identity. Never keep listening on a stale
    // interface or reuse an invitation for a different local address.
    fn refresh_listener(&mut self) {
        if self.bind.is_some() || self.server.is_none() || Instant::now() < self.next_route_check {
            return;
        }
        self.next_route_check = Instant::now() + Duration::from_secs(3);
        if let Ok(addr) = route() {
            if self.manager_address().as_deref() == Some(&addr.to_string()) {
                return;
            }
        }
        self.stop_transient();
        self.change += 1;
        self.notice = "局域网地址已变更，请在其他设备上更新地址。".into();
    }

    fn configure(&mut self) -> Result<(), String> {
        if self.book.paused
            || self.book.role() != HostRole::Manager
            || (self.offer.is_none() && self.book.cached().next().is_none())
        {
            self.server = None;
            return Ok(());
        }
        let config = self.key.server(
            &self.book,
            self.offer.is_some(),
            self.offer.as_ref().and_then(|o| o.candidate.as_ref()),
        )?;
        if let Some(server) = &self.server {
            server.configure(config)
        } else {
            let addr = self.bind.map_or_else(route, Ok)?;
            self.server = Some(Server::bind(addr, config)?);
        }
        Ok(())
    }

    fn reconfigure(&mut self) {
        if let Err(message) = self.configure() {
            self.server = None;
            self.notice = message;
            self.next = Instant::now() + Duration::from_secs(3);
        }
    }

    fn commit(&mut self, next: Book) -> Result<(), String> {
        if next != self.book {
            self.store.commit(&next)?;
            if self.book.trust_version != next.trust_version
                || self.book.paused != next.paused
                || self.book.space_id != next.space_id
                || self.book.endpoint != next.endpoint
            {
                self.change += 1;
            }
            self.book = next;
        }
        Ok(())
    }

    fn fresh(&self, id: &str) -> Option<Profile> {
        self.live
            .get(id)
            .filter(|report| report.fresh())
            .map(|report| report.profile.clone())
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
            checking_address: ip(self.route_probe.as_deref()),
            host_id: self.book.local_id.clone(),
            role: self.book.role() as i32,
            space_id: self.book.space_id.clone(),
            manager_id: self.book.manager_id.clone(),
            trust_version: self.book.trust_version,
            paused: self.book.paused,
            change: self.token(),
            notice: self.notice.clone(),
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
    }

    fn stop_transient(&mut self) {
        self.offer = None;
        self.joining = None;
        self.route_probe = None;
        self.server = None;
        self.client = Client::default();
        self.last_sync = None;
        self.directory.clear();
        self.live.clear();
        self.failures = 0;
        self.next = Instant::now();
    }

    /// Network waits run in separate bounded tasks. This poll only processes
    /// completed work and never waits for a member or a manager to be online.
    pub async fn tick(&mut self) {
        self.expire();
        if self.book.paused {
            return;
        }
        if self.book.role() == HostRole::Manager {
            self.refresh_listener();
            if self.server.is_none()
                && Instant::now() >= self.next
                && (self.offer.is_some() || self.book.cached().next().is_some())
            {
                self.reconfigure();
                if self.server.is_some() {
                    self.notice.clear()
                }
            }
            for _ in 0..16 {
                let Some(query) = self
                    .server
                    .as_mut()
                    .and_then(|s| s.requests.try_recv().ok())
                else {
                    break;
                };
                if query.answer.is_closed() {
                    continue;
                }
                let response = self.handle(query.session, query.identity.as_deref(), query.request);
                let _ = query.answer.send(response);
            }
        } else if self.joining.is_some() || self.book.role() == HostRole::Participant {
            if let Some(result) = self.client.poll().await {
                if let Err(reason) = result.and_then(|resp| self.receive(resp)) {
                    self.failed(reason)
                }
            }
            if !self.client.busy() && Instant::now() >= self.next {
                if let Err(reason) = self.dial() {
                    self.failed(reason)
                }
            }
        }
    }

    fn failed(&mut self, reason: String) {
        self.client = Client::default();
        self.failures = self.failures.saturating_add(1);
        self.next = Instant::now() + Duration::from_secs(1u64 << self.failures.min(3));
        self.last_sync = None;
        self.notice = if self.route_probe.take().is_some() {
            self.change += 1;
            "未能在新地址验证管理设备，已保留原连接地址。".into()
        } else {
            reason
        };
    }

    fn dial(&mut self) -> Result<(), String> {
        let (owner, space, endpoint, ticket) = if let Some(j) = &self.joining {
            (&j.owner, &j.space, &j.endpoint, j.ticket.as_ref())
        } else {
            (
                self.book.binding(&self.book.manager_id).ok_or(INVALID)?,
                &self.book.space_id,
                self.route_probe.as_ref().unwrap_or(&self.book.endpoint),
                None,
            )
        };
        let remote = self.remote(endpoint)?;
        let config = self.key.client(&owner.certificate, ticket.is_none())?;
        let action = match ticket {
            Some(ticket) => Action::Claim(Claim {
                ticket: ticket.clone(),
                certificate: self.key.cert.clone(),
            }),
            None => Action::Presence(Presence {
                membership_id: owner.membership_id.clone(),
                profile: Some(self.profile.clone()),
            }),
        };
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
                    Some(j) if j.ticket.is_none() => (&j.owner, &j.endpoint),
                    Some(_) => return Err(INVALID.into()),
                    None => (
                        self.book.binding(&self.book.manager_id).ok_or(INVALID)?,
                        self.route_probe.as_ref().unwrap_or(&self.book.endpoint),
                    ),
                };
                let mut book = self.book.clone();
                let rows = book.receive(
                    binding,
                    space,
                    endpoint,
                    response.roster.as_ref().ok_or(INVALID)?,
                )?;
                self.commit(book)?;
                self.joining = None;
                if self.route_probe.take().is_some() {
                    self.change += 1;
                }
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

    fn handle(&mut self, session: Weak<()>, identity: Option<&[u8]>, request: Request) -> Response {
        let mut reply = Response {
            version: PROTOCOL,
            space_id: request.space_id.clone(),
            ..Default::default()
        };
        if session.strong_count() == 0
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
                        },
                    );
                    reply.status = Status::Admitted.into();
                    reply.roster = Some(self.book.roster(&self.profile, |id| self.fresh(id)));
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
            || claim.ticket.len() != 32
            || claim.ticket != offer.invitation.ticket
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
        server.configure(config);
        offer.candidate = Some(binding);
        self.change += 1;
        true
    }
}

#[cfg(test)]
mod tests;
