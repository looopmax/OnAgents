//! Account mail only. Directory callers authenticate bindings before installing routes.
//! Queue acceptance is never a business acknowledgement.
#[cfg(target_os = "android")]
pub use iroh::dns::install_android_jni_context;
use iroh::{
    endpoint::{presets, Connection},
    Endpoint, EndpointId, SecretKey,
};
use std::{
    collections::{BTreeMap, VecDeque},
    path::Path,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::{
    sync::{mpsc, Semaphore},
    time::timeout,
};

#[cfg(any(test, feature = "test-loopback"))]
pub(crate) mod fixture;

const ALPN: &[u8] = b"onagents/account-mail/1";
const MAX: usize = 256 * 1024;
const CAP: usize = 32;
const DEADLINE: Duration = Duration::from_secs(15);

#[derive(Default)]
struct State {
    bound: bool,
    peers: BTreeMap<String, EndpointId>,
    live: BTreeMap<EndpointId, Connection>,
    incoming: VecDeque<(EndpointId, Vec<u8>)>,
    expires: Option<Instant>,
}
impl State {
    fn pin(&self, id: EndpointId) -> Option<String> {
        if self.expires.is_some_and(|t| Instant::now() >= t) {
            return None;
        }
        self.peers
            .iter()
            .find(|(_, v)| **v == id)
            .map(|(k, _)| k.clone())
    }
    fn restrict(&mut self, peers: BTreeMap<String, EndpointId>) {
        let allowed = |id: &EndpointId| {
            self.peers
                .iter()
                .any(|(pin, old)| old == id && peers.get(pin) == Some(id))
        };
        self.live.retain(|id, c| {
            if allowed(id) {
                return c.close_reason().is_none();
            }
            c.close(0u32.into(), b"revoked");
            false
        });
        self.incoming.retain(|(id, _)| allowed(id));
        self.peers = peers;
    }
}
type Shared = Arc<Mutex<State>>;
type Message = (String, EndpointId, Vec<u8>);

pub struct Transport {
    id: EndpointId,
    state: Shared,
    tx: mpsc::Sender<Message>,
    lease: Option<Duration>,
    #[cfg(any(test, feature = "test-loopback"))]
    local: Arc<Mutex<Option<iroh::EndpointAddr>>>,
    #[cfg(any(test, feature = "test-loopback"))]
    addresses: Arc<Mutex<BTreeMap<EndpointId, iroh::EndpointAddr>>>,
}

impl Transport {
    pub fn open(path: &Path) -> Result<Self, String> {
        Self::start(path, None)
    }
    pub fn open_mobile(path: &Path) -> Result<Self, String> {
        Self::start(path, Some(Duration::from_secs(35)))
    }
    fn start(path: &Path, lease: Option<Duration>) -> Result<Self, String> {
        let key = SecretKey::from_bytes(&*onagents_mail::iroh_secret(path)?);
        let id = key.public();
        let (tx, mut rx) = mpsc::channel::<Message>(CAP);
        let state = Shared::default();
        let worker = state.clone();
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| e.to_string())?;
        #[cfg(any(test, feature = "test-loopback"))]
        let local = Arc::new(Mutex::new(None));
        #[cfg(any(test, feature = "test-loopback"))]
        let publish = local.clone();
        #[cfg(any(test, feature = "test-loopback"))]
        let addresses = Arc::new(Mutex::new(BTreeMap::new()));
        #[cfg(any(test, feature = "test-loopback"))]
        let lookup = addresses.clone();
        std::thread::Builder::new().name("iroh-mail".into()).spawn(move || runtime.block_on(async move {
            #[cfg(any(test,feature="test-loopback"))]
            let make_builder=|| Endpoint::builder(presets::Minimal);
            #[cfg(not(any(test,feature="test-loopback")))]
            let make_builder=|| Endpoint::builder(presets::N0).addr_filter(iroh::address_lookup::AddrFilter::relay_only());
            let mut delay=1;
            let ep=loop {
                if rx.is_closed(){return}
                if let Ok(ep)=make_builder().secret_key(key.clone()).alpns(vec![ALPN.to_vec()]).bind().await {break ep}
                tokio::select! {
                    _=tokio::time::sleep(Duration::from_secs(delay))=>delay=(delay*2).min(30),
                    msg=rx.recv()=>if msg.is_none(){return},
                }
            };
            #[cfg(any(test,feature="test-loopback"))]
            { fixture::publish(&ep); *publish.lock().unwrap()=Some(ep.addr()); }
            worker.lock().unwrap().bound=true;
            let inbound=Arc::new(Semaphore::new(CAP));
            let outbound=Arc::new(Semaphore::new(CAP));
            let mut dial_locks=BTreeMap::new();
            let mut tick=tokio::time::interval(Duration::from_secs(1));
            loop {
                tokio::select! {
                    _=tick.tick()=>{
                        let mut s=worker.lock().unwrap();
                        if s.expires.is_some_and(|t|Instant::now()>=t){s.restrict(BTreeMap::new());}
                        dial_locks.retain(|id,_| s.pin(*id).is_some());
                    }
                    request=ep.accept()=>{
                        let Some(request)=request else {break};
                        let Ok(permit)=inbound.clone().try_acquire_owned() else {request.refuse();continue};
                        let shared=worker.clone();
                        tokio::spawn(async move {
                            let _permit=permit;
                            if let Ok(Ok(c))=timeout(DEADLINE,request).await {
                                if register(&c,&shared,id){read_frames(c,shared).await;}
                            }
                        });
                    }
                    message=rx.recv()=>{
                        let Some((pin,remote,body))=message else {break};
                        let Ok(permit)=outbound.clone().try_acquire_owned() else {continue};
                        let shared=worker.clone();
                        let ep=ep.clone();
                        #[cfg(any(test,feature="test-loopback"))]
                        let addr=lookup.lock().unwrap().get(&remote).cloned().unwrap_or_else(||fixture::resolve(remote));
                        #[cfg(not(any(test,feature="test-loopback")))]
                        let addr=iroh::EndpointAddr::new(remote);
                        let lock=dial_locks.entry(remote).or_insert_with(||Arc::new(tokio::sync::Mutex::new(()))).clone();
                        tokio::spawn(async move {
                            let _permit=permit;
                            let _=timeout(DEADLINE, async {
                                let _guard=lock.lock().await;
                                transmit(ep,addr,pin,body,shared).await;
                            }).await;
                        });
                    }
                }
            }
            worker.lock().unwrap().restrict(BTreeMap::new());
            ep.close().await;
        })).map_err(|e|e.to_string())?;
        Ok(Self {
            id,
            state,
            tx,
            lease,
            #[cfg(any(test, feature = "test-loopback"))]
            local,
            #[cfg(any(test, feature = "test-loopback"))]
            addresses,
        })
    }
    pub fn bound(&self) -> bool {
        !self.tx.is_closed() && self.state.lock().unwrap().bound
    }
    pub fn endpoint_id(&self) -> String {
        self.id.to_string()
    }
    pub fn set_peers(&self, peers: BTreeMap<String, String>) {
        let mut s = self.state.lock().unwrap();
        let mut routes = BTreeMap::new();
        for (k, v) in peers {
            if let Ok(id) = v.parse::<EndpointId>() {
                if id != self.id && !k.is_empty() && v == id.to_string() {
                    routes.insert(k, id);
                }
            }
        }
        let mut counts = BTreeMap::new();
        for id in routes.values() {
            *counts.entry(*id).or_insert(0usize) += 1;
        }
        routes.retain(|_, id| counts[id] == 1);
        if s.expires.is_some_and(|t| Instant::now() >= t) {
            s.restrict(BTreeMap::new());
        }
        s.restrict(routes);
        s.expires = self.lease.map(|d| Instant::now() + d);
    }
    pub fn ready(&self, pin: &str) -> bool {
        let s = self.state.lock().unwrap();
        s.peers.get(pin).is_some_and(|id| {
            s.pin(*id).is_some() && s.live.get(id).is_some_and(|c| c.close_reason().is_none())
        })
    }
    pub fn send(&self, pin: &str, frame: &[u8]) -> bool {
        if frame.is_empty() || frame.len() > MAX {
            return false;
        }
        let s = self.state.lock().unwrap();
        let Some(&id) = s.peers.get(pin) else {
            return false;
        };
        if s.pin(id).is_none() {
            return false;
        }
        #[cfg(any(test, feature = "test-loopback"))]
        let copies = fixture::copies(frame);
        #[cfg(not(any(test, feature = "test-loopback")))]
        let copies = 1;
        (0..copies).all(|_| {
            self.tx
                .try_send((pin.to_owned(), id, frame.to_vec()))
                .is_ok()
        })
    }
    pub fn receive(&self) -> Option<(String, Vec<u8>)> {
        let mut s = self.state.lock().unwrap();
        while let Some((id, bytes)) = s.incoming.pop_front() {
            if let Some(pin) = s.pin(id) {
                return Some((pin, bytes));
            }
        }
        None
    }
}

