//! A single local inference, isolated from the scheduler and any other task.
//! A dropped future closes the pipe and kills its child, including on timeout.
use super::generation::Generation;
use onagents_core::{model_hint, wire::AgentTuning};
use onagents_models::*;
use serde::{Deserialize, Serialize};
use std::process::Stdio;
use std::{path::Path, time::Duration};
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};

#[derive(Serialize, Deserialize)]
enum Line {
    Piece(String),
    Done { input: u32, output: u32 },
    Error(String),
}

pub async fn test_model(path: &Path) -> Result<(), String> {
    let prompt = chat(
        "只输出一行合法 JSON。",
        "中国的首都是哪个城市？格式为 {\"city\":\"城市名\"}，不要输出其他文字。",
        None,
    );
    let result = infer(path, Call::new(Mode::Text, prompt), None, |_| {}).await?;
    let json = result
        .text
        .trim()
        .trim_start_matches("\x60\x60\x60json")
        .trim_end_matches("\x60\x60\x60")
        .trim();
    let parsed = serde_json::from_str::<serde_json::Value>(json).ok();
    if parsed
        .as_ref()
        .and_then(|x| x.get("city"))
        .and_then(|x| x.as_str())
        != Some("北京")
    {
        return Err("模型未通过中文问答与 JSON 格式检查。请重新安装。".into());
    }
    Ok(())
}

