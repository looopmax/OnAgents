//! Linux and macOS process boundary. Only authenticated local peers can send frames.
mod acp;
mod activity;
mod basic_tools;
mod bridge_sync;
mod connectors;
#[cfg(target_os = "macos")]
mod credentials;
mod engine;
mod generation;
mod js_tool;
mod model;
mod provider;
mod service;

use fs2::FileExt;
use onagents_bridge::{encode_reply, error_reply, Request, MAX_COMMAND};
use service::Host;
use std::{
    env, fs, io,
    os::unix::fs::{DirBuilderExt, FileTypeExt, MetadataExt, OpenOptionsExt},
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

fn private_dir(dir: PathBuf) -> io::Result<PathBuf> {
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

const SOCKET_PATH_LIMIT: usize = if cfg!(target_os = "macos") { 103 } else { 107 };

// Darwin allows 103 bytes plus a NUL, Linux allows 107. A sandboxed
// macOS HOME includes Library/Containers/<bundle>/Data. Only shorten the
// two socket names, keeping the workspace and its exclusive lock stable.
// Keep in sync with packages/platform/lib/src/desktop_socket.dart.
fn socket_paths(home: &Path, limit: usize) -> io::Result<[PathBuf; 2]> {
    let standard = home.join(".local/share/onagents");
    let paths = [standard.join("host.sock"), standard.join("sync.sock")];
    if paths[0].as_os_str().len() <= limit {
        return Ok(paths);
    }
    let short = home.join(".onagents");
    let paths = [short.join("host"), short.join("sync")];
    if paths[0].as_os_str().len() > limit {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "本机用户目录路径过长。",
        ));
    }
    Ok(paths)
}

fn clear_stale_socket(path: &Path) -> io::Result<()> {
    match path.symlink_metadata() {
        Ok(meta) if meta.file_type().is_socket() && meta.uid() == unsafe { libc::geteuid() } => {
            fs::remove_file(path)
        }
        Ok(_) => Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "本机连接路径已被占用。",
        )),
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error),
    }
}

fn home_dir() -> io::Result<PathBuf> {
    env::var_os("HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .ok_or_else(|| io::Error::other("请检查主目录设置。"))
}

fn data_dir(home: &Path) -> io::Result<PathBuf> {
    let data = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home.join(".local/share"));
    private_dir(data.join("onagents"))
}

async fn serve(open_host: impl FnOnce(PathBuf) -> Result<Host, String>) -> io::Result<()> {
    // All launches from this account rendezvous at one stable address,
    // even if two launchers specify different XDG data roots. Hold the
    // lock for the whole lifetime, including model verification and stop.
    let home = home_dir()?;
    let root = home.join(".local/share");
    let runtime = private_dir(root.join("onagents"))?;
    let Some(_instance) = claim(&runtime)? else {
        return Ok(());
    };
    let dir = data_dir(&home)?;
    // Keep honoring the original data lock for previous versions.
    let _storage = if fs::canonicalize(&runtime)? != fs::canonicalize(&dir)? {
        let Some(lock) = claim(&dir)? else {
            return Ok(());
        };
        Some(lock)
    } else {
        None
    };
    let [socket, sync_socket] = socket_paths(&home, SOCKET_PATH_LIMIT)?;
    if let Some(parent) = socket.parent().filter(|path| *path != runtime) {
        private_dir(parent.to_owned())?;
    }
    clear_stale_socket(&socket)?;
    clear_stale_socket(&sync_socket)?;
    let host = Arc::new(Mutex::new(open_host(dir).map_err(io::Error::other)?));
    let listener = UnixListener::bind(&socket)?;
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
    let _ = clear_stale_socket(&socket);
    let _ = clear_stale_socket(&sync_socket);
    let shutdown = host.lock().await.shutdown().await;
    result.and(shutdown.map_err(io::Error::other))
}

pub(super) fn run() -> io::Result<()> {
    // Set the process mask before starting any threads, including SQLite's.
    unsafe {
        libc::umask(0o077);
    }
    #[cfg(target_os = "macos")]
    if credentials::start()? {
        return Ok(());
    }
    #[cfg(feature = "inference")]
    if env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("--inference-worker")) {
        if let Some(file) = env::args_os().nth(2) {
            engine::worker(&PathBuf::from(file));
        }
        return Ok(());
    }
    if env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("--acp")) {
        let dir = data_dir(&home_dir()?)?;
        return tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?
            .block_on(acp::serve(dir));
    }
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()?
        .block_on(serve(Host::open))
}

#[cfg(test)]
mod endpoint_tests {
    use super::*;

    #[test]
    fn endpoints_count_utf8_bytes_and_never_move_the_database() {
        let suffix = "/.local/share/onagents/host.sock";
        let short = PathBuf::from(format!("/{}", "a".repeat(102 - suffix.len())));
        let [host, sync] = socket_paths(&short, 103).unwrap();
        assert_eq!(host.as_os_str().len(), 103);
        assert_eq!(sync, short.join(".local/share/onagents/sync.sock"));
        let long = PathBuf::from(format!("{}家", short.display()));
        assert_eq!(
            socket_paths(&long, 103).unwrap(),
            [long.join(".onagents/host"), long.join(".onagents/sync")]
        );
        assert_eq!(
            socket_paths(&long, 107).unwrap()[0],
            long.join(".local/share/onagents/host.sock")
        );
        let too_long = PathBuf::from(format!("/{}", "家".repeat(32)));
        assert!(socket_paths(&too_long, 103).is_err());
    }

    #[test]
    fn startup_only_removes_owned_socket_files() {
        use std::os::unix::{fs::symlink, net::UnixListener};
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("host");
        clear_stale_socket(&path).unwrap();
        drop(UnixListener::bind(&path).unwrap());
        let link = root.path().join("link");
        symlink(&path, &link).unwrap();
        assert!(clear_stale_socket(&link).is_err());
        assert!(link.is_symlink());
        clear_stale_socket(&path).unwrap();
        fs::write(&path, "owned by the user").unwrap();
        assert!(clear_stale_socket(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"owned by the user");
    }
}

#[cfg(test)]
mod manager_recovery_fixture;
