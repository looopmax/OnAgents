use crate::error::{err, Result, UpdateError};
use ring::rand::{SecureRandom, SystemRandom};
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or(Duration::ZERO)
        .as_secs()
}

pub fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}

pub fn hex_decode(s: &str) -> std::result::Result<Vec<u8>, ()> {
    if s.len() % 2 != 0 {
        return Err(());
    }
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(s.len() / 2);
    for pair in bytes.chunks_exact(2) {
        let hi = (pair[0] as char).to_digit(16).ok_or(())?;
        let lo = (pair[1] as char).to_digit(16).ok_or(())?;
        out.push(((hi << 4) | lo) as u8);
    }
    Ok(out)
}

pub fn random_hex(len_bytes: usize) -> String {
    let mut buf = vec![0u8; len_bytes];
    let rng = SystemRandom::new();
    if rng.fill(&mut buf).is_err() {
        let fallback = format!("{}{}{}", now_unix(), std::process::id(), buf.len());
        let digest = ring::digest::digest(&ring::digest::SHA256, fallback.as_bytes());
        return hex_encode(digest.as_ref());
    }
    hex_encode(&buf)
}

pub fn create_private_dir(path: &Path) -> Result<()> {
    fs::create_dir_all(path)
        .map_err(|e| UpdateError::new("io_error", format!("create dir failed: {e}")))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(path, fs::Permissions::from_mode(0o700))
            .map_err(|e| UpdateError::new("io_error", format!("chmod dir failed: {e}")))?;
    }
    Ok(())
}

pub fn sync_dir(path: &Path) {
    if let Ok(dir) = File::open(path) {
        let _ = dir.sync_all();
    }
}

pub fn atomic_write(path: &Path, bytes: &[u8]) -> Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| UpdateError::new("io_error", "path has no parent"))?;
    fs::create_dir_all(parent)
        .map_err(|e| UpdateError::new("io_error", format!("create parent failed: {e}")))?;
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "state".to_string());
    let tmp = parent.join(format!(".{name}.tmp-{}", random_hex(8)));
    let write_res = (|| -> std::io::Result<()> {
        let mut f = OpenOptions::new().write(true).create_new(true).open(&tmp)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            f.set_permissions(fs::Permissions::from_mode(0o600))?;
        }
        f.write_all(bytes)?;
        f.sync_all()?;
        drop(f);
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    if let Err(e) = write_res {
        let _ = fs::remove_file(&tmp);
        return err("io_error", format!("atomic write failed: {e}"));
    }
    sync_dir(parent);
    Ok(())
}

pub fn write_json_atomic<T: serde::Serialize>(path: &Path, value: &T) -> Result<()> {
    let bytes = serde_json::to_vec(value)
        .map_err(|e| UpdateError::new("io_error", format!("serialize failed: {e}")))?;
    atomic_write(path, &bytes)
}

pub fn append_log(updates_root: &Path, stage: &str, code: &str) {
    let _ = fs::create_dir_all(updates_root);
    let path = updates_root.join("updater.log");
    if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(path) {
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = f.set_permissions(fs::Permissions::from_mode(0o600));
        }
        let _ = writeln!(f, "{} {} {}", now_unix(), stage, code);
    }
}

pub struct TempDirGuard {
    pub path: PathBuf,
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

#[cfg(unix)]
pub fn flock_exclusive_nb(file: &File) -> std::io::Result<()> {
    use std::os::unix::io::AsRawFd;
    let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if rc == 0 {
        Ok(())
    } else {
        Err(std::io::Error::last_os_error())
    }
}

#[cfg(unix)]
pub fn flock_exclusive_block(file: &File) -> std::io::Result<()> {
    use std::os::unix::io::AsRawFd;
    loop {
        let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX) };
        if rc == 0 {
            return Ok(());
        }
        let e = std::io::Error::last_os_error();
        if e.kind() != std::io::ErrorKind::Interrupted {
            return Err(e);
        }
    }
}

pub fn default_lock_files() -> Vec<PathBuf> {
    let mut out = Vec::new();
    if let Some(home) = std::env::var_os("HOME").map(PathBuf::from) {
        out.push(home.join(".local/share/onagents/host.lock"));
        out.push(
            home.join(
                "Library/Containers/dev.looopmax.onagents/Data/.local/share/onagents/host.lock",
            ),
        );
    }
    out
}

pub fn acquire_host_locks(paths: &[PathBuf]) -> Result<Vec<File>> {
    let mut held = Vec::new();
    {
        for path in paths {
            let path = path.clone();
            if let Ok(meta) = fs::symlink_metadata(&path) {
                if !meta.is_file() {
                    continue;
                }
                let mut opts = OpenOptions::new();
                opts.read(true).write(true);
                #[cfg(unix)]
                {
                    use std::os::unix::fs::OpenOptionsExt;
                    opts.custom_flags(libc::O_NOFOLLOW);
                }
                if let Ok(file) = opts.open(&path) {
                    #[cfg(unix)]
                    if flock_exclusive_nb(&file).is_err() {
                        return err("host_busy", "local host lock is held");
                    }
                    held.push(file);
                }
            }
        }
    }
    Ok(held)
}

pub fn process_exited(pid: u32) -> bool {
    if pid == 0 {
        return false;
    }
    #[cfg(unix)]
    unsafe {
        if libc::kill(pid as libc::pid_t, 0) == 0 {
            return false;
        }
        let e = std::io::Error::last_os_error();
        e.raw_os_error() == Some(libc::ESRCH)
    }
    #[cfg(windows)]
    {
        use windows_sys::Win32::System::Threading::{OpenProcess, PROCESS_SYNCHRONIZE};
        unsafe {
            let h = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
            if h.is_null() {
                return true;
            }
            windows_sys::Win32::Foundation::CloseHandle(h);
            false
        }
    }
}

pub fn wait_for_parent_exit(pid: u32) -> Result<()> {
    if pid == 0 {
        return err("parent_timeout", "invalid parent pid");
    }
    #[cfg(windows)]
    {
        use windows_sys::Win32::Foundation::{CloseHandle, WAIT_OBJECT_0};
        use windows_sys::Win32::System::Threading::{
            OpenProcess, WaitForSingleObject, PROCESS_SYNCHRONIZE,
        };
        unsafe {
            let h = OpenProcess(PROCESS_SYNCHRONIZE, 0, pid);
            if h.is_null() {
                return Ok(());
            }
            let rc = WaitForSingleObject(h, 120_000);
            CloseHandle(h);
            if rc == WAIT_OBJECT_0 {
                return Ok(());
            }
            return err(
                "parent_timeout",
                "timed out waiting for parent process to exit",
            );
        }
    }
    #[cfg(not(windows))]
    {
        let start = std::time::Instant::now();
        let timeout = Duration::from_secs(120);
        while start.elapsed() < timeout {
            if process_exited(pid) {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(200));
        }
        err(
            "parent_timeout",
            "timed out waiting for parent process to exit",
        )
    }
}