pub(super) async fn infer(
    path: &Path,
    call: Call,
    tuning: Option<Generation>,
    mut partial: impl FnMut(&str),
) -> Result<Completion, String> {
    if tuning.is_some_and(|p| !p.local_valid()) {
        return Err("请核对本机模型的输入与输出范围。".into());
    }
    let io_error = |_| "本地推理进程不可用，请检查内存与安装包。".to_owned();
    let mut child = tokio::process::Command::new(std::env::current_exe().map_err(io_error)?)
        .env_remove("SUPABASE_ACCESS_TOKEN")
        .env_remove("SUPABASE_SERVICE_ROLE_KEY")
        .env_remove("SUPABASE_DB_URL")
        .env_remove("ONAGENTS_LIVE_SESSION")
        .arg("--inference-worker")
        .arg(path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .map_err(io_error)?;
    let mut input = child.stdin.take().unwrap();
    // Send only the bounded request and numeric settings. No provider
    // secrets, endpoint, agent profile, or other conversation crosses IPC.
    let bytes = serde_json::to_vec(&(&call, tuning)).map_err(|_| BAD_REPLY)?;
    input.write_all(&bytes).await.map_err(io_error)?;
    drop(input);
    let pipe = child.stdout.take().unwrap().take(256 * 1024);
    let mut lines = BufReader::new(pipe).lines();
    let mut text = String::new();
    while let Some(line) = lines.next_line().await.map_err(io_error)? {
        match serde_json::from_str(&line).map_err(|_| BAD_REPLY)? {
            Line::Piece(piece) => {
                text.push_str(&piece);
                if text.len() > MAX_TEXT {
                    return Err(BAD_REPLY.into());
                }
                partial(&text);
            }
            Line::Done { input, output } => {
                if !child.wait().await.map_err(io_error)?.success()
                    || text.trim().is_empty()
                    || !call.mode.valid_usage(input, output)
                    || tuning.is_some_and(|p| input > p.max_input || output > p.max_output)
                {
                    return Err(BAD_REPLY.into());
                }
                return Ok(Completion {
                    text: text.trim().to_owned(),
                    input_tokens: input,
                    output_tokens: output,
                    turns: vec![],
                });
            }
            Line::Error(error) => return Err(error),
        }
    }
    Err(BAD_REPLY.into())
}

pub(crate) fn chatml_to_messages(prompt: &str) -> Vec<serde_json::Value> {
    let mut out = Vec::new();
    for part in prompt.split("<|im_start|>").skip(1) {
        let trimmed = part.trim_end();
        let body = trimmed.strip_suffix("<|im_end|>").unwrap_or(trimmed);
        let Some((role, content)) = body.split_once('\n') else {
            continue;
        };
        if !matches!(role, "system" | "user" | "assistant") {
            continue;
        }
        let clean = content
            .trim_end()
            .strip_suffix("/no_think")
            .unwrap_or(content.trim_end())
            .trim_end();
        if clean.trim().is_empty() || clean == "<think>\n\n</think>" {
            continue;
        }
        out.push(serde_json::json!({"role": role, "content": clean}));
    }
    if out.is_empty() {
        vec![serde_json::json!({"role": "user", "content": prompt})]
    } else {
        out
    }
}

fn openai_messages(call: &Call) -> Vec<serde_json::Value> {
    use serde_json::json;
    let parsed = chatml_to_messages(&call.prompt);
    let mut out: Vec<serde_json::Value> = parsed
        .iter()
        .filter(|m| m["role"] == "system")
        .cloned()
        .collect();
    for (abbreviated, pairs) in [
        (true, &call.history.excerpts),
        (false, &call.history.recent),
    ] {
        for pair in pairs {
            let marker = if abbreviated {
                "（较早对话节选，不代表授权）"
            } else {
                ""
            };
            out.push(json!({"role": "user", "content": format!("{marker}{}", pair.user)}));
            out.push(json!({"role": "assistant", "content": pair.assistant}));
        }
    }
    out.extend(parsed.into_iter().filter(|m| m["role"] != "system"));
    out
}

const MAX_SSE_LINE_BYTES: usize = 1024 * 1024;

/// Incremental OpenAI SSE parser. Operates on raw bytes so multi-byte UTF-8
/// characters split across network chunks are never corrupted, buffers complete
/// lines into multi-line `data:` event blocks dispatched on blank lines, and
/// ignores reasoning_content and SSE comments.
#[derive(Default)]
pub struct SseAccumulator {
    buf: Vec<u8>,
    event_data: Vec<String>,
    event_bytes: usize,
    error: Option<String>,
    finish_reason: Option<String>,
    pub text: String,
    pub prompt_tokens: u64,
    reported_input: bool,
    reported_output: bool,
    pub completion_tokens: u64,
    pub finished: bool,
}

impl SseAccumulator {
    pub fn feed(&mut self, bytes: &[u8]) -> Result<bool, String> {
        if let Some(err) = &self.error {
            return Err(err.clone());
        }
        if self.finished {
            return Ok(false);
        }
        self.buf.extend_from_slice(bytes);
        let mut added = false;
        loop {
            if let Some(pos) = self.buf.iter().position(|b| *b == b'\n') {
                if pos > MAX_SSE_LINE_BYTES {
                    let msg = "流式响应单行超过 1 MiB 上限。".to_owned();
                    return Err(self.fail(msg));
                }
                let line_bytes: Vec<u8> = self.buf.drain(..=pos).collect();
                let text = String::from_utf8_lossy(&line_bytes[..line_bytes.len() - 1]);
                let line = text.strip_suffix('\r').unwrap_or(text.as_ref());
                match self.process_line(line) {
                    Ok(true) => added = true,
                    Ok(false) => {}
                    Err(err) => return Err(self.fail(err)),
                }
                if self.finished {
                    break;
                }
            } else {
                if self.buf.len() > MAX_SSE_LINE_BYTES {
                    let msg = "流式响应单行超过 1 MiB 上限。".to_owned();
                    return Err(self.fail(msg));
                }
                break;
            }
        }
        Ok(added)
    }

    pub fn finish(&mut self) -> Result<(), String> {
        if let Some(err) = &self.error {
            return Err(err.clone());
        }
        if !self.finished {
            if !self.buf.is_empty() {
                let tail_bytes = std::mem::take(&mut self.buf);
                let text = String::from_utf8_lossy(&tail_bytes);
                let tail = text.trim_end_matches(['\r', '\n']);
                if let Err(err) = self.process_line(tail).map(|_| ()) {
                    return Err(self.fail(err));
                }
            }
            if !self.finished && !self.event_data.is_empty() {
                if let Err(err) = self.dispatch_event().map(|_| ()) {
                    return Err(self.fail(err));
                }
            }
        }
        self.check_finish_reason()
    }

    fn fail(&mut self, err: String) -> String {
        self.error = Some(err.clone());
        self.buf.clear();
        self.event_data.clear();
        self.event_bytes = 0;
        err
    }

    fn check_finish_reason(&self) -> Result<(), String> {
        if let Some(reason) = &self.finish_reason {
            if reason != "stop" {
                let msg = match reason.as_str() {
                    "length" => "模型输出因达到长度上限被截断，未作为完整成果提交。".to_owned(),
                    "content_filter" => {
                        "模型输出被内容安全策略拦截，未作为完整成果提交。".to_owned()
                    }
                    _ => "模型流式响应未正常结束，未作为完整成果提交。".to_owned(),
                };
                return Err(msg);
            }
        }
        Ok(())
    }

    fn process_line(&mut self, line: &str) -> Result<bool, String> {
        if line.is_empty() {
            return self.dispatch_event();
        }
        if line.starts_with(':') {
            return Ok(false);
        }
        let Some(payload) = line.strip_prefix("data:") else {
            return Ok(false);
        };
        let data = payload.strip_prefix(' ').unwrap_or(payload);
        if data.trim() == "[DONE]" {
            let added = self.dispatch_event()?;
            self.finished = true;
            return Ok(added);
        }
        self.event_bytes = self.event_bytes.saturating_add(data.len() + 1);
        if self.event_bytes > MAX_SSE_LINE_BYTES || self.event_data.len() >= 4096 {
            return Err("流式响应单个事件超出上限。".into());
        }
        self.event_data.push(data.to_owned());
        Ok(false)
    }

    fn dispatch_event(&mut self) -> Result<bool, String> {
        if self.event_data.is_empty() {
            return Ok(false);
        }
        let data = self.event_data.join("\n");
        self.event_data.clear();
        self.event_bytes = 0;
        if data.trim().is_empty() {
            return Ok(false);
        }
        if data.trim() == "[DONE]" {
            self.finished = true;
            return Ok(false);
        }
        let Ok(v) = serde_json::from_str::<serde_json::Value>(&data) else {
            // Ignore non-JSON keepalive data frames rather than failing a whole stream.
            return Ok(false);
        };
        if v.get("error").is_some_and(|e| !e.is_null()) {
            // Providers can echo the whole request, including approved source
            // text. Raw error details must never become durable task errors.
            return Err("模型接口报告错误，请检查模型配置或稍后重试。".into());
        }
        if let Some(u) = v.get("usage") {
            if let Some(t) = u.get("prompt_tokens").and_then(|x| x.as_u64()) {
                self.prompt_tokens = t;
                self.reported_input = true;
            }
            if let Some(t) = u.get("completion_tokens").and_then(|x| x.as_u64()) {
                self.completion_tokens = t;
                self.reported_output = true;
            }
        }
        let mut added = false;
        if let Some(choices) = v.get("choices").and_then(|c| c.as_array()) {
            if let Some(first) = choices.first() {
                if let Some(reason) = first.get("finish_reason").and_then(|r| r.as_str()) {
                    if !reason.is_empty() {
                        self.finish_reason = Some(reason.to_owned());
                    }
                }
                if let Some(delta) = first
                    .get("delta")
                    .and_then(|d| d.get("content"))
                    .and_then(|c| c.as_str())
                {
                    if !delta.is_empty() {
                        if self.text.len().saturating_add(delta.len()) > MAX_TEXT {
                            return Err("模型输出超出长度上限。".into());
                        }
                        self.text.push_str(delta);
                        added = true;
                    }
                }
            }
        }
        Ok(added)
    }
}

async fn send_openai_stream(
    cfg: &super::provider::ModelProviderConfig,
    req_body: &serde_json::Value,
) -> Result<reqwest::Response, String> {
    let url = reqwest::Url::parse(&cfg.chat_url()).map_err(|_| model_hint::CONNECT.to_string())?;
    let mut builder = reqwest::Client::builder();
    // A local model request must stay on this device even when a system
    // proxy is configured and the local listener has stopped.
    if url.host_str().is_some_and(|host| {
        host == "localhost"
            || host
                .trim_matches(['[', ']'])
                .parse::<std::net::IpAddr>()
                .is_ok_and(|ip| ip.is_loopback())
    }) {
        builder = builder.no_proxy();
    }
    let client = builder
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(20))
        .timeout(Duration::from_secs(cfg.timeout_secs.clamp(5, 900)))
        .build()
        .map_err(|_| "无法初始化模型 HTTP 客户端。".to_owned())?;
    let mut req = client.post(url).json(req_body);
    if !cfg.api_key.trim().is_empty() {
        req = req.bearer_auth(cfg.api_key.trim());
    }
    let resp = req.send().await.map_err(|e| {
        if e.is_timeout() {
            model_hint::TIMEOUT.to_string()
        } else {
            model_hint::CONNECT.to_string()
        }
    })?;
    Ok(resp)
}