async fn transmit(
    ep: Endpoint,
    addr: iroh::EndpointAddr,
    pin: String,
    body: Vec<u8>,
    shared: Shared,
) {
    let remote = addr.id;
    let cached = {
        let s = shared.lock().unwrap();
        if s.pin(remote).as_ref() != Some(&pin) {
            return;
        }
        s.live
            .get(&remote)
            .filter(|c| c.close_reason().is_none())
            .cloned()
    };
    let conn = match cached {
        Some(c) => c,
        None => {
            let Ok(c) = ep.connect(addr, ALPN).await else {
                return;
            };
            if register(&c, &shared, ep.id()) {
                tokio::spawn(read_frames(c.clone(), shared.clone()));
                c
            } else {
                let Some(active) = shared.lock().unwrap().live.get(&remote).cloned() else {
                    return;
                };
                active
            }
        }
    };
    let Ok(mut stream) = conn.open_uni().await else {
        return;
    };
    if shared.lock().unwrap().pin(remote).as_ref() != Some(&pin) {
        return;
    }
    if stream.write_all(&body).await.is_ok() {
        let _ = stream.finish();
    }
}

// Simultaneous dials converge on the connection initiated by the smaller id.
fn register(conn: &Connection, shared: &Shared, local: EndpointId) -> bool {
    let id = conn.remote_id();
    let mut s = shared.lock().unwrap();
    if s.pin(id).is_none() {
        conn.close(0u32.into(), b"unauthorized");
        return false;
    }
    if let Some(active) = s.live.get(&id).filter(|c| c.close_reason().is_none()) {
        if active.side() == conn.side()
            || (conn.side() == iroh::endpoint::Side::Client) != (local < id)
        {
            conn.close(0u32.into(), b"duplicate");
            return false;
        }
        active.close(0u32.into(), b"duplicate");
    }
    s.live.insert(id, conn.clone());
    true
}

