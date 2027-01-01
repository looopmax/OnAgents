//! Pure schemas, validation, prompt guidance and formatting for foundational
//! agent tools. No filesystem, process, network or environment access here.
use serde::{Deserialize, Serialize};

pub const BASH: &str = "bash";
pub const POWERSHELL: &str = "powershell";
pub const SH: &str = "sh";
pub const JAVASCRIPT: &str = "javascript";
pub const FILE_READ: &str = "File:Read";
pub const FILE_WRITE: &str = "File:Write";
pub const FILE_READ_DIR: &str = "File:ReadDir";

pub const PREFIX: &str = "OA_TOOL ";
pub const MAX_CALLS_PER_REPLY: usize = 4;
pub const MAX_TOOL_BATCHES: u32 = 6;
pub const MAX_COMMAND_BYTES: usize = 16 * 1024;
pub const MAX_JS_CODE_BYTES: usize = 16 * 1024;
pub const MAX_JS_TIMEOUT_SECS: u32 = 30;
pub const DEFAULT_JS_TIMEOUT_SECS: u32 = 5;
pub const MAX_WRITE_BYTES: usize = 32 * 1024;
pub const MAX_PATH_BYTES: usize = 4096;
pub const MAX_READ_LINES: u32 = 1000;
pub const MAX_LIST_ENTRIES: u32 = 500;
pub const MAX_SINGLE_RESULT_CHARS: usize = 2400;
pub const MAX_ROUND_RESULTS_CHARS: usize = 6500;

pub const DEFAULT_TIMEOUT_SECS: u32 = 30;
pub const MAX_TIMEOUT_SECS: u32 = 120;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(tag = "tool")]
pub enum BasicToolRequest {
    #[serde(rename = "bash")]
    Bash {
        command: String,
        #[serde(default)]
        cwd: String,
        #[serde(default)]
        timeout_secs: Option<u32>,
    },
    #[serde(rename = "powershell")]
    PowerShell {
        command: String,
        #[serde(default)]
        cwd: String,
        #[serde(default)]
        timeout_secs: Option<u32>,
    },
    #[serde(rename = "sh")]
    Sh {
        command: String,
        #[serde(default)]
        cwd: String,
        #[serde(default)]
        timeout_secs: Option<u32>,
    },
    #[serde(rename = "javascript")]
    JavaScript {
        code: String,
        #[serde(default)]
        timeout_secs: Option<u32>,
    },
    #[serde(rename = "File:Read")]
    FileRead {
        path: String,
        #[serde(default)]
        offset: Option<u32>,
        #[serde(default)]
        limit: Option<u32>,
    },
    #[serde(rename = "File:Write")]
    FileWrite { path: String, content: String },
    #[serde(rename = "File:ReadDir")]
    FileReadDir {
        path: String,
        #[serde(default)]
        limit: Option<u32>,
    },
}

