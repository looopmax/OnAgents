//! Synchronous local execution of foundational basic tools for foreground and
//! mobile sessions. All model-facing failures are returned as readable text.
#![forbid(unsafe_code)]

use onagents_tools::basic::{
    format_file_read, format_readdir, BasicToolRequest, EntryInfo, MAX_LIST_ENTRIES,
    MAX_READ_LINES, MAX_WRITE_BYTES,
};
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::path::{Component, Path, PathBuf};
use std::process;
use std::sync::atomic::{AtomicU64, Ordering};

const MAX_READ_BYTES: u64 = 2 * 1024 * 1024;
const BASH_DESKTOP_ONLY: &str = "bash 仅在 macOS/Linux 桌面执行 Host 可用。";

static NEXT_COUNTER: AtomicU64 = AtomicU64::new(1);

/// Current platform's shell tool identifier, if any.
pub fn platform_shell() -> Option<&'static str> {
    #[cfg(windows)]
    {
        Some(onagents_tools::basic::POWERSHELL)
    }
    #[cfg(any(target_os = "macos", target_os = "linux"))]
    {
        Some(onagents_tools::basic::BASH)
    }
    #[cfg(target_os = "android")]
    {
        Some(onagents_tools::basic::SH)
    }
    #[cfg(not(any(
        windows,
        target_os = "macos",
        target_os = "linux",
        target_os = "android"
    )))]
    {
        None
    }
}

/// Synchronous local execution of one validated basic tool request.
/// Returns model-facing text (never Err for tool-level failures such as file not found,
/// non-zero exit code, timeout or permission denied — format them as readable error/exit text).
pub fn execute_sync(
    req: &BasicToolRequest,
    root_dir: &Path,
    allow_shell: bool,
    allow_write: bool,
) -> String {
    if let Err(e) = req.check_permission(allow_shell, allow_write, platform_shell()) {
        return e;
    }
    match req {
        BasicToolRequest::Bash { .. } => BASH_DESKTOP_ONLY.to_owned(),
        BasicToolRequest::Sh {
            command,
            cwd,
            timeout_secs,
        } => {
            #[cfg(unix)]
            {
                crate::sh_runner::execute_sh(command, cwd, root_dir, *timeout_secs)
            }
            #[cfg(not(unix))]
            {
                let _ = (command, cwd, root_dir, timeout_secs);
                "sh 仅在 Android 执行端可用（Windows 请用 powershell）。".to_owned()
            }
        }
        BasicToolRequest::JavaScript { code, timeout_secs } => {
            crate::js_tool::run_javascript(code, *timeout_secs, root_dir, allow_write)
        }
        BasicToolRequest::PowerShell { command, cwd, .. } => {
            #[cfg(windows)]
            {
                execute_powershell(command, cwd, root_dir, req.timeout_secs())
            }
            #[cfg(not(windows))]
            {
                let _ = (command, cwd, root_dir);
                "powershell 仅在 Windows 设备可用。".to_owned()
            }
        }
        BasicToolRequest::FileRead {
            path,
            offset,
            limit,
        } => execute_read(path, *offset, *limit, root_dir),
        BasicToolRequest::FileWrite { path, content } => execute_write(path, content, root_dir),
        BasicToolRequest::FileReadDir { path, limit } => execute_readdir(path, *limit, root_dir),
    }
}

pub(crate) fn ensure_root(root_dir: &Path) -> Result<PathBuf, String> {
    if root_dir.as_os_str().is_empty() {
        return Err("工作根目录为空。".into());
    }
    if !root_dir.exists() {
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            let mut builder = fs::DirBuilder::new();
            builder.recursive(true).mode(0o700);
            builder
                .create(root_dir)
                .map_err(|e| format!("无法创建工作根目录：{e}"))?;
        }
        #[cfg(not(unix))]
        {
            fs::create_dir_all(root_dir).map_err(|e| format!("无法创建工作根目录：{e}"))?;
        }
    }
    let canonical = fs::canonicalize(root_dir).map_err(|e| format!("无法解析工作根目录：{e}"))?;
    if !canonical.is_dir() {
        return Err("工作根目录不是有效目录。".into());
    }
    Ok(canonical)
}

