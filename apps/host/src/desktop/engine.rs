//! A single local inference, isolated from the scheduler and any other task.
//! A dropped future closes the pipe and kills its child, including on timeout.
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
    let result = infer(path, Call::new(Mode::Text, prompt), |_| {}).await?;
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

pub async fn infer(
    path: &Path,
    call: Call,
    mut partial: impl FnMut(&str),
) -> Result<Completion, String> {
    let io_error = |_| "本地推理进程不可用，请检查内存与安装包。".to_owned();
    let mut child = tokio::process::Command::new(std::env::current_exe().map_err(io_error)?)
        .arg("--inference-worker")
        .arg(path)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .map_err(io_error)?;
    let mut input = child.stdin.take().unwrap();
    let bytes = serde_json::to_vec(&call).map_err(|_| BAD_REPLY)?;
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

/// Incremental OpenAI SSE parser. Operates on raw bytes so multi-byte UTF-8
/// characters split across network chunks are never corrupted, and only parses
/// complete newline-terminated lines. Ignores reasoning_content and SSE comments.
#[derive(Default)]
pub struct SseAccumulator {
    buf: Vec<u8>,
    pub text: String,
    pub prompt_tokens: u64,
    pub completion_tokens: u64,
    pub finished: bool,
}

impl SseAccumulator {
    pub fn feed(&mut self, bytes: &[u8]) -> Result<bool, String> {
        self.buf.extend_from_slice(bytes);
        let mut added = false;
        while let Some(pos) = self.buf.iter().position(|b| *b == b'\n') {
            let line_bytes: Vec<u8> = self.buf.drain(..=pos).collect();
            let line = String::from_utf8_lossy(&line_bytes);
            if self.process_line(line.trim())? {
                added = true;
            }
            if self.finished {
                break;
            }
        }
        Ok(added)
    }

    pub fn finish(&mut self) -> Result<(), String> {
        if !self.finished && !self.buf.is_empty() {
            let tail = String::from_utf8_lossy(&self.buf).trim().to_owned();
            self.buf.clear();
            self.process_line(&tail)?;
        }
        Ok(())
    }

    fn process_line(&mut self, line: &str) -> Result<bool, String> {
        if line.is_empty() || line.starts_with(':') {
            return Ok(false);
        }
        let Some(payload) = line.strip_prefix("data:") else {
            return Ok(false);
        };
        let data = payload.trim_start();
        if data == "[DONE]" {
            self.finished = true;
            return Ok(false);
        }
        let Ok(v) = serde_json::from_str::<serde_json::Value>(data) else {
            // Ignore non-JSON keepalive data frames rather than failing a whole stream.
            return Ok(false);
        };
        if let Some(err) = v.get("error") {
            let msg = err
                .get("message")
                .and_then(|m| m.as_str())
                .unwrap_or("模型流式接口返回错误");
            return Err(format!("流式模型错误：{msg}"));
        }
        if let Some(u) = v.get("usage") {
            if let Some(t) = u.get("prompt_tokens").and_then(|x| x.as_u64()) {
                self.prompt_tokens = t;
            }
            if let Some(t) = u.get("completion_tokens").and_then(|x| x.as_u64()) {
                self.completion_tokens = t;
            }
        }
        let mut added = false;
        if let Some(choices) = v.get("choices").and_then(|c| c.as_array()) {
            if let Some(first) = choices.first() {
                if let Some(delta) = first
                    .get("delta")
                    .and_then(|d| d.get("content"))
                    .and_then(|c| c.as_str())
                {
                    if !delta.is_empty() {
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
    let client = reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(20))
        .timeout(Duration::from_secs(cfg.timeout_secs.clamp(5, 900)))
        .build()
        .map_err(|_| "无法初始化模型 HTTP 客户端。".to_owned())?;
    let mut req = client.post(cfg.chat_url()).json(req_body);
    if !cfg.api_key.trim().is_empty() {
        req = req.bearer_auth(cfg.api_key.trim());
    }
    let resp = req
        .send()
        .await
        .map_err(|e| format!("模型流式接口请求失败（{e}）：请检查 Base URL、网络与超时设置。"))?;
    Ok(resp)
}

pub async fn infer_openai(
    cfg: &super::provider::ModelProviderConfig,
    call: Call,
    mut partial: impl FnMut(&str),
) -> Result<Completion, String> {
    use serde_json::json;
    let max_out = cfg.max_tokens.clamp(16, call.mode.limit());
    let messages = chatml_to_messages(&call.prompt);
    let input_est = (call.prompt.chars().count() / 3).max(1) as u32;
    let mut req_body = json!({
        "model": cfg.model.trim(),
        "messages": messages,
        "temperature": cfg.temperature,
        "max_tokens": max_out,
        "stream": true,
        "stream_options": {"include_usage": true},
    });
    if !matches!(call.mode, Mode::Text) {
        req_body["response_format"] = json!({"type": "json_object"});
    }

    let mut resp = send_openai_stream(cfg, &req_body).await?;
    if resp.status().as_u16() == 400 {
        let txt = resp.text().await.unwrap_or_default();
        if txt.contains("stream_options") {
            // Older OpenAI-compatible servers may reject stream_options; retry without it.
            let mut fallback = req_body.clone();
            if let Some(obj) = fallback.as_object_mut() {
                obj.remove("stream_options");
            }
            resp = send_openai_stream(cfg, &fallback).await?;
        } else {
            let snippet: String = txt.chars().take(300).collect();
            let snippet = if cfg.api_key.trim().is_empty() {
                snippet
            } else {
                snippet.replace(cfg.api_key.trim(), "***")
            };
            return Err(format!("模型流式接口返回 HTTP 400：{snippet}"));
        }
    }
    if !resp.status().is_success() {
        let status = resp.status();
        let text = resp.text().await.unwrap_or_default();
        let snippet: String = text.chars().take(300).collect();
        let snippet = if cfg.api_key.trim().is_empty() {
            snippet
        } else {
            snippet.replace(cfg.api_key.trim(), "***")
        };
        return Err(format!(
            "模型流式接口返回 HTTP {}：{}",
            status.as_u16(),
            snippet
        ));
    }

    let mut acc = SseAccumulator::default();
    while !acc.finished {
        let Some(chunk) = resp
            .chunk()
            .await
            .map_err(|e| format!("流式响应读取中断：{e}"))?
        else {
            break;
        };
        if acc.feed(&chunk)? {
            partial(&acc.text);
        }
    }
    acc.finish()?;
    let content = acc.text.trim().to_owned();
    if content.is_empty() {
        return Err("模型流式接口未返回正文。".into());
    }
    if content.len() > MAX_TEXT {
        return Err("模型输出超出长度上限。".into());
    }
    let input_tokens = if acc.prompt_tokens > 0 {
        (acc.prompt_tokens as u32).min(MAX_INPUT)
    } else {
        input_est.min(MAX_INPUT)
    }
    .max(1);
    let output_est = (content.chars().count() / 2).max(1) as u32;
    let output_tokens = (if acc.completion_tokens > 0 {
        acc.completion_tokens as u32
    } else {
        output_est
    })
    .clamp(1, call.mode.limit());
    Ok(Completion {
        text: content,
        input_tokens,
        output_tokens,
        turns: vec![],
    })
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
    let Ok(call) = serde_json::from_reader::<_, Call>(std::io::stdin().take(256 * 1024)) else {
        return;
    };
    if call.prompt.is_empty() || call.prompt.len() > 96 * 1024 {
        return;
    }
    let mut pipe = std::io::stdout().lock();
    let mut send = |line: Line| -> Result<(), String> {
        let line = serde_json::to_string(&line).map_err(|_| BAD_REPLY)?;
        writeln!(pipe, "{line}")
            .and_then(|_| pipe.flush())
            .map_err(|_| BAD_REPLY.to_owned())
    };
    if let Err(error) = generate(path, &call, &mut send) {
        let _ = send(Line::Error(error));
    }
}

#[cfg(feature = "inference")]
fn generate(
    path: &Path,
    call: &Call,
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
    const CONTEXT: u32 = MAX_INPUT + MAX_OUTPUT;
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
    let tokens = call.fit(MAX_INPUT as usize, |prompt| {
        vocab.tokenize(prompt.as_bytes(), false, true)
    })?;
    let mut pos = tokens.len() as u32;
    // Leave room for the active client's renderer and the device's other
    // work. Small CPU quotas make llama.cpp's thread barriers expensive.
    let threads =
        std::thread::available_parallelism().map_or(1, |n| (n.get() / 2).clamp(1, 4)) as i32;
    let params = LlamaContextParams::default()
        .with_n_ctx(std::num::NonZeroU32::new(CONTEXT))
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
        _ => LlamaSampler::greedy(),
    };
    let mut bytes = Vec::new();
    let limit = call.mode.limit();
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
    Err(format!(
        "达到本步 {limit} 个输出 token 上限，未保存不完整的结果。请缩短任务。"
    ))
}

#[cfg(test)]
mod provider_tests {
    use super::{chatml_to_messages, SseAccumulator};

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
}