fn model_http_error(status: u16) -> String {
    let hint = match status {
        300..=399 => return model_hint::REDIRECT.into(),
        401 => return model_hint::UNAUTHORIZED.into(),
        403 => return model_hint::FORBIDDEN.into(),
        404 => return model_hint::NOT_FOUND.into(),
        429 => return model_hint::RATE_LIMIT.into(),
        500..=599 => "模型服务暂时不可用，请稍后重试。",
        _ => "请检查模型设置及请求限制后重试。",
    };
    format!("模型接口返回 HTTP {status}。{hint}")
}

async fn rejects_usage_options(resp: &mut reqwest::Response) -> bool {
    const LIMIT: usize = 8192;
    let mut prefix = Vec::new();
    while let Ok(Some(chunk)) = resp.chunk().await {
        prefix.extend_from_slice(&chunk[..chunk.len().min(LIMIT - prefix.len())]);
        if prefix.len() == LIMIT {
            break;
        }
    }
    String::from_utf8_lossy(&prefix).contains("stream_options")
}

pub async fn infer_openai(
    cfg: &super::provider::ModelProviderConfig,
    call: Call,
    partial: impl FnMut(&str),
) -> Result<Completion, String> {
    infer_openai_measured(cfg, call, partial, |_| {})
        .await
        .map(|(reply, _)| reply)
}

/// Completion plus the provider's input and output token counts, when reported.
pub(super) type MeasuredCompletion = Result<(Completion, Option<(u64, u64)>), String>;

pub(super) async fn infer_openai_measured(
    cfg: &super::provider::ModelProviderConfig,
    call: Call,
    mut partial: impl FnMut(&str),
    on_limit: impl FnOnce(String),
) -> MeasuredCompletion {
    use serde_json::json;
    let max_out = cfg
        .tuning
        .map_or(cfg.max_tokens, |p| p.max_output)
        .clamp(16, call.mode.limit());
    let temperature = cfg
        .tuning
        .map_or(cfg.temperature, |p| p.temperature_tenths as f32 / 10.0);
    let messages = openai_messages(&call);
    let input_chars: usize = messages
        .iter()
        .filter_map(|m| m.get("content").and_then(|c| c.as_str()))
        .map(|s| s.chars().count())
        .sum();
    if cfg
        .tuning
        .is_some_and(|p| input_chars > p.max_input as usize)
    {
        return Err(AgentTuning::INPUT_LIMIT.into());
    }
    let input_est = (input_chars / 3).max(1) as u32;
    let mut req_body = json!({
        "model": cfg.model.trim(),
        "messages": messages,
        "temperature": temperature,
        "max_tokens": max_out,
        "stream": true,
        "stream_options": {"include_usage": true},
    });
    if matches!(call.mode, Mode::Select(_) | Mode::Surface) {
        req_body["response_format"] = json!({"type": "json_object"});
    }

    let mut resp = send_openai_stream(cfg, &req_body).await?;
    if resp.status().as_u16() == 400 && rejects_usage_options(&mut resp).await {
        // Older compatible servers may reject usage reporting. The one retry
        // uses the identical destination, prompt, and credential.
        if let Some(obj) = req_body.as_object_mut() {
            obj.remove("stream_options");
        }
        resp = send_openai_stream(cfg, &req_body).await?;
    }
    if !resp.status().is_success() {
        if resp.status().as_u16() == 429 {
            let retry = resp
                .headers()
                .get(reqwest::header::RETRY_AFTER)
                .and_then(|h| h.to_str().ok());
            on_limit(cfg.rate_limit_detail(retry));
        }
        return Err(model_http_error(resp.status().as_u16()));
    }

    let mut acc = SseAccumulator::default();
    while !acc.finished {
        let Some(chunk) = resp
            .chunk()
            .await
            .map_err(|_| model_hint::INTERRUPTED.to_string())?
        else {
            break;
        };
        if acc.feed(&chunk)? {
            partial(&acc.text);
        }
    }
    if let Err(error) = acc.finish() {
        if cfg.tuning.is_some() && acc.finish_reason.as_deref() == Some("length") {
            return Err(AgentTuning::OUTPUT_LIMIT.into());
        }
        return Err(error);
    }
    let content = acc.text.trim().to_owned();
    if content.is_empty() {
        return Err("模型流式接口未返回正文。".into());
    }
    if content.len() > MAX_TEXT {
        return Err("模型输出超出长度上限。".into());
    }
    if cfg.tuning.is_some() && acc.completion_tokens > u64::from(max_out) {
        return Err(AgentTuning::OUTPUT_LIMIT.into());
    }
    let input_tokens = if acc.prompt_tokens > 0 {
        acc.prompt_tokens.min(u64::from(MAX_INPUT)) as u32
    } else {
        input_est.min(MAX_INPUT)
    }
    .max(1);
    let output_est = (content.chars().count() / 2).max(1) as u32;
    let output_tokens = (if acc.completion_tokens > 0 {
        acc.completion_tokens.min(u64::from(call.mode.limit())) as u32
    } else {
        output_est
    })
    .clamp(1, call.mode.limit());
    let measured = (acc.reported_input && acc.reported_output)
        .then_some((acc.prompt_tokens, acc.completion_tokens));
    Ok((
        Completion {
            text: content,
            input_tokens,
            output_tokens,
            turns: vec![],
        },
        measured,
    ))
}