fn normalize_lexical(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for comp in path.components() {
        match comp {
            Component::Prefix(_) | Component::RootDir | Component::Normal(_) => {
                out.push(comp.as_os_str());
            }
            Component::CurDir => {}
            Component::ParentDir => {
                out.pop();
            }
        }
    }
    out
}

fn lexical_target(canonical_root: &Path, raw: &str) -> Result<PathBuf, String> {
    if raw.contains('\0') {
        return Err("路径包含非法 NUL 字符。".into());
    }
    let p = Path::new(raw);
    let is_absolute = p.is_absolute();
    let joined = if is_absolute {
        p.to_path_buf()
    } else {
        canonical_root.join(p)
    };
    let normalized = normalize_lexical(&joined);
    if !is_absolute && !normalized.starts_with(canonical_root) {
        return Err("相对路径越出工作根目录，请使用根目录内的文件名。".into());
    }
    Ok(normalized)
}

pub(crate) fn resolve_existing(canonical_root: &Path, raw: &str) -> Result<PathBuf, String> {
    if raw.trim().is_empty() {
        if raw.contains('\0') {
            return Err("路径包含非法 NUL 字符。".into());
        }
        return Ok(canonical_root.to_path_buf());
    }
    let lexical = lexical_target(canonical_root, raw)?;
    let canonical =
        fs::canonicalize(&lexical).map_err(|e| format!("目标路径不存在或无法访问：{e}"))?;
    if !canonical.starts_with(canonical_root) {
        return Err("路径越出工作根目录（或经符号链接指向根目录之外）。请改用工作根目录内的相对路径（例如 note.txt）。".into());
    }
    Ok(canonical)
}

pub(crate) fn resolve_write_target(canonical_root: &Path, raw: &str) -> Result<PathBuf, String> {
    if raw.trim().is_empty() {
        return Err("写入路径不能为空，且不能指向工作根目录本身。".into());
    }
    let lexical = lexical_target(canonical_root, raw)?;
    if lexical == canonical_root {
        return Err("写入目标不能是工作根目录本身。".into());
    }
    let file_name = lexical
        .file_name()
        .ok_or_else(|| "无效的目标文件名。".to_string())?;
    match fs::symlink_metadata(&lexical) {
        Ok(meta) => {
            if meta.is_dir() {
                return Err("目标是目录，无法写入文件。".into());
            }
            if meta.file_type().is_symlink() {
                let resolved = fs::canonicalize(&lexical)
                    .map_err(|_| "符号链接目标无效或不存在，拒绝写入。".to_string())?;
                if !resolved.starts_with(canonical_root) || resolved == canonical_root {
                    return Err("符号链接目标越出工作根目录，拒绝写入。".into());
                }
                if resolved.is_dir() {
                    return Err("目标是目录，无法写入文件。".into());
                }
            }
            let parent = lexical
                .parent()
                .ok_or_else(|| "无法定位目标父目录。".to_string())?;
            let canonical_parent =
                fs::canonicalize(parent).map_err(|e| format!("无法解析父目录：{e}"))?;
            if !canonical_parent.starts_with(canonical_root) || !canonical_parent.is_dir() {
                return Err("父目录越出工作根目录或不是有效目录。".into());
            }
            Ok(canonical_parent.join(file_name))
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            let parent = lexical
                .parent()
                .ok_or_else(|| "无法定位目标父目录。".to_string())?;
            let mut ancestor = parent;
            loop {
                match fs::symlink_metadata(ancestor) {
                    Ok(_) => break,
                    Err(err) if err.kind() == io::ErrorKind::NotFound => {
                        ancestor = ancestor
                            .parent()
                            .ok_or_else(|| "无法定位已存在的父目录。".to_string())?;
                    }
                    Err(err) => return Err(format!("无法访问父目录：{err}")),
                }
            }
            let canonical_ancestor =
                fs::canonicalize(ancestor).map_err(|e| format!("无法解析父目录：{e}"))?;
            if !canonical_ancestor.starts_with(canonical_root) || !canonical_ancestor.is_dir() {
                return Err("父目录越出工作根目录或不是有效目录。".into());
            }
            fs::create_dir_all(parent).map_err(|e| format!("无法创建父目录：{e}"))?;
            let canonical_parent =
                fs::canonicalize(parent).map_err(|e| format!("无法解析父目录：{e}"))?;
            if !canonical_parent.starts_with(canonical_root) || !canonical_parent.is_dir() {
                return Err("父目录越出工作根目录。".into());
            }
            Ok(canonical_parent.join(file_name))
        }
        Err(e) => Err(format!("无法检查目标路径状态：{e}")),
    }
}

