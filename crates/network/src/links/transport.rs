//! Only bounded Host protocol messages cross this edge. Neither an incoming
//! stream nor a slow peer ever holds the Harness's command lock.
use super::tls::{self, TLS};
use onagents_cluster::wire::{Request, Response};
use prost::Message;
use quinn::{Connection, Endpoint, ServerConfig};
use std::future::IntoFuture;
use std::{
    net::{SocketAddr, SocketAddrV4},
    sync::Arc,
    time::Duration,
};
use tokio::{
    sync::{mpsc, oneshot, Semaphore},
    task::{JoinHandle, JoinSet},
    time::timeout,
};

const MAX_REQUEST: usize = 16 * 1024;
// A full, opted-in roster can carry 16 pins and 64 agent cards.
// Legacy peers still receive a small presence-only roster.
pub(super) const MAX_REPLY: usize = 32 * 1024;
const TIMEOUT: Duration = Duration::from_secs(4);

pub struct Query {
    pub remote: SocketAddrV4,
    pub identity: Option<Vec<u8>>,
    pub session: std::sync::Weak<()>,
    pub request: Request,
    pub answer: oneshot::Sender<Response>,
}

async fn serve(connection: Connection, send: mpsc::Sender<Query>) -> Result<(), ()> {
    let SocketAddr::V4(remote) = connection.remote_address() else {
        return Err(());
    };
    let identity = tls::identity(&connection).map_err(|_| ())?;
    // The server task alone keeps this alive. A queued message or a cached
    // proof cannot prolong a disconnected session.
    let session = Arc::new(());
    loop {
        let (mut writer, mut reader) = timeout(Duration::from_secs(10), connection.accept_bi())
            .await
            .map_err(|_| ())?
            .map_err(|_| ())?;
        timeout(TIMEOUT, async {
            let data = reader.read_to_end(MAX_REQUEST).await.map_err(|_| ())?;
            let request = Request::decode(data.as_slice()).map_err(|_| ())?;
            let (answer, receiver) = oneshot::channel();
            send.try_send(Query {
                remote,
                identity: identity.clone(),
                session: Arc::downgrade(&session),
                request,
                answer,
            })
            .map_err(|_| ())?;
            let reply = receiver.await.map_err(|_| ())?.encode_to_vec();
            if reply.len() > MAX_REPLY {
                return Err(());
            }
            writer.write_all(&reply).await.map_err(|_| ())?;
            writer.finish().map_err(|_| ())
        })
        .await
        .map_err(|_| ())??;
    }
}

pub struct Server {
    endpoint: Endpoint,
    listener: JoinHandle<()>,
    pub requests: mpsc::Receiver<Query>,
}

impl Server {
    pub fn bind(addr: SocketAddrV4, config: ServerConfig) -> Result<Self, String> {
        let endpoint = Endpoint::server(config, addr.into())
            .map_err(|_| "无法在当前局域网开启 Host 连接。")?;
        Self::from_endpoint(endpoint, false)
    }

    pub fn from_endpoint(endpoint: Endpoint, allow_public: bool) -> Result<Self, String> {
        let loopback = endpoint
            .local_addr()
            .map(|a| a.ip().is_loopback())
            .unwrap_or(false);
        let (sender, requests) = mpsc::channel(64);
        let socket = endpoint.clone();
        let listener = tokio::spawn(async move {
            let slots = Arc::new(Semaphore::new(32));
            let mut tasks = JoinSet::new();
            while let Some(incoming) = socket.accept().await {
                while tasks.try_join_next().is_some() {}
                let SocketAddr::V4(remote) = incoming.remote_address() else {
                    incoming.refuse();
                    continue;
                };
                if !allow_public && !super::allowed(*remote.ip(), loopback) {
                    incoming.refuse();
                    continue;
                }
                if !incoming.remote_address_validated() {
                    let _ = incoming.retry();
                    continue;
                }
                let Ok(permit) = slots.clone().try_acquire_owned() else {
                    incoming.refuse();
                    continue;
                };
                let tx = sender.clone();
                tasks.spawn(async move {
                    let _permit = permit;
                    if let Ok(Ok(connection)) = timeout(TIMEOUT, incoming.into_future()).await {
                        let _ = serve(connection, tx).await;
                    }
                });
            }
        });
        Ok(Self {
            endpoint,
            listener,
            requests,
        })
    }

