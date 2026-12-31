use crate::canonical::to_python_canonical;
use crate::error::{err, Result, UpdateError};
use crate::job::{Job, LastUpdateRecord};
use crate::util::{
    acquire_host_locks, create_private_dir, flock_exclusive_block, hex_decode, now_unix,
    random_hex, sync_dir, write_json_atomic,
};
use ring::signature::{UnparsedPublicKey, ED25519};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::fs::{self, File};
#[cfg(target_os = "linux")]
use std::io::Read;
#[cfg(target_os = "linux")]
use std::io::Write;
use std::path::{Component, Path, PathBuf};
use std::process::{Command, Stdio};
#[cfg(target_os = "linux")]
use std::time::{Duration, Instant};

const CONTEXT: &[u8] = b"OnAgents/Linux/package/v1\x00";
const MAX_MANIFEST: u64 = 64 * 1024;

fn tar_program() -> &'static str {
    if Path::new("/usr/bin/tar").exists() {
        "/usr/bin/tar"
    } else {
        "tar"
    }
}

pub fn verify_manifest(job: &Job) -> Result<Option<Vec<u8>>> {
    if job.manifest_path.is_empty() {
        return Ok(None);
    }
    let path = Path::new(&job.manifest_path);
    if !path.exists() {
        return err("manifest_invalid", "manifestPath does not exist");
    }
    let meta = fs::symlink_metadata(path)
        .map_err(|e| UpdateError::new("manifest_invalid", format!("stat manifest: {e}")))?;
    if !meta.is_file() || meta.len() == 0 || meta.len() > MAX_MANIFEST {
        return err("manifest_invalid", "invalid manifest size or type");
    }
    let raw = fs::read(path)
        .map_err(|e| UpdateError::new("manifest_invalid", format!("read manifest: {e}")))?;
    let v: Value = serde_json::from_slice(&raw)
        .map_err(|_| UpdateError::new("manifest_invalid", "manifest is not valid JSON"))?;
    let body = v
        .get("body")
        .filter(|b| b.is_object())
        .ok_or_else(|| UpdateError::new("manifest_invalid", "missing body object"))?;
    let sig_hex = v
        .get("signature")
        .and_then(|s| s.as_str())
        .ok_or_else(|| UpdateError::new("manifest_invalid", "missing signature"))?;
    let sig = hex_decode(sig_hex)
        .map_err(|_| UpdateError::new("manifest_invalid", "invalid signature hex"))?;
    let pk = hex_decode(&job.public_key_hex)
        .map_err(|_| UpdateError::new("manifest_invalid", "invalid publicKeyHex"))?;
    if pk.len() != 32 || sig.len() != 64 {
        return err("manifest_invalid", "invalid key or signature length");
    }
    let mut msg = CONTEXT.to_vec();
    let canonical = to_python_canonical(body)
        .map_err(|e| UpdateError::new("manifest_invalid", format!("canonical body: {e}")))?;
    msg.extend_from_slice(&canonical);
    UnparsedPublicKey::new(&ED25519, &pk)
        .verify(&msg, &sig)
        .map_err(|_| {
            UpdateError::new("manifest_invalid", "Ed25519 signature verification failed")
        })?;

    let channel_ok = body.get("channel").and_then(|c| c.as_str()) == Some(job.channel.as_str());
    let size_ok = match body.get("size") {
        None | Some(Value::Null) => true,
        Some(s) => s.as_u64() == Some(job.size),
    };
    let sha_ok = body.get("sha256").and_then(|s| s.as_str()) == Some(job.sha256.as_str());
    let pkg = body.get("package");
    let build_ok = pkg.and_then(|p| p.get("build")).and_then(|b| b.as_u64()) == Some(job.to_build);
    let login_ok = pkg.and_then(|p| p.get("login")).and_then(|l| l.as_bool()) == Some(true);
    let workspace_ok = pkg
        .and_then(|p| p.get("workspace"))
        .and_then(|w| w.as_u64())
        .map(|w| matches!(w, 5..=8))
        .unwrap_or(false);
    let now = now_unix();
    let expires_ok = body
        .get("expires")
        .and_then(|e| e.as_u64())
        .map(|e| e > now)
        .unwrap_or(false);
    let issued_ok = body
        .get("issued")
        .and_then(|e| e.as_u64())
        .map(|i| i <= now + 300)
        .unwrap_or(false);

    if !(channel_ok
        && size_ok
        && sha_ok
        && build_ok
        && login_ok
        && workspace_ok
        && expires_ok
        && issued_ok)
    {
        return err(
            "manifest_invalid",
            "manifest body fields failed policy checks",
        );
    }
    Ok(Some(raw))
}

