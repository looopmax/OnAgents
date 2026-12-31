//! Local desktop execution for foundational tools. Every path is confined to
//! the configured root directory; shell processes run in their own process group.
use onagents_tools::basic::{
    default_timeout, format_file_read, format_readdir, format_shell_result, BasicToolRequest,
    EntryInfo, MAX_LIST_ENTRIES, MAX_READ_LINES,
};
use std::{
    fs, io,
    os::unix::{fs::DirBuilderExt, fs::PermissionsExt},
    path::{Path, PathBuf},
    process::Stdio,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::io::{AsyncRead, AsyncReadExt};

const MAX_READ_BYTES: u64 = 4 * 1024 * 1024;
const SHELL_STREAM_CAP: u64 = 64 * 1024;

pub fn platform_shell() -> Option<&'static str> {
    #[cfg(any(target_os = "macos", target_os = "linux"))]
    {
        Some(onagents_tools::basic::BASH)
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux")))]
    {
        None
    }
}

pub fn default_root(base: &Path, key: &str) -> PathBuf {
    use sha2::{Digest, Sha256};
    let digest = format!("{:x}", Sha256::digest(key.as_bytes()));
    let dir = base.join("agent-tools").join(&digest[..24]);
    let _ = fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir);
    let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    fs::canonicalize(&dir).unwrap_or(dir)
}

pub(super) fn canonical_root(path: &Path) -> Result<PathBuf, String> {
    let canonical =
        fs::canonicalize(path).map_err(|_| "工具工作根目录不存在或无法访问。".to_string())?;
    if !canonical.is_dir() {
        return Err("工具工作根目录不是目录。".into());
    }
    Ok(canonical)
}

pub(super) fn resolve_existing(
    root: &Path,
    rel: &str,
    allow_root: bool,
) -> Result<PathBuf, String> {
    let raw = Path::new(rel);
    if raw.is_absolute() {
        let canonical = fs::canonicalize(raw).map_err(|_| "路径不存在或无法访问。".to_string())?;
        if !canonical.starts_with(root) {
            return Err("该绝对路径超出已授权的工作根目录，请改用根目录内的相对路径。".into());
        }
        return Ok(canonical);
    }
    let joined = if rel.trim().is_empty() || rel == "." {
        if !allow_root {
            return Err("请指定具体文件路径。".into());
        }
        root.to_path_buf()
    } else {
        root.join(rel)
    };
    let canonical =
        fs::canonicalize(&joined).map_err(|_| format!("路径不存在或无法访问：{rel}"))?;
    if !canonical.starts_with(root) {
        return Err("路径超出已授权的工作根目录，请改用相对路径（例如 note.txt）。".into());
    }
    Ok(canonical)
}

pub(super) fn resolve_write(root: &Path, rel: &str) -> Result<(PathBuf, PathBuf), String> {
    let raw = Path::new(rel);
    let rel_path = raw;
    if rel.trim().is_empty() || rel == "." || rel_path.file_name().is_none() {
        return Err("请指定要写入的文件名。".into());
    }
    if rel_path
        .components()
        .any(|c| matches!(c, std::path::Component::ParentDir))
    {
        return Err("路径不能包含 ..。".into());
    }
    let target = if raw.is_absolute() {
        let t = raw.to_path_buf();
        // Accept if nearest existing ancestor canonicalizes inside root.
        t
    } else {
        root.join(rel_path)
    };
    let parent = target.parent().ok_or("无效的文件路径。")?;
    let mut ancestor = parent.to_path_buf();
    while !ancestor.exists() {
        if !ancestor.starts_with(root) {
            return Err("路径超出已授权的工作根目录，请改用相对路径（例如 note.txt）。".into());
        }
        ancestor = ancestor.parent().ok_or("无效路径")?.to_path_buf();
    }
    let canonical_ancestor =
        fs::canonicalize(&ancestor).map_err(|_| "无法解析目标目录。".to_string())?;
    if !canonical_ancestor.starts_with(root) {
        return Err("路径超出已授权的工作根目录（不要写桌面/家目录等外部绝对路径）。请改用相对路径（例如 note.txt）。".into());
    }
    fs::create_dir_all(parent).map_err(|_| "无法创建目标子目录。".to_string())?;
    let canonical_parent =
        fs::canonicalize(parent).map_err(|_| "无法解析目标目录。".to_string())?;
    if !canonical_parent.starts_with(root) {
        return Err("该绝对路径超出已授权的工具工作根目录，请使用根目录内的相对路径。".into());
    }
    if let Ok(meta) = fs::symlink_metadata(&target) {
        if meta.file_type().is_symlink() || !meta.is_file() {
            return Err("目标不是普通文件（不允许通过符号链接写入）。".into());
        }
    }
    Ok((target, canonical_parent))
}