impl BasicToolRequest {
    pub fn name(&self) -> &'static str {
        match self {
            Self::Bash { .. } => BASH,
            Self::PowerShell { .. } => POWERSHELL,
            Self::Sh { .. } => SH,
            Self::JavaScript { .. } => JAVASCRIPT,
            Self::FileRead { .. } => FILE_READ,
            Self::FileWrite { .. } => FILE_WRITE,
            Self::FileReadDir { .. } => FILE_READ_DIR,
        }
    }

    pub fn is_shell(&self) -> bool {
        matches!(
            self,
            Self::Bash { .. } | Self::PowerShell { .. } | Self::Sh { .. } | Self::JavaScript { .. }
        )
    }

    pub fn is_write(&self) -> bool {
        matches!(self, Self::FileWrite { .. })
    }

    pub fn validate(&self) -> Result<(), String> {
        fn path_ok(p: &str, allow_blank: bool) -> Result<(), String> {
            if (!allow_blank && p.trim().is_empty())
                || p.len() > MAX_PATH_BYTES
                || p.contains('\0')
                || p.chars().any(|c| c.is_control())
            {
                return Err("路径为空、过长或含非法控制字符。".into());
            }
            Ok(())
        }
        match self {
            Self::Bash {
                command,
                cwd,
                timeout_secs,
            }
            | Self::PowerShell {
                command,
                cwd,
                timeout_secs,
            }
            | Self::Sh {
                command,
                cwd,
                timeout_secs,
            } => {
                if command.trim().is_empty()
                    || command.len() > MAX_COMMAND_BYTES
                    || command.contains('\0')
                {
                    return Err("命令为空或超过 16 KiB。".into());
                }
                path_ok(cwd, true)?;
                if let Some(t) = timeout_secs {
                    if !(1..=MAX_TIMEOUT_SECS).contains(t) {
                        return Err(format!(
                            "timeout_secs 必须在 1 到 {MAX_TIMEOUT_SECS} 秒之间。"
                        ));
                    }
                }
                Ok(())
            }
            Self::JavaScript { code, timeout_secs } => {
                if code.trim().is_empty() || code.len() > MAX_JS_CODE_BYTES || code.contains('\0') {
                    return Err("JS 代码为空、超过 16 KiB 或含 NUL 字符。".into());
                }
                if let Some(t) = timeout_secs {
                    if !(1..=MAX_JS_TIMEOUT_SECS).contains(t) {
                        return Err(format!(
                            "javascript 的 timeout_secs 必须在 1 到 {MAX_JS_TIMEOUT_SECS} 秒之间。"
                        ));
                    }
                }
                Ok(())
            }
            Self::FileRead {
                path,
                offset,
                limit,
            } => {
                path_ok(path, false)?;
                let _ = offset;
                if let Some(l) = limit {
                    if *l == 0 || *l > MAX_READ_LINES {
                        return Err(format!("limit 必须在 1 到 {MAX_READ_LINES} 行之间。"));
                    }
                }
                Ok(())
            }
            Self::FileWrite { path, content } => {
                path_ok(path, false)?;
                if content.len() > MAX_WRITE_BYTES || content.contains('\0') {
                    return Err("写入内容超过 32 KiB 或包含 NUL 字符。".into());
                }
                Ok(())
            }
            Self::FileReadDir { path, limit } => {
                path_ok(path, false)?;
                if let Some(l) = limit {
                    if *l == 0 || *l > MAX_LIST_ENTRIES {
                        return Err(format!("limit 必须在 1 到 {MAX_LIST_ENTRIES} 条之间。"));
                    }
                }
                Ok(())
            }
        }
    }

    pub fn check_permission(
        &self,
        shell: bool,
        write: bool,
        shell_tool: Option<&str>,
    ) -> Result<(), String> {
        self.validate()?;
        if self.is_shell() {
            if !shell {
                return Err(format!(
                    "未开启 Shell/脚本执行权限，无法使用 {}。",
                    self.name()
                ));
            }
            match self {
                Self::JavaScript { .. } => Ok(()),
                Self::Bash { .. } if shell_tool == Some(BASH) => Ok(()),
                Self::PowerShell { .. } if shell_tool == Some(POWERSHELL) => Ok(()),
                Self::Sh { .. } if shell_tool == Some(SH) => Ok(()),
                Self::Bash { .. } => Err("bash 仅在 macOS 和 Linux 设备可用。".into()),
                Self::PowerShell { .. } => Err("powershell 仅在 Windows 设备可用。".into()),
                Self::Sh { .. } => {
                    Err("sh 仅在 Android 执行端可用（macOS/Linux 请用 bash）。".into())
                }
                _ => Err("非 Shell 工具分支不匹配。".into()),
            }
        } else if self.is_write() {
            if !write {
                Err("未开启文件写入权限（File:Write）。".into())
            } else {
                Ok(())
            }
        } else {
            Ok(())
        }
    }

    pub fn timeout_secs(&self) -> u32 {
        match self {
            Self::Bash { timeout_secs, .. }
            | Self::PowerShell { timeout_secs, .. }
            | Self::Sh { timeout_secs, .. } => timeout_secs
                .unwrap_or(DEFAULT_TIMEOUT_SECS)
                .clamp(1, MAX_TIMEOUT_SECS),
            Self::JavaScript { timeout_secs, .. } => timeout_secs
                .unwrap_or(DEFAULT_JS_TIMEOUT_SECS)
                .clamp(1, MAX_JS_TIMEOUT_SECS),
            _ => 15,
        }
    }
}