pub fn precheck_archive(package_path: &Path) -> Result<()> {
    let list_out = Command::new(tar_program())
        .arg("-tzf")
        .arg(package_path)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| UpdateError::new("package_invalid", format!("run tar list: {e}")))?;
    if list_out.stdout.len() > 8 * 1024 * 1024 {
        return err("package_invalid", "archive listing exceeds 8 MiB limit");
    }
    if !list_out.status.success() {
        return err("package_invalid", "tar listing failed");
    }
    let listing = std::str::from_utf8(&list_out.stdout)
        .map_err(|_| UpdateError::new("package_invalid", "archive listing is not UTF-8"))?;
    let mut seen = HashSet::new();
    let mut count = 0usize;
    for line in listing.lines() {
        if line.is_empty() {
            return err("package_invalid", "empty archive entry name");
        }
        count += 1;
        if count > 4096 {
            return err("package_invalid", "too many archive entries");
        }
        validate_entry_name(line, &mut seen)?;
    }
    if count == 0 {
        return err("package_invalid", "archive is empty");
    }

    let verbose = Command::new(tar_program())
        .arg("-tvzf")
        .arg(package_path)
        .stdin(Stdio::null())
        .output()
        .map_err(|e| UpdateError::new("package_invalid", format!("run tar verbose list: {e}")))?;
    if !verbose.status.success() || verbose.stdout.len() > 16 * 1024 * 1024 {
        return err("package_invalid", "verbose tar listing failed");
    }
    let verbose_str = std::str::from_utf8(&verbose.stdout)
        .map_err(|_| UpdateError::new("package_invalid", "verbose listing is not UTF-8"))?;
    for line in verbose_str.lines() {
        if line.trim().is_empty() {
            continue;
        }
        let first = line.chars().next().unwrap_or('?');
        if first != 'd' && first != '-' {
            return err("package_invalid", "archive contains links or special files");
        }
    }
    Ok(())
}

fn validate_entry_name(line: &str, seen: &mut HashSet<String>) -> Result<()> {
    if line.starts_with('/') || line.contains('\\') || line.len() > 512 {
        return err("package_invalid", format!("unsafe archive path: {line}"));
    }
    let trimmed = line.strip_suffix('/').unwrap_or(line);
    if trimmed.is_empty() {
        return err("package_invalid", "invalid root archive entry");
    }
    let parts: Vec<&str> = trimmed.split('/').collect();
    if parts[0] != "OnAgents"
        || parts
            .iter()
            .any(|p| *p == ".." || *p == "." || p.is_empty())
    {
        return err(
            "package_invalid",
            format!("archive entry outside OnAgents/: {line}"),
        );
    }
    if !seen.insert(trimmed.to_string()) {
        return err(
            "package_invalid",
            format!("duplicate archive entry: {line}"),
        );
    }
    Ok(())
}

fn verify_no_symlinks_and_files(app_dir: &Path) -> Result<()> {
    let meta = fs::symlink_metadata(app_dir)
        .map_err(|e| UpdateError::new("package_invalid", format!("missing OnAgents dir: {e}")))?;
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return err("package_invalid", "OnAgents root must be a real directory");
    }
    let mut stack = vec![app_dir.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let entries = fs::read_dir(&dir)
            .map_err(|e| UpdateError::new("package_invalid", format!("read slot dir: {e}")))?;
        for entry in entries {
            let entry = entry
                .map_err(|e| UpdateError::new("package_invalid", format!("dir entry: {e}")))?;
            let meta = fs::symlink_metadata(entry.path())
                .map_err(|e| UpdateError::new("package_invalid", format!("stat entry: {e}")))?;
            if meta.file_type().is_symlink() {
                return err("package_invalid", "extracted package contains a symlink");
            }
            if meta.is_dir() {
                stack.push(entry.path());
            }
        }
    }
    for rel in [
        "onagents",
        "onagents-host",
        "data/release.json",
        "lib/libapp.so",
        "lib/libflutter_linux_gtk.so",
    ] {
        let p = app_dir.join(rel);
        let m = fs::symlink_metadata(&p).map_err(|_| {
            UpdateError::new("package_invalid", format!("missing required file: {rel}"))
        })?;
        if !m.is_file() || m.file_type().is_symlink() {
            return err(
                "package_invalid",
                format!("required path is not regular file: {rel}"),
            );
        }
        #[cfg(target_os = "linux")]
        if m.len() == 0 {
            return err("package_invalid", format!("required file is empty: {rel}"));
        }
    }
    Ok(())
}

fn current_slot_name(root: &Path) -> Option<String> {
    let link = fs::read_link(root.join("current")).ok()?;
    for comp in link.components() {
        if let Component::Normal(name) = comp {
            let s = name.to_string_lossy();
            if s.len() == 32 && s.bytes().all(|b| b.is_ascii_hexdigit()) {
                return Some(s.to_string());
            }
        }
    }
    None
}

