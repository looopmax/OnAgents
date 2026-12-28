//! A single local inference, isolated from the scheduler and any other task.
//! A dropped future closes the pipe and kills its child, including on timeout.
use onagents_models::*;
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::process::Stdio;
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

#[cfg(feature = "inference")]
pub fn worker(path: &Path) {
    use std::io::{Read, Write};
    // If the Host is killed abruptly, do not orphan an inference process.
    let parent = unsafe { libc::getppid() };
    if parent == 1
        || unsafe { libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) } != 0
        || unsafe { libc::getppid() } != parent
    {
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
    use std::os::fd::AsRawFd;
    const LOAD: &str = "模型未能加载，请检查可用内存或重新安装。";
    const CONTEXT: u32 = MAX_INPUT + MAX_OUTPUT;
    const BATCH: usize = 512;
    // Hold this descriptor across loading. Replacing the original path after
    // verification cannot make llama.cpp load a different file.
    let file = super::model::verified_file(path)?;
    let mut backend = LlamaBackend::init().map_err(|_| LOAD)?;
    backend.void_logs();
    let model = LlamaModel::load_from_file(
        &backend,
        format!("/proc/self/fd/{}", file.as_raw_fd()),
        &LlamaModelParams::default().with_n_gpu_layers(0),
    )
    .map_err(|_| LOAD)?;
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