async fn read_capped<R: AsyncRead + Unpin>(mut r: R, max: u64) -> (Vec<u8>, bool) {
    let mut buf = Vec::new();
    let mut limited = (&mut r).take(max + 1);
    let _ = limited.read_to_end(&mut buf).await;
    let truncated = buf.len() as u64 > max;
    if truncated {
        buf.truncate(max as usize);
    }
    let _ = tokio::io::copy(&mut r, &mut tokio::io::sink()).await;
    (buf, truncated)
}

struct ProcessGroupGuard {
    pgid: i32,
    armed: bool,
}

impl Drop for ProcessGroupGuard {
    fn drop(&mut self) {
        if self.armed {
            unsafe {
                libc::kill(-self.pgid, libc::SIGKILL);
            }
        }
    }
}

async fn run_bash(command: &str, cwd: &str, timeout_secs: Option<u32>, root: &Path) -> String {
    let dir = if cwd.trim().is_empty() || cwd == "." {
        root.to_path_buf()
    } else {
        match resolve_existing(root, cwd, true) {
            Ok(p) if p.is_dir() => p,
            Ok(_) => return "cwd 不是目录。".into(),
            Err(e) => return e,
        }
    };
    let mut cmd = tokio::process::Command::new("/bin/bash");
    cmd.arg("-c")
        .arg(command)
        .current_dir(&dir)
        .env_clear()
        .env("PATH", "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
        .env("HOME", &dir)
        .env("TMPDIR", "/tmp")
        .env("LANG", "C.UTF-8")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .process_group(0)
        .kill_on_drop(true);
    let mut child = match cmd.spawn() {
        Ok(c) => c,
        Err(e) => return format!("无法启动 /bin/bash：{e}"),
    };
    let pid = child.id().unwrap_or(0);
    if pid == 0 {
        return "无法获取 bash 进程标识。".into();
    }
    let mut guard = ProcessGroupGuard {
        pgid: pid as i32,
        armed: true,
    };
    let stdout = child.stdout.take();
    let stderr = child.stderr.take();
    let timeout = Duration::from_secs(u64::from(default_timeout(timeout_secs)));
    let result = tokio::time::timeout(timeout, async {
        let out_fut = async move {
            match stdout {
                Some(s) => read_capped(s, SHELL_STREAM_CAP).await,
                None => (Vec::new(), false),
            }
        };
        let err_fut = async move {
            match stderr {
                Some(s) => read_capped(s, SHELL_STREAM_CAP).await,
                None => (Vec::new(), false),
            }
        };
        let (o, e, status) = tokio::join!(out_fut, err_fut, child.wait());
        (o, e, status.ok())
    })
    .await;
    match result {
        Ok(((out, out_trunc), (err, err_trunc), status)) => {
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
            guard.armed = false;
            let exit_code = status.and_then(|s| s.code());
            format_shell_result(
                exit_code,
                false,
                out_trunc || err_trunc,
                &String::from_utf8_lossy(&out),
                &String::from_utf8_lossy(&err),
            )
        }
        Err(_) => {
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
            let _ = child.start_kill();
            let _ = child.wait().await;
            guard.armed = false;
            format_shell_result(None, true, false, "（命令超时，整个进程组已终止）", "")
        }
    }
}

fn do_file_read(path: &str, offset: Option<u32>, limit: Option<u32>, root: &Path) -> String {
    let file = match resolve_existing(root, path, false) {
        Ok(p) => p,
        Err(e) => return e,
    };
    if !file.is_file() {
        return "目标路径不是普通文件。".into();
    }
    let meta = match fs::metadata(&file) {
        Ok(m) => m,
        Err(_) => return "无法读取文件元数据。".into(),
    };
    let Ok(content) = fs::read(&file) else {
        return "无法读取文件内容。".into();
    };
    if content.len() as u64 > MAX_READ_BYTES {
        return "文件超过 4 MiB，请用 bash 的 head/tail/sed 分段读取。".into();
    }
    let text = match String::from_utf8(content) {
        Ok(t) => t,
        Err(_) => return "文件不是有效的 UTF-8 文本。".into(),
    };
    let lines: Vec<&str> = text.lines().collect();
    let start = offset.unwrap_or(1).max(1);
    let count = limit.unwrap_or(200).clamp(1, MAX_READ_LINES);
    let start_idx = (start as usize).saturating_sub(1);
    if start_idx > lines.len() {
        return format_file_read(path, start, &[], lines.len(), meta.len(), false);
    }
    let end_idx = (start_idx + count as usize).min(lines.len());
    let slice: Vec<String> = lines[start_idx..end_idx]
        .iter()
        .map(|l| l.chars().take(400).collect())
        .collect();
    let has_more = end_idx < lines.len();
    format_file_read(path, start, &slice, lines.len(), meta.len(), has_more)
}

fn do_file_write(path: &str, content: &str, root: &Path) -> String {
    let (target, parent) = match resolve_write(root, path) {
        Ok(v) => v,
        Err(e) => return e,
    };
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let mut backup_note = String::new();
    if target.exists() {
        let name = target
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("file");
        let bak = parent.join(format!("onagents-previous-{name}-{stamp}.bak"));
        if fs::copy(&target, &bak).is_err() {
            return "写入前创建备份失败，已取消写入。".into();
        }
        backup_note = format!(
            "，旧内容已备份为 {}",
            bak.file_name().unwrap().to_string_lossy()
        );
    }
    let tmp = parent.join(format!(".onagents-tmp-{stamp}-{}", std::process::id()));
    let write_result = (|| -> io::Result<()> {
        use std::io::Write;
        let mut f = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&tmp)?;
        f.write_all(content.as_bytes())?;
        f.sync_all()?;
        fs::rename(&tmp, &target)?;
        Ok(())
    })();
    match write_result {
        Ok(()) => format!(
            "已原子写入 {}（{} 字节{}）。",
            path,
            content.len(),
            backup_note
        ),
        Err(e) => {
            let _ = fs::remove_file(&tmp);
            format!("写入失败：{e}")
        }
    }
}

