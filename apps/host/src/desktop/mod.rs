//! Linux process boundary. Only authenticated local peers can send frames.
mod bridge_sync;
mod coordinator;
mod engine;
mod model;
mod provider;
mod service;

use fs2::FileExt;
use onagents_bridge::{encode_reply, error_reply, Request, MAX_COMMAND};
use service::Host;
use std::{
    env, fs, io,
    os::unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt},
    path::{Path, PathBuf},
    sync::Arc,
    time::Duration,
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{UnixListener, UnixStream},
    sync::{Mutex, Notify, Semaphore},
    time::timeout,
};
const IO_TIMEOUT: Duration = Duration::from_secs(5);

fn private_dir(base: &Path) -> io::Result<PathBuf> {
    let dir = base.join("onagents");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir)?;
    let meta = dir.symlink_metadata()?;
    if !meta.is_dir() || meta.uid() != unsafe { libc::geteuid() } || meta.mode() & 0o077 != 0 {
        return Err(io::Error::other("OnAgents 数据目录必须只有本人可访问。"));
    }
    Ok(dir)
}

async fn read(stream: &mut UnixStream) -> Result<Request, String> {
    let n = stream.read_u32().await.map_err(|_| "未收到命令。")? as usize;
    if !(1..=MAX_COMMAND).contains(&n) {
        return Err("命令大小超出限制。".into());
    }
    let mut buf = vec![0; n];
    stream
        .read_exact(&mut buf)
        .await
        .map_err(|_| "命令不完整。")?;
    Request::decode(&buf)
}

async fn respond(mut stream: UnixStream, host: Arc<Mutex<Host>>, stopped: Arc<Notify>) {
    let (result, should_stop) = match timeout(IO_TIMEOUT, read(&mut stream)).await {
        Ok(Ok(request)) => {
            let mut host = host.lock().await;
            let was_stopping = host.stopping();
            let result = host.handle(&request).await;
            // A failed terminal commit also closes the writer. Only the
            // initiating request may stop the listener after its reply.
            (result, !was_stopping && host.stopping())
        }
        Ok(Err(reason)) => (Err(reason), false),
        Err(_) => return,
    };
    let reply = result.unwrap_or_else(error_reply);
    let body = encode_reply(&reply);
    let _ = timeout(IO_TIMEOUT, async {
        stream.write_u32(body.len() as u32).await?;
        stream.write_all(&body).await?;
        stream.shutdown().await
    })
    .await;
    if should_stop {
        stopped.notify_one();
    }
}

async fn respond_sync(mut stream: UnixStream, host: Arc<Mutex<Host>>) {
    let read_res = timeout(IO_TIMEOUT, async {
        let mut buf = Vec::new();
        let mut byte = [0u8; 1];
        while buf.len() <= 64 * 1024 {
            let n = stream.read(&mut byte).await?;
            if n == 0 {
                break;
            }
            if byte[0] == b'\n' {
                break;
            }
            buf.push(byte[0]);
        }
        Ok::<Vec<u8>, std::io::Error>(buf)
    })
    .await;
    let Ok(Ok(buf)) = read_res else { return };
    if buf.is_empty() || buf.len() > 64 * 1024 {
        return;
    }
    let reply = match serde_json::from_slice::<serde_json::Value>(&buf) {
        Ok(req) => match host.lock().await.handle_sync_rpc(&req) {
            Ok(result) => serde_json::json!({"ok": true, "result": result}),
            Err(error) => serde_json::json!({"ok": false, "error": error}),
        },
        Err(_) => serde_json::json!({"ok": false, "error": "请求 JSON 格式无效。"}),
    };
    let mut body = serde_json::to_vec(&reply).unwrap_or_else(|_| b"{\"ok\":false}".to_vec());
    body.push(b'\n');
    let _ = timeout(IO_TIMEOUT, async {
        stream.write_all(&body).await?;
        stream.shutdown().await
    })
    .await;
}