fn slot_floor(root: &Path, current: Option<&str>) -> u64 {
    let mut floor = fs::read(root.join("update-high-water.json"))
        .ok()
        .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
        .and_then(|v| {
            v.get("highestBuild")
                .or_else(|| v.get("highest"))
                .and_then(|n| n.as_u64())
        })
        .unwrap_or(0);
    if let Some(cur) = current {
        if let Ok(bytes) = fs::read(root.join("slots").join(cur).join("state.json")) {
            if let Ok(v) = serde_json::from_slice::<Value>(&bytes) {
                if let Some(h) = v.get("highest").and_then(|n| n.as_u64()) {
                    floor = floor.max(h);
                }
            }
        }
    }
    floor
}

pub fn run_linux_job(job: &Job, verify_only: bool) -> Result<()> {
    let manifest_bytes = verify_manifest(job)?;
    precheck_archive(Path::new(&job.package_path))?;
    if verify_only {
        return Ok(());
    }

    let root = if !job.install_root.is_empty() {
        PathBuf::from(&job.install_root)
    } else {
        std::env::var_os("HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("/"))
            .join(".local/opt/onagents")
    };
    create_private_dir(&root)?;
    create_private_dir(&root.join("slots"))?;
    let lock_file = File::create(root.join("update.lock"))
        .map_err(|e| UpdateError::new("io_error", format!("open update.lock: {e}")))?;
    flock_exclusive_block(&lock_file)
        .map_err(|e| UpdateError::new("io_error", format!("flock update.lock: {e}")))?;

    crate::util::wait_for_parent_exit(job.parent_pid)?;
    let _host_locks = acquire_host_locks(&crate::job::job_host_locks(job))?;

    let prev_slot = current_slot_name(&root);
    let floor = slot_floor(&root, prev_slot.as_deref());
    if job.to_build <= floor {
        return err(
            "build_replay",
            format!("build {} <= highest {}", job.to_build, floor),
        );
    }

    let slot_name = random_hex(16);
    let slot = root.join("slots").join(&slot_name);
    create_private_dir(&slot)?;
    let install_result = stage_and_activate(
        job,
        &root,
        &slot,
        &slot_name,
        prev_slot.as_deref(),
        floor,
        manifest_bytes.as_deref(),
    );
    if install_result.is_err() {
        let _ = fs::remove_dir_all(&slot);
    }
    install_result
}

#[allow(clippy::too_many_arguments)]
fn stage_and_activate(
    job: &Job,
    root: &Path,
    slot: &Path,
    slot_name: &str,
    prev_slot: Option<&str>,
    floor: u64,
    manifest_bytes: Option<&[u8]>,
) -> Result<()> {
    let status = Command::new(tar_program())
        .arg("-xzf")
        .arg(&job.package_path)
        .arg("-C")
        .arg(slot)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|e| UpdateError::new("package_invalid", format!("extract tar: {e}")))?;
    if !status.success() {
        return err("package_invalid", "tar extraction failed");
    }
    verify_no_symlinks_and_files(&slot.join("OnAgents"))?;

    let manifest_out = match manifest_bytes {
        Some(raw) => raw.to_vec(),
        None => serde_json::to_vec(&json!({
            "sha256": job.sha256,
            "size": job.size,
            "build": job.to_build,
        }))
        .unwrap_or_default(),
    };
    fs::write(slot.join("manifest.json"), manifest_out).map_err(|e| UpdateError {
        code: "io_error",
        message: format!("write slot manifest: {e}"),
    })?;
    let highest = job.to_build.max(floor);
    write_json_atomic(
        &slot.join("state.json"),
        &json!({"highest": highest, "previous": prev_slot}),
    )?;

    #[cfg(target_os = "linux")]
    if health_check(&slot.join("OnAgents")).is_err() {
        return err("health_failed", "candidate host health check failed");
    }

    sync_dir(slot);
    sync_dir(&root.join("slots"));

    let link_name = format!(".current-{}", random_hex(8));
    let tmp_link = root.join(&link_name);
    let target_rel = format!("slots/{}/OnAgents", slot_name);
    std::os::unix::fs::symlink(&target_rel, &tmp_link)
        .map_err(|e| UpdateError::new("io_error", format!("create current symlink: {e}")))?;
    if let Err(e) = fs::rename(&tmp_link, root.join("current")) {
        let _ = fs::remove_file(&tmp_link);
        return err("activate_failed", format!("rename current symlink: {e}"));
    }
    sync_dir(root);
    write_json_atomic(
        &root.join("update-high-water.json"),
        &json!({"highestBuild": highest}),
    )?;

    if job.relaunch {
        Command::new(root.join("current").join("onagents"))
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| UpdateError::new("relaunch_failed", format!("relaunch onagents: {e}")))?;
    }
    Ok(())
}