fn do_readdir(path: &str, limit: Option<u32>, root: &Path) -> String {
    let dir = match resolve_existing(root, path, true) {
        Ok(p) => p,
        Err(e) => return e,
    };
    if !dir.is_dir() {
        return "目标路径不是目录。".into();
    }
    let cap = limit.unwrap_or(200).clamp(1, MAX_LIST_ENTRIES) as usize;
    let Ok(rd) = fs::read_dir(&dir) else {
        return "无法读取目录。".into();
    };
    let mut items: Vec<EntryInfo> = Vec::new();
    for entry in rd.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        let (kind, size) = match fs::symlink_metadata(entry.path()) {
            Ok(m) if m.file_type().is_symlink() => ("symlink", m.len()),
            Ok(m) if m.is_dir() => ("dir", 0),
            Ok(m) if m.is_file() => ("file", m.len()),
            _ => ("other", 0),
        };
        items.push(EntryInfo { name, kind, size });
    }
    items.sort_by(|a, b| a.name.cmp(&b.name));
    let has_more = items.len() > cap;
    items.truncate(cap);
    format_readdir(path, &items, has_more)
}

pub async fn execute_local(
    req: &BasicToolRequest,
    root_dir: &Path,
    allow_shell: bool,
    allow_write: bool,
) -> String {
    if let Err(e) = req.check_permission(allow_shell, allow_write, platform_shell()) {
        return format!("工具权限拒绝：{e}");
    }
    let root = match canonical_root(root_dir) {
        Ok(r) => r,
        Err(e) => return e,
    };
    match req {
        BasicToolRequest::Bash {
            command,
            cwd,
            timeout_secs,
        } => run_bash(command, cwd, *timeout_secs, &root).await,
        BasicToolRequest::PowerShell { .. } => {
            "powershell 仅在 Windows 设备可用。若在 macOS/Linux 执行请改用 bash。".into()
        }
        BasicToolRequest::Sh { .. } => {
            "sh 工具仅在 Android 执行端可用；macOS/Linux 请改用 bash。".into()
        }
        BasicToolRequest::JavaScript { code, timeout_secs } => {
            crate::desktop::js_tool::run_javascript(code, *timeout_secs, &root, allow_write)
        }
        BasicToolRequest::FileRead {
            path,
            offset,
            limit,
        } => do_file_read(path, *offset, *limit, &root),
        BasicToolRequest::FileWrite { path, content } => {
            do_file_write(path, content, root.as_path())
        }
        BasicToolRequest::FileReadDir { path, limit } => do_readdir(path, *limit, &root),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Instant;

    #[tokio::test(flavor = "multi_thread")]
    async fn bash_reports_exit_codes_and_kills_process_group_on_timeout() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let ok = execute_local(
            &BasicToolRequest::Bash {
                command: "echo hello-from-bash".into(),
                cwd: "".into(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(
            ok.contains("exit_code=0") && ok.contains("hello-from-bash"),
            "{ok}"
        );

        let fail = execute_local(
            &BasicToolRequest::Bash {
                command: "echo out; echo err >&2; exit 7".into(),
                cwd: "".into(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(
            fail.contains("exit_code=7") && fail.contains("out") && fail.contains("err"),
            "{fail}"
        );

        let started = Instant::now();
        let timed = execute_local(
            &BasicToolRequest::Bash {
                command: "(sleep 3; touch survived) & sleep 30".into(),
                cwd: "".into(),
                timeout_secs: Some(1),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(timed.contains("timed_out=true"), "{timed}");
        assert!(started.elapsed().as_secs() < 6);
        tokio::time::sleep(Duration::from_millis(2600)).await;
        assert!(
            !root.join("survived").exists(),
            "background grandchild survived process-group kill"
        );
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn bash_cwd_must_stay_inside_root_and_env_is_minimal() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let outside = tempfile::tempdir().unwrap();
        let esc = execute_local(
            &BasicToolRequest::Bash {
                command: "pwd".into(),
                cwd: outside.path().display().to_string(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(esc.contains("绝对路径") || esc.contains("超出"), "{esc}");
        let dotdot = execute_local(
            &BasicToolRequest::Bash {
                command: "pwd".into(),
                cwd: "../".into(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(dotdot.contains("超出"), "{dotdot}");
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn file_tools_atomic_write_backup_pagination_and_symlink_defense() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let outside = tempfile::tempdir().unwrap();
        fs::write(outside.path().join("secret.txt"), "outside-secret").unwrap();

        let w1 = execute_local(
            &BasicToolRequest::FileWrite {
                path: "sub/notes.txt".into(),
                content: "line1\nline2\nline3\n".into(),
            },
            &root,
            false,
            true,
        )
        .await;
        assert!(w1.contains("已原子写入"), "{w1}");
        let w2 = execute_local(
            &BasicToolRequest::FileWrite {
                path: "sub/notes.txt".into(),
                content: "new-body".into(),
            },
            &root,
            false,
            true,
        )
        .await;
        assert!(w2.contains("已备份"), "{w2}");
        let baks: Vec<_> = fs::read_dir(root.join("sub"))
            .unwrap()
            .flatten()
            .filter(|e| {
                e.file_name()
                    .to_string_lossy()
                    .starts_with("onagents-previous-")
                    && e.file_name().to_string_lossy().ends_with(".bak")
            })
            .collect();
        assert_eq!(baks.len(), 1);
        assert_eq!(
            fs::read_to_string(baks[0].path()).unwrap(),
            "line1\nline2\nline3\n"
        );

        let r = execute_local(
            &BasicToolRequest::FileRead {
                path: "sub/notes.txt".into(),
                offset: None,
                limit: None,
            },
            &root,
            false,
            false,
        )
        .await;
        assert!(r.contains("new-body"), "{r}");

        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(outside.path(), root.join("escape-dir")).unwrap();
            let wr = execute_local(
                &BasicToolRequest::FileWrite {
                    path: "escape-dir/pwn.txt".into(),
                    content: "bad".into(),
                },
                &root,
                false,
                true,
            )
            .await;
            assert!(wr.contains("超出") || wr.contains("符号链接"), "{wr}");
            assert!(!outside.path().join("pwn.txt").exists());
            let rd = execute_local(
                &BasicToolRequest::FileRead {
                    path: "escape-dir/secret.txt".into(),
                    offset: None,
                    limit: None,
                },
                &root,
                false,
                false,
            )
            .await;
            assert!(rd.contains("超出"), "{rd}");
        }
        let abs = execute_local(
            &BasicToolRequest::FileRead {
                path: outside.path().join("secret.txt").display().to_string(),
                offset: None,
                limit: None,
            },
            &root,
            false,
            false,
        )
        .await;
        assert!(abs.contains("超出") || abs.contains("绝对路径"), "{abs}");

        let ls = execute_local(
            &BasicToolRequest::FileReadDir {
                path: "sub".into(),
                limit: Some(10),
            },
            &root,
            false,
            false,
        )
        .await;
        assert!(
            ls.contains("notes.txt") && ls.contains("onagents-previous-"),
            "{ls}"
        );
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn permissions_block_shell_and_write_before_touching_disk() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let sh = execute_local(
            &BasicToolRequest::Bash {
                command: "touch nope".into(),
                cwd: "".into(),
                timeout_secs: None,
            },
            &root,
            false,
            false,
        )
        .await;
        assert!(sh.contains("未开启 Shell"), "{sh}");
        assert!(!root.join("nope").exists());
        let wr = execute_local(
            &BasicToolRequest::FileWrite {
                path: "a.txt".into(),
                content: "x".into(),
            },
            &root,
            false,
            false,
        )
        .await;
        assert!(wr.contains("未开启文件写入"), "{wr}");
        assert!(!root.join("a.txt").exists());
        let ps = execute_local(
            &BasicToolRequest::PowerShell {
                command: "ls".into(),
                cwd: "".into(),
                timeout_secs: None,
            },
            &root,
            true,
            true,
        )
        .await;
        assert!(ps.contains("Windows"), "{ps}");
    }
}
