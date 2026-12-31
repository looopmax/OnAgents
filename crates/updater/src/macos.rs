use crate::error::{err, Result, UpdateError};
use crate::job::{Job, LastUpdateRecord, BUNDLE_ID};
use crate::util::{
    acquire_host_locks, now_unix, random_hex, sync_dir, write_json_atomic, TempDirGuard,
};
use serde_json::{json, Value};
use std::fs::{self, DirBuilder, OpenOptions};
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::process::Command;

fn ditto_copy(src: &Path, dst: &Path) -> Result<()> {
    let status = Command::new("/usr/bin/ditto")
        .arg(src)
        .arg(dst)
        .status()
        .map_err(|e| UpdateError::new("activate_failed", format!("spawn ditto: {e}")))?;
    if !status.success() {
        return err("activate_failed", "ditto copy failed");
    }
    Ok(())
}

fn codesign_dump(app: &Path) -> String {
    let out = Command::new("/usr/bin/codesign")
        .arg("-dv")
        .arg("--verbose=4")
        .arg(app)
        .output();
    match out {
        Ok(o) => {
            let mut s = String::from_utf8_lossy(&o.stdout).into_owned();
            s.push('\n');
            s.push_str(&String::from_utf8_lossy(&o.stderr));
            s
        }
        Err(_) => String::new(),
    }
}

pub fn extract_team_id(app: &Path) -> Option<String> {
    for line in codesign_dump(app).lines() {
        if let Some(rest) = line.strip_prefix("TeamIdentifier=") {
            let val = rest.trim();
            if !val.is_empty() && val != "not set" {
                return Some(val.to_string());
            }
        }
    }
    None
}

fn extract_identifier(app: &Path) -> Option<String> {
    for line in codesign_dump(app).lines() {
        if let Some(rest) = line.strip_prefix("Identifier=") {
            return Some(rest.trim().to_string());
        }
    }
    None
}

fn find_staged_app(staging: &Path) -> Result<PathBuf> {
    let mut found = Vec::new();
    let direct = staging.join("OnAgents.app");
    if direct.is_dir() {
        found.push(direct);
    }
    if let Ok(entries) = fs::read_dir(staging) {
        for entry in entries.flatten() {
            let sub = entry.path().join("OnAgents.app");
            if sub.is_dir() {
                found.push(sub);
            }
        }
    }
    found.sort();
    found.dedup();
    if found.len() != 1 {
        return err(
            "package_invalid",
            "expected exactly one OnAgents.app in zip",
        );
    }
    Ok(found.remove(0))
}

fn run_cmd_checked(cmd: &mut Command, code: &'static str, what: &str) -> Result<()> {
    match cmd.output() {
        Ok(o) if o.status.success() => Ok(()),
        _ => err(code, format!("{what} failed")),
    }
}

pub fn precheck_package(job: &Job) -> Result<(TempDirGuard, PathBuf)> {
    let pkg = Path::new(&job.package_path);
    let is_zip = pkg
        .extension()
        .map(|e| e.eq_ignore_ascii_case("zip"))
        .unwrap_or(false);
    if !is_zip {
        return err("package_invalid", "macOS package must be a .zip archive");
    }
    let staging_path = PathBuf::from(format!(
        "/private/tmp/oa-updater-{}-{}",
        std::process::id(),
        random_hex(8)
    ));
    DirBuilder::new()
        .mode(0o700)
        .create(&staging_path)
        .map_err(|e| UpdateError::new("io_error", format!("create staging dir: {e}")))?;
    let guard = TempDirGuard {
        path: staging_path.clone(),
    };

    run_cmd_checked(
        Command::new("/usr/bin/ditto")
            .arg("-x")
            .arg("-k")
            .arg(pkg)
            .arg(&staging_path),
        "package_invalid",
        "ditto extract",
    )?;

    let app = find_staged_app(&staging_path)?;
    let plist = app.join("Contents/Info.plist");
    if !plist.is_file() {
        return err("package_invalid", "Contents/Info.plist missing");
    }
    let plutil_out = Command::new("/usr/bin/plutil")
        .args(["-extract", "CFBundleIdentifier", "raw", "-o", "-"])
        .arg(&plist)
        .output()
        .map_err(|e| UpdateError::new("package_invalid", format!("run plutil: {e}")))?;
    let bundle_id = String::from_utf8_lossy(&plutil_out.stdout)
        .trim()
        .to_string();
    if !plutil_out.status.success() || bundle_id != BUNDLE_ID {
        return err("package_invalid", "CFBundleIdentifier mismatch");
    }

    run_cmd_checked(
        Command::new("/usr/bin/codesign")
            .args(["--verify", "--deep", "--strict"])
            .arg(&app),
        "signature_invalid",
        "codesign --verify",
    )?;

    match extract_team_id(&app) {
        Some(cand_tid) => {
            let expected = if !job.team_id.is_empty() {
                Some(job.team_id.clone())
            } else if !job.app_path.is_empty() && Path::new(&job.app_path).exists() {
                extract_team_id(Path::new(&job.app_path))
            } else {
                None
            };
            if let Some(exp) = expected {
                if exp != cand_tid {
                    return err(
                        "team_mismatch",
                        "TeamIdentifier does not match expected team",
                    );
                }
            }
            let host = app.join("Contents/MacOS/onagents-host");
            if !host.is_file() {
                return err("signature_invalid", "missing onagents-host helper");
            }
            run_cmd_checked(
                Command::new("/usr/bin/codesign")
                    .arg("--verify")
                    .arg("--strict")
                    .arg(&host),
                "signature_invalid",
                "codesign onagents-host",
            )?;
            let host_id = extract_identifier(&host).unwrap_or_default();
            if !host_id.starts_with("dev.looopmax.onagents") {
                return err("signature_invalid", "onagents-host identifier mismatch");
            }
        }
        None => {
            if !job.allow_adhoc {
                return err("missing_team_id", "ad-hoc app requires allowAdhoc");
            }
        }
    }

    if !job.allow_adhoc {
        run_cmd_checked(
            Command::new("/usr/sbin/spctl")
                .args(["--assess", "--type", "execute"])
                .arg(&app),
            "notarization_failed",
            "spctl assessment",
        )?;
    }

    Ok((guard, app))
}

