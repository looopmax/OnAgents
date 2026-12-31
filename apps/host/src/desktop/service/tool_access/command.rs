//! Two fixed executables. No shell, no caller arguments, inherited environment
//! or access to the original path. A closed pipe cancels the whole process.
use super::{plan::Output, AccessKind, INVALID};
use onagents_tools::scoped::TEXT_MAX;
use std::process::Stdio;
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    process::{Child, Command},
};

const ERROR: &str = "隔离进程未能完成，文件未被修改。";

pub(super) fn describe(kind: AccessKind) -> Result<&'static str, String> {
    match kind {
        AccessKind::AccessCount => Ok("/usr/bin/wc -l -w -c"),
        AccessKind::AccessSort => Ok("/usr/bin/sort"),
        _ => Err(INVALID.into()),
    }
}

struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        if let Some(pid) = self.0.id() {
            // SAFETY: this child was spawned as a separate process-group leader.
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
            let _ = self.0.start_kill();
        }
    }
}

fn start(kind: AccessKind, dir: &std::path::Path) -> Result<Process, String> {
    let mut args = describe(kind)?.split_ascii_whitespace();
    let program = args.next().ok_or(INVALID)?;
    let profile = format!(
        r#"(version 1)
(deny default)
(import "system.sb")
(deny network* file-write* process-fork)
(allow process-exec file-read* file-map-executable (literal "{program}"))"#
    );
    let mut cmd = Command::new("/usr/bin/sandbox-exec");
    cmd.arg("-p")
        .arg(profile)
        .arg(program)
        .args(args)
        .process_group(0)
        .kill_on_drop(true)
        .env_clear()
        .env("LC_ALL", "C")
        .current_dir(dir)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    // SAFETY: only async-signal-safe syscalls run between fork and exec.
    unsafe {
        cmd.pre_exec(|| {
            for (resource, limit) in [
                (libc::RLIMIT_CPU, 3),
                (libc::RLIMIT_CORE, 0),
                (libc::RLIMIT_FSIZE, 0),
                (libc::RLIMIT_NOFILE, 64),
            ] {
                let r = libc::rlimit {
                    rlim_cur: limit,
                    rlim_max: limit,
                };
                if libc::setrlimit(resource, &r) != 0 {
                    return Err(std::io::Error::last_os_error());
                }
            }
            Ok(())
        });
    }
    cmd.spawn()
        .map(Process)
        .map_err(|_| "无法创建隔离进程，已停止。".into())
}

pub(super) async fn run(kind: AccessKind, bytes: Vec<u8>) -> Result<Output, String> {
    if bytes.len() > TEXT_MAX || !cfg!(target_os = "macos") {
        return Err(INVALID.into());
    }
    let dir = tempfile::tempdir().map_err(|_| ERROR)?;
    let mut child = start(kind, dir.path())?;
    let mut input = child.0.stdin.take().ok_or(ERROR)?;
    let mut output = child
        .0
        .stdout
        .take()
        .ok_or(ERROR)?
        .take((TEXT_MAX + 1) as u64);
    let mut result = Vec::new();
    let send = async move { input.write_all(&bytes).await };
    tokio::try_join!(send, output.read_to_end(&mut result)).map_err(|_| ERROR)?;
    if result.len() > TEXT_MAX || !child.0.wait().await.map_err(|_| ERROR)?.success() {
        return Err(ERROR.into());
    }
    Output::text(result)
}

#[cfg(all(test, target_os = "macos"))]
mod tests {
    use super::*;
    use AccessKind::*;
    #[tokio::test]
    async fn commands_treat_shell_syntax_as_bytes() {
        let sample = b"z\n$(echo test)\na\n";
        let out = run(AccessSort, sample.to_vec()).await.unwrap();
        assert_eq!(out.bytes, b"$(echo test)\na\nz\n");
        let out = run(AccessCount, sample.to_vec()).await.unwrap();
        let counts: String = String::from_utf8(out.bytes).unwrap();
        assert_eq!(
            counts.split_whitespace().collect::<Vec<_>>(),
            ["3", "4", "17"]
        );
        assert!(run(AccessWrite, b"x".to_vec()).await.is_err());
    }

    #[tokio::test]
    async fn cancellation_reaps_blocked_command_group() {
        let tmp = tempfile::tempdir().unwrap();
        let proc = start(AccessCount, tmp.path()).unwrap();
        let group = proc.0.id().unwrap() as i32;
        drop(proc);
        for _ in 0..100 {
            // SAFETY: signal 0 only checks existence of our own process group.
            if unsafe { libc::kill(-group, 0) } != 0
                && std::io::Error::last_os_error().raw_os_error() == Some(libc::ESRCH)
            {
                return;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        panic!("cancel left the process group running");
    }
}
