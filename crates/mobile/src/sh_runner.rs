//! Safe-subset wrapper around POSIX process-group controls for Android `sh`.
//! Lives outside `basic_tools.rs` (which is `#![forbid(unsafe_code)]`).
use crate::basic_tools::{ensure_root, resolve_existing};
use onagents_tools::basic::{default_timeout, format_shell_result};
use std::io::Read;
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

pub fn execute_sh(command: &str, cwd: &str, root_dir: &Path, timeout_secs: Option<u32>) -> String {
    #[cfg(target_os = "android")]
    let shell_bin = if Path::new("/system/bin/sh").exists() {
        "/system/bin/sh"
    } else {
        "/bin/sh"
    };
    #[cfg(not(target_os = "android"))]
    let shell_bin = "/bin/sh";

    let canonical_root = match ensure_root(root_dir) {
        Ok(r) => r,
        Err(e) => return e,
    };
    let resolved_cwd = if cwd.trim().is_empty() || cwd == "." {
        canonical_root.clone()
    } else {
        match resolve_existing(&canonical_root, cwd) {
            Ok(p) if p.is_dir() => p,
            Ok(_) => return "cwd 不是目录。".into(),
            Err(e) => return e,
        }
    };
    let mut cmd = Command::new(shell_bin);
    cmd.arg("-c")
        .arg(command)
        .current_dir(&resolved_cwd)
        .env_clear()
        .env(
            "PATH",
            "/system/bin:/system/xbin:/usr/local/bin:/usr/bin:/bin",
        )
        .env("HOME", &resolved_cwd)
        .env("TMPDIR", &resolved_cwd)
        .env("LANG", "C.UTF-8")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    cmd.process_group(0);

    let mut child = match cmd.spawn() {
        Ok(c) => c,
        Err(e) => return format!("无法启动 {shell_bin}：{e}"),
    };
    let pid = child.id() as i32;
    let stdout = child.stdout.take();
    let stderr = child.stderr.take();
    let out_h = thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut s) = stdout {
            let mut limited = (&mut s).take(64 * 1024 + 1);
            let _ = limited.read_to_end(&mut buf);
        }
        let truncated = buf.len() as u64 > 64 * 1024;
        buf.truncate(64 * 1024);
        (buf, truncated)
    });
    let err_h = thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(mut s) = stderr {
            let mut limited = (&mut s).take(64 * 1024 + 1);
            let _ = limited.read_to_end(&mut buf);
        }
        let truncated = buf.len() as u64 > 64 * 1024;
        buf.truncate(64 * 1024);
        (buf, truncated)
    });

    let secs = default_timeout(timeout_secs).clamp(1, 120);
    let deadline = Instant::now() + Duration::from_secs(u64::from(secs));
    let mut timed_out = false;
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break Some(st),
            Ok(None) => {}
            Err(_) => break None,
        }
        if Instant::now() >= deadline {
            timed_out = true;
            unsafe {
                libc::kill(-pid, libc::SIGKILL);
            }
            let _ = child.kill();
            let _ = child.wait();
            break None;
        }
        thread::sleep(Duration::from_millis(25));
    };
    // Kill any leftover background grandchildren in the same process group.
    unsafe {
        libc::kill(-pid, libc::SIGKILL);
    }
    let (out, out_t) = out_h.join().unwrap_or_default();
    let (err, err_t) = err_h.join().unwrap_or_default();
    if timed_out {
        format_shell_result(
            None,
            true,
            out_t || err_t,
            &String::from_utf8_lossy(&out),
            &format!(
                "（命令超过 {secs} 秒未结束，进程组已终止）\n{}",
                String::from_utf8_lossy(&err)
            ),
        )
    } else {
        match status.and_then(|s| s.code()) {
            Some(code) => format_shell_result(
                Some(code),
                false,
                out_t || err_t,
                &String::from_utf8_lossy(&out),
                &String::from_utf8_lossy(&err),
            ),
            None => format_shell_result(
                None,
                false,
                out_t || err_t,
                &String::from_utf8_lossy(&out),
                &String::from_utf8_lossy(&err),
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sh_runs_in_root_and_times_out_process_group() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let ok = execute_sh(
            "printf sh-ran-ok > out.txt && cat out.txt",
            ".",
            &root,
            Some(5),
        );
        assert!(
            ok.contains("exit_code=0") && ok.contains("sh-ran-ok"),
            "{ok}"
        );
        assert_eq!(fs_read(&root.join("out.txt")), "sh-ran-ok");

        let esc = execute_sh("pwd", "../", &root, Some(5));
        assert!(esc.contains("越出"), "{esc}");

        let start = std::time::Instant::now();
        let timed = execute_sh(
            "(sleep 3; echo survived > leak.txt) & sleep 20",
            ".",
            &root,
            Some(1),
        );
        assert!(timed.contains("timed_out=true"), "{timed}");
        assert!(
            start.elapsed().as_secs() < 6,
            "timeout took too long: {:?}",
            start.elapsed()
        );
        std::thread::sleep(Duration::from_millis(2400));
        assert!(
            !root.join("leak.txt").exists(),
            "grandchild survived process-group kill"
        );
    }

    fn fs_read(p: &Path) -> String {
        std::fs::read_to_string(p).unwrap_or_default()
    }
}