fn resolve_dest(job: &Job) -> PathBuf {
    if !job.install_root.is_empty() {
        let p = PathBuf::from(&job.install_root);
        if p.to_string_lossy().ends_with(".app") {
            return p;
        }
        return p.join("OnAgents.app");
    }
    if !job.app_path.is_empty() && !job.app_path.starts_with("/Volumes/") {
        let p = PathBuf::from(&job.app_path);
        let candidate = if p.to_string_lossy().ends_with(".app") {
            p
        } else {
            p.join("OnAgents.app")
        };
        if let Some(parent) = candidate.parent() {
            if parent.is_dir() {
                let probe = parent.join(format!(".oa-wtest-{}", random_hex(4)));
                if OpenOptions::new()
                    .write(true)
                    .create_new(true)
                    .open(&probe)
                    .is_ok()
                {
                    let _ = fs::remove_file(&probe);
                    return candidate;
                }
            }
        }
    }
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    home.join("Applications/OnAgents.app")
}

fn read_high_water(updates_root: &Path) -> (Option<u64>, u32) {
    fs::read(updates_root.join("updater-state.json"))
        .ok()
        .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
        .map(|v| {
            (
                v.get("highestBuild").and_then(|n| n.as_u64()),
                v.get("workspaceSchema")
                    .and_then(|n| n.as_u64())
                    .unwrap_or(0) as u32,
            )
        })
        .unwrap_or((None, 0))
}

