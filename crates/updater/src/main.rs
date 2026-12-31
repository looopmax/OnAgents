#[cfg(unix)]
mod canonical;
mod error;
mod job;
#[cfg(unix)]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(test)]
mod updater_tests;
mod util;
#[cfg(windows)]
mod windows;
#[cfg(not(windows))]
mod windows_stub {
    use crate::error::{err, Result};
    use crate::job::Job;
    use std::path::Path;
    pub fn run_windows_job(_job: &Job, _verify_only: bool) -> Result<Option<&'static str>> {
        err(
            "unsupported_target",
            "windows-x64 target requires a Windows updater binary",
        )
    }
    #[allow(dead_code)]
    pub fn rollback_windows(_root: &Path, _updates_root: &Path) -> Result<()> {
        err("unsupported_target", "Windows rollback requires Windows")
    }
}
#[cfg(not(windows))]
use windows_stub as windows;

use job::{validate_job, verify_package, write_last_update, Job};
use serde_json::json;
use std::path::PathBuf;
use std::process::ExitCode;

struct Cli {
    job_path: Option<PathBuf>,
    verify_only: bool,
    rollback: bool,
    root: Option<PathBuf>,
    updates_root: Option<PathBuf>,
}

fn parse_args() -> std::result::Result<Cli, String> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut cli = Cli {
        job_path: None,
        verify_only: false,
        rollback: false,
        root: None,
        updates_root: None,
    };
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--job" => {
                i += 1;
                if i >= args.len() {
                    return Err("--job requires a path".to_string());
                }
                cli.job_path = Some(PathBuf::from(&args[i]));
            }
            "--verify-only" => cli.verify_only = true,
            "--rollback" => cli.rollback = true,
            "--root" => {
                i += 1;
                if i >= args.len() {
                    return Err("--root requires a path".to_string());
                }
                cli.root = Some(PathBuf::from(&args[i]));
            }
            "--updates-root" => {
                i += 1;
                if i >= args.len() {
                    return Err("--updates-root requires a path".to_string());
                }
                cli.updates_root = Some(PathBuf::from(&args[i]));
            }
            other => return Err(format!("unknown argument: {other}")),
        }
        i += 1;
    }
    Ok(cli)
}

fn run_verify_or_install(job: &Job, verify_only: bool) -> error::Result<Option<&'static str>> {
    verify_package(job)?;
    if verify_only {
        return run_precheck_only(job);
    }
    match job.target.as_str() {
        "macos" => {
            #[cfg(target_os = "macos")]
            {
                macos::run_macos_job(job, false)?;
                Ok(None)
            }
            #[cfg(not(target_os = "macos"))]
            error::err("unsupported_target", "macos target requires macOS binary")
        }
        "linux-x64-tar" => {
            #[cfg(unix)]
            {
                linux::run_linux_job(job, false)?;
                Ok(None)
            }
            #[cfg(not(unix))]
            error::err("unsupported_target", "linux target requires a Unix binary")
        }
        "windows-x64" => windows::run_windows_job(job, false),
        _ => error::err("unsupported_target", "unsupported target"),
    }
}

fn run_precheck_only(job: &Job) -> error::Result<Option<&'static str>> {
    match job.target.as_str() {
        "macos" => {
            #[cfg(target_os = "macos")]
            {
                macos::run_macos_job(job, true)?;
                Ok(None)
            }
            #[cfg(not(target_os = "macos"))]
            error::err("unsupported_target", "macos target requires macOS binary")
        }
        "linux-x64-tar" => {
            #[cfg(unix)]
            {
                linux::run_linux_job(job, true)?;
                Ok(None)
            }
            #[cfg(not(unix))]
            error::err("unsupported_target", "linux target requires a Unix binary")
        }
        "windows-x64" => windows::run_windows_job(job, true),
        _ => error::err("unsupported_target", "unsupported target"),
    }
}

fn run_rollback(cli: &Cli) -> error::Result<()> {
    let root = cli
        .root
        .as_ref()
        .ok_or_else(|| "rollback requires --root".to_string());
    let updates_root = cli
        .updates_root
        .as_ref()
        .ok_or_else(|| "rollback requires --updates-root".to_string());
    let root = match root {
        Ok(r) => r,
        Err(e) => return error::err("invalid_args", e),
    };
    let updates_root = match updates_root {
        Ok(u) => u,
        Err(e) => return error::err("invalid_args", e),
    };
    #[cfg(target_os = "macos")]
    {
        macos::rollback_macos(root, updates_root)
    }
    #[cfg(target_os = "linux")]
    {
        linux::rollback_linux(root, updates_root)
    }
    #[cfg(windows)]
    {
        windows::rollback_windows(root, updates_root)
    }
}

fn main() -> ExitCode {
    let cli = match parse_args() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("onagents-updater: invalid_args: {}", e);
            return std::process::ExitCode::from(1);
        }
    };

    if cli.rollback {
        return match run_rollback(&cli) {
            Ok(()) => {
                println!("{}", json!({"status": "rolledBack"}));
                std::process::ExitCode::SUCCESS
            }
            Err(e) => {
                eprintln!("onagents-updater: {}: {}", e.code, e.message);
                std::process::ExitCode::from(1)
            }
        };
    }

    let job_path = match cli.job_path {
        Some(p) => p,
        None => {
            eprintln!("onagents-updater: invalid_args: --job is required");
            return std::process::ExitCode::from(1);
        }
    };

    let raw = match std::fs::read(&job_path) {
        Ok(b) => b,
        Err(e) => {
            eprintln!("onagents-updater: invalid_job: cannot read job file: {}", e);
            return std::process::ExitCode::from(1);
        }
    };
    let job: Job = match serde_json::from_slice(&raw) {
        Ok(j) => j,
        Err(e) => {
            eprintln!("onagents-updater: invalid_job: invalid job json: {}", e);
            return std::process::ExitCode::from(1);
        }
    };

    let updates_root = PathBuf::from(&job.updates_root);
    let _ = crate::util::create_private_dir(&updates_root);
    crate::util::append_log(&updates_root, "start", "ok");

    if let Err(e) = validate_job(&job, cli.verify_only) {
        crate::util::append_log(&updates_root, "validate_job", e.code);
        if !cli.verify_only {
            write_last_update(&updates_root, &job, "failed", e.code);
        }
        eprintln!("onagents-updater: {}: {}", e.code, e.message);
        return std::process::ExitCode::from(1);
    }

    crate::util::append_log(&updates_root, "verify_package", "ok");
    match run_verify_or_install(&job, cli.verify_only) {
        Ok(pre_done) => {
            crate::util::append_log(&updates_root, "done", "success");
            if !cli.verify_only {
                match pre_done {
                    None => write_last_update(&updates_root, &job, "success", "ok"),
                    Some(status) if status != "success" => {
                        write_last_update(&updates_root, &job, status, "restored_previous")
                    }
                    Some(_) => {}
                }
            }
            let summary = json!({
                "status": if cli.verify_only { "verified" } else { pre_done.unwrap_or("success") },
                "target": job.target,
                "toBuild": job.to_build,
            });
            println!("{}", summary);
            std::process::ExitCode::SUCCESS
        }
        Err(e) => {
            crate::util::append_log(&updates_root, "error", e.code);
            if !cli.verify_only {
                write_last_update(&updates_root, &job, "failed", e.code);
            }
            eprintln!("onagents-updater: {}: {}", e.code, e.message);
            std::process::ExitCode::from(1)
        }
    }
}
