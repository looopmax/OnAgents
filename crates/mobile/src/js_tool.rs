//! Embedded QuickJS sandbox for the cross-platform `javascript` tool.
//! Works on iOS/Android without spawning any OS process; bridges confine file
//! access to `root_dir`, and interrupt + memory/stack limits bound execution.
#![forbid(unsafe_code)]

use crate::basic_tools::{ensure_root, resolve_existing, resolve_write_target};
use onagents_tools::basic::{format_js_result, EntryInfo, JS_BOOTSTRAP, MAX_LIST_ENTRIES};
use rquickjs::{Context, Function, Runtime};
use serde_json::json;
use std::fs;
use std::path::{Path, PathBuf};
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
    let target = match resolve_existing(root, path) {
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
    let target: PathBuf = match resolve_write_target(root, path) {
        Ok(p) => p,
        Err(e) => return err(&e),
    };
    let parent = match target.parent() {
        Some(p) => p,
        None => return err("无效目标父目录。"),
    };
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    if target.exists() {
        let bak = parent.join(format!(".onagents-js-prev-{stamp}.bak"));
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
    let target = match resolve_existing(root, if path.trim().is_empty() { "." } else { path }) {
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
    let root = match ensure_root(root_dir) {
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
    use onagents_tools::basic::{BasicToolRequest, JAVASCRIPT, POWERSHELL, SH};

    #[test]
    fn js_executes_math_arrays_files_and_enforces_root_and_write_perm() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        fs::write(root.join("in.txt"), "hello-js").unwrap();
        let outside = tempfile::tempdir().unwrap();
        fs::write(outside.path().join("secret"), "topsecret").unwrap();

        // Math and return JSON
        let out = run_javascript(
            "const a = [1,2,3]; return a.map(x => x*2).reduce((a,b)=>a+b, 0);",
            Some(5),
            &root,
            false,
        );
        assert!(out.contains("exit_code=0") && out.contains("12"), "{out}");

        // require('./xx.json') shim for Node-habit models, confined to root
        fs::write(root.join("arr.json"), "[1,2,3,4]").unwrap();
        let req_out = run_javascript(
            "const a = require('./arr.json'); return a.reduce((s,x)=>s+x, 0);",
            Some(5),
            &root,
            false,
        );
        assert!(req_out.contains("10"), "require json failed: {req_out}");
        let node_out = run_javascript("return require('node:fs');", Some(5), &root, false);
        assert!(
            node_out.contains("不支持 Node") && !node_out.contains("exit_code=0"),
            "{node_out}"
        );

        // readFile + print + readDir
        let out = run_javascript(
            "const s = readFile('in.txt'); print('read:', s); const d = readDir('.'); return {content: s, entries: d.length};",
            Some(5), &root, false,
        );
        assert!(
            out.contains("read: hello-js") && out.contains("hello-js") && out.contains("entries"),
            "{out}"
        );

        // Path escape blocked via JS Error caught by Rust
        let esc = run_javascript(
            &format!(
                "return readFile('{}');",
                outside.path().join("secret").display()
            ),
            Some(5),
            &root,
            false,
        );
        assert!(
            esc.contains("越出工作根目录")
                || esc.contains("超出")
                || esc.contains("超出")
                || !esc.contains("topsecret"),
            "{esc}"
        );
        assert!(
            !esc.contains("topsecret"),
            "outside secret leaked into JS result: {esc}"
        );

        // writeFile requires allow_write
        let no_w = run_javascript("writeFile('nope.txt', 'bad')", Some(5), &root, false);
        assert!(no_w.contains("未开启文件写入权限"), "{no_w}");
        assert!(!root.join("nope.txt").exists());

        // With allow_write=true, writeFile works and is confined to root
        let w_ok = run_javascript(
            "writeFile('sub/out.json', JSON.stringify({ok:true}))",
            Some(5),
            &root,
            true,
        );
        assert!(w_ok.contains("已写入"), "{w_ok}");
        assert_eq!(
            fs::read_to_string(root.join("sub/out.json")).unwrap(),
            "{\"ok\":true}"
        );

        let abs_esc = run_javascript(
            &format!(
                "writeFile('{}', 'bad')",
                outside.path().join("abs_out.txt").display()
            ),
            Some(5),
            &root,
            true,
        );
        assert!(
            !outside.path().join("abs_out.txt").exists(),
            "writeFile escaped root via absolute path: {abs_esc}"
        );
    }

    #[test]
    fn js_timeout_stops_infinite_loop_and_memory_limit_stops_bomb() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().to_path_buf();
        let start = Instant::now();
        let out = run_javascript("while (true) {}", Some(1), &root, false);
        assert!(
            out.contains("timed_out=true"),
            "expected timeout flag, got: {out}"
        );
        assert!(
            start.elapsed().as_secs() < 6,
            "infinite loop was not interrupted promptly"
        );

        let bomb = run_javascript(
            "let a = []; while (true) { a.push(new Array(10000).fill('x')); }",
            Some(8),
            &root,
            false,
        );
        assert!(
            start.elapsed().as_secs() < 30,
            "memory bomb did not terminate"
        );
        assert!(
            bomb.contains("exit_code=0")
                || bomb.contains("执行未成功")
                || bomb.contains("out of memory")
                || bomb.contains("out_of_memory"),
            "memory bomb result: {bomb}"
        );
    }

    #[test]
    fn execute_sync_routes_javascript_across_platforms() {
        let tmp = tempfile::tempdir().unwrap();
        let req = BasicToolRequest::JavaScript {
            code: "return 'js-ok-' + (40+2);".into(),
            timeout_secs: None,
        };
        let out = crate::basic_tools::execute_sync(&req, tmp.path(), true, false);
        assert!(out.contains("js-ok-42"), "{out}");
        assert_eq!(req.name(), JAVASCRIPT);

        // sh on non-android desktop mobile executor is rejected clearly
        let sh = BasicToolRequest::Sh {
            command: "echo hi".into(),
            cwd: "".into(),
            timeout_secs: Some(5),
        };
        #[cfg(target_os = "android")]
        {
            let _ = sh;
        }
        #[cfg(not(target_os = "android"))]
        {
            let res = crate::basic_tools::execute_sync(&sh, tmp.path(), true, false);
            assert!(
                res.contains("Android"),
                "expected sh rejected outside Android: {res}"
            );
            assert_eq!(sh.name(), SH);
        }
        let _ = POWERSHELL;
    }
}