pub fn run_macos_job(job: &Job, verify_only: bool) -> Result<()> {
    let (guard, staged_app) = precheck_package(job)?;
    if verify_only {
        drop(guard);
        return Ok(());
    }

    crate::util::wait_for_parent_exit(job.parent_pid)?;
    let _host_locks = acquire_host_locks(&crate::job::job_host_locks(job))?;
    let updates_root = PathBuf::from(&job.updates_root);
    let (existing_high, _) = read_high_water(&updates_root);
    if let Some(h) = existing_high {
        if job.to_build <= h {
            return err(
                "build_replay",
                format!("build {} <= highest {}", job.to_build, h),
            );
        }
    }

    let dest = resolve_dest(job);
    let parent = dest
        .parent()
        .ok_or_else(|| UpdateError::new("activate_failed", "dest has no parent"))?
        .to_path_buf();
    fs::create_dir_all(&parent)
        .map_err(|e| UpdateError::new("activate_failed", format!("create dest parent: {e}")))?;

    let tmp_new = parent.join(format!(".OnAgents.new-{}", random_hex(6)));
    if let Err(e) = ditto_copy(&staged_app, &tmp_new) {
        let _ = fs::remove_dir_all(&tmp_new);
        return Err(e);
    }

    let mut old_tmp: Option<PathBuf> = None;
    if fs::symlink_metadata(&dest).is_ok() {
        let cand = parent.join(format!(".OnAgents.old-{}", random_hex(6)));
        if let Err(e) = fs::rename(&dest, &cand) {
            let _ = fs::remove_dir_all(&tmp_new);
            return err("activate_failed", format!("rename old app: {e}"));
        }
        old_tmp = Some(cand);
    }

    if let Err(e) = fs::rename(&tmp_new, &dest) {
        if let Some(ref old) = old_tmp {
            let _ = fs::rename(old, &dest);
        }
        let _ = fs::remove_dir_all(&tmp_new);
        return err(
            "activate_failed",
            format!("activate new app rename failed: {e}"),
        );
    }
    sync_dir(&parent);

    let backup_dir = updates_root.join("rollback-backup");
    let backup_app = backup_dir.join("OnAgents.app");
    let mut saved_backup = false;
    if let Some(old) = old_tmp {
        let _ = fs::remove_dir_all(&backup_dir);
        if fs::create_dir_all(&backup_dir).is_ok() {
            if fs::rename(&old, &backup_app).is_err() {
                if ditto_copy(&old, &backup_app).is_ok() {
                    let _ = fs::remove_dir_all(&old);
                    saved_backup = true;
                }
            } else {
                saved_backup = true;
            }
        }
        if !saved_backup {
            let _ = fs::remove_dir_all(&old);
        }
    }
    sync_dir(&updates_root);

    let meta_path = if saved_backup {
        json!(backup_app.to_string_lossy())
    } else {
        Value::Null
    };
    let _ = write_json_atomic(
        &updates_root.join("rollback-meta.json"),
        &json!({
            "path": meta_path,
            "fromBuild": job.from_build,
            "workspaceSchema": job.workspace_schema,
        }),
    );
    let new_high = existing_high.unwrap_or(job.from_build).max(job.to_build);
    write_json_atomic(
        &updates_root.join("updater-state.json"),
        &json!({"highestBuild": new_high, "workspaceSchema": job.workspace_schema}),
    )?;

    drop(guard);

    if job.relaunch {
        run_cmd_checked(
            Command::new("/usr/bin/open").arg("-n").arg(&dest),
            "relaunch_failed",
            "open -n app",
        )?;
    }
    Ok(())
}

pub fn rollback_macos(root: &Path, updates_root: &Path) -> Result<()> {
    let meta_bytes = fs::read(updates_root.join("rollback-meta.json"))
        .map_err(|_| UpdateError::new("rollback_unavailable", "missing rollback-meta.json"))?;
    let meta: Value = serde_json::from_slice(&meta_bytes)
        .map_err(|_| UpdateError::new("rollback_unavailable", "invalid rollback-meta.json"))?;
    let (_, cur_schema) = read_high_water(updates_root);
    let meta_schema = meta
        .get("workspaceSchema")
        .and_then(|n| n.as_u64())
        .unwrap_or(0) as u32;
    if cur_schema != 0 && meta_schema != cur_schema {
        return err(
            "rollback_schema_mismatch",
            "rollback workspace schema mismatch",
        );
    }
    let backup = meta
        .get("path")
        .and_then(|p| p.as_str())
        .map(PathBuf::from)
        .unwrap_or_else(|| updates_root.join("rollback-backup/OnAgents.app"));
    if !backup.is_dir() {
        return err("rollback_unavailable", "rollback backup app missing");
    }
    let root_str = root.to_string_lossy();
    let dest = if root_str.ends_with(".app") {
        root.to_path_buf()
    } else {
        root.join("OnAgents.app")
    };
    let parent = dest
        .parent()
        .ok_or_else(|| UpdateError::new("activate_failed", "rollback dest has no parent"))?
        .to_path_buf();
    fs::create_dir_all(&parent)
        .map_err(|e| UpdateError::new("activate_failed", format!("mkdir rollback parent: {e}")))?;
    let tmp_new = parent.join(format!(".OnAgents.rb-new-{}", random_hex(6)));
    ditto_copy(&backup, &tmp_new)?;
    let mut old_tmp = None;
    if dest.exists() {
        let cand = parent.join(format!(".OnAgents.rb-old-{}", random_hex(6)));
        fs::rename(&dest, &cand)
            .map_err(|e| UpdateError::new("activate_failed", format!("rename current app: {e}")))?;
        old_tmp = Some(cand);
    }
    if let Err(e) = fs::rename(&tmp_new, &dest) {
        if let Some(ref o) = old_tmp {
            let _ = fs::rename(o, &dest);
        }
        return err("activate_failed", format!("rollback switch failed: {e}"));
    }
    sync_dir(&parent);
    if let Some(o) = old_tmp {
        let _ = fs::remove_dir_all(o);
    }
    let rec = LastUpdateRecord {
        from_build: meta.get("fromBuild").and_then(|n| n.as_u64()).unwrap_or(0),
        to_build: 0,
        target: "macos".to_string(),
        status: "rolledBack".to_string(),
        reason_code: "manual_rollback".to_string(),
        timestamp: now_unix(),
    };
    let _ = write_json_atomic(&updates_root.join("last-update.json"), &rec);
    Ok(())
}