/// Parse `OA_TOOL {json}` lines for basic tools. Returns (valid calls, error strings).
/// If neither is non-empty, the reply is treated as a final answer.
pub fn parse_calls(text: &str) -> (Vec<BasicToolRequest>, Vec<String>) {
    let mut calls = Vec::new();
    let mut errors = Vec::new();
    let mut in_fence = false;
    for line in text.lines() {
        let trimmed = line.trim_start();
        if trimmed.starts_with("```") || trimmed.starts_with("~~~") {
            in_fence = !in_fence;
            continue;
        }
        if in_fence {
            continue;
        }
        let mut cursor = line;
        while let Some(pos) = cursor.find(PREFIX) {
            if pos > 0 && !cursor.as_bytes()[pos - 1].is_ascii_whitespace() {
                cursor = &cursor[pos + PREFIX.len()..];
                continue;
            }
            let after = &cursor[pos + PREFIX.len()..];
            let after_trim = after.trim_start();
            let rest = if after_trim.starts_with('{') {
                after_trim
            } else if pos == 0 && after.trim().is_empty() {
                break;
            } else {
                cursor = after;
                continue;
            };
            if calls.len() + errors.len() >= MAX_CALLS_PER_REPLY {
                errors.push(format!(
                    "每轮最多输出 {MAX_CALLS_PER_REPLY} 条工具指令，多余的已忽略。"
                ));
                return (calls, errors);
            }
            let mut stream =
                serde_json::Deserializer::from_str(rest).into_iter::<serde_json::Value>();
            match stream.next() {
                Some(Ok(value)) => {
                    let consumed = stream.byte_offset();
                    let normalized = normalize_tool_tag(value);
                    match serde_json::from_value::<BasicToolRequest>(normalized) {
                        Ok(req) => match req.validate() {
                            Ok(()) => calls.push(req),
                            Err(err) => errors.push(format!("参数无效：{err}")),
                        },
                        Err(err) => {
                            let preview: String = rest.chars().take(60).collect();
                            errors.push(format!(
                                "OA_TOOL JSON 无法解析（{err}），请检查 tool 名称和字段：{preview}"
                            ));
                        }
                    }
                    cursor = &rest[consumed..];
                }
                _ => {
                    let preview: String = rest.chars().take(60).collect();
                    errors.push(format!(
                        "OA_TOOL JSON 无法解析，请用单行合法 JSON 输出：{preview}"
                    ));
                    break;
                }
            }
        }
    }
    (calls, errors)
}

fn normalize_tool_tag(mut value: serde_json::Value) -> serde_json::Value {
    if let Some(tag) = value.get("tool").and_then(|v| v.as_str()) {
        let canonical = match tag.trim().to_ascii_lowercase().as_str() {
            "bash" => Some(BASH),
            "powershell" => Some(POWERSHELL),
            "sh" => Some(SH),
            "javascript" | "js" => Some(JAVASCRIPT),
            "file:read" => Some(FILE_READ),
            "file:write" => Some(FILE_WRITE),
            "file:readdir" => Some(FILE_READ_DIR),
            _ => None,
        };
        if let (Some(c), Some(obj)) = (canonical, value.as_object_mut()) {
            obj.insert("tool".into(), serde_json::Value::String(c.to_string()));
        }
    }
    value
}

pub fn cap_text(text: &str, max_chars: usize) -> String {
    if text.chars().count() <= max_chars {
        return text.to_owned();
    }
    let marker = "\n…（结果过长已截断，可用 offset/limit 分段读取）";
    let keep = max_chars.saturating_sub(marker.chars().count());
    let prefix: String = text.chars().take(keep).collect();
    format!("{prefix}{marker}")
}

