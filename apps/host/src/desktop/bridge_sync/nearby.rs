//! macOS advertises an opaque, rotating hint. DNS-SD can't establish a
//! session. Each socket has its own fresh challenge state and bounded queues.
use onagents_network::{
    links::Links,
    live::{nearby, Channel, Input, MAX_SEALED},
};
use std::{
    ffi::{c_void, CString},
    io::{ErrorKind, Read, Write},
    net::{TcpListener, TcpStream},
    time::{Duration, Instant},
};

#[derive(Default)]
pub(super) struct Local {
    service: Option<Advertisement>,
    clients: Vec<Stream>,
    retry: Option<Instant>,
}
struct Advertisement {
    _registration: Registration,
    listener: TcpListener,
    pin: String,
}
struct Registration(usize);
extern "C" {
    fn DNSServiceRegister(
        reference: *mut usize,
        flags: u32,
        interface: u32,
        name: *const libc::c_char,
        kind: *const libc::c_char,
        domain: *const libc::c_char,
        host: *const libc::c_char,
        port: u16,
        length: u16,
        data: *const c_void,
        callback: *const c_void,
        context: *mut c_void,
    ) -> i32;
    fn DNSServiceRefDeallocate(reference: usize);
}

impl Drop for Registration {
    fn drop(&mut self) {
        // SAFETY: this newly registered handle has exactly one owner.
        unsafe { DNSServiceRefDeallocate(self.0) }
    }
}

impl Advertisement {
    fn start(pin: &str) -> Option<Self> {
        // An ephemeral port and a new hint on each registration. Neither the
        // account ID nor the device name nor the fingerprint is broadcast.
        let listener = TcpListener::bind(("0.0.0.0", 0)).ok()?;
        listener.set_nonblocking(true).ok()?;
        let name = CString::new(nearby::announce(pin).ok()?).ok()?;
        let kind = CString::new(nearby::SERVICE).ok()?;
        let port = listener.local_addr().ok()?.port();
        let mut handle = 0;
        // SAFETY: dns_sd.h copies both strings synchronously. No callback or
        // context pointers are installed. An automatic rename will fail the discovery label check.
        let status = unsafe {
            DNSServiceRegister(
                &mut handle,
                0,
                0,
                name.as_ptr(),
                kind.as_ptr(),
                c"local.".as_ptr(),
                std::ptr::null(),
                port.to_be(),
                0,
                std::ptr::null(),
                std::ptr::null(),
                std::ptr::null_mut(),
            )
        };
        (status == 0 && handle != 0).then(|| Self {
            _registration: Registration(handle),
            listener,
            pin: pin.into(),
        })
    }
}

struct Stream {
    socket: TcpStream,
    path: nearby::Path,
    input: Vec<u8>,
    output: Vec<u8>,
    expires: Instant,
}

impl Stream {
    fn open(socket: TcpStream) -> Option<Self> {
        socket.set_nonblocking(true).ok()?;
        socket.set_nodelay(true).ok()?;
        Some(Self {
            socket,
            path: nearby::Path::default(),
            input: vec![],
            output: vec![],
            expires: Instant::now() + Duration::from_secs(7),
        })
    }

    fn send(&mut self, sealed: &[u8]) -> bool {
        if sealed.is_empty()
            || sealed.len() > MAX_SEALED
            || self.output.len() + sealed.len() > MAX_SEALED * 2
        {
            return false;
        }
        self.output
            .extend_from_slice(&(sealed.len() as u32).to_be_bytes());
        self.output.extend_from_slice(sealed);
        true
    }

    fn tick(
        &mut self,
        channel: &Channel<'_>,
        links: &Links,
        result: &mut Vec<Input>,
    ) -> Option<()> {
        if self.expires <= Instant::now() {
            return None;
        }
        if !self.output.is_empty() {
            match self.socket.write(&self.output) {
                Ok(0) => return None,
                Ok(n) => {
                    self.output.drain(..n);
                }
                Err(e) if e.kind() == ErrorKind::WouldBlock => {}
                Err(_) => return None,
            }
        }
        let mut scratch = [0u8; 32768];
        for _ in 0..8 {
            if self.input.len() >= 4 {
                let len = u32::from_be_bytes(self.input[..4].try_into().ok()?) as usize;
                if !(1..=MAX_SEALED).contains(&len) {
                    return None;
                }
                if self.input.len() >= 4 + len {
                    let input = self
                        .path
                        .accept(channel, &self.input[4..4 + len], |r, b, e| {
                            links.sign_account_mail(r, b, e)
                        })
                        .ok()?;
                    self.input.drain(..4 + len);
                    if self.path.peer(channel).is_some() {
                        self.expires = Instant::now() + Duration::from_secs(120)
                    }
                    match input {
                        Input::ProbeReply(bytes) => {
                            if !self.send(&bytes) {
                                return None;
                            }
                        }
                        other => result.push(other),
                    }
                    continue;
                }
            }
            if self.path.peer(channel).is_none() && self.input.len() > 8192 {
                return None;
            }
            match self.socket.read(&mut scratch) {
                Ok(0) => return None,
                Ok(n) => self.input.extend_from_slice(&scratch[..n]),
                Err(e) if e.kind() == ErrorKind::WouldBlock => break,
                Err(_) => return None,
            }
        }
        Some(())
    }
}

impl Local {
    pub(super) fn drain(&mut self, channel: &Channel<'_>, links: &Links) -> Vec<Input> {
        let pin = links.view().host_id;
        if !channel.directory.ready
            || channel
                .directory
                .devices
                .iter()
                .all(|d| d.platform != "iOS" || !channel.keys.contains_key(&d.id))
        {
            *self = Self::default();
            return vec![];
        }
        if self.service.as_ref().is_some_and(|s| s.pin != pin) {
            *self = Self::default()
        }
        if self.service.is_none() && self.retry.is_none_or(|at| at <= Instant::now()) {
            self.retry = Some(Instant::now() + Duration::from_secs(45));
            self.service = Advertisement::start(&pin);
        }
        let Some(service) = &self.service else {
            return vec![];
        };
        // No public addresses or URLs, no anonymous RPC, bounded work per Host tick.
        for _ in 0..4 {
            let Ok((stream, peer)) = service.listener.accept() else {
                break;
            };
            if self.clients.len() < 8
                && matches!(peer.ip(),std::net::IpAddr::V4(ip) if ip.is_private()||ip.is_link_local()||ip.is_loopback())
            {
                if let Some(client) = Stream::open(stream) {
                    self.clients.push(client)
                }
            }
        }
        let mut packets = vec![];
        self.clients
            .retain_mut(|s| s.tick(channel, links, &mut packets).is_some());
        packets
    }

    pub(super) fn contact(
        &mut self,
        channel: &Channel<'_>,
        id: &str,
    ) -> Option<&mut onagents_network::live::Presence> {
        self.clients
            .iter_mut()
            .find(|c| c.path.peer(channel) == Some(id))
            .map(|c| c.path.presence())
    }
    pub(super) fn send(&mut self, channel: &Channel<'_>, id: &str, data: &[u8]) -> bool {
        self.clients
            .iter_mut()
            .find(|c| c.path.peer(channel) == Some(id))
            .is_some_and(|c| c.send(data))
    }

    pub(super) fn active(&self) -> bool {
        self.clients
            .iter()
            .any(|s| s.expires > Instant::now() && s.path.is_ready())
    }
}
