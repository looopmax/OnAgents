//! The app uses bounded text transforms. The standalone Host uses two fixed,
//! sandboxed executables with no paths, caller arguments or inherited environment.
use super::scoped::TEXT_MAX;
use super::{plan::Output, AccessKind, INVALID};
use std::process::Stdio;
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    process::{Child, Command},
};

const ERROR: &str = "隔离进程未能完成，文件未被修改。";

// An app-sandboxed helper cannot install the standalone Seatbelt profile.
// Choose before showing the approval and keep that decision for this process.
// Never retry a failed sandbox command with an unrestricted child.
fn in_app() -> bool {
    static APP: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *APP.get_or_init(|| {
        std::env::current_exe().map_or(true, |exe| {
            exe.ancestors().nth(2).is_some_and(|p| {
                p.ends_with("Contents")
                    && p.parent()
                        .and_then(|p| p.extension())
                        .is_some_and(|e| e == "app")
            })
        })
    })
}

pub(super) fn describe(kind: AccessKind) -> Result<(&'static str, &'static str), String> {
    if in_app() {
        let title = match kind {
            AccessKind::AccessCount => "内置统计 · 行数、词数、字节数",
            AccessKind::AccessSort => "内置排序 · 按 UTF-8 字节顺序",
            _ => return Err(INVALID.into()),
        };
        Ok((
            title,
            "仅在应用沙箱内存中处理本次批准的文本。不开启子进程，不联网，不改原件。",
        ))
    } else {
        Ok((
            executable(kind)?,
            "隔离临时目录内运行，仅读取所选文件的标准输入副本。无网络，不改原件。",
        ))
    }
}

fn executable(kind: AccessKind) -> Result<&'static str, String> {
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
    let mut args = executable(kind)?.split_ascii_whitespace();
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

// Equivalent to the two commands in the C locale. No path, process, network
// or storage is exposed to this operation. Reject excess output as usual.
fn transform(kind: AccessKind, input: &[u8]) -> Result<Output, String> {
    if input.len() > TEXT_MAX || input.contains(&0) {
        return Err(INVALID.into());
    }
    let text = std::str::from_utf8(input).map_err(|_| INVALID)?;
    let result = match kind {
        AccessKind::AccessCount => {
            let lines = input.iter().filter(|&&b| b == b'\n').count();
            let words = input
                .split(|b| b.is_ascii_whitespace() || *b == 0x0b)
                .filter(|word| !word.is_empty())
                .count();
            format!("{lines:8}{words:8}{:8}\n", input.len())
        }
        AccessKind::AccessSort => {
            let mut lines: Vec<_> = text.split_terminator('\n').collect();
            lines.sort_unstable();
            let mut result = String::with_capacity(text.len());
            for line in lines {
                result.push_str(line);
                result.push('\n');
            }
            result
        }
        _ => return Err(INVALID.into()),
    };
    Output::text(result.into_bytes())
}

pub(super) async fn run(kind: AccessKind, bytes: Vec<u8>) -> Result<Output, String> {
    if bytes.len() > TEXT_MAX || !cfg!(target_os = "macos") {
        return Err(INVALID.into());
    }
    if in_app() {
        return transform(kind, &bytes);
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
    async fn bounded_app_tools_agree_with_the_standalone_sandbox() {
        assert!(!in_app());
        for sample in [
            "",
            "\n\n",
            "a\nz\nb",
            "b\r\na\r\n",
            "中 文\né\nA\n",
            "a\tb\x0bc\u{a0}d\n",
            "$(echo test)\na\n",
        ] {
            for kind in [AccessCount, AccessSort] {
                let builtin = transform(kind, sample.as_bytes()).unwrap();
                let reference = run(kind, sample.as_bytes().to_vec()).await.unwrap();
                assert_eq!(builtin.bytes, reference.bytes, "{kind:?}: {sample:?}");
            }
        }
        assert!(transform(AccessWrite, b"no").is_err());
        assert!(transform(AccessSort, b"\0").is_err());
        assert!(transform(AccessCount, &[0xff]).is_err());
        assert!(transform(AccessCount, &vec![b'a'; TEXT_MAX + 1]).is_err());
        assert!(transform(AccessSort, &vec![b'a'; TEXT_MAX]).is_err());
        assert_eq!(
            transform(AccessSort, &vec![b'\n'; TEXT_MAX])
                .unwrap()
                .bytes
                .len(),
            TEXT_MAX
        );
    }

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