fn path_label(canonical_root: &Path, target: &Path) -> String {
    match target.strip_prefix(canonical_root) {
        Ok(rel) if rel.as_os_str().is_empty() => ".".to_owned(),
        Ok(rel) => rel.to_string_lossy().replace('\\', "/"),
        Err(_) => target.to_string_lossy().into_owned(),
    }
}

fn execute_read(path: &str, offset: Option<u32>, limit: Option<u32>, root_dir: &Path) -> String {
    let canonical_root = match ensure_root(root_dir) {
        Ok(root) => root,
        Err(e) => return e,
    };
    let target = match resolve_existing(&canonical_root, path) {
        Ok(target) => target,
        Err(e) => return format!("读取失败：{e}"),
    };
    let meta = match fs::metadata(&target) {
        Ok(meta) => meta,
        Err(e) => return format!("无法读取文件信息：{e}"),
    };
    if meta.is_dir() {
        return "目标是目录，请使用 File:ReadDir 查看目录内容。".to_owned();
    }
    if !meta.is_file() || target == canonical_root {
        return "目标不是普通文件，无法读取。".to_owned();
    }
    let file_size = meta.len();
    let file = match fs::File::open(&target) {
        Ok(file) => file,
        Err(e) => return format!("无法打开文件：{e}"),
    };
    let mut buf = Vec::new();
    if let Err(e) = file.take(MAX_READ_BYTES + 1).read_to_end(&mut buf) {
        return format!("读取文件失败：{e}");
    }
    if buf.len() as u64 > MAX_READ_BYTES {
        buf.truncate(MAX_READ_BYTES as usize);
    }
    let text = match String::from_utf8(buf) {
        Ok(text) => text,
        Err(_) => return "文件不是有效 UTF-8 文本".to_owned(),
    };
    let lines: Vec<String> = text.lines().map(str::to_owned).collect();
    let total_lines = lines.len();
    let offset = offset.unwrap_or(1).max(1).max(1);
    let limit = limit.unwrap_or(200).clamp(1, MAX_READ_LINES) as usize;
    let start = (offset as usize).saturating_sub(1).min(total_lines);
    let end = start.saturating_add(limit).min(total_lines);
    let has_more = end < total_lines;
    format_file_read(
        &path_label(&canonical_root, &target),
        offset,
        &lines[start..end],
        total_lines,
        file_size,
        has_more,
    )
}

fn next_receipt() -> String {
    let counter = NEXT_COUNTER.fetch_add(1, Ordering::Relaxed);
    let mixed = (u64::from(process::id()) << 20) ^ counter.wrapping_mul(0x9E37_79B9_7F4A_7C15);
    format!("{:010x}", mixed & 0xFF_FFFF_FFFF)
}