fn claim(dir: &Path) -> io::Result<Option<fs::File>> {
    let lock = fs::File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(dir.join("host.lock"))?;
    match lock.try_lock_exclusive() {
        Ok(()) => Ok(Some(lock)),
        Err(e) if e.kind() == io::ErrorKind::WouldBlock => Ok(None),
        Err(e) => Err(e),
    }
}

async fn serve() -> io::Result<()> {
    // All launches from this account rendezvous at one stable address,
    // even if two launchers specify different XDG data roots. Hold the
    // lock for the whole lifetime, including model verification and stop.
    let root = env::var_os("HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .ok_or_else(|| io::Error::other("请检查主目录设置。"))?
        .join(".local/share");
    let runtime = private_dir(&root)?;
    let Some(_instance) = claim(&runtime)? else {
        return Ok(());
    };
    let data = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or(root);
    let dir = private_dir(&data)?;
    // Keep honoring the original data lock for previous versions.
    let _storage = if fs::canonicalize(&runtime)? != fs::canonicalize(&dir)? {
        let Some(lock) = claim(&dir)? else {
            return Ok(());
        };
        Some(lock)
    } else {
        None
    };
    let socket = runtime.join("host.sock");
    let _ = fs::remove_file(&socket);
    let host = Arc::new(Mutex::new(Host::open(dir).map_err(io::Error::other)?));
    let listener = UnixListener::bind(&socket)?;
    let sync_socket = runtime.join("sync.sock");
    let _ = fs::remove_file(&sync_socket);
    let sync_listener = UnixListener::bind(&sync_socket)?;
    let slots = Arc::new(Semaphore::new(16));
    let stopped = Arc::new(Notify::new());
    let mut timer = tokio::time::interval(Duration::from_millis(120));
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    let result = loop {
        tokio::select! {
            _ = stopped.notified() => break Ok(()),
            _ = term.recv() => break Ok(()),
            _ = tokio::signal::ctrl_c() => break Ok(()),
            _ = timer.tick() => {
                if let Err(reason) = host.lock().await.tick().await {
                    break Err(io::Error::other(reason));
                }
            }
            sync_conn = sync_listener.accept() => {
                let (stream, _) = match sync_conn {
                    Ok(connection) => connection,
                    Err(error) => break Err(error),
                };
                if !stream.peer_cred().is_ok_and(|p| p.uid() == unsafe { libc::geteuid() }) { continue; }
                if let Ok(permit) = slots.clone().try_acquire_owned() {
                    let host = host.clone();
                    tokio::spawn(async move {
                        let _permit = permit;
                        respond_sync(stream, host).await;
                    });
                }
            }
            conn = listener.accept() => {
                let (stream,_) = match conn {
                    Ok(connection) => connection,
                    Err(error) => break Err(error),
                };
                if !stream.peer_cred().is_ok_and(|p|p.uid() == unsafe {libc::geteuid()}) {continue;}
                if let Ok(permit) = slots.clone().try_acquire_owned() {
                    let host = host.clone();
                    let stopped = stopped.clone();
                    tokio::spawn(async move {
                        let _permit = permit;
                        respond(stream,host,stopped).await;
                    });
                }
            }
        }
    };
    drop(listener);
    drop(sync_listener);
    let _ = fs::remove_file(socket);
    let _ = fs::remove_file(sync_socket);
    let shutdown = host.lock().await.shutdown().await;
    result.and(shutdown.map_err(io::Error::other))
}

pub(super) fn run() -> io::Result<()> {
    // Set the process mask before starting any threads, including SQLite's.
    unsafe {
        libc::umask(0o077);
    }
    #[cfg(feature = "inference")]
    if env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("--inference-worker")) {
        if let Some(file) = env::args_os().nth(2) {
            engine::worker(&PathBuf::from(file));
        }
        return Ok(());
    }
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()?
        .block_on(serve())
}