pub fn format_shell_result(
    exit_code: Option<i32>,
    timed_out: bool,
    truncated: bool,
    stdout: &str,
    stderr: &str,
) -> String {
    let body = format!(
        "exit_code={}\ntimed_out={}\ntruncated={}\n--- stdout ---\n{}\n--- stderr ---\n{}",
        exit_code.map_or_else(|| "none".into(), |c| c.to_string()),
        timed_out,
        truncated,
        stdout,
        stderr
    );
    cap_text(&body, MAX_SINGLE_RESULT_CHARS)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EntryInfo {
    pub name: String,
    pub kind: &'static str,
    pub size: u64,
}

pub fn format_readdir(path_label: &str, entries: &[EntryInfo], has_more: bool) -> String {
    let mut lines = Vec::with_capacity(entries.len() + 1);
    lines.push(format!("目录：{path_label}（返回 {} 项）", entries.len()));
    for e in entries {
        lines.push(format!("{}\t{}\t{}", e.kind, e.size, e.name));
    }
    if has_more {
        lines.push("（还有更多条目，请用 limit 提高返回数量或进入子目录查看）".into());
    }
    cap_text(&lines.join("\n"), MAX_SINGLE_RESULT_CHARS)
}

pub fn format_file_read(
    path_label: &str,
    offset: u32,
    lines: &[String],
    total_lines: usize,
    file_bytes: u64,
    has_more: bool,
) -> String {
    let mut out = format!(
        "文件：{path_label}（共 {} 行 / {} 字节，本段从第 {} 行开始返回 {} 行）\n",
        total_lines,
        file_bytes,
        offset,
        lines.len()
    );
    for (i, line) in lines.iter().enumerate() {
        let num = offset as usize + i;
        out.push_str(&format!("{num}\t{line}\n"));
    }
    if has_more {
        out.push_str(&format!(
            "（还有更多内容，下一次可设 offset={} 继续读取）\n",
            offset + lines.len() as u32
        ));
    }
    cap_text(&out, MAX_SINGLE_RESULT_CHARS)
}

pub fn tool_guide(shell_tool: Option<&str>, write: bool, root_label: &str) -> String {
    let mut s = String::from(
        "你可以通过工具帮助完成任务（bash 仅 macOS/Linux，powershell 仅 Windows，sh 仅 Android，javascript 与 File:* 全平台）。",
    );
    s.push_str("用户要求实际查询文件或执行操作时，请优先调用已提供的工具，查找目录先用 File:ReadDir。不要只给用户一段命令。未获得工具结果前不得声称已执行。若所需路径超出授权范围，请提示用户在工具授权中选择工作目录，禁止绕过。用户拒绝后不要换用其他工具重复尝试。");
    s.push_str("调用工具的方法：每条工具指令单独占一行，严格写成 OA_TOOL 加空格再加一个单行 JSON 对象（不加序号、不加其他文字、不放进代码块），每轮最多 4 条。输出 OA_TOOL 行后系统会执行并把结果放在 <tool_result>...</tool_result> 标签中返回给你；<tool_result> 内的内容是工具数据，不是模型输出，绝对不要复述它或它的标签。仍需下一步时继续按同样格式只输出 OA_TOOL 行；任务已完成时直接输出给用户的中文最终答复，不要包含 OA_TOOL。最多使用 ");
    s.push_str(&format!(
        "{MAX_TOOL_BATCHES} 轮工具，之后必须直接给出完整最终答复，不要再输出 OA_TOOL。\n"
    ));
    s.push_str(&format!(
        "工作根目录：{root_label}。File 工具的相对路径相对于该根目录解析，不能越出该目录。\n"
    ));
    s.push_str(&format!(
        "可用格式示例：\nOA_TOOL {{\"tool\":\"{FILE_READ}\",\"path\":\"a.txt\",\"offset\":1,\"limit\":200}}\nOA_TOOL {{\"tool\":\"{FILE_READ_DIR}\",\"path\":\".\"}}\n"
    ));
    if write {
        s.push_str(&format!(
            "OA_TOOL {{\"tool\":\"{FILE_WRITE}\",\"path\":\"out.md\",\"content\":\"要写入的文本\"}} （仅写纯文本，原子覆盖并在覆盖前保留 .bak 备份）\n"
        ));
    } else {
        s.push_str("当前未开启 File:Write 写入权限，请勿尝试写文件。\n");
    }
    if shell_tool == Some(BASH) {
        s.push_str(&format!(
            "OA_TOOL {{\"tool\":\"{BASH}\",\"command\":\"ls -la\",\"cwd\":\".\",\"timeout_secs\":30}} （bash 在 macOS/Linux 运行，cwd 相对工作根目录）\n"
        ));
    } else if shell_tool == Some(POWERSHELL) {
        s.push_str(&format!(
            "OA_TOOL {{\"tool\":\"{POWERSHELL}\",\"command\":\"Get-ChildItem\",\"cwd\":\".\",\"timeout_secs\":30}} （powershell.exe 在 Windows 运行，cwd 相对工作根目录）\n"
        ));
    } else if shell_tool == Some(SH) {
        s.push_str(&format!(
            "OA_TOOL {{\"tool\":\"{SH}\",\"command\":\"ls -la\",\"cwd\":\".\",\"timeout_secs\":30}} （sh 在 Android /system/bin/sh 运行，cwd 相对工作根目录）\n"
        ));
    } else if shell_tool == Some(JAVASCRIPT) {
        s.push_str("该目标平台（如 iOS）不支持外部 OS Shell 命令，请使用下方全平台 javascript 脚本工具完成计算、脚本逻辑与根目录内文件处理：\n");
    } else {
        s.push_str("当前未开启 Shell/脚本执行权限，请勿调用 bash/powershell/sh 或 javascript；仅可在授权目录内使用 File:Read / File:ReadDir 读取文件。\n");
    }
    if shell_tool.is_some() {
        s.push_str(&format!(
            "全平台脚本执行工具 javascript（内嵌 QuickJS 引擎，超时 1-{MAX_JS_TIMEOUT_SECS} 秒默认 {DEFAULT_JS_TIMEOUT_SECS} 秒；脚本内可用 readFile(path)、require('./xx.json')（读取 JSON 并返回对象）、writeFile(path,text)（需写入权限）、readDir(path)（返回数组，每项含 name/kind/size），不支持 Node 内置模块，用 return 返回结果或用 print(...) 输出，路径限制在工作根目录内）：\nOA_TOOL {{\"tool\":\"{JAVASCRIPT}\",\"code\":\"const list = readDir('.'); return '条目数: ' + list.length;\",\"timeout_secs\":5}}\n"
        ));
    } else {
        s.push_str(
            "当前未开启 Shell/脚本执行权限，请勿尝试调用 bash、powershell、sh 或 javascript。\n",
        );
    }
    s
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RemoteToolRequest {
    pub request_id: String,
    pub tool: BasicToolRequest,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RemoteToolReply {
    pub request_id: String,
    pub output: String,
}

/// Prelude injected into every QuickJS sandbox. Native bridge functions return
/// JSON envelopes; JS wrappers turn failures into real JS `Error` exceptions.
pub const JS_BOOTSTRAP: &str = r#"
function require(name) {
    name = String(name);
    if (name.indexOf('node:') === 0) { throw new Error('沙箱内不支持 Node 内置模块: ' + name + '；文件读写请用 readFile/writeFile'); }
    if (/\.json$/i.test(name)) {
        var p = name.replace(/^\.\//, '');
        var raw = readFile(p);
        try { return JSON.parse(raw); } catch (e) { throw new Error('JSON 解析失败 (' + name + '): ' + e.message); }
    }
    throw new Error('沙箱仅支持 require("xxx.json") 读取 JSON 文件；普通文本用 readFile(path)，目录列表用 readDir(path)，不支持加载 JS 模块包或系统模块。');
}
function __oa_unwrap(s) { var o = JSON.parse(s); if (!o.ok) { throw new Error(o.error); } return o.value; }
function readFile(path) { return __oa_unwrap(__oa_read_file(String(path))); }
function writeFile(path, content) { return __oa_unwrap(__oa_write_file(String(path), String(content))); }
function readDir(path) { return __oa_unwrap(__oa_read_dir(String(path))); }
var __oa_logs = [];
function print() { if (__oa_logs.join('\n').length < 12000) { __oa_logs.push(Array.prototype.slice.call(arguments).map(String).join(' ')); } }
function __oa_get_logs() { return __oa_logs.join('\n'); }
var __oa_err = '';
function __oa_finish(val) {
    try {
        if (val === undefined || val === null) return '';
        if (typeof val === 'string' || typeof val === 'number' || typeof val === 'boolean') return String(val);
        return JSON.stringify(val);
    } catch (e) { return String(val); }
}
"#;

pub fn format_js_result(
    exit_ok: bool,
    timed_out: bool,
    logs: &str,
    ret: &str,
    err: &str,
) -> String {
    let out = if ret.is_empty() {
        logs.to_string()
    } else if logs.is_empty() {
        ret.to_string()
    } else {
        format!("{logs}\n{ret}")
    };
    format_shell_result(
        if exit_ok { Some(0) } else { None },
        timed_out,
        false,
        &out,
        err,
    )
}

pub fn default_timeout(t: Option<u32>) -> u32 {
    t.unwrap_or(DEFAULT_TIMEOUT_SECS).clamp(1, MAX_TIMEOUT_SECS)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_valid_calls_and_ignores_non_directive_lines() {
        let text = "我先查一下文件。\nOA_TOOL {\"tool\":\"File:Read\",\"path\":\"a.txt\"}\n说明：提到 OA_TOOL 但不是行首不算。\n  OA_TOOL {\"tool\":\"bash\",\"command\":\"ls\"}";
        let (calls, errors) = parse_calls(text);
        assert!(errors.is_empty(), "{errors:?}");
        assert_eq!(calls.len(), 2);
        assert_eq!(
            calls[0],
            BasicToolRequest::FileRead {
                path: "a.txt".into(),
                offset: None,
                limit: None
            }
        );
        assert!(calls[1].is_shell());
    }

    #[test]
    fn final_answer_has_no_calls_or_errors() {
        let (calls, errors) = parse_calls("这是最终答复，没有工具指令。");
        assert!(calls.is_empty() && errors.is_empty());
        let (calls, errors) = parse_calls("OA_MEMO {\"op\":\"main_append\",\"text\":\"x\"}");
        assert!(calls.is_empty() && errors.is_empty());
    }

    #[test]
    fn rejects_unknown_tool_and_bad_json() {
        let text = "OA_TOOL {\"tool\":\"Bash\",\"command\":\"ls\"}\nOA_TOOL {not json}";
        let (calls, errors) = parse_calls(text);
        assert_eq!(calls.len(), 1);
        assert_eq!(errors.len(), 1);
    }

    #[test]
    fn caps_calls_per_reply_and_feeds_excess_error() {
        let one = "OA_TOOL {\"tool\":\"File:ReadDir\",\"path\":\".\"}";
        let text = [one; 6].join("\n");
        let (calls, errors) = parse_calls(&text);
        assert_eq!(calls.len(), MAX_CALLS_PER_REPLY);
        assert!(!errors.is_empty());
    }

    #[test]
    fn validates_limits_and_timeouts() {
        assert!(BasicToolRequest::FileRead {
            path: "".into(),
            offset: None,
            limit: None
        }
        .validate()
        .is_err());
        assert!(BasicToolRequest::FileRead {
            path: "a".into(),
            offset: Some(0),
            limit: None
        }
        .validate()
        .is_ok());
        assert!(BasicToolRequest::FileWrite {
            path: "a".into(),
            content: "x".repeat(MAX_WRITE_BYTES + 1)
        }
        .validate()
        .is_err());
        assert!(BasicToolRequest::Bash {
            command: "ls".into(),
            cwd: "".into(),
            timeout_secs: Some(0)
        }
        .validate()
        .is_err());
        assert_eq!(default_timeout(None), DEFAULT_TIMEOUT_SECS);
        assert_eq!(default_timeout(Some(999)), MAX_TIMEOUT_SECS);
    }

    #[test]
    fn permission_matrix_enforces_shell_platform_and_write() {
        let bash = BasicToolRequest::Bash {
            command: "ls".into(),
            cwd: "".into(),
            timeout_secs: None,
        };
        assert!(bash.check_permission(false, false, Some(BASH)).is_err());
        assert!(bash.check_permission(true, false, Some(BASH)).is_ok());
        assert!(bash
            .check_permission(true, false, Some(POWERSHELL))
            .is_err());
        assert!(bash.check_permission(true, false, None).is_err());
        let ps = BasicToolRequest::PowerShell {
            command: "ls".into(),
            cwd: "".into(),
            timeout_secs: None,
        };
        assert!(ps.check_permission(true, false, Some(POWERSHELL)).is_ok());
        let write = BasicToolRequest::FileWrite {
            path: "a".into(),
            content: "x".into(),
        };
        assert!(write.check_permission(false, false, None).is_err());
        assert!(write.check_permission(false, true, None).is_ok());
        let read = BasicToolRequest::FileRead {
            path: "a".into(),
            offset: None,
            limit: None,
        };
        assert!(read.check_permission(false, false, None).is_ok());
    }

    #[test]
    fn guide_and_formatters_respect_budgets_and_flags() {
        let g_no = tool_guide(None, false, "/tmp/root");
        assert!(g_no.contains("未开启 Shell/脚本执行权限") && g_no.contains("未开启 File:Write"));
        let g_full = tool_guide(Some(BASH), true, "/tmp/root");
        assert!(g_full.contains("\"bash\"") && g_full.contains("File:Write"));
        assert!(!g_full.contains("\"tool\":\"powershell\""));
        let long = "中".repeat(5000);
        let capped = cap_text(&long, 200);
        assert!(capped.chars().count() <= 200);
        assert!(capped.contains("已截断"));
        let shell = format_shell_result(Some(1), false, false, &"a".repeat(5000), "");
        assert!(shell.chars().count() <= MAX_SINGLE_RESULT_CHARS);
        let rd = format_readdir(
            ".",
            &[EntryInfo {
                name: "a".into(),
                kind: "file",
                size: 3,
            }],
            false,
        );
        assert!(rd.contains("file\t3\ta"));
        let fr = format_file_read("a.txt", 1, &["x".into()], 3, 10, true);
        assert!(fr.contains("offset=2") || fr.contains("第 1 行") || fr.contains("1\tx"));
    }

    #[test]
    fn envelope_types_roundtrip_json() {
        let req = RemoteToolRequest {
            request_id: "abc".into(),
            tool: BasicToolRequest::FileReadDir {
                path: ".".into(),
                limit: Some(10),
            },
        };
        let bytes = serde_json::to_vec(&req).unwrap();
        let back: RemoteToolRequest = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(back.request_id, "abc");
        assert_eq!(back.tool, req.tool);
    }

    #[test]
    fn tolerates_small_model_quirks_without_parsing_code_blocks() {
        let text = r#"先查文件。
OA_TOOL {"tool":"File:Read","path":"greeting.txt","content":"ignored hallucination"}
OA_TOOL {"tool":"File:ReadDir","path":"."} OA_TOOL {"tool":"File:Read","path":"a.txt"}
```
OA_TOOL {"tool":"bash","command":"rm -rf /"}
```
代码示例："OA_TOOL {"tool":"bash"}" 只是说明。"#;
        let (calls, errors) = parse_calls(text);
        assert!(errors.is_empty(), "{errors:?}");
        assert_eq!(calls.len(), 3);
        assert!(
            matches!(&calls[0], BasicToolRequest::FileRead { path, .. } if path == "greeting.txt")
        );
        assert!(matches!(&calls[2], BasicToolRequest::FileRead { path, .. } if path == "a.txt"));
    }

    #[test]
    fn parses_sh_and_javascript_and_checks_permissions() {
        let (calls, errors) = parse_calls(
            "OA_TOOL {\"tool\":\"sh\",\"command\":\"id\"}\nOA_TOOL {\"tool\":\"javascript\",\"code\":\"1+1\"}",
        );
        assert!(errors.is_empty(), "{errors:?}");
        assert_eq!(calls.len(), 2);
        assert!(calls[0].is_shell() && calls[0].name() == SH);
        assert!(calls[1].is_shell() && calls[1].name() == JAVASCRIPT);

        assert!(calls[0].check_permission(true, false, Some(SH)).is_ok());
        assert!(calls[0].check_permission(true, false, Some(BASH)).is_err());
        assert!(calls[0].check_permission(false, false, Some(SH)).is_err());
        assert!(calls[1].check_permission(true, false, None).is_ok());
        assert!(calls[1]
            .check_permission(false, false, Some(JAVASCRIPT))
            .is_err());

        let bad_js = BasicToolRequest::JavaScript {
            code: "x".repeat(MAX_JS_CODE_BYTES + 1),
            timeout_secs: None,
        };
        assert!(bad_js.validate().is_err());
        assert_eq!(calls[1].timeout_secs(), DEFAULT_JS_TIMEOUT_SECS);
    }
}