fn execute_write(path: &str, content: &str, root_dir: &Path) -> String {
    if content.len() > MAX_WRITE_BYTES || content.contains('\0') {
        return "写入内容超过 32 KiB 或包含 NUL 字符。".to_owned();
    }
    let canonical_root = match ensure_root(root_dir) {
        Ok(root) => root,
        Err(e) => return e,
    };
    let target = match resolve_write_target(&canonical_root, path) {
        Ok(target) => target,
        Err(e) => return format!("写入被拒绝：{e}"),
    };
    let parent = match target.parent() {
        Some(parent) => parent,
        None => return "无法定位目标父目录。".to_owned(),
    };
    let existing = match fs::symlink_metadata(&target) {
        Ok(meta) => {
            if meta.is_dir() {
                return "目标是目录，无法写入文件。".to_owned();
            }
            true
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => false,
        Err(e) => return format!("无法检查目标文件状态：{e}"),
    };

    let pid = process::id();
    let (tmp_path, mut tmp_file) = loop {
        let counter = NEXT_COUNTER.fetch_add(1, Ordering::Relaxed);
        let candidate = parent.join(format!(".onagents-tool-{pid}-{counter}.tmp"));
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        match options.open(&candidate) {
            Ok(file) => break (candidate, file),
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            Err(e) => return format!("无法创建临时写入文件：{e}"),
        }
    };

    if let Err(e) = tmp_file
        .write_all(content.as_bytes())
        .and_then(|()| tmp_file.sync_all())
    {
        drop(tmp_file);
        let _ = fs::remove_file(&tmp_path);
        return format!("写入临时文件失败：{e}");
    }
    drop(tmp_file);

    let label = path_label(&canonical_root, &target);
    if existing {
        let (backup_name, backup_path) = loop {
            let name = format!("onagents-previous-{}.bak", next_receipt());
            let candidate = parent.join(&name);
            if fs::symlink_metadata(&candidate).is_err() {
                break (name, candidate);
            }
        };
        if let Err(e) = fs::rename(&target, &backup_path) {
            let _ = fs::remove_file(&tmp_path);
            return format!("备份原文件失败，未写入新内容：{e}");
        }
        if let Err(e) = fs::rename(&tmp_path, &target) {
            let restored = fs::rename(&backup_path, &target).is_ok();
            let _ = fs::remove_file(&tmp_path);
            return if restored {
                format!("替换目标文件失败，已恢复原文件：{e}")
            } else {
                format!("替换目标文件失败且恢复原文件失败（{e}），原文件保留在 {backup_name}。")
            };
        }
        format!(
            "已覆盖写入 {label}（{} 字节），原文件备份为 {backup_name}。",
            content.len()
        )
    } else {
        if let Err(e) = fs::rename(&tmp_path, &target) {
            let _ = fs::remove_file(&tmp_path);
            return format!("将临时文件移动到目标位置失败：{e}");
        }
        format!("已写入 {label}（{} 字节），新文件已创建。", content.len())
    }
}

fn execute_readdir(path: &str, limit: Option<u32>, root_dir: &Path) -> String {
    let canonical_root = match ensure_root(root_dir) {
        Ok(root) => root,
        Err(e) => return e,
    };
    let target = match resolve_existing(&canonical_root, path) {
        Ok(target) => target,
        Err(e) => return format!("读取目录失败：{e}"),
    };
    if !target.is_dir() {
        return "目标不是目录，无法使用 File:ReadDir 读取。".to_owned();
    }
    let read_dir = match fs::read_dir(&target) {
        Ok(rd) => rd,
        Err(e) => return format!("无法读取目录：{e}"),
    };
    let mut entries = Vec::new();
    for entry in read_dir {
        let Ok(entry) = entry else {
            continue;
        };
        let Ok(ft) = entry.file_type() else {
            continue;
        };
        let kind = if ft.is_symlink() {
            "symlink"
        } else if ft.is_dir() {
            "dir"
        } else if ft.is_file() {
            "file"
        } else {
            "other"
        };
        let size = entry.metadata().map(|m| m.len()).unwrap_or(0);
        entries.push(EntryInfo {
            name: entry.file_name().to_string_lossy().into_owned(),
            kind,
            size,
        });
    }
    entries.sort_by(|a, b| {
        let a_dir = (a.kind == "dir") as u8;
        let b_dir = (b.kind == "dir") as u8;
        b_dir.cmp(&a_dir).then_with(|| a.name.cmp(&b.name))
    });
    let limit = limit.unwrap_or(200).clamp(1, MAX_LIST_ENTRIES) as usize;
    let has_more = entries.len() > limit;
    entries.truncate(limit);
    format_readdir(&path_label(&canonical_root, &target), &entries, has_more)
}

#[cfg(windows)]
fn resolve_cwd(canonical_root: &Path, cwd: &str) -> Result<PathBuf, String> {
    if cwd.contains('\0') {
        return Err("cwd 包含非法字符。".into());
    }
    if cwd.trim().is_empty() || cwd == "." {
        return Ok(canonical_root.to_path_buf());
    }
    let lexical = lexical_target(canonical_root, cwd)?;
    let canonical = fs::canonicalize(&lexical)
        .map_err(|_| "cwd 不存在，必须是工作根目录内已存在的目录。".to_string())?;
    if !canonical.starts_with(canonical_root) || !canonical.is_dir() {
        return Err("cwd 越出工作根目录或不是有效目录。".into());
    }
    Ok(canonical)
}

#[cfg(windows)]
fn execute_powershell(command: &str, cwd: &str, root_dir: &Path, timeout_secs: u32) -> String {
    use onagents_tools::basic::format_shell_result;
    use std::env;
    use std::ffi::OsString;
    use std::os::windows::process::CommandExt;
    use std::process::{Command, Stdio};
    use std::thread;
    use std::time::{Duration, Instant};

    let canonical_root = match ensure_root(root_dir) {
        Ok(root) => root,
        Err(e) => return e,
    };
    let resolved_cwd = match resolve_cwd(&canonical_root, cwd) {
        Ok(dir) => dir,
        Err(e) => return e,
    };
    let exe = env::var_os("SystemRoot")
        .map(|s| PathBuf::from(s).join("System32/WindowsPowerShell/v1.0/powershell.exe"))
        .filter(|p| p.is_file())
        .unwrap_or_else(|| PathBuf::from("powershell.exe"));
    let script = format!(
        "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $OutputEncoding = [System.Text.Encoding]::UTF8; {command}"
    );
    let mut cmd = Command::new(exe);
    cmd.args([
        "-NoLogo",
        "-NoProfile",
        "-NonInteractive",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        script.as_str(),
    ])
    .current_dir(&resolved_cwd)
    .env_clear();

    let path_env = env::var_os("PATH").unwrap_or_else(|| {
        env::var_os("SystemRoot")
            .map(|sr| {
                let mut p = PathBuf::from(sr);
                p.push("System32");
                p.into_os_string()
            })
            .unwrap_or_else(|| OsString::from(r"C:\Windows\System32"))
    });
    cmd.env("PATH", path_env);
    if let Some(sr) = env::var_os("SystemRoot") {
        cmd.env("SystemRoot", sr);
    }
    cmd.env("TEMP", &canonical_root)
        .env("TMP", &canonical_root)
        .env("LANG", "C.UTF-8")
        .env("LC_ALL", "C.UTF-8")
        .env("HOME", &canonical_root)
        .env("USERPROFILE", &canonical_root)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
    cmd.creation_flags(CREATE_NEW_PROCESS_GROUP);

    let mut child = match cmd.spawn() {
        Ok(child) => child,
        Err(e) => return format!("无法启动 powershell 进程：{e}"),
    };

    const STREAM_CAP: u64 = 64 * 1024;
    let stdout_pipe = child.stdout.take();
    let stderr_pipe = child.stderr.take();
    let out_handle = thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(pipe) = stdout_pipe {
            let _ = pipe.take(STREAM_CAP).read_to_end(&mut buf);
        }
        let hit_cap = buf.len() as u64 >= STREAM_CAP;
        (String::from_utf8_lossy(&buf).into_owned(), hit_cap)
    });
    let err_handle = thread::spawn(move || {
        let mut buf = Vec::new();
        if let Some(pipe) = stderr_pipe {
            let _ = pipe.take(STREAM_CAP).read_to_end(&mut buf);
        }
        let hit_cap = buf.len() as u64 >= STREAM_CAP;
        (String::from_utf8_lossy(&buf).into_owned(), hit_cap)
    });

    let deadline = Instant::now()
        + Duration::from_secs(u64::from(
            timeout_secs.clamp(1, onagents_tools::basic::MAX_TIMEOUT_SECS),
        ));
    let mut timed_out = false;
    let status = loop {
        match child.try_wait() {
            Ok(Some(status)) => break Some(status),
            Ok(None) => {}
            Err(_) => {
                let _ = child.kill();
                let _ = child.wait();
                break None;
            }
        }
        if Instant::now() >= deadline {
            timed_out = true;
            let pid = child.id().to_string();
            let _ = Command::new("taskkill")
                .args(["/PID", &pid, "/T", "/F"])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            let _ = child.kill();
            let _ = child.wait();
            break None;
        }
        thread::sleep(Duration::from_millis(30));
    };

    let (stdout, out_cap) = out_handle.join().unwrap_or_default();
    let (stderr, err_cap) = err_handle.join().unwrap_or_default();
    if timed_out {
        return format_shell_result(None, true, false, &stdout, &stderr);
    }
    format_shell_result(
        status.and_then(|s| s.code()),
        false,
        out_cap || err_cap,
        &stdout,
        &stderr,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    fn write_req(path: &str, content: &str) -> BasicToolRequest {
        BasicToolRequest::FileWrite {
            path: path.to_owned(),
            content: content.to_owned(),
        }
    }

    fn read_req(path: &str, offset: Option<u32>, limit: Option<u32>) -> BasicToolRequest {
        BasicToolRequest::FileRead {
            path: path.to_owned(),
            offset,
            limit,
        }
    }

    #[test]
    fn file_write_read_and_read_dir_confined_to_root() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let content = "alpha\nbeta\ngamma\ndelta\nepsilon\n";

        let out = execute_sync(&write_req("notes/hello.txt", content), root, false, true);
        assert!(out.contains("新文件已创建"), "{out}");
        assert!(out.contains("notes/hello.txt"), "{out}");
        assert!(out.contains(&content.len().to_string()), "{out}");

        let out = execute_sync(&read_req("notes/hello.txt", None, None), root, false, false);
        assert!(out.contains("1\talpha"), "{out}");
        assert!(out.contains("5\tepsilon"), "{out}");
        assert!(out.contains("共 5 行"), "{out}");

        let page = execute_sync(
            &read_req("notes/hello.txt", Some(2), Some(2)),
            root,
            false,
            false,
        );
        assert!(page.contains("2\tbeta"), "{page}");
        assert!(page.contains("3\tgamma"), "{page}");
        assert!(!page.contains("1\talpha"), "{page}");
        assert!(!page.contains("4\tdelta"), "{page}");
        assert!(page.contains("offset=4"), "{page}");

        let past_end = execute_sync(
            &read_req("notes/hello.txt", Some(99), Some(10)),
            root,
            false,
            false,
        );
        assert!(!past_end.is_empty());
        assert!(past_end.contains("返回 0 行"), "{past_end}");

        let second = execute_sync(
            &write_req("notes/hello.txt", "second version\n"),
            root,
            false,
            true,
        );
        assert!(second.contains("onagents-previous-"), "{second}");
        assert!(second.contains(".bak"), "{second}");
        let third = execute_sync(
            &write_req("notes/hello.txt", "third version\n"),
            root,
            false,
            true,
        );
        assert!(third.contains(".bak"), "{third}");

        let after = execute_sync(&read_req("notes/hello.txt", None, None), root, false, false);
        assert!(after.contains("third version"), "{after}");
        assert!(!after.contains("second version"), "{after}");

        let bak_files: Vec<_> = fs::read_dir(root.join("notes"))
            .unwrap()
            .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
            .filter(|name| name.starts_with("onagents-previous-") && name.ends_with(".bak"))
            .collect();
        assert!(
            bak_files.len() >= 2,
            "expected retained backups, got {bak_files:?}"
        );
        assert!(bak_files.iter().all(|name| {
            let backup = fs::read_to_string(root.join("notes").join(name)).unwrap();
            backup.contains("alpha") || backup.contains("second version")
        }));

        assert!(
            execute_sync(&write_req("top.txt", "top\n"), root, false, true)
                .contains("新文件已创建")
        );
        fs::create_dir_all(root.join("adir")).unwrap();
        #[cfg(unix)]
        std::os::unix::fs::symlink(root.join("top.txt"), root.join("alink")).unwrap();

        let listing = execute_sync(
            &BasicToolRequest::FileReadDir {
                path: ".".to_owned(),
                limit: None,
            },
            root,
            false,
            false,
        );
        assert!(listing.contains("dir\t"), "{listing}");
        assert!(listing.contains("\tadir"), "{listing}");
        assert!(listing.contains("file\t"), "{listing}");
        assert!(listing.contains("\ttop.txt"), "{listing}");
        let dir_pos = listing.find("\tadir").unwrap();
        let file_pos = listing.find("\ttop.txt").unwrap();
        assert!(
            dir_pos < file_pos,
            "directories should sort before files: {listing}"
        );
        #[cfg(unix)]
        assert!(listing.contains("symlink\t"), "{listing}");

        let limited = execute_sync(
            &BasicToolRequest::FileReadDir {
                path: ".".to_owned(),
                limit: Some(1),
            },
            root,
            false,
            false,
        );
        assert!(limited.contains("返回 1 项"), "{limited}");
        assert!(limited.contains("还有更多条目"), "{limited}");
    }

    #[test]
    fn file_tools_reject_escape_outside_root() {
        let base = tempfile::tempdir().unwrap();
        let root = base.path().join("root");
        fs::create_dir_all(&root).unwrap();
        let outside_path = base.path().join("outside.txt");
        fs::write(&outside_path, "outside-secret").unwrap();
        let outside_abs = outside_path.to_string_lossy().into_owned();

        for path in ["../outside.txt", outside_abs.as_str()] {
            let read_out = execute_sync(&read_req(path, None, None), &root, false, false);
            assert!(!read_out.is_empty());
            assert!(!read_out.contains("outside-secret"), "{read_out}");

            let write_out = execute_sync(&write_req(path, "pwned"), &root, false, true);
            assert!(!write_out.contains("新文件已创建"), "{write_out}");
            assert_eq!(fs::read_to_string(&outside_path).unwrap(), "outside-secret");
        }

        for new_rel in ["../brand_new.txt", "sub/../../brand_new2.txt"] {
            let out = execute_sync(&write_req(new_rel, "escape"), &root, false, true);
            assert!(out.contains("越出") || out.contains("拒绝"), "{out}");
        }
        assert!(!base.path().join("brand_new.txt").exists());
        assert!(!base.path().join("brand_new2.txt").exists());

        let outside_new_abs = base.path().join("outside_new_abs.txt");
        let out = execute_sync(
            &write_req(&outside_new_abs.to_string_lossy(), "escape"),
            &root,
            false,
            true,
        );
        assert!(!out.contains("新文件已创建"), "{out}");
        assert!(!outside_new_abs.exists());

        #[cfg(unix)]
        {
            std::os::unix::fs::symlink(&outside_path, root.join("link_file")).unwrap();
            std::os::unix::fs::symlink(base.path(), root.join("link_dir")).unwrap();

            let link_read = execute_sync(&read_req("link_file", None, None), &root, false, false);
            assert!(!link_read.contains("outside-secret"), "{link_read}");
            let link_write = execute_sync(&write_req("link_file", "pwned"), &root, false, true);
            assert!(link_write.contains("写入被拒绝"), "{link_write}");
            assert_eq!(fs::read_to_string(&outside_path).unwrap(), "outside-secret");

            let dir_write = execute_sync(
                &write_req("link_dir/created_outside.txt", "pwned"),
                &root,
                false,
                true,
            );
            assert!(dir_write.contains("写入被拒绝"), "{dir_write}");
            assert!(!base.path().join("created_outside.txt").exists());
        }

        let fresh_root = base.path().join("fresh_root");
        assert!(!fresh_root.exists());
        let out = execute_sync(&write_req("inner/a.txt", "ok\n"), &fresh_root, false, true);
        assert!(out.contains("新文件已创建"), "{out}");
        assert!(fresh_root.join("inner/a.txt").is_file());
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = fs::metadata(&fresh_root).unwrap().permissions().mode();
            assert_eq!(
                mode & 0o077,
                0,
                "root should not grant group/other permissions: {mode:o}"
            );
        }
    }

    #[test]
    fn file_read_missing_file_returns_error_text_not_panic() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();

        let missing = execute_sync(&read_req("missing.txt", None, None), root, false, false);
        assert!(!missing.is_empty());
        assert!(
            missing.contains("失败") || missing.contains("无法"),
            "{missing}"
        );

        fs::create_dir_all(root.join("subdir")).unwrap();
        for path in [".", "subdir"] {
            let out = execute_sync(&read_req(path, None, None), root, false, false);
            assert!(out.contains("请使用 File:ReadDir"), "{out}");
        }

        let file_as_dir = execute_sync(
            &BasicToolRequest::FileReadDir {
                path: "missing_dir".to_owned(),
                limit: None,
            },
            root,
            false,
            false,
        );
        assert!(!file_as_dir.is_empty());

        let write_to_dir = execute_sync(&write_req("subdir", "nope"), root, false, true);
        assert!(write_to_dir.contains("目录"), "{write_to_dir}");
        assert!(root.join("subdir").is_dir());

        fs::write(root.join("bad.bin"), [0xff, 0xfe, 0xfd, 0x80]).unwrap();
        let non_utf8 = execute_sync(&read_req("bad.bin", None, None), root, false, false);
        assert_eq!(non_utf8, "文件不是有效 UTF-8 文本");
    }

    #[test]
    fn permission_gates_and_platform_shell_errors() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();

        let blocked_write = execute_sync(&write_req("blocked.txt", "secret"), root, false, false);
        assert!(blocked_write.contains("权限"), "{blocked_write}");
        assert!(!root.join("blocked.txt").exists());

        let shell_req = BasicToolRequest::PowerShell {
            command: "Write-Output should_not_run".to_owned(),
            cwd: String::new(),
            timeout_secs: Some(5),
        };
        let no_shell = execute_sync(&shell_req, root, false, true);
        assert!(no_shell.contains("未开启 Shell"), "{no_shell}");
        assert!(!no_shell.contains("should_not_run\n"), "{no_shell}");

        let bash_no_shell = execute_sync(
            &BasicToolRequest::Bash {
                command: "echo should_not_run".to_owned(),
                cwd: String::new(),
                timeout_secs: Some(5),
            },
            root,
            false,
            false,
        );
        assert!(bash_no_shell.contains("未开启 Shell"), "{bash_no_shell}");

        #[cfg(not(windows))]
        {
            let ps = execute_sync(&shell_req, root, true, false);
            assert!(ps.contains("仅在 Windows"), "{ps}");
            assert!(ps.contains("powershell"), "{ps}");
            assert_ne!(platform_shell(), Some(onagents_tools::basic::POWERSHELL));
        }
        #[cfg(windows)]
        {
            assert_eq!(platform_shell(), Some(onagents_tools::basic::POWERSHELL));
        }
        #[cfg(any(target_os = "macos", target_os = "linux"))]
        {
            let bash = execute_sync(
                &BasicToolRequest::Bash {
                    command: "echo hi".to_owned(),
                    cwd: ".".to_owned(),
                    timeout_secs: Some(5),
                },
                root,
                true,
                false,
            );
            assert_eq!(bash, BASH_DESKTOP_ONLY);
        }

        fs::write(root.join("readable.txt"), "ok").unwrap();
        let still_readable =
            execute_sync(&read_req("readable.txt", None, None), root, false, false);
        assert!(still_readable.contains("ok"), "{still_readable}");
    }

    #[cfg(windows)]
    #[test]
    fn powershell_echo_and_timeout() {
        use std::time::{Duration, Instant};

        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();

        let echo = execute_sync(
            &BasicToolRequest::PowerShell {
                command: "Write-Output 'hello-pw'".to_owned(),
                cwd: ".".to_owned(),
                timeout_secs: Some(20),
            },
            root,
            true,
            false,
        );
        assert!(echo.contains("exit_code=0"), "{echo}");
        assert!(echo.contains("timed_out=false"), "{echo}");
        assert!(echo.contains("hello-pw"), "{echo}");

        let start = Instant::now();
        let timed = execute_sync(
            &BasicToolRequest::PowerShell {
                command: "Start-Sleep -Seconds 30".to_owned(),
                cwd: String::new(),
                timeout_secs: Some(1),
            },
            root,
            true,
            false,
        );
        let elapsed = start.elapsed();
        assert!(timed.contains("timed_out=true"), "{timed}");
        assert!(timed.contains("exit_code=none"), "{timed}");
        assert!(
            elapsed < Duration::from_secs(10),
            "timeout took too long: {elapsed:?}"
        );

        let bad_cwd = execute_sync(
            &BasicToolRequest::PowerShell {
                command: "Write-Output 'cwd-escape-ran'".to_owned(),
                cwd: "..".to_owned(),
                timeout_secs: Some(5),
            },
            root,
            true,
            false,
        );
        assert!(!bad_cwd.contains("cwd-escape-ran\n"), "{bad_cwd}");
        assert!(
            bad_cwd.contains("越出") || bad_cwd.contains("cwd"),
            "{bad_cwd}"
        );
    }
}
