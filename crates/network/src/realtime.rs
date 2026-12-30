//! One bounded, ephemeral Supabase Realtime connection. A disconnect drops
//! all in-flight frames. Only the sender's local outbox may schedule retries.
use crate::{account::SessionFile, live};
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use futures_util::{SinkExt, StreamExt};
use serde_json::{json, Value};
use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    time::Duration,
};
use tokio::{
    net::TcpStream,
    sync::mpsc,
    task::JoinHandle,
    time::{interval, timeout, Instant, MissedTickBehavior},
};
use tokio_tungstenite::{
    connect_async_with_config,
    tungstenite::{protocol::WebSocketConfig, Message},
    MaybeTlsStream, WebSocketStream,
};

const IO: Duration = Duration::from_secs(8);
const HEARTBEAT: Duration = Duration::from_secs(20);
const MAX_FRAME: usize = 256 * 1024;
const QUEUE: usize = 24;
type Socket = WebSocketStream<MaybeTlsStream<TcpStream>>;

fn endpoint(url: &str, key: &str) -> Option<reqwest::Url> {
    let mut url = reqwest::Url::parse(url).ok()?;
    if !url.username().is_empty()
        || url.password().is_some()
        || url.path() != "/"
        || url.query().is_some()
        || url.fragment().is_some()
        || key.is_empty()
    {
        return None;
    }
    let scheme = match (url.scheme(), url.host_str()?) {
        ("https", _) => "wss",
        ("http", "127.0.0.1" | "localhost" | "[::1]") => "ws",
        _ => return None,
    };
    url.set_scheme(scheme).ok()?;
    url.set_path("/realtime/v1/websocket");
    url.query_pairs_mut()
        .append_pair("apikey", key)
        .append_pair("vsn", "1.0.0");
    Some(url)
}

pub struct Realtime {
    worker: JoinHandle<()>,
    ready: Arc<AtomicBool>,
    outgoing: mpsc::Sender<Vec<u8>>,
    incoming: mpsc::Receiver<Vec<u8>>,
}

impl Drop for Realtime {
    fn drop(&mut self) {
        self.worker.abort();
    }
}

impl Realtime {
    pub fn open(session: &SessionFile) -> Option<Self> {
        let url = endpoint(&session.supabase_url, &session.anon_key)?;
        let topic = live::topic(&session.user_id);
        let token = session.access_token.clone();
        if token.is_empty() || session.user_id.is_empty() {
            return None;
        }
        let (outgoing, rx) = mpsc::channel(QUEUE);
        let (tx, incoming) = mpsc::channel(QUEUE);
        let ready = Arc::new(AtomicBool::new(false));
        let active = ready.clone();
        let worker = tokio::spawn(async move {
            let _ = run(url, topic, token, active, rx, tx).await;
        });
        Some(Self {
            worker,
            ready,
            outgoing,
            incoming,
        })
    }

    pub fn closed(&self) -> bool {
        self.worker.is_finished()
    }
    pub fn connected(&self) -> bool {
        self.ready.load(Ordering::Acquire) && !self.closed()
    }
    pub fn receive(&mut self) -> Option<Vec<u8>> {
        self.incoming.try_recv().ok()
    }
    pub fn send(&self, ciphertext: Vec<u8>) -> bool {
        self.connected()
            && ciphertext.len() <= live::MAX_SEALED
            && self.outgoing.try_send(ciphertext).is_ok()
    }
}

fn broadcast(topic: &str, reference: u64, bytes: &[u8]) -> Value {
    json!({"topic":topic,"event":"broadcast","ref":reference.to_string(),
        "payload":{"type":"broadcast","event":"oa","payload":{"sealed":B64.encode(bytes)}}})
}

fn extract(topic: &str, value: &Value) -> Option<Vec<u8>> {
    if value["topic"] != topic || value["event"] != "broadcast" {
        return None;
    }
    let message = &value["payload"];
    if message["type"] != "broadcast"
        || message["event"] != "oa"
        || !message["persist"].is_null()
        || message["payload"].as_object()?.len() != 1
    {
        return None;
    }
    // Realtime can attach an ID to a live broadcast. It is neither proof of
    // delivery nor a reason to accept a replay.
    let meta = &message["meta"];
    if !meta.is_null()
        && (!meta.is_object()
            || !matches!(meta.get("replayed"), None | Some(Value::Bool(false)))
            || meta.get("persist").is_some())
    {
        return None;
    }
    let raw = message["payload"]["sealed"].as_str()?;
    if raw.len() > live::MAX_SEALED.div_ceil(3) * 4 {
        return None;
    }
    let bytes = B64.decode(raw).ok()?;
    (bytes.len() <= live::MAX_SEALED && !bytes.is_empty()).then_some(bytes)
}