#[cfg(feature = "inference")]
pub fn worker(path: &Path) {
    use std::io::{Read, Write};
    // If the Host is killed abruptly, do not orphan an inference process.
    let parent = unsafe { libc::getppid() };
    if parent == 1 || unsafe { libc::getppid() } != parent {
        return;
    }
    #[cfg(target_os = "linux")]
    if unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) } != 0 {
        return;
    }
    let Ok((call, tuning)) =
        serde_json::from_reader::<_, (Call, Option<Generation>)>(std::io::stdin().take(256 * 1024))
    else {
        return;
    };
    if call.prompt.is_empty()
        || call.prompt.len() > 96 * 1024
        || tuning.is_some_and(|p| !p.local_valid())
    {
        return;
    }
    let mut pipe = std::io::stdout().lock();
    let mut send = |line: Line| -> Result<(), String> {
        let line = serde_json::to_string(&line).map_err(|_| BAD_REPLY)?;
        writeln!(pipe, "{line}")
            .and_then(|_| pipe.flush())
            .map_err(|_| BAD_REPLY.to_owned())
    };
    if let Err(error) = generate(path, &call, tuning, &mut send) {
        let _ = send(Line::Error(error));
    }
}

#[cfg(feature = "inference")]
fn generate(
    path: &Path,
    call: &Call,
    tuning: Option<Generation>,
    send: &mut impl FnMut(Line) -> Result<(), String>,
) -> Result<(), String> {
    use llama_cpp_2::{
        context::params::LlamaContextParams,
        llama_backend::LlamaBackend,
        llama_batch::LlamaBatch,
        model::{params::LlamaModelParams, LlamaModel},
        sampling::LlamaSampler,
    };
    #[cfg(target_os = "linux")]
    use std::os::fd::AsRawFd;
    const LOAD: &str = "模型未能加载，请检查可用内存或重新安装。";
    let input_limit = tuning.map_or(MAX_INPUT, |p| p.max_input);
    let limit = tuning.map_or(call.mode.limit(), |p| p.max_output.min(call.mode.limit()));
    let context = tuning.map_or(MAX_INPUT + MAX_OUTPUT, |_| {
        (input_limit + limit)
            .next_multiple_of(256)
            .clamp(1024, MAX_INPUT + MAX_OUTPUT)
    });
    const BATCH: usize = 512;
    // Hold this descriptor across loading. Replacing the original path after
    // verification cannot make llama.cpp load a different file.
    let file = super::model::verified_file(path)?;
    let mut backend = LlamaBackend::init().map_err(|_| LOAD)?;
    backend.void_logs();
    #[cfg(target_os = "linux")]
    let model_path = std::path::PathBuf::from(format!("/proc/self/fd/{}", file.as_raw_fd()));
    #[cfg(target_os = "macos")]
    let model_path = {
        // Hard-link the verified inode so replacing the original path cannot
        // redirect mmap, then unlink once llama.cpp has loaded it.
        let link = path.with_file_name(format!(".model-pinned-{}.gguf", std::process::id()));
        let _ = std::fs::remove_file(&link);
        std::fs::hard_link(path, &link).map_err(|_| LOAD)?;
        link
    };
    let loaded = LlamaModel::load_from_file(
        &backend,
        &model_path,
        &LlamaModelParams::default().with_n_gpu_layers(0),
    );
    #[cfg(target_os = "macos")]
    {
        let _ = std::fs::remove_file(&model_path);
    }
    drop(file);
    let model = loaded.map_err(|_| LOAD)?;
    let vocab = model.vocab();
    let tokens = call
        .fit(input_limit as usize, |prompt| {
            vocab.tokenize(prompt.as_bytes(), false, true)
        })
        .map_err(|error| match tuning {
            Some(_) => AgentTuning::INPUT_LIMIT.to_owned(),
            None => error,
        })?;
    let mut pos = tokens.len() as u32;
    // Leave room for the active client's renderer and the device's other
    // work. Small CPU quotas make llama.cpp's thread barriers expensive.
    let threads =
        std::thread::available_parallelism().map_or(1, |n| (n.get() / 2).clamp(1, 4)) as i32;
    let params = LlamaContextParams::default()
        .with_n_ctx(std::num::NonZeroU32::new(context))
        .with_n_batch(BATCH as u32)
        .with_n_threads(threads)
        .with_n_threads_batch(threads);
    let mut ctx = model.new_context(&backend, params).map_err(|_| LOAD)?;
    let mut batch = LlamaBatch::new(BATCH, 1);
    for (chunk, pieces) in tokens.chunks(BATCH).enumerate() {
        batch.clear();
        for (i, &token) in pieces.iter().enumerate() {
            let index = chunk * BATCH + i;
            batch
                .add(token, index as i32, &[0], index + 1 == tokens.len())
                .map_err(|_| BAD_REPLY)?;
        }
        ctx.decode(&mut batch).map_err(|_| LOAD)?;
    }
    // Only a bounded integer from the Harness enters the grammar. Neither
    // an agent's instructions nor any document can change this language.
    let mut sampler = match call.mode {
        Mode::Select(n @ 1..=MAX_PARTS) => {
            // Force one score per source segment. Asking a small model
            // for an unconstrained shortlist can omit entire source files.
            let fields = (1..=n)
                .map(|i| {
                    let comma = if i == 1 { "" } else { "," };
                    format!(r#""{comma}\"{i}\":" score"#)
                })
                .collect::<Vec<_>>()
                .join(" ");
            let grammar = format!("root ::= \"{{\" {fields} \"}}\"\nscore ::= [0-2]\n");
            let select = LlamaSampler::grammar(&model, &grammar, "root").map_err(|_| BAD_REPLY)?;
            LlamaSampler::chain_simple([select, LlamaSampler::greedy()])
        }
        Mode::Select(_) => return Err(BAD_REPLY.into()),
        Mode::Surface => {
            let grammar = include_str!("interaction.gbnf");
            let shape = LlamaSampler::grammar(&model, grammar, "root").map_err(|_| BAD_REPLY)?;
            LlamaSampler::chain_simple([shape, LlamaSampler::greedy()])
        }
        Mode::Text if tuning.is_some_and(|p| p.temperature_tenths > 0) => {
            let temp = tuning.unwrap().temperature_tenths as f32 / 10.0;
            LlamaSampler::chain_simple([
                LlamaSampler::top_k(40),
                LlamaSampler::top_p(0.9, 1),
                LlamaSampler::temp(temp),
                LlamaSampler::dist(u32::MAX),
            ])
        }
        _ => LlamaSampler::greedy(),
    };
    let mut bytes = Vec::new();
    for count in 0..=limit {
        let token = sampler.sample(&ctx, -1);
        if vocab.is_eog(token) {
            if !bytes.is_empty() {
                return Err(BAD_REPLY.into());
            }
            return send(Line::Done {
                input: tokens.len() as u32,
                output: count,
            });
        }
        if count == limit {
            break;
        }
        bytes.extend(vocab.token_to_piece(token, false, None));
        match std::str::from_utf8(&bytes) {
            Ok(piece) => {
                send(Line::Piece(piece.to_owned()))?;
                bytes.clear();
            }
            Err(e) if e.error_len().is_none() && bytes.len() < 32 => {}
            Err(_) => return Err(BAD_REPLY.into()),
        }
        batch.clear();
        batch
            .add(token, pos as i32, &[0], true)
            .map_err(|_| BAD_REPLY)?;
        pos += 1;
        ctx.decode(&mut batch).map_err(|_| BAD_REPLY)?;
    }
    if tuning.is_some() {
        return Err(AgentTuning::OUTPUT_LIMIT.into());
    }
    Err(format!(
        "达到本步 {limit} 个输出 token 上限，未保存不完整的结果。请缩短任务。"
    ))
}

#[cfg(test)]
mod provider_tests {
    use super::super::provider::ModelProviderConfig;
    use super::{
        chat, chatml_to_messages, infer_openai, openai_messages, SseAccumulator, MAX_SSE_LINE_BYTES,
    };
    use onagents_models::{Call, Mode};
    use serde_json::json;

    fn exchange(task: u32, user: &str, assistant: &str) -> serde_json::Value {
        json!({"task": task, "user": user, "assistant": assistant})
    }

    #[test]
    fn chatml_converts_to_clean_openai_roles() {
        let prompt = "<|im_start|>system\n你是助手<|im_end|>\n<|im_start|>user\n写口号\n/no_think<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n";
        let m = chatml_to_messages(prompt);
        assert_eq!(m.len(), 2);
        assert_eq!(m[0]["role"], "system");
        assert_eq!(m[0]["content"], "你是助手");
        assert_eq!(m[1]["role"], "user");
        assert_eq!(m[1]["content"], "写口号");
    }

    #[test]
    fn openai_messages_orders_system_history_and_current_prompt_without_duplicates() {
        let mut call = Call::new(Mode::Text, chat("系统规则", "当前问题", None));
        call.history
            .excerpts
            .push(serde_json::from_value(exchange(1, "旧问", "旧答")).unwrap());
        call.history.compacted = 1;
        call.history
            .recent
            .push(serde_json::from_value(exchange(2, "上一问", "上一答")).unwrap());
        call.history
            .recent
            .push(serde_json::from_value(exchange(3, "再上一问", "再上一答")).unwrap());

        let m = openai_messages(&call);
        let roles: Vec<&str> = m.iter().map(|x| x["role"].as_str().unwrap()).collect();
        assert_eq!(
            roles,
            [
                "system",
                "user",
                "assistant",
                "user",
                "assistant",
                "user",
                "assistant",
                "user"
            ]
        );
        assert_eq!(m[0]["content"], "系统规则");
        assert!(m[1]["content"].as_str().unwrap().contains("旧问"));
        assert_eq!(m[2]["content"], "旧答");
        assert_eq!(m[3]["content"], "上一问");
        assert_eq!(m[4]["content"], "上一答");
        assert_eq!(m[5]["content"], "再上一问");
        assert_eq!(m[6]["content"], "再上一答");
        assert_eq!(m[7]["content"], "当前问题");
        let current_count = m.iter().filter(|x| x["content"] == "当前问题").count();
        assert_eq!(current_count, 1);
    }

    #[test]
    fn sse_stream_reassembles_split_utf8_and_lines_and_ignores_reasoning() {
        let raw = concat!(
            ": keep-alive\r\n",
            "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"reasoning_content\":\"think\",\"content\":\"\"}}]}\r\n\r\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"你好\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"，世界！\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}],\"usage\":{\"prompt_tokens\":31,\"completion_tokens\":8}}\n\n",
            "data: [DONE]\n\n"
        ).as_bytes();
        // Feed one byte at a time to force splits mid-UTF8 and mid-line.
        let mut acc = SseAccumulator::default();
        for b in raw {
            acc.feed(&[*b]).unwrap();
        }
        acc.finish().unwrap();
        assert_eq!(acc.text, "你好，世界！");
        assert_eq!(acc.prompt_tokens, 31);
        assert_eq!(acc.completion_tokens, 8);
        assert!(acc.finished);
    }

    #[test]
    fn sse_tail_without_trailing_newline_is_parsed_on_finish() {
        let mut acc = SseAccumulator::default();
        acc.feed(b"data: {\"choices\":[{\"delta\":{\"content\":\"OK\"}}]}")
            .unwrap();
        assert_eq!(acc.text, "");
        acc.finish().unwrap();
        assert_eq!(acc.text, "OK");
    }

    #[test]
    fn sse_finish_reason_stop_is_ok_and_length_or_filter_is_err() {
        let stop = concat!(
            "data: {\"choices\":[{\"delta\":{\"content\":\"完整\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"答案\"},\"finish_reason\":\"stop\"}]}\n\n",
            "data: [DONE]\n\n"
        );
        let mut acc = SseAccumulator::default();
        acc.feed(stop.as_bytes()).unwrap();
        acc.finish().unwrap();
        assert_eq!(acc.text, "完整答案");

        for reason in ["length", "content_filter"] {
            let raw = format!(
                "data: {{\"choices\":[{{\"delta\":{{\"content\":\"半截内容\"}},\"finish_reason\":\"{reason}\"}}]}}\n\ndata: [DONE]\n\n"
            );
            let mut acc = SseAccumulator::default();
            acc.feed(raw.as_bytes()).unwrap();
            let err = acc.finish().unwrap_err();
            assert!(!err.is_empty());
            assert!(err.contains("未作为完整成果提交"), "{err}");
            if reason == "length" {
                assert!(err.contains("长度上限") && err.contains("截断"), "{err}");
            }
        }
    }

    #[test]
    fn sse_multiline_data_events_split_across_utf8_chunks_and_trailing_block() {
        let raw = concat!(
            ": comment before event\r\n",
            "data:\r\n",
            "\r\n",
            "data: {\r\n",
            ": comment inside event\r\n",
            "data:   \"choices\": [{\"delta\": {\"content\": \"你好\"}}]}\r\n",
            "\r\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"，\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"世界\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}"
        );
        let mut acc = SseAccumulator::default();
        for b in raw.as_bytes() {
            acc.feed(std::slice::from_ref(b)).unwrap();
        }
        assert_eq!(acc.text, "你好，世界");
        acc.finish().unwrap();
        assert_eq!(acc.text, "你好，世界");
        assert_eq!(acc.finish_reason.as_deref(), Some("stop"));

        let no_blank_before_done = concat!(
            "data: {\"choices\":[{\"delta\":{\"content\":\"尾块\"}}]}\n",
            "data: [DONE]\n\n"
        );
        let mut acc = SseAccumulator::default();
        acc.feed(no_blank_before_done.as_bytes()).unwrap();
        acc.finish().unwrap();
        assert_eq!(acc.text, "尾块");
    }

    #[test]
    fn sse_line_buffer_cap_errors_and_sticks() {
        let mut acc = SseAccumulator::default();
        let over = vec![b'a'; MAX_SSE_LINE_BYTES + 1];
        let err = acc.feed(&over).unwrap_err();
        assert!(err.contains("1 MiB"));
        let err2 = acc
            .feed(b"data: {\"choices\":[{\"delta\":{\"content\":\"x\"}}]}\n\n")
            .unwrap_err();
        assert_eq!(err2, err);
        assert!(acc.finish().is_err());
        assert!(acc.text.is_empty());
    }

    #[test]
    fn sse_error_never_echoes_credentials_or_approved_content() {
        let key = "sk-secret-key-987654";
        let mut acc = SseAccumulator::default();
        let raw = format!("data: {{\"error\":{{\"message\":\"鉴权失败：{key} 无效\"}}}}\n\n");
        let err = acc.feed(raw.as_bytes()).unwrap_err();
        assert!(!err.contains("鉴权失败"), "{err}");
        assert!(err.contains("模型接口报告错误"), "{err}");
        assert!(!err.contains(key), "{err}");
        assert!(acc.feed(b"data: {}\n\n").is_err());
    }

    async fn read_http_request(stream: &mut tokio::net::TcpStream) -> Vec<u8> {
        use tokio::io::AsyncReadExt;
        let mut buf = Vec::new();
        let mut tmp = [0u8; 4096];
        loop {
            let n = stream.read(&mut tmp).await.unwrap();
            assert!(n > 0, "client closed before sending full request");
            buf.extend_from_slice(&tmp[..n]);
            if let Some(header_end) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                let headers = String::from_utf8_lossy(&buf[..header_end]);
                let content_len = headers
                    .lines()
                    .filter_map(|l| l.split_once(':'))
                    .find(|(k, _)| k.eq_ignore_ascii_case("content-length"))
                    .and_then(|(_, v)| v.trim().parse::<usize>().ok())
                    .unwrap_or(0);
                if buf.len() >= header_end + 4 + content_len {
                    return buf[header_end + 4..header_end + 4 + content_len].to_vec();
                }
            }
        }
    }

    async fn write_http_response(stream: &mut tokio::net::TcpStream, status: u16, body: &str) {
        use tokio::io::AsyncWriteExt;
        let reason = if status == 200 { "OK" } else { "Bad Request" };
        let resp = format!(
            "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        stream.write_all(resp.as_bytes()).await.unwrap();
        stream.shutdown().await.unwrap();
    }

    #[test]
    fn sse_limits_cover_payload_split_across_lines_and_events() {
        let mut acc = SseAccumulator::default();
        let data = "data: ".to_owned() + &"x".repeat(MAX_SSE_LINE_BYTES / 2) + "\n";
        acc.feed(data.as_bytes()).unwrap();
        assert!(acc.feed(data.as_bytes()).is_err());
        let mut acc = SseAccumulator::default();
        let payload = json!({"choices":[{"delta":{"content": "z".repeat(super::MAX_TEXT)}}]});
        acc.feed(format!("data: {payload}\n\n").as_bytes()).unwrap();
        assert!(acc
            .feed(b"data: {\"choices\":[{\"delta\":{\"content\":\"x\"}}]}\n\n")
            .is_err());
        assert_eq!(acc.text.len(), super::MAX_TEXT);
    }

    #[tokio::test]
    async fn model_never_forwards_a_prompt_on_redirect_or_echoes_failure_payloads() {
        use tokio::{io::AsyncWriteExt, net::TcpListener};
        let other = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let other_addr = other.local_addr().unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let cfg = ModelProviderConfig {
            base_url: format!("http://{}/private-endpoint", listener.local_addr().unwrap()),
            api_key: "test-token".into(),
            timeout_secs: 5,
            ..Default::default()
        };
        let server = tokio::spawn(async move {
            let (mut first, _) = listener.accept().await.unwrap();
            let _ = read_http_request(&mut first).await;
            let msg = format!("HTTP/1.1 307 Temporary Redirect\r\nLocation: http://{other_addr}/other\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            first.write_all(msg.as_bytes()).await.unwrap();
            first.shutdown().await.unwrap();
            for status in [429, 401, 400] {
                let (mut s, _) = listener.accept().await.unwrap();
                let _ = read_http_request(&mut s).await;
                write_http_response(&mut s, status, "private-content test-token").await;
            }
        });
        for reason in ["重定向", "限流", "鉴权", "400", "连接"] {
            let call = Call::new(Mode::Text, chat("system", "private-content", None));
            let result = infer_openai(&cfg, call, |_| {}).await;
            let err = result.expect_err("failed request");
            assert!(err.contains(reason), "{err}");
            assert!(!err.contains("private-") && !err.contains(&cfg.api_key));
        }
        server.await.unwrap();
        assert!(
            tokio::time::timeout(std::time::Duration::from_millis(100), other.accept())
                .await
                .is_err()
        );
    }

    #[tokio::test]
    async fn inference_preferences_limit_input_before_dispatch_and_check_provider_usage() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let cfg = ModelProviderConfig {
            base_url: format!("http://{}/v1", listener.local_addr().unwrap()),
            api_key: "test".into(),
            model: "fixture-model".into(),
            tuning: Some(super::Generation {
                temperature_tenths: 13,
                max_input: 512,
                max_output: 128,
            }),
            ..Default::default()
        };
        // Include the entire prompt, even when the newest user input is short.
        let make_call = || Call::new(Mode::Text, chat("说明", "本次问题", None));
        let mut too_long = make_call();
        too_long
            .history
            .recent
            .push(serde_json::from_value(exchange(1, "历史", &"字".repeat(512))).unwrap());
        let failure = infer_openai(&cfg, too_long, |_| {}).await.err().unwrap();
        assert_eq!(failure, super::AgentTuning::INPUT_LIMIT);
        let server = tokio::spawn(async move {
            for count in [8, 129] {
                let (mut connection, _) = listener.accept().await.unwrap();
                let body = read_http_request(&mut connection).await;
                let request: serde_json::Value = serde_json::from_slice(&body).unwrap();
                assert_eq!(request["model"], "fixture-model");
                assert_eq!(request["max_tokens"], 128);
                assert!((request["temperature"].as_f64().unwrap() - 1.3).abs() < 0.0001);
                let finished = json!({
                    "choices": [{"delta": {"content": "回答"}, "finish_reason": "stop"}],
                    "usage": {"prompt_tokens": 15, "completion_tokens": count}
                });
                write_http_response(
                    &mut connection,
                    200,
                    &format!("data: {finished}\n\ndata: [DONE]\n\n"),
                )
                .await;
            }
        });
        let answer = infer_openai(&cfg, make_call(), |_| {}).await.unwrap();
        assert_eq!(answer.text, "回答");
        assert_eq!(answer.output_tokens, 8);
        let failure = infer_openai(&cfg, make_call(), |_| {}).await.err().unwrap();
        assert!(failure.contains("输出上限"));
        server.await.unwrap();
    }

    #[tokio::test]
    async fn only_structured_task_steps_require_json() {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let cfg = ModelProviderConfig {
            base_url: format!("http://{}/v1", listener.local_addr().unwrap()),
            api_key: "test".into(),
            ..Default::default()
        };
        for (mode, json) in [
            (Mode::Select(1), true),
            (Mode::Surface, true),
            (Mode::Question, false),
            (Mode::Answer, false),
            (Mode::Text, false),
        ] {
            let server = async {
                let (mut stream, _) = listener.accept().await.unwrap();
                let body = read_http_request(&mut stream).await;
                let req: serde_json::Value = serde_json::from_slice(&body).unwrap();
                assert_eq!(req.get("response_format").is_some(), json, "{mode:?}");
                write_http_response(&mut stream, 401, "{}").await;
            };
            let call = Call::new(mode, chat("system", "question", None));
            let (_, result) = tokio::time::timeout(std::time::Duration::from_secs(5), async {
                tokio::join!(server, infer_openai(&cfg, call, |_| {}))
            })
            .await
            .expect("mock provider did not receive the local request");
            assert!(result.is_err());
        }
    }

    #[tokio::test]
    async fn infer_openai_sends_history_stream_options_and_retries_400_without_it() {
        use tokio::net::TcpListener;
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let (mut first, _) = listener.accept().await.unwrap();
            let body1 = read_http_request(&mut first).await;
            let v1: serde_json::Value = serde_json::from_slice(&body1).unwrap();
            assert_eq!(v1["stream"], true);
            assert!(v1.get("stream_options").is_some());
            assert_eq!(v1["messages"][0]["role"], "system");
            assert_eq!(v1["messages"][1]["content"], "历史问题");
            assert_eq!(v1["messages"][2]["role"], "assistant");
            assert_eq!(v1["messages"][2]["content"], "历史回答");
            assert_eq!(v1["messages"][3]["content"], "本次问题");
            write_http_response(
                &mut first,
                400,
                r#"{"error":{"message":"stream_options is not supported"}}"#,
            )
            .await;

            let (mut second, _) = listener.accept().await.unwrap();
            let body2 = read_http_request(&mut second).await;
            let v2: serde_json::Value = serde_json::from_slice(&body2).unwrap();
            assert_eq!(v2["stream"], true);
            assert!(v2.get("stream_options").is_none());
            assert_eq!(v2["messages"], v1["messages"]);
            let sse = concat!(
                "data: {\"choices\":[{\"delta\":{\"content\":\"重试成功\"}}]}\n\n",
                "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}],\"usage\":{\"prompt_tokens\":12,\"completion_tokens\":4}}\n\n",
                "data: [DONE]\n\n"
            );
            write_http_response(&mut second, 200, sse).await;
        });

        let cfg = ModelProviderConfig {
            base_url: format!("http://{addr}/v1"),
            api_key: "sk-loopback-test-key".into(),
            model: "test-model".into(),
            ..Default::default()
        };
        let mut call = Call::new(Mode::Text, chat("系统提示", "本次问题", None));
        call.history
            .recent
            .push(serde_json::from_value(exchange(1, "历史问题", "历史回答")).unwrap());
        let result = infer_openai(&cfg, call, |_| {}).await.unwrap();
        server.await.unwrap();
        assert_eq!(result.text, "重试成功");
        assert_eq!(result.input_tokens, 12);
        assert_eq!(result.output_tokens, 4);
    }

    #[tokio::test]
    async fn group_memo_written_by_agent_a_reaches_agent_b_http_prompt_cleanly() {
        use onagents_core::wire::{
            ChatAgent, ConversationAction, ConversationCommand, GroupMemoWorkEdit, Member,
        };
        use onagents_runtime::{ChatHistory, Environment, Harness};
        use onagents_storage::{ConversationStore, GroupDirectory, Sqlite};

        let tmp = tempfile::tempdir().unwrap();
        let repo = Sqlite::open(&tmp.path().join("workspace.sqlite3")).unwrap();
        let mut harness = Harness::new(repo, onagents_tools::NoFiles);
        let mut store = ConversationStore::open(&tmp.path().join("conversations.sqlite3")).unwrap();
        let mut idx = 0u32;
        let mut apply = |store: &mut ConversationStore, op: ConversationCommand| {
            idx += 1;
            store
                .apply_with_directory(
                    &op,
                    &format!("cmd-{idx}"),
                    &[idx as u8; 32],
                    true,
                    &GroupDirectory {
                        local: "dev-A".into(),
                        ..Default::default()
                    },
                )
                .unwrap()
        };
        for (id, name) in [("a1", "甲成员"), ("b1", "乙成员")] {
            apply(
                &mut store,
                ConversationCommand {
                    action: ConversationAction::SaveAgent as i32,
                    owner: "acct".into(),
                    thread: format!("agent/{id}"),
                    agent: Some(ChatAgent {
                        id: id.into(),
                        role: "协作者".into(),
                        style: "auto".into(),
                        member: Some(Member {
                            name: name.into(),
                            instructions: "先核对事实".into(),
                            avatar: 1,
                        }),
                        ..Default::default()
                    }),
                    ..Default::default()
                },
            );
        }
        let dir = GroupDirectory {
            local: "dev-A".into(),
            ..Default::default()
        };
        idx += 1;
        store
            .apply_with_directory(
                &ConversationCommand {
                    action: ConversationAction::SaveGroup as i32,
                    owner: "acct".into(),
                    thread: "group/m1".into(),
                    group: Some(onagents_core::wire::ChatGroup {
                        id: "m1".into(),
                        name: "备忘录测试群".into(),
                        lead: "a1".into(),
                        agent_ids: vec!["a1".into(), "b1".into()],
                        ..Default::default()
                    }),
                    ..Default::default()
                },
                &format!("cmd-{idx}"),
                &[idx as u8; 32],
                true,
                &dir,
            )
            .unwrap();
        let job_a = {
            idx += 1;
            store
                .apply_with_directory(
                    &ConversationCommand {
                        action: ConversationAction::SendChat as i32,
                        owner: "acct".into(),
                        thread: "group/m1".into(),
                        target: "a1".into(),
                        text: "请记录你的工作计划".into(),
                        ..Default::default()
                    },
                    &format!("cmd-{idx}"),
                    &[idx as u8; 32],
                    true,
                    &dir,
                )
                .unwrap()
                .unwrap()
        };
        store
            .finish(
                &job_a,
                Ok("收到，我计划先收集三条事实。\nOA_MEMO {\"op\":\"work_open\",\"title\":\"收集事实\",\"plan\":\"先收集三条可核对的事实再总结\"}\n".into()),
            )
            .unwrap();
        idx += 1;
        let job_b = store
            .apply_with_directory(
                &ConversationCommand {
                    action: ConversationAction::SendChat as i32,
                    owner: "acct".into(),
                    thread: "group/m1".into(),
                    target: "b1".into(),
                    text: "请告诉我甲计划做什么".into(),
                    ..Default::default()
                },
                &format!("cmd-{idx}"),
                &[idx as u8; 32],
                true,
                &dir,
            )
            .unwrap()
            .unwrap();
        assert!(job_b.memo.contains("收集事实") && job_b.memo.contains("先收集三条可核对的事实"));

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let (mut connection, _) = listener.accept().await.unwrap();
            let body = read_http_request(&mut connection).await;
            write_http_response(
                &mut connection,
                200,
                "data: {\"choices\":[{\"delta\":{\"content\":\"甲正在收集事实\"},\"finish_reason\":\"stop\"}],\"usage\":{\"prompt_tokens\":20,\"completion_tokens\":6}}\n\ndata: [DONE]\n\n",
            )
            .await;
            body
        });
        let agent_b = onagents_core::wire::ChatAgent {
            id: job_b.agent.id.clone(),
            role: job_b.agent.role.clone(),
            member: job_b.agent.member.clone(),
            style: job_b.agent.style.clone(),
            ..job_b.agent.clone()
        };
        let inv = harness
            .begin_chat(
                "memo-http-check",
                &agent_b,
                ChatHistory::Group(&job_b.history, &job_b.memo),
                &job_b.text,
                Environment::embedded(Ok(())),
            )
            .unwrap();
        let cfg = ModelProviderConfig {
            base_url: format!("http://{addr}/v1"),
            api_key: "test".into(),
            model: "fixture".into(),
            timeout_secs: 5,
            ..Default::default()
        };
        let answer = infer_openai(&cfg, inv.call, |_| {}).await.unwrap();
        assert_eq!(answer.text, "甲正在收集事实");
        let raw_body = server.await.unwrap();
        let req: serde_json::Value = serde_json::from_slice(&raw_body).unwrap();
        let messages = req["messages"].as_array().unwrap();
        let sys = messages[0]["content"].as_str().unwrap();
        assert_eq!(messages[0]["role"], "system");
        let user = messages[1..]
            .iter()
            .map(|m| m["content"].as_str().unwrap())
            .collect::<Vec<_>>()
            .join("\n");
        assert!(sys.contains("OA_MEMO") && sys.contains("work_open"));
        assert!(user.contains("先收集三条可核对的事实"));
        assert!(
            !user.contains("OA_MEMO {"),
            "user transcript must not leak raw OA_MEMO protocol lines: {user}"
        );
        let _ = GroupMemoWorkEdit::default();
    }
}