#[allow(dead_code)]
pub fn rollback_linux(root: &Path, updates_root: &Path) -> Result<()> {
    let cur_state = fs::read(root.join("current").join("state.json"))
        .ok()
        .and_then(|b| serde_json::from_slice::<Value>(&b).ok());
    let prev = cur_state
        .as_ref()
        .and_then(|v| v.get("previous"))
        .and_then(|p| p.as_str())
        .ok_or_else(|| {
            UpdateError::new("rollback_unavailable", "no previous Linux slot recorded")
        })?;
    let prev_dir = root.join("slots").join(prev);
    if !prev_dir.is_dir() {
        return err("rollback_unavailable", "previous slot directory missing");
    }
    let tmp_link = root.join(format!(".rollback-{}", random_hex(8)));
    std::os::unix::fs::symlink(format!("slots/{prev}/OnAgents"), &tmp_link)
        .map_err(|e| UpdateError::new("activate_failed", format!("rollback symlink: {e}")))?;
    if let Err(e) = fs::rename(&tmp_link, root.join("current")) {
        let _ = fs::remove_file(&tmp_link);
        return err("activate_failed", format!("rollback rename: {e}"));
    }
    sync_dir(root);
    let rec = LastUpdateRecord {
        from_build: 0,
        to_build: 0,
        target: "linux-x64-tar".to_string(),
        status: "rolledBack".to_string(),
        reason_code: "manual_rollback".to_string(),
        timestamp: now_unix(),
    };
    let _ = write_json_atomic(&updates_root.join("last-update.json"), &rec);
    Ok(())
}

#[cfg(target_os = "linux")]
fn health_check(app_dir: &Path) -> Result<()> {
    use std::os::unix::net::UnixStream;

    for rel in [
        "onagents",
        "onagents-host",
        "lib/libapp.so",
        "lib/libflutter_linux_gtk.so",
    ] {
        let mut f = File::open(app_dir.join(rel))
            .map_err(|_| UpdateError::new("health_failed", "cannot open candidate binary"))?;
        let mut header = [0u8; 20];
        f.read_exact(&mut header)
            .map_err(|_| UpdateError::new("health_failed", "cannot read ELF header"))?;
        if &header[..6] != b"\x7fELF\x02\x01" || header[18] != 0x3e || header[19] != 0x00 {
            return err("health_failed", "expected x86-64 ELF header");
        }
    }

    let home = PathBuf::from(format!("/tmp/oa-health-{}", random_hex(8)));
    create_private_dir(&home)?;
    let mut child = Command::new(app_dir.join("onagents-host"))
        .current_dir(app_dir)
        .env("HOME", &home)
        .env("PATH", "/usr/bin:/bin")
        .env("LANG", "C.UTF-8")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| {
            let _ = fs::remove_dir_all(&home);
            UpdateError::new("health_failed", format!("spawn host failed: {e}"))
        })?;

    let result = (|| -> Result<()> {
        let sock = home.join(".local/share/onagents/host.sock");
        let deadline = Instant::now() + Duration::from_secs(15);
        let mut stream = loop {
            if let Ok(s) = UnixStream::connect(&sock) {
                break s;
            }
            if Instant::now() >= deadline {
                return err("health_failed", "timed out waiting for host.sock");
            }
            if let Ok(Some(_)) = child.try_wait() {
                return err("health_failed", "candidate host exited before socket ready");
            }
            std::thread::sleep(Duration::from_millis(50));
        };
        stream
            .set_read_timeout(Some(Duration::from_secs(3)))
            .map_err(|e| UpdateError::new("health_failed", format!("set timeout: {e}")))?;
        stream
            .write_all(b"\x00\x00\x00\x02\x08\x03")
            .map_err(|e| UpdateError::new("health_failed", format!("write probe: {e}")))?;
        let mut len_buf = [0u8; 4];
        stream
            .read_exact(&mut len_buf)
            .map_err(|e| UpdateError::new("health_failed", format!("read length: {e}")))?;
        let size = u32::from_be_bytes(len_buf) as usize;
        if !(4..=1_048_576).contains(&size) {
            return err("health_failed", "invalid health response length");
        }
        let mut payload = vec![0u8; size];
        stream
            .read_exact(&mut payload)
            .map_err(|e| UpdateError::new("health_failed", format!("read payload: {e}")))?;
        if !payload.starts_with(b"\x08\x03\x1a") {
            return err("health_failed", "unexpected health response prefix");
        }
        Ok(())
    })();

    let _ = child.kill();
    let _ = child.wait();
    let _ = fs::remove_dir_all(&home);
    result
}
