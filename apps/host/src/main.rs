mod agent_loop;
mod agent_ui;
mod collaboration;
mod context;
mod discovery;
mod engine;
mod files;
mod model;
mod runtime;
mod schema;
mod store;
use schema::local::v3 as wire;

use fs2::FileExt;
use prost::Message;
use runtime::Host;
use sha2::{Digest, Sha256};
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
use wire::{Command, Reply};

const MAX_COMMAND: usize = 64 * 1024;
const MAX_REPLY: usize = 1024 * 1024;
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

async fn read(stream: &mut UnixStream) -> Result<(Command, Vec<u8>), String> {
    let n = stream.read_u32().await.map_err(|_| "未收到命令。")? as usize;
    if !(1..=MAX_COMMAND).contains(&n) {
        return Err("命令大小超出限制。".into());
    }
    let mut buf = vec![0; n];
    stream
        .read_exact(&mut buf)
        .await
        .map_err(|_| "命令不完整。")?;
    let cmd = Command::decode(&*buf).map_err(|_| "命令格式无效。")?;
    Ok((cmd, Sha256::digest(&buf).to_vec()))
}

async fn respond(mut stream: UnixStream, host: Arc<Mutex<Host>>, stopped: Arc<Notify>) {
    let result = match timeout(IO_TIMEOUT, read(&mut stream)).await {
        Ok(Ok((cmd, digest))) => host.lock().await.handle(cmd, &digest).await,
        Ok(Err(reason)) => Err(reason),
        Err(_) => return,
    };
    let reply = result.unwrap_or_else(|error| Reply {
        version: 3,
        error,
        ..Default::default()
    });
    let mut body = reply.encode_to_vec();
    if body.len() > MAX_REPLY {
        body = Reply {
            version: 3,
            error: "回复超过本机传输上限。".into(),
            ..Default::default()
        }
        .encode_to_vec();
    }
    let _ = timeout(IO_TIMEOUT, async {
        stream.write_u32(body.len() as u32).await?;
        stream.write_all(&body).await?;
        stream.shutdown().await
    })
    .await;
    if reply.stopping {
        stopped.notify_one();
    }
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
    let slots = Arc::new(Semaphore::new(16));
    let stopped = Arc::new(Notify::new());
    let mut timer = tokio::time::interval(Duration::from_millis(120));
    let mut term = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;
    loop {
        tokio::select! {
            _ = stopped.notified() => break,
            _ = term.recv() => break,
            _ = tokio::signal::ctrl_c() => break,
            _ = timer.tick() => { host.lock().await.tick().await.map_err(io::Error::other)?; }
            conn = listener.accept() => {
                let (stream,_) = conn?;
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
    }
    drop(listener);
    let _ = fs::remove_file(socket);
    Ok(())
}

fn main() -> io::Result<()> {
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
