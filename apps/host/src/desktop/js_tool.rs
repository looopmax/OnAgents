//! Embedded QuickJS sandbox for the cross-platform `javascript` tool.
//! Works on iOS/Android without spawning any OS process; bridges confine file
//! access to `root_dir`, and interrupt + memory/stack limits bound execution.

use super::basic_tools::{canonical_root, resolve_existing, resolve_write};
use onagents_tools::basic::{format_js_result, EntryInfo, JS_BOOTSTRAP, MAX_LIST_ENTRIES};
use rquickjs::{Context, Function, Runtime};
use serde_json::json;
use std::fs;
use std::path::Path;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};
use std::time::{Duration, Instant};

const MEMORY_LIMIT_BYTES: usize = 32 * 1024 * 1024;
const STACK_LIMIT_BYTES: usize = 512 * 1024;
const MAX_JS_READ_BYTES: u64 = 2 * 1024 * 1024;

fn ok(v: &impl serde::Serialize) -> String {
    json!({"ok": true, "value": v}).to_string()
}

fn err(e: &str) -> String {
    json!({"ok": false, "error": e}).to_string()
}

fn js_read(root: &Path, path: &str) -> String {
    if path.len() > 4096 || path.contains('\0') {
        return err("路径无效。");
    }
    let target = match resolve_existing(root, path, false) {
        Ok(p) => p,
        Err(e) => return err(&e),
    };
    if !target.is_file() {
        return err("目标路径不是普通文件（查看目录请用 readDir）。");
    }
    let meta = match fs::metadata(&target) {
        Ok(m) => m,
        Err(_) => return err("无法读取文件元数据。"),
    };
    if meta.len() > MAX_JS_READ_BYTES {
        return err("文件超过 2 MiB 上限。");
    }
    match fs::read_to_string(&target) {
        Ok(s) => ok(&s),
        Err(_) => err("文件不是有效的 UTF-8 文本或读取失败。"),
    }
}

fn js_write(root: &Path, path: &str, content: &str, allow_write: bool) -> String {
    if !allow_write {
        return err("未开启文件写入权限（writeFile）。");
    }
    if path.len() > 4096 || content.len() > 32 * 1024 || content.contains('\0') {
        return err("路径无效或写入内容超过 32 KiB / 含 NUL。");
    }
    let (target, parent) = match resolve_write(root, path) {
        Ok(v) => v,
        Err(e) => return err(&e),
    };
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    if target.exists() {
        let name = target
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("file");
        let bak = parent.join(format!("onagents-previous-{name}-{stamp}.bak"));
        if fs::copy(&target, &bak).is_err() {
            return err("覆盖前创建备份失败，已取消写入。");
        }
    }
    let tmp = parent.join(format!(".onagents-js-tmp-{stamp}"));
    let res = (|| -> std::io::Result<()> {
        fs::write(&tmp, content.as_bytes())?;
        fs::rename(&tmp, &target)
    })();
    match res {
        Ok(()) => ok(&format!("已写入 {path}（{} 字节）", content.len())),
        Err(e) => {
            let _ = fs::remove_file(&tmp);
            err(&format!("写入失败：{e}"))
        }
    }
}

fn js_readdir(root: &Path, path: &str) -> String {
    if path.len() > 4096 || path.contains('\0') {
        return err("路径无效。");
    }
    let target = match resolve_existing(root, if path.trim().is_empty() { "." } else { path }, true)
    {
        Ok(p) => p,
        Err(e) => return err(&e),
    };
    if !target.is_dir() {
        return err("目标路径不是目录。");
    }
    let mut items = Vec::new();
    if let Ok(rd) = fs::read_dir(&target) {
        for entry in rd.flatten().take(MAX_LIST_ENTRIES as usize) {
            let name = entry.file_name().to_string_lossy().into_owned();
            let (kind, size) = match fs::symlink_metadata(entry.path()) {
                Ok(m) if m.file_type().is_symlink() => ("symlink", m.len()),
                Ok(m) if m.is_dir() => ("dir", 0),
                Ok(m) if m.is_file() => ("file", m.len()),
                _ => ("other", 0),
            };
            items.push(EntryInfo { name, kind, size });
        }
    }
    items.sort_by(|a, b| a.name.cmp(&b.name));
    let list: Vec<serde_json::Value> = items
        .iter()
        .map(|e| json!({"name": e.name, "kind": e.kind, "size": e.size}))
        .collect();
    ok(&list)
}