async fn write(socket: &mut Socket, message: Value) -> Option<()> {
    timeout(IO, socket.send(Message::Text(message.to_string().into())))
        .await
        .ok()?
        .ok()
}

async fn run(
    url: reqwest::Url,
    topic: String,
    token: String,
    ready: Arc<AtomicBool>,
    mut outgoing: mpsc::Receiver<Vec<u8>>,
    incoming: mpsc::Sender<Vec<u8>>,
) -> Option<()> {
    let config = WebSocketConfig::default()
        .max_message_size(Some(MAX_FRAME))
        .max_frame_size(Some(MAX_FRAME));
    let (mut socket, _) = timeout(
        IO,
        connect_async_with_config(url.as_str(), Some(config), true),
    )
    .await
    .ok()?
    .ok()?;
    write(&mut socket,json!({"topic":topic,"event":"phx_join","ref":"1","payload":{
        "access_token":token,
        "config":{"broadcast":{"self":false,"ack":false},"presence":{"enabled":false},"postgres_changes":[],"private":false}
    }})).await?;
    drop(token);
    let mut pulse = interval(HEARTBEAT);
    pulse.set_missed_tick_behavior(MissedTickBehavior::Delay);
    pulse.tick().await;
    let mut reference = 1u64;
    let mut pending = None;
    let mut joined = false;
    let deadline = Instant::now() + IO;
    loop {
        tokio::select! {
            _=tokio::time::sleep_until(deadline),if !joined=>return None,
            _=pulse.tick()=> {
                if pending.is_some() || !joined {return None}
                reference+=1;
                pending=Some(reference.to_string());
                write(&mut socket,json!({"topic":"phoenix","event":"heartbeat","ref":pending,"payload":{}})).await?;
            }
            packet=outgoing.recv(), if joined=>{
                reference+=1;
                write(&mut socket,broadcast(&topic,reference,&packet?)).await?;
            }
            message=socket.next()=>{
                let text=match message?.ok()? {
                    Message::Close(_)=>return None,
                    Message::Text(text)=>text,
                    _=>continue,
                };
                let Ok(value)=serde_json::from_str::<Value>(&text) else {continue};
                if value["event"]=="phx_reply" {
                    if value["topic"]==topic && value["ref"]=="1" && !joined {
                        if value["payload"]["status"]!="ok" {return None}
                        joined=true;
                        ready.store(true,Ordering::Release);
                    }else if value["topic"]=="phoenix" && pending.is_some() && value["ref"].as_str()==pending.as_deref() {
                        if value["payload"]["status"]!="ok" {return None}
                        pending=None;
                    }
                    continue;
                }
                if value["topic"]!=topic{continue}
                match value["event"].as_str(){
                    Some("phx_close"|"phx_error")=>return None,
                    Some("system") if value["payload"]["status"]=="error"=>return None,
                    Some("broadcast") if joined=>{
                        if let Some(bytes)=extract(&topic,&value){
                            // On overload decline the frame. Without a peer
                            // receipt the sender can retry, even after restart.
                            let _=incoming.try_send(bytes);
                        }
                    }
                    _=>{}
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn realtime_uses_wss_without_credentials_in_the_authority_or_redirect_path() {
        let url = endpoint("https://localhost/", "sb_publishable_demo").unwrap();
        assert_eq!(
            url.as_str(),
            "wss://localhost/realtime/v1/websocket?apikey=sb_publishable_demo&vsn=1.0.0"
        );
        assert!(endpoint("http://127.0.0.1:7201", "test").is_some());
        for url in [
            "http://example.com",
            "ws://example.com",
            "https://x@y",
            "https://x/?debug=true",
            "https://x/sneak",
        ] {
            assert!(endpoint(url, "test").is_none());
        }
    }

    #[test]
    fn only_the_sealed_body_goes_out_and_replay_is_ignored() {
        let bytes = b"sealed";
        let mut frame = broadcast("topic", 2, bytes);
        assert_eq!(
            frame,
            json!({"topic":"topic","ref":"2","event":"broadcast","payload":{"type":"broadcast","event":"oa","payload":{"sealed":"c2VhbGVk"}}})
        );
        assert_eq!(extract("topic", &frame), Some(bytes.to_vec()));
        assert!(extract("other", &frame).is_none());
        frame["payload"]["meta"] = json!({"id":"id","replayed":false});
        assert_eq!(extract("topic", &frame), Some(bytes.to_vec()));
        frame["payload"]["persist"] = json!(true);
        assert!(extract("topic", &frame).is_none());
        frame["payload"].as_object_mut().unwrap().remove("persist");
        frame["payload"]["meta"] = json!({"replayed":true});
        assert!(extract("topic", &frame).is_none());
    }
}
