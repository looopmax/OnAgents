//! Local text-only ACP clients. A session is scoped to one owner, profile,
//! conversation and allowlisted executable. History only lives in that child.
mod launch;
mod stdio;
use onagents_core::wire::AcpService;
use std::{
    collections::BTreeMap,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
    time::Duration,
};
use tokio::{
    sync::{mpsc, oneshot},
    task::AbortHandle,
};

pub(super) fn installed() -> Vec<String> {
    launch::IDS
        .iter()
        .filter(|id| launch::find(id).is_some())
        .map(|id| id.to_string())
        .collect()
}
pub(super) async fn probe(id: &str) -> Result<AcpService, String> {
    static PROBES: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(2);
    let _slot = PROBES
        .try_acquire()
        .map_err(|_| "已有 ACP 程序正在检测，请稍后重试。")?;
    let program = launch::find(id).ok_or("此设备未安装该 ACP 程序。")?;
    probe_program(id, &program).await.map_err(|reason| {
        if id == "opencode" && reason == "ACP 程序已经退出。" {
            "OpenCode 未完成隔离 stdio 握手，请检查该版本是否依赖独立后台服务。".to_owned()
        } else {
            reason
        }
    })
}
async fn probe_program(id: &str, p: &launch::Program) -> Result<AcpService, String> {
    let (v1, v2) = tokio::join!(
        stdio::Link::open(p, 1, false),
        stdio::Link::open(p, 2, false)
    );
    let supported_protocol_versions = [&v1, &v2]
        .into_iter()
        .filter_map(|r| r.as_ref().ok().map(|s| u32::from(s.version)))
        .collect();
    let first = v1.or(v2)?;
    Ok(AcpService {
        name: id.into(),
        title: match id {
            "opencode" => "OpenCode",
            "commandcode" => "Command Code",
            "kimi" => "Kimi Code",
            "claude" => "Claude Code",
            "pi" => "Pi",
            "deepseek" => "DeepSeek Harness",
            "minimax" => "MiniMax Code",
            other => other,
        }
        .into(),
        version: first.release.clone(),
        protocol_version: first.version.into(),
        supported_protocol_versions,
        transport: "stdio".into(),
        text_prompt: true,
        cancellation: true,
        model_ready: false,
    })
}
type Key = (String, String, String, String);
struct Handle {
    sender: mpsc::Sender<Job>,
    abort: AbortHandle,
    connected: Arc<AtomicBool>,
    lease: Arc<()>,
    used: std::time::Instant,
}
struct Job {
    _lease: Arc<()>,
    text: String,
    cancel: Arc<AtomicBool>,
    answer: oneshot::Sender<Result<String, String>>,
}
fn sessions() -> &'static Mutex<BTreeMap<Key, Handle>> {
    static SESSIONS: OnceLock<Mutex<BTreeMap<Key, Handle>>> = OnceLock::new();
    SESSIONS.get_or_init(Mutex::default)
}
pub(super) fn connected(owner: &str) -> Vec<String> {
    sessions()
        .lock()
        .map(|table| {
            table
                .iter()
                .filter(|((_, account, _, _), handle)| {
                    account == owner
                        && !handle.sender.is_closed()
                        && handle.connected.load(Ordering::Acquire)
                })
                .map(|((id, _, _, _), _)| id.clone())
                .collect()
        })
        .unwrap_or_default()
}
pub(super) fn stop_all(owner: &str) {
    for id in launch::IDS {
        stop(id, owner);
    }
}
pub(super) fn stop(id: &str, owner: &str) {
    if let Ok(mut sessions) = sessions().lock() {
        sessions.retain(|(provider, account, _, _), h| {
            if provider == id && account == owner {
                h.abort.abort();
                false
            } else {
                !h.sender.is_closed()
            }
        });
    }
}
pub(super) async fn prompt(
    id: &str,
    owner: &str,
    agent: &str,
    thread: &str,
    text: &str,
    cancel: Arc<AtomicBool>,
) -> Result<String, String> {
    let program = launch::find(id).ok_or("此设备未安装该 ACP 程序。")?;
    start(
        (id.into(), owner.into(), agent.into(), thread.into()),
        program,
        text,
        cancel,
    )
    .await
}
async fn start(
    key: Key,
    program: launch::Program,
    text: &str,
    cancel: Arc<AtomicBool>,
) -> Result<String, String> {
    if [&key.1, &key.2, &key.3]
        .into_iter()
        .any(|s| s.is_empty() || s.len() > 256 || s.chars().any(char::is_control))
        || text.trim().is_empty()
        || text.len() > 65536
    {
        return Err("ACP 会话或文本长度无效。".into());
    }
    if cancel.load(Ordering::Acquire) {
        return Err("ACP 调用已取消。".into());
    }
    let (answer, result) = oneshot::channel();
    {
        let mut sessions = sessions().lock().map_err(|_| "ACP 会话不可用。")?;
        sessions.retain(|_, h| !h.sender.is_closed());
        if !sessions.contains_key(&key) && sessions.len() >= 8 {
            let oldest = sessions
                .iter()
                .filter(|(_, h)| Arc::strong_count(&h.lease) == 1)
                .min_by_key(|(_, h)| h.used)
                .map(|(k, _)| k.clone())
                .ok_or("其他 ACP 会话正在使用中，请稍后再试。")?;
            if let Some(idle) = sessions.remove(&oldest) {
                idle.abort.abort();
            }
        }
        // Never retain group context, a one-shot fact grant or plan inputs in a reusable process.
        let ephemeral =
            key.3.starts_with("group/") || key.3.starts_with("design/") || key.3.contains("/turn/");
        let handle = sessions.entry(key).or_insert_with(|| {
            let (sender, rx) = mpsc::channel(1);
            let connected = Arc::new(AtomicBool::new(false));
            let abort =
                tokio::spawn(worker(program, rx, ephemeral, connected.clone())).abort_handle();
            Handle {
                sender,
                abort,
                connected,
                lease: Arc::new(()),
                used: std::time::Instant::now(),
            }
        });
        handle.used = std::time::Instant::now();
        handle
            .sender
            .try_send(Job {
                _lease: handle.lease.clone(),
                text: text.into(),
                cancel,
                answer,
            })
            .map_err(|_| "该 ACP 会话已有请求等待执行。")?;
    }
    result.await.map_err(|_| "ACP 会话已停止。")?
}
async fn worker(
    program: launch::Program,
    mut jobs: mpsc::Receiver<Job>,
    ephemeral: bool,
    connected: Arc<AtomicBool>,
) {
    let mut link = None;
    while let Ok(Some(mut job)) = tokio::time::timeout(Duration::from_secs(180), jobs.recv()).await
    {
        if job.answer.is_closed() || job.cancel.load(Ordering::Acquire) {
            continue;
        }
        let work = async {
            if link.is_none() {
                let mut opened = match stdio::Link::open(&program, 1, true).await {
                    Ok(v) => v,
                    Err(_) => stdio::Link::open(&program, 2, true).await?,
                };
                opened.new_session().await?;
                link = Some(opened);
                connected.store(true, Ordering::Release);
            }
            link.as_mut()
                .ok_or("ACP 会话不可用。")?
                .prompt(&job.text)
                .await
        };
        let interrupted = async {
            loop {
                if job.cancel.load(Ordering::Acquire) {
                    break;
                }
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
        };
        let result = tokio::select! {
            res=tokio::time::timeout(Duration::from_secs(120),work)=>res.unwrap_or_else(|_|Err("ACP 调用超时。".into())),
            _=interrupted=>Err("ACP 调用已取消。".into()),
            _=job.answer.closed()=>Err("ACP 调用已取消。".into()),
        };
        let failed = result.is_err();
        if failed || ephemeral {
            jobs.close();
        }
        if failed {
            if let Some(child) = link.as_mut() {
                child.cancel().await;
            }
        }
        let _ = job.answer.send(result);
        if failed || ephemeral {
            break;
        }
    }
}
#[cfg(all(test, target_os = "macos"))]
mod tests;
