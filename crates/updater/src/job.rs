use crate::error::{err, Result, UpdateError};
use crate::util::{hex_encode, now_unix};
use ring::digest;
use serde::{Deserialize, Serialize};
use std::fs::File;
use std::io::Read;
use std::path::Path;

pub const MAX_PACKAGE_SIZE: u64 = 536_870_912;
pub const BUNDLE_ID: &str = "dev.looopmax.onagents";

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Job {
    pub from_build: u64,
    pub to_build: u64,
    pub channel: String,
    pub target: String,
    pub package_path: String,
    pub sha256: String,
    pub size: u64,
    pub workspace_schema: u32,
    pub parent_pid: u32,
    pub updates_root: String,
    pub relaunch: bool,
    #[serde(default)]
    pub app_path: String,
    #[serde(default)]
    pub install_root: String,
    #[serde(default)]
    pub team_id: String,
    #[serde(default)]
    pub allow_adhoc: bool,
    #[serde(default)]
    pub manifest_path: String,
    #[serde(default)]
    pub public_key_hex: String,
    #[serde(default)]
    #[cfg_attr(not(windows), allow(dead_code))]
    pub allowed_thumbprints: Vec<String>,
    #[serde(default)]
    #[cfg_attr(not(windows), allow(dead_code))]
    pub previous_package_path: String,
    #[serde(default)]
    pub lock_dir: String,
}

pub fn job_host_locks(job: &Job) -> Vec<std::path::PathBuf> {
    if !job.lock_dir.is_empty() {
        vec![std::path::PathBuf::from(&job.lock_dir).join("host.lock")]
    } else {
        crate::util::default_lock_files()
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LastUpdateRecord {
    pub from_build: u64,
    pub to_build: u64,
    pub target: String,
    pub status: String,
    pub reason_code: String,
    pub timestamp: u64,
}

pub fn write_last_update(updates_root: &Path, job: &Job, status: &str, reason_code: &str) {
    let rec = LastUpdateRecord {
        from_build: job.from_build,
        to_build: job.to_build,
        target: job.target.clone(),
        status: status.to_string(),
        reason_code: reason_code.to_string(),
        timestamp: now_unix(),
    };
    let _ = crate::util::write_json_atomic(&updates_root.join("last-update.json"), &rec);
}

pub fn validate_job(job: &Job, verify_only: bool) -> Result<()> {
    if job.channel != "stable" && job.channel != "preview" {
        return err("invalid_job", "channel must be stable or preview");
    }
    if !matches!(
        job.target.as_str(),
        "macos" | "windows-x64" | "linux-x64-tar"
    ) {
        return err(
            "unsupported_target",
            format!("unsupported target: {}", job.target),
        );
    }
    if job.allow_adhoc && job.channel == "stable" {
        return err(
            "invalid_job",
            "allowAdhoc is forbidden on the stable channel",
        );
    }
    if !verify_only && job.to_build <= job.from_build {
        return err("invalid_job", "toBuild must be greater than fromBuild");
    }
    Ok(())
}

pub fn verify_package(job: &Job) -> Result<()> {
    let path = Path::new(&job.package_path);
    let meta = std::fs::symlink_metadata(path)
        .map_err(|e| UpdateError::new("package_hash_mismatch", format!("package metadata: {e}")))?;
    if !meta.file_type().is_file() || meta.file_type().is_symlink() {
        return err("package_hash_mismatch", "packagePath is not a regular file");
    }
    if meta.len() != job.size || job.size == 0 || job.size > MAX_PACKAGE_SIZE {
        return err("package_hash_mismatch", "package size mismatch");
    }
    if job.sha256.len() != 64
        || !job
            .sha256
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return err(
            "package_hash_mismatch",
            "sha256 must be 64 lowercase hex chars",
        );
    }
    let mut file = File::open(path)
        .map_err(|e| UpdateError::new("package_hash_mismatch", format!("open package: {e}")))?;
    let mut ctx = digest::Context::new(&digest::SHA256);
    let mut buf = [0u8; 65_536];
    loop {
        let n = file
            .read(&mut buf)
            .map_err(|e| UpdateError::new("package_hash_mismatch", format!("read package: {e}")))?;
        if n == 0 {
            break;
        }
        ctx.update(&buf[..n]);
    }
    let actual = hex_encode(ctx.finish().as_ref());
    if actual != job.sha256 {
        return err("package_hash_mismatch", "package sha256 mismatch");
    }
    Ok(())
}