async fn read_frames(conn: Connection, shared: Shared) {
    let id = conn.remote_id();
    while let Ok(mut stream) = conn.accept_uni().await {
        let Ok(Ok(bytes)) = timeout(DEADLINE, stream.read_to_end(MAX)).await else {
            break;
        };
        let mut s = shared.lock().unwrap();
        if s.pin(id).is_none()
            || !s
                .live
                .get(&id)
                .is_some_and(|c| c.stable_id() == conn.stable_id())
            || bytes.is_empty()
        {
            break;
        }
        if s.incoming.len() < CAP {
            s.incoming.push_back((id, bytes));
        }
    }
    conn.close(0u32.into(), b"closed");
    let mut s = shared.lock().unwrap();
    if s.live
        .get(&id)
        .is_some_and(|c| c.stable_id() == conn.stable_id())
    {
        s.live.remove(&id);
    }
}

#[cfg(any(test, feature = "test-loopback"))]
impl Transport {
    pub fn test_route(&self, peer: &Self) {
        let deadline = Instant::now() + Duration::from_secs(5);
        loop {
            if let Some(addr) = peer.local.lock().unwrap().clone() {
                self.addresses.lock().unwrap().insert(peer.id, addr);
                return;
            }
            assert!(Instant::now() < deadline, "endpoint failed to bind");
            std::thread::sleep(Duration::from_millis(10));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn receive(t: &Transport) -> (String, Vec<u8>) {
        let deadline = Instant::now() + Duration::from_secs(6);
        loop {
            if let Some(frame) = t.receive() {
                return frame;
            }
            assert!(Instant::now() < deadline, "iroh frame timeout");
            std::thread::sleep(Duration::from_millis(10));
        }
    }
    #[test]
    fn desktop_mobile_round_trip_and_revocation() {
        let dir = tempfile::tempdir().unwrap();
        let key = dir.path().join("desktop.key");
        let a = Transport::open(&key).unwrap();
        let b = Transport::open_mobile(&dir.path().join("phone.key")).unwrap();
        assert!(!a.send("phone", b"unauthorized"));
        a.set_peers(BTreeMap::from([("phone".into(), b.endpoint_id())]));
        b.set_peers(BTreeMap::from([("desktop".into(), a.endpoint_id())]));
        a.test_route(&b);
        assert!(a.send("phone", b"request"));
        assert_eq!(receive(&b), ("desktop".into(), b"request".to_vec()));
        assert!(b.ready("desktop"));
        assert!(b.send("desktop", b"receipt"));
        assert_eq!(receive(&a), ("phone".into(), b"receipt".to_vec()));
        b.state.lock().unwrap().expires = Some(Instant::now());
        assert!(!b.send("desktop", b"expired"));
        a.set_peers(BTreeMap::new());
        assert!(!a.ready("phone"));
        assert!(!a.send("phone", b"revoked"));
        let id = a.endpoint_id();
        drop(a);
        assert_eq!(Transport::open(&key).unwrap().endpoint_id(), id);
    }
}