pub fn run_javascript(
    code: &str,
    timeout_secs: Option<u32>,
    root_dir: &Path,
    allow_write: bool,
) -> String {
    let timeout = timeout_secs
        .unwrap_or(onagents_tools::basic::DEFAULT_JS_TIMEOUT_SECS)
        .clamp(1, onagents_tools::basic::MAX_JS_TIMEOUT_SECS);
    let root = match canonical_root(root_dir) {
        Ok(r) => r,
        Err(e) => return e,
    };
    let deadline = Instant::now() + Duration::from_secs(u64::from(timeout));
    let interrupted = Arc::new(AtomicBool::new(false));

    let runtime = match Runtime::new() {
        Ok(r) => r,
        Err(e) => return format!("无法初始化 JavaScript 引擎：{e}"),
    };
    runtime.set_memory_limit(MEMORY_LIMIT_BYTES);
    runtime.set_max_stack_size(STACK_LIMIT_BYTES);
    let flag = interrupted.clone();
    runtime.set_interrupt_handler(Some(Box::new(move || {
        if Instant::now() >= deadline {
            flag.store(true, Ordering::SeqCst);
            true
        } else {
            false
        }
    })));

    let context = match Context::full(&runtime) {
        Ok(c) => c,
        Err(e) => return format!("无法创建 JavaScript 上下文：{e}"),
    };

    let outcome = context.with(|ctx| -> Result<(String, String), String> {
        let globals = ctx.globals();
        let r1 = root.clone();
        let f_read = Function::new(ctx.clone(), move |p: String| js_read(&r1, &p))
            .map_err(|e| format!("注册 readFile 失败：{e}"))?;
        globals
            .set("__oa_read_file", f_read)
            .map_err(|e| format!("绑定 readFile 失败：{e}"))?;

        let r2 = root.clone();
        let f_write =
            Function::new(ctx.clone(), move |p: String, c: String| js_write(&r2, &p, &c, allow_write))
                .map_err(|e| format!("注册 writeFile 失败：{e}"))?;
        globals
            .set("__oa_write_file", f_write)
            .map_err(|e| format!("绑定 writeFile 失败：{e}"))?;

        let r3 = root;
        let f_list = Function::new(ctx.clone(), move |p: String| js_readdir(&r3, &p))
            .map_err(|e| format!("注册 readDir 失败：{e}"))?;
        globals
            .set("__oa_read_dir", f_list)
            .map_err(|e| format!("绑定 readDir 失败：{e}"))?;

        ctx.eval::<(), _>(JS_BOOTSTRAP.as_bytes())
            .map_err(|e| format!("JS 初始化失败：{e}"))?;

        let src_json = serde_json::to_string(code).unwrap_or_else(|_| "\"\"".into());
        let runner = format!(
            "var __oa_src = {src_json};\nvar __oa_out = ''; var __oa_err = '';\ntry {{ var __oa_v = /\\breturn\\b/.test(__oa_src) ? (new Function(__oa_src))() : (0, eval)(__oa_src); __oa_out = __oa_finish(__oa_v); }} catch (__e) {{ __oa_err = String((__e && __e.message) ? __e.message : __e); if (__e && __e.stack) __oa_err += ' | ' + String(__e.stack).slice(0, 400); }}\n__oa_out;"
        );
        let ret: String = ctx
            .eval::<String, _>(runner.into_bytes())
            .map_err(|e| format!("JS 引擎异常（可能已超时或被中断）：{e}"))?;
        let err_text: String = ctx
            .eval::<String, _>(b"__oa_err".to_vec())
            .unwrap_or_default();
        let logs: String = ctx
            .eval::<String, _>(b"__oa_get_logs()".to_vec())
            .unwrap_or_default();
        if !err_text.is_empty() {
            if !logs.is_empty() {
                return Err(format!("{err_text}（异常前 print 输出：{logs}）"));
            }
            return Err(err_text);
        }
        Ok((logs, ret))
    });

    match outcome {
        Ok((logs, ret)) => format_js_result(true, false, &logs, &ret, ""),
        Err(e) => {
            let timed_out = interrupted.load(Ordering::SeqCst) || e.contains("interrupted");
            format_js_result(
                false,
                timed_out,
                "",
                "",
                &format!("JavaScript 执行未成功：{e}"),
            )
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_tools::basic::{BasicToolRequest, JAVASCRIPT};

    #[tokio::test(flavor = "multi_thread")]
    async fn desktop_execute_local_runs_js_with_confined_file_io() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let out = crate::desktop::basic_tools::execute_local(
            &BasicToolRequest::JavaScript {
                code:
                    "writeFile('note.txt', 'from-js'); return readFile('note.txt').toUpperCase();"
                        .into(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            true,
        )
        .await;
        assert!(out.contains("FROM-JS"), "{out}");
        assert_eq!(
            fs::read_to_string(root.join("note.txt")).unwrap(),
            "from-js"
        );
        let _ = JAVASCRIPT;
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn desktop_js_rejects_infinite_loop_by_timeout_and_blocks_escape() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        let out = crate::desktop::basic_tools::execute_local(
            &BasicToolRequest::JavaScript {
                code: "for(;;){}".into(),
                timeout_secs: Some(1),
            },
            &root,
            true,
            false,
        )
        .await;
        assert!(out.contains("timed_out=true"), "{out}");
        let read_esc = crate::desktop::basic_tools::execute_local(
            &BasicToolRequest::JavaScript {
                code: "return readFile('/etc/hosts');".into(),
                timeout_secs: Some(5),
            },
            &root,
            true,
            true,
        )
        .await;
        assert!(
            read_esc.contains("超出") || read_esc.contains("拒绝"),
            "{read_esc}"
        );
        assert!(
            !read_esc.contains("localhost") || !read_esc.contains("#"),
            "hosts content must not leak: {read_esc}"
        );
    }
}