    pub fn configure(&self, config: ServerConfig) {
        self.endpoint.set_server_config(Some(config))
    }
    pub fn address(&self) -> Result<String, String> {
        self.endpoint
            .local_addr()
            .map(|a| a.to_string())
            .map_err(|_| TLS.into())
    }
}

impl Drop for Server {
    fn drop(&mut self) {
        self.listener.abort();
        self.endpoint.close(0u32.into(), b"stopped");
    }
}

type ResultFrame = Result<(Connection, Response), String>;

/// Reuse the authenticated connection across heartbeats. Switching from
/// unauthenticated claim to authenticated presence always creates a new one.
#[derive(Default)]
pub struct Client {
    endpoint: Option<Endpoint>,
    connection: Option<Connection>,
    task: Option<JoinHandle<ResultFrame>>,
    shared_endpoint: bool,
}

impl Client {
    pub fn with_endpoint(endpoint: Endpoint) -> Self {
        let mut client = Self::default();
        client.endpoint = Some(endpoint);
        client.shared_endpoint = true;
        client
    }
    pub fn uses_endpoint(&self, endpoint: &Endpoint) -> bool {
        match (
            self.endpoint.as_ref().and_then(|e| e.local_addr().ok()),
            endpoint.local_addr().ok(),
        ) {
            (Some(a), Some(b)) => a == b,
            _ => false,
        }
    }
    pub fn is_shared(&self) -> bool {
        self.shared_endpoint
    }
    pub fn busy(&self) -> bool {
        self.task.is_some()
    }

    pub fn request(
        &mut self,
        remote: SocketAddrV4,
        cert: &[u8],
        config: quinn::ClientConfig,
        body: Request,
    ) -> Result<(), String> {
        if self.busy() || body.encoded_len() > MAX_REQUEST {
            return Err(TLS.into());
        }
        if self.endpoint.is_none() {
            self.endpoint = Some(Endpoint::client(([0, 0, 0, 0], 0).into()).map_err(|_| TLS)?);
        }
        let endpoint = self.endpoint.as_ref().unwrap().clone();
        let pinned = cert.to_vec();
        let previous = self
            .connection
            .take()
            .filter(|c| c.close_reason().is_none() && c.remote_address() == SocketAddr::V4(remote));
        self.task = Some(tokio::spawn(async move {
            timeout(TIMEOUT, async move {
                let connection = match previous {
                    Some(c) => c,
                    None => endpoint
                        .connect_with(config, remote.into(), tls::NAME)
                        .map_err(|_| TLS)?
                        .await
                        .map_err(|_| TLS)?,
                };
                if tls::identity(&connection)?.as_deref() != Some(pinned.as_slice()) {
                    return Err(TLS.into());
                }
                let (mut writer, mut reader) = connection.open_bi().await.map_err(|_| TLS)?;
                writer
                    .write_all(&body.encode_to_vec())
                    .await
                    .map_err(|_| TLS)?;
                writer.finish().map_err(|_| TLS)?;
                let data = reader.read_to_end(MAX_REPLY).await.map_err(|_| TLS)?;
                let response = Response::decode(data.as_slice()).map_err(|_| TLS)?;
                Ok((connection, response))
            })
            .await
            .map_err(|_| TLS)?
        }));
        Ok(())
    }

    pub async fn poll(&mut self) -> Option<Result<Response, String>> {
        if !self.task.as_ref()?.is_finished() {
            return None;
        }
        let result = self.task.take()?.await.unwrap_or_else(|_| Err(TLS.into()));
        Some(result.map(|(conn, reply)| {
            self.connection = Some(conn);
            reply
        }))
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        if let Some(task) = self.task.take() {
            task.abort()
        }
        if !self.shared_endpoint {
            if let Some(endpoint) = &self.endpoint {
                endpoint.close(0u32.into(), b"stopped");
            }
        }
    }
}
