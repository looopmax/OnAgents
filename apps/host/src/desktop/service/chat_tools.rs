//! Multi-round foundational tool loop for native desktop chat jobs.
//! Intermediate tool turns never publish to the group; only the final answer
//! goes through `finish`/`finish_incoming` (preserving OA_MEMO parsing).
use super::*;
use onagents_core::wire::AgentToolPolicy;
use onagents_runtime::{ChatHistory, ToolPrompt};
use onagents_storage::IncomingChat;
use onagents_tools::basic::{
    cap_text, parse_calls, tool_guide, BasicToolRequest, RemoteToolReply, RemoteToolRequest,
    MAX_CALLS_PER_REPLY, MAX_SINGLE_RESULT_CHARS, MAX_TOOL_BATCHES, PREFIX,
};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    fs,
    path::PathBuf,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex, MutexGuard,
    },
};
use tokio::sync::{mpsc, oneshot};

type OutTx = mpsc::UnboundedSender<(String, String, Vec<u8>)>;
type Waiters = Arc<Mutex<HashMap<String, oneshot::Sender<String>>>>;

const LOOP_DEADLINE_SECS: u64 = 900;
const REMOTE_REPLY_TIMEOUT_SECS: u64 = 150;
const MAX_INFLIGHT_DEVICE_TOOLS: usize = 8;

pub(super) fn conv_key(seq: u32) -> String {
    format!("c:{seq}")
}

pub(super) fn inbox_key(request: &str) -> String {
    format!("i:{request}")
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

enum LoopTarget {
    Conv {
        job: Box<ChatJob>,
    },
    Incoming {
        job: Box<IncomingChat>,
        agent: Box<ChatAgent>,
    },
}

impl LoopTarget {
    fn owner(&self) -> &str {
        match self {
            Self::Conv { job } => &job.owner,
            Self::Incoming { job, .. } => &job.owner,
        }
    }

    fn agent(&self) -> &ChatAgent {
        match self {
            Self::Conv { job } => &job.agent,
            Self::Incoming { agent, .. } => agent.as_ref(),
        }
    }

    fn text(&self) -> &str {
        match self {
            Self::Conv { job } => &job.text,
            Self::Incoming { job, .. } => &job.text,
        }
    }

    fn activity(&self) -> String {
        match self {
            Self::Conv { job } => format!("chat-{}", job.sequence),
            Self::Incoming { job, .. } => format!("inbox-{}", job.request),
        }
    }

    fn history(&self) -> ChatHistory<'_> {
        match self {
            Self::Conv { job } => {
                let direct = if job.agent.harness_id.is_empty() {
                    job.history.as_slice()
                } else {
                    &[]
                };
                if job.thread.starts_with("group/") {
                    ChatHistory::Group(&job.history, &job.memo)
                } else if !job.facts.is_empty() {
                    ChatHistory::DirectWithFacts(direct, &job.facts)
                } else {
                    ChatHistory::Direct(direct)
                }
            }
            Self::Incoming { job, agent } => {
                if job.group.is_some() {
                    ChatHistory::Group(&job.history, &job.memo)
                } else if agent.harness_id.is_empty() {
                    ChatHistory::Direct(&job.history)
                } else {
                    ChatHistory::Direct(&[])
                }
            }
        }
    }

    fn worker(&self, ticket: TextTicket) -> Worker {
        match self {
            Self::Conv { job } => Worker::Conversation {
                job: Box::new(clone_chat_job(job)),
                ticket,
            },
            Self::Incoming { job, agent } => Worker::Incoming {
                harness_id: agent.harness_id.clone(),
                revision: agent.revision,
                member_id: agent.id.clone(),
                name: agent
                    .member
                    .as_ref()
                    .map(|m| m.name.clone())
                    .unwrap_or_default(),
                job: Box::new(clone_incoming_job(job)),
                ticket,
            },
        }
    }
}

struct ExecScope {
    local_root: PathBuf,
    local_shell: bool,
    local_write: bool,
    target_device: String,
    target_shell_cap: Option<&'static str>,
    guide: String,
}

pub(super) struct ActiveLoop {
    target: LoopTarget,
    scope: ExecScope,
    provider: ModelProviderConfig,
    rounds: u32,
    steps: Vec<(String, String)>,
    pending_calls: Option<String>,
    final_only: bool,
    executing: Option<JoinHandle<String>>,
    in_model: bool,
    deadline: Instant,
    remote_out_tx: OutTx,
    waiters: Waiters,
}

impl Drop for ActiveLoop {
    fn drop(&mut self) {
        if let Some(handle) = self.executing.take() {
            handle.abort();
        }
    }
}

struct WaiterGuard {
    map: Waiters,
    id: String,
}

impl Drop for WaiterGuard {
    fn drop(&mut self) {
        lock(&self.map).remove(&self.id);
    }
}

fn extract_tool_lines(text: &str) -> String {
    let kept: Vec<&str> = text
        .lines()
        .map(str::trim_start)
        .filter(|l| l.starts_with(PREFIX))
        .collect();
    if kept.is_empty() {
        "OA_TOOL".into()
    } else {
        kept.join("\n")
    }
}

fn clean_final_text(text: &str) -> String {
    let t = strip_tool_lines(text);
    let trimmed = t.trim_start();
    if let Some(rest) = trimmed.strip_prefix("当时的回答：") {
        let r = rest.trim_start();
        if !r.is_empty() {
            return r.to_string();
        }
    }
    t
}

fn strip_tool_lines(text: &str) -> String {
    let kept: Vec<&str> = text
        .lines()
        .filter(|l| !l.trim_start().starts_with(PREFIX) && !l.contains("<tool_result>"))
        .collect();
    let joined = kept.join("\n");
    if joined.trim().is_empty() {
        "工具调用步骤已执行完毕（达到轮次上限），结果已保留，可继续向我提问。".into()
    } else {
        joined
    }
}

fn random_request_id() -> String {
    static COUNTER: AtomicU64 = AtomicU64::new(1);
    let n = COUNTER.fetch_add(1, Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let seed = format!("{}-{nanos}-{n}", std::process::id());
    let hex = format!("{:x}", Sha256::digest(seed.as_bytes()));
    hex[..32].to_string()
}

#[allow(clippy::too_many_arguments)]
async fn run_remote_one(
    req: &BasicToolRequest,
    scope_shell: Option<&'static str>,
    allow_shell: bool,
    allow_write: bool,
    owner: &str,
    target_device: &str,
    out_tx: &OutTx,
    waiters: &Waiters,
) -> String {
    if let Err(e) = req.check_permission(allow_shell, allow_write, scope_shell) {
        return format!("工具权限拒绝：{e}");
    }
    let request_id = random_request_id();
    let (tx, rx) = oneshot::channel();
    {
        let mut map = lock(waiters);
        if map.len() >= 64 {
            return "远端工具并发等待过多，请稍后再试。".into();
        }
        map.insert(request_id.clone(), tx);
    }
    let _guard = WaiterGuard {
        map: waiters.clone(),
        id: request_id.clone(),
    };
    let payload = RemoteToolRequest {
        request_id: request_id.clone(),
        tool: req.clone(),
    };
    let Ok(bytes) = serde_json::to_vec(&payload) else {
        return "无法编码工具请求。".into();
    };
    if out_tx
        .send((owner.to_string(), target_device.to_string(), bytes))
        .is_err()
    {
        return "本机工具投递队列不可用。".into();
    }
    match tokio::time::timeout(Duration::from_secs(REMOTE_REPLY_TIMEOUT_SECS), rx).await {
        Ok(Ok(text)) => cap_text(&text, MAX_SINGLE_RESULT_CHARS),
        Ok(Err(_)) => "远端工具通道已关闭。".into(),
        Err(_) => "远端工具执行超时（150 秒未收到目标设备结果）。".into(),
    }
}

#[allow(clippy::too_many_arguments)]
async fn run_batch(
    scope_local_root: PathBuf,
    allow_shell: bool,
    allow_write: bool,
    target_device: String,
    target_shell_cap: Option<&'static str>,
    owner: String,
    calls: Vec<BasicToolRequest>,
    errors: Vec<String>,
    _prev_feedback: String,
    round_no: u32,
    out_tx: OutTx,
    waiters: Waiters,
) -> String {
    let mut lines = Vec::new();
    for err in errors.into_iter().take(MAX_CALLS_PER_REPLY) {
        lines.push(format!("[指令格式有误] {err}"));
    }
    let local_mode = target_device.is_empty();
    for call in calls {
        let label = call.name();
        let out = if local_mode {
            super::super::basic_tools::execute_local(
                &call,
                &scope_local_root,
                allow_shell,
                allow_write,
            )
            .await
        } else {
            run_remote_one(
                &call,
                target_shell_cap,
                allow_shell,
                allow_write,
                &owner,
                &target_device,
                &out_tx,
                &waiters,
            )
            .await
        };
        let body = cap_text(&out, MAX_SINGLE_RESULT_CHARS);
        lines.push(format!("$ {label}\n{body}"));
        if lines
            .iter()
            .map(|l: &String| l.chars().count())
            .sum::<usize>()
            > onagents_tools::basic::MAX_ROUND_RESULTS_CHARS
        {
            lines.push("（本批其余结果因长度上限省略）".into());
            break;
        }
    }
    if lines.is_empty() {
        lines.push(format!(
            "第 {round_no} 批没有可执行的有效工具指令，请检查 OA_TOOL JSON 格式或给出最终答复。"
        ));
    }
    lines.join("\n\n")
}

impl Host {
    pub(super) fn tool_loop_enabled_for(
        &self,
        owner: &str,
        agent: &ChatAgent,
    ) -> Option<AgentToolPolicy> {
        if !agent.harness_id.is_empty() {
            return None;
        }
        self.chats
            .as_ref()
            .ok()?
            .tool_policy_for(owner, &agent.id)
            .ok()
            .filter(|p| p.enabled)
    }

    fn build_exec_scope(
        &self,
        owner: &str,
        agent_id: &str,
        policy: &AgentToolPolicy,
    ) -> Result<ExecScope, String> {
        let local_device = self
            .supabase
            .as_ref()
            .map(|s| s.directory().local_device_id)
            .unwrap_or_default();
        let remote_target = !policy.target_device_id.trim().is_empty()
            && policy.target_device_id.trim() != local_device;
        if remote_target {
            let target_device = policy.target_device_id.trim().to_string();
            let platform = self
                .supabase
                .as_ref()
                .and_then(|s| {
                    let d = s.directory();
                    d.devices
                        .iter()
                        .find(|d| d.id == target_device)
                        .map(|d| d.platform.to_ascii_lowercase())
                })
                .unwrap_or_default();
            let target_shell_cap = match platform.as_str() {
                "windows" => Some(onagents_tools::basic::POWERSHELL),
                "macos" | "linux" => Some(onagents_tools::basic::BASH),
                "android" => Some(onagents_tools::basic::SH),
                _ => None,
            };
            let root_label =
                "目标执行设备上已授权的工具工作目录（相对路径均相对该目录）".to_string();
            let guide_shell = if policy.allow_shell {
                Some(target_shell_cap.unwrap_or(onagents_tools::basic::JAVASCRIPT))
            } else {
                None
            };
            let guide = tool_guide(guide_shell, policy.allow_write, &root_label);
            Ok(ExecScope {
                local_root: super::super::basic_tools::default_root(
                    &self.dir,
                    &format!("{owner}/{agent_id}"),
                ),
                local_shell: policy.allow_shell,
                local_write: policy.allow_write,
                target_device,
                target_shell_cap,
                guide,
            })
        } else {
            let root_path = if policy.root_dir.trim().is_empty() {
                super::super::basic_tools::default_root(&self.dir, &format!("{owner}/{agent_id}"))
            } else {
                PathBuf::from(policy.root_dir.trim())
            };
            let canonical = fs::canonicalize(&root_path).map_err(|_| {
                "工具工作根目录不存在或不可访问，请检查智能体基础工具设置。".to_string()
            })?;
            if !canonical.is_dir() {
                return Err("工具工作根目录不是目录。".into());
            }
            let guide = tool_guide(
                if policy.allow_shell {
                    super::super::basic_tools::platform_shell()
                } else {
                    None
                },
                policy.allow_write,
                &canonical.display().to_string(),
            );
            Ok(ExecScope {
                local_root: canonical,
                local_shell: policy.allow_shell,
                local_write: policy.allow_write,
                target_device: String::new(),
                target_shell_cap: super::super::basic_tools::platform_shell(),
                guide,
            })
        }
    }

    pub(super) fn try_launch_tool_loop(&mut self, job: &ChatJob) -> bool {
        let Some(policy) = self.tool_loop_enabled_for(&job.owner, &job.agent) else {
            return false;
        };
        let key = conv_key(job.sequence);
        let scope = match self.build_exec_scope(&job.owner, &job.agent.id, &policy) {
            Ok(s) => s,
            Err(e) => {
                if let Ok(store) = &mut self.chats {
                    let _ = store.finish(job, Err(e));
                }
                return true;
            }
        };
        self.begin_tool_loop(
            key,
            LoopTarget::Conv {
                job: Box::new(clone_chat_job(job)),
            },
            scope,
            true,
        );
        true
    }

    pub(super) fn try_launch_incoming_tool_loop(
        &mut self,
        job: &IncomingChat,
        agent: &ChatAgent,
    ) -> bool {
        let Some(policy) = self.tool_loop_enabled_for(&job.owner, agent) else {
            return false;
        };
        let key = inbox_key(&job.request);
        let scope = match self.build_exec_scope(&job.owner, &agent.id, &policy) {
            Ok(s) => s,
            Err(_) => {
                if let Ok(store) = &mut self.chats {
                    let _ = store.finish_incoming(job, None);
                }
                return true;
            }
        };
        self.begin_tool_loop(
            key,
            LoopTarget::Incoming {
                job: Box::new(clone_incoming_job(job)),
                agent: Box::new(agent.clone()),
            },
            scope,
            false,
        );
        true
    }

    fn begin_tool_loop(
        &mut self,
        key: String,
        target: LoopTarget,
        scope: ExecScope,
        is_conv: bool,
    ) {
        let provider = self.chat_provider(target.agent());
        let env = self.chat_conditions(target.owner(), target.agent(), &provider);
        let history = target.history();
        let begin = self.harness.begin_chat_tools(
            &target.activity(),
            target.agent(),
            history,
            target.text(),
            ToolPrompt {
                steps: &[],
                guide: &scope.guide,
                final_only: false,
            },
            env,
        );
        match begin {
            Ok(run) => {
                let worker = target.worker(run.ticket);
                let remaining = if is_conv {
                    run.remaining
                } else {
                    run.remaining.min(Duration::from_secs(240))
                };
                let entry = ActiveLoop {
                    target,
                    scope,
                    provider: provider.clone(),
                    rounds: 0,
                    steps: Vec::new(),
                    pending_calls: None,
                    final_only: false,
                    executing: None,
                    in_model: true,
                    deadline: Instant::now() + Duration::from_secs(LOOP_DEADLINE_SECS),
                    remote_out_tx: self.tool_out_tx.clone(),
                    waiters: self.remote_waiters.clone(),
                };
                self.tool_loops.insert(key, entry);
                self.launch_with_provider(worker, run.call, remaining, provider);
            }
            Err(error) => match &target {
                LoopTarget::Conv { job } => {
                    if let Ok(store) = &mut self.chats {
                        let _ = store.finish(job, Err(error));
                    }
                }
                LoopTarget::Incoming { job, .. } => {
                    if let Ok(store) = &mut self.chats {
                        let _ = store.finish_incoming(job, None);
                    }
                }
            },
        }
    }

    pub(super) fn handle_tool_conversation_result(
        &mut self,
        job: &ChatJob,
        result: Result<String, String>,
    ) -> bool {
        let key = conv_key(job.sequence);
        if !self.tool_loops.contains_key(&key) {
            return false;
        }
        self.advance_after_model(&key, result);
        true
    }

    pub(super) fn handle_tool_incoming_result(
        &mut self,
        job: &IncomingChat,
        result: Result<String, String>,
    ) -> bool {
        let key = inbox_key(&job.request);
        if !self.tool_loops.contains_key(&key) {
            return false;
        }
        self.advance_after_model(&key, result);
        true
    }

    fn finish_loop_target(&mut self, target: &LoopTarget, result: Result<String, String>) {
        if let Ok(store) = &mut self.chats {
            match target {
                LoopTarget::Conv { job } => {
                    if let Err(e) = store.finish(job, result) {
                        self.chats = Err(e);
                    }
                }
                LoopTarget::Incoming { job, .. } => {
                    let text = result.ok();
                    if let Err(e) = store.finish_incoming(job, text.as_deref()) {
                        self.chats = Err(e);
                    }
                }
            }
        }
    }

    fn advance_after_model(&mut self, key: &str, result: Result<String, String>) {
        let Some(mut entry) = self.tool_loops.remove(key) else {
            return;
        };
        let text = match result {
            Ok(t) => t,
            Err(e) => {
                self.finish_loop_target(&entry.target, Err(e));
                return;
            }
        };
        if entry.final_only {
            let mut cleaned = clean_final_text(&text);
            if cleaned.trim().is_empty() || cleaned.contains("工具调用步骤已执行完毕") {
                if let Some((_, last_result)) = entry.steps.last() {
                    cleaned = format!(
                        "本轮工具步骤已达到调用上限并停止。最后一次工具真实返回结果供参考：\n\n{}",
                        cap_text(last_result, 1200)
                    );
                }
            }
            self.finish_loop_target(&entry.target, Ok(cleaned));
            return;
        }
        let timed_out = Instant::now() >= entry.deadline;
        let rounds_done = entry.rounds >= MAX_TOOL_BATCHES;
        let (calls, errors) = parse_calls(&text);
        let tool_requests = !calls.is_empty() || !errors.is_empty();
        if timed_out || (tool_requests && rounds_done) {
            // Tool budget exhausted or loop timer hit: run one final synthesis
            // pass without tool instructions so the user gets a real answer
            // grounded in collected tool results instead of a canned placeholder.
            entry.final_only = true;
            self.resume_loop_after_tools(key.to_string(), entry);
            return;
        }
        if !tool_requests {
            self.finish_loop_target(&entry.target, Ok(clean_final_text(&text)));
            return;
        }
        let active = match &entry.target {
            LoopTarget::Conv { job } => {
                self.chats
                    .as_ref()
                    .ok()
                    .and_then(|s| s.chat_cancelled(job).ok())
                    == Some(false)
            }
            LoopTarget::Incoming { job, .. } => {
                self.chats
                    .as_ref()
                    .ok()
                    .and_then(|s| s.incoming_active(job).ok())
                    == Some(true)
            }
        };
        if !active {
            if let LoopTarget::Conv { job } = &entry.target {
                if let Ok(store) = &mut self.chats {
                    let _ = store.cancel(job);
                }
            }
            return;
        }
        entry.rounds += 1;
        let s = &entry.scope;
        let handle = tokio::spawn(run_batch(
            s.local_root.clone(),
            s.local_shell,
            s.local_write,
            s.target_device.clone(),
            s.target_shell_cap,
            entry.target.owner().to_string(),
            calls,
            errors,
            String::new(),
            entry.rounds,
            entry.remote_out_tx.clone(),
            entry.waiters.clone(),
        ));
        entry.executing = Some(handle);
        entry.pending_calls = Some(extract_tool_lines(&text));
        entry.in_model = false;
        self.tool_loops.insert(key.to_string(), entry);
    }

    pub(super) fn receive_tool_envelope(&mut self, from_peer: &str, body: &[u8]) {
        if body.len() > 96 * 1024 {
            return;
        }
        let Ok(value) = serde_json::from_slice::<serde_json::Value>(body) else {
            return;
        };
        if value.get("output").is_some() && value.get("request_id").is_some() {
            if let Ok(reply) = serde_json::from_value::<RemoteToolReply>(value) {
                if let Some(tx) = lock(&self.remote_waiters).remove(&reply.request_id) {
                    let _ = tx.send(reply.output);
                }
            }
        } else if value.get("tool").is_some() && value.get("request_id").is_some() {
            self.incoming_tool_reqs
                .push((from_peer.to_string(), body.to_vec()));
        }
    }

    async fn pump_incoming_tool_requests(&mut self) {
        let reqs = std::mem::take(&mut self.incoming_tool_reqs);
        if reqs.is_empty() {
            return;
        }
        let Some((_, owner)) = self.account_user_key.clone() else {
            return;
        };
        if self.stopping() {
            return;
        }
        for (peer, body) in reqs {
            if body.len() > 96 * 1024 {
                continue;
            }
            let Ok(req) = serde_json::from_slice::<RemoteToolRequest>(&body) else {
                continue;
            };
            if req.request_id.is_empty()
                || req.request_id.len() > 64
                || !req
                    .request_id
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
            {
                continue;
            }
            let perm = self
                .chats
                .as_ref()
                .ok()
                .and_then(|s| s.device_tool_permission(&owner).ok())
                .unwrap_or_default();
            let root = if perm.root_dir.trim().is_empty() {
                super::super::basic_tools::default_root(&self.dir, &format!("device/{owner}"))
            } else {
                PathBuf::from(perm.root_dir.trim())
            };
            let inflight = self.tool_inflight.load(Ordering::Relaxed);
            let immediate: Option<String> = if !perm.allow_remote {
                Some("本设备未开启「允许远端工具调用」权限（在 设置 → 资料与授权 中开启）。".into())
            } else if inflight >= MAX_INFLIGHT_DEVICE_TOOLS {
                Some("本设备正在执行其他远端工具请求，请稍后重试。".into())
            } else {
                None
            };
            if let Some(output) = immediate {
                let reply = serde_json::to_vec(&RemoteToolReply {
                    request_id: req.request_id,
                    output,
                })
                .unwrap_or_default();
                if let Ok(store) = &self.chats {
                    let _ = store.send_agent_tool_envelope(&owner, &peer, &reply);
                }
                continue;
            }
            self.tool_inflight.fetch_add(1, Ordering::Relaxed);
            let out_tx = self.tool_out_tx.clone();
            let inflight_arc = self.tool_inflight.clone();
            let owner_c = owner.clone();
            let peer_c = peer.clone();
            tokio::spawn(async move {
                let output = super::super::basic_tools::execute_local(
                    &req.tool,
                    &root,
                    perm.allow_shell,
                    perm.allow_write,
                )
                .await;
                if let Ok(reply) = serde_json::to_vec(&RemoteToolReply {
                    request_id: req.request_id,
                    output,
                }) {
                    let _ = out_tx.send((owner_c, peer_c, reply));
                }
                inflight_arc.fetch_sub(1, Ordering::Relaxed);
            });
        }
    }

    pub(super) fn abort_cancelled_tool_loops(&mut self) -> Result<(), String> {
        let keys: Vec<String> = self.tool_loops.keys().cloned().collect();
        let mut drop_keys = Vec::new();
        for k in keys {
            if let Some(entry) = self.tool_loops.get(&k) {
                if let LoopTarget::Conv { job } = &entry.target {
                    if self
                        .chats
                        .as_ref()
                        .map_err(Clone::clone)?
                        .chat_cancelled(job)?
                    {
                        drop_keys.push(k);
                    }
                }
            }
        }
        for k in drop_keys {
            self.tool_loops.remove(&k);
        }
        Ok(())
    }

    pub(super) async fn cancel_loop_job(&mut self, entry: ActiveLoop) -> Result<(), String> {
        let conv_job = match &entry.target {
            LoopTarget::Conv { job } => Some(clone_chat_job(job)),
            _ => None,
        };
        drop(entry);
        if let Some(job) = conv_job {
            let matches_running = matches!(&self.running, Some(Run {
                worker: Worker::Conversation { job: rjob, .. }, ..
            }) if rjob.sequence == job.sequence && rjob.thread == job.thread && rjob.owner == job.owner);
            if matches_running {
                self.cancel_run().await;
            } else if let Ok(store) = &mut self.chats {
                let _ = store.cancel(&job);
            }
        }
        Ok(())
    }

    pub(super) async fn pump_chat_tools(&mut self) {
        self.pump_incoming_tool_requests().await;

        let mut queued: Vec<(String, String, Vec<u8>)> = Vec::new();
        while let Ok(item) = self.tool_out_rx.try_recv() {
            queued.push(item);
            if queued.len() >= 32 {
                break;
            }
        }
        if !queued.is_empty() {
            if let Ok(store) = &self.chats {
                for (owner, peer, body) in queued {
                    let _ = store.send_agent_tool_envelope(&owner, &peer, &body);
                }
            }
        }

        let due: Vec<String> = self
            .tool_loops
            .iter()
            .filter_map(|(k, l)| {
                let exec_done = l.executing.as_ref().is_some_and(|h| h.is_finished());
                let idle_unstarted = !l.in_model && l.executing.is_none();
                (exec_done || idle_unstarted).then(|| k.clone())
            })
            .collect();
        for key in due {
            let Some(mut entry) = self.tool_loops.remove(&key) else {
                continue;
            };
            if let Some(handle) = entry.executing.take() {
                let out = handle.await.unwrap_or_else(|_| "工具执行被中断。".into());
                let assistant_turn = entry
                    .pending_calls
                    .take()
                    .unwrap_or_else(|| "（工具调用）".into());
                entry.steps.push((assistant_turn, out));
                if entry.steps.len() > 6 {
                    entry.steps.remove(0);
                }
            }
            self.resume_loop_after_tools(key, entry);
        }
    }

    fn resume_loop_after_tools(&mut self, key: String, mut entry: ActiveLoop) {
        if Instant::now() >= entry.deadline && !entry.final_only {
            self.finish_loop_target(&entry.target, Err("基础工具处理超时。".into()));
            return;
        }
        match &entry.target {
            LoopTarget::Conv { job } => {
                let active = self
                    .chats
                    .as_ref()
                    .ok()
                    .and_then(|s| s.chat_cancelled(job).ok())
                    == Some(false);
                if !active {
                    if let Ok(store) = &mut self.chats {
                        let _ = store.cancel(job);
                    }
                    return;
                }
            }
            LoopTarget::Incoming { job, .. } => {
                if self
                    .chats
                    .as_ref()
                    .ok()
                    .and_then(|s| s.incoming_active(job).ok())
                    != Some(true)
                {
                    self.finish_loop_target(&entry.target, Err("远端请求已结束。".into()));
                    return;
                }
            }
        }
        if self.running.is_some() {
            entry.in_model = false;
            self.tool_loops.insert(key, entry);
            return;
        }
        let env = self.chat_conditions(entry.target.owner(), entry.target.agent(), &entry.provider);
        let begin = self.harness.begin_chat_tools(
            &entry.target.activity(),
            entry.target.agent(),
            entry.target.history(),
            entry.target.text(),
            ToolPrompt {
                steps: &entry.steps,
                guide: &entry.scope.guide,
                final_only: entry.final_only,
            },
            env,
        );
        match begin {
            Ok(run) => {
                let worker = entry.target.worker(run.ticket);
                let remaining = match &entry.target {
                    LoopTarget::Conv { .. } => run.remaining,
                    LoopTarget::Incoming { .. } => run.remaining.min(Duration::from_secs(240)),
                };
                let provider = entry.provider.clone();
                entry.in_model = true;
                self.tool_loops.insert(key, entry);
                self.launch_with_provider(worker, run.call, remaining, provider);
            }
            Err(error) => self.finish_loop_target(&entry.target, Err(error)),
        }
    }
}

fn clone_chat_job(j: &ChatJob) -> ChatJob {
    ChatJob {
        owner: j.owner.clone(),
        thread: j.thread.clone(),
        sequence: j.sequence,
        agent: j.agent.clone(),
        history: j.history.clone(),
        facts: j.facts.clone(),
        text: j.text.clone(),
        memo: j.memo.clone(),
    }
}

fn clone_incoming_job(j: &IncomingChat) -> IncomingChat {
    IncomingChat {
        owner: j.owner.clone(),
        request: j.request.clone(),
        peer: j.peer.clone(),
        agent_id: j.agent_id.clone(),
        text: j.text.clone(),
        history: j.history.clone(),
        interrupted: j.interrupted,
        group: j.group.clone(),
        memo: j.memo.clone(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_core::wire::{
        ChatAgent, ChatState, ConversationAction, ConversationCommand, Member,
    };
    use onagents_storage::GroupDirectory;
    use std::collections::{BTreeSet, VecDeque};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::{TcpListener, TcpStream};

    async fn read_body(stream: &mut TcpStream) -> String {
        let mut buf = Vec::new();
        let mut tmp = [0u8; 4096];
        loop {
            let n = stream.read(&mut tmp).await.unwrap_or(0);
            if n == 0 {
                return String::new();
            }
            buf.extend_from_slice(&tmp[..n]);
            if let Some(end) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                let headers = String::from_utf8_lossy(&buf[..end]);
                let len = headers
                    .lines()
                    .filter_map(|l| l.split_once(':'))
                    .find(|(k, _)| k.eq_ignore_ascii_case("content-length"))
                    .and_then(|(_, v)| v.trim().parse::<usize>().ok())
                    .unwrap_or(0);
                if buf.len() >= end + 4 + len {
                    return String::from_utf8_lossy(&buf[end + 4..end + 4 + len]).into_owned();
                }
            }
        }
    }

    async fn write_sse(stream: &mut TcpStream, text: &str) {
        let c1 = serde_json::json!({"choices":[{"delta":{"content": text}}]});
        let c2 = serde_json::json!({"choices":[{"delta":{},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":5}});
        let sse = format!("data: {c1}\n\ndata: {c2}\n\ndata: [DONE]\n\n");
        let resp = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{sse}",
            sse.len()
        );
        let _ = stream.write_all(resp.as_bytes()).await;
        let _ = stream.shutdown().await;
    }

    struct MockServer {
        base_url: String,
        bodies: Arc<Mutex<Vec<String>>>,
    }

    async fn spawn_mock(replies: Vec<String>) -> MockServer {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let replies = Arc::new(Mutex::new(VecDeque::from(replies)));
        let bodies = Arc::new(Mutex::new(Vec::new()));
        let r2 = replies.clone();
        let b2 = bodies.clone();
        tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let r2 = r2.clone();
                let b2 = b2.clone();
                tokio::spawn(async move {
                    let body = read_body(&mut stream).await;
                    if !body.is_empty() {
                        b2.lock().unwrap_or_else(|e| e.into_inner()).push(body);
                    }
                    let reply = {
                        let mut q = r2.lock().unwrap_or_else(|e| e.into_inner());
                        q.pop_front().unwrap_or_else(|| "已完成。".into())
                    };
                    write_sse(&mut stream, &reply).await;
                });
            }
        });
        MockServer {
            base_url: format!("http://{addr}/v1"),
            bodies,
        }
    }

    fn apply(
        store: &mut ConversationStore,
        id: &str,
        op: &ConversationCommand,
        dir: &GroupDirectory,
    ) -> Option<ChatJob> {
        store
            .apply_with_directory(op, id, &[1u8; 32], true, dir)
            .unwrap()
    }

    fn seed_agent_and_policy(
        host: &mut Host,
        work_dir: &std::path::Path,
        enabled: bool,
    ) -> ChatJob {
        let dir = GroupDirectory {
            local: "dev-local".into(),
            devices: BTreeSet::from(["dev-local".to_string()]),
            ..Default::default()
        };
        let store = host.chats.as_mut().unwrap();
        apply(
            store,
            "seed-agent",
            &ConversationCommand {
                owner: "user-a".into(),
                action: ConversationAction::SaveAgent as i32,
                thread: "agent/a1".into(),
                agent: Some(ChatAgent {
                    id: "a1".into(),
                    role: "协作者".into(),
                    style: "auto".into(),
                    member: Some(Member {
                        name: "阿墨".into(),
                        instructions: "认真完成任务".into(),
                        avatar: 1,
                    }),
                    ..Default::default()
                }),
                ..Default::default()
            },
            &dir,
        );
        apply(
            store,
            "seed-policy",
            &ConversationCommand {
                owner: "user-a".into(),
                action: ConversationAction::SaveAgentToolPolicy as i32,
                thread: "agent/a1".into(),
                tool_policy: Some(AgentToolPolicy {
                    enabled,
                    allow_shell: enabled,
                    allow_write: enabled,
                    root_dir: work_dir.display().to_string(),
                    target_device_id: String::new(),
                }),
                ..Default::default()
            },
            &dir,
        );
        apply(
            store,
            "send-1",
            &ConversationCommand {
                owner: "user-a".into(),
                action: ConversationAction::SendChat as i32,
                thread: "agent/a1".into(),
                text: "请把结果写入 out/hello.txt".into(),
                ..Default::default()
            },
            &dir,
        )
        .unwrap()
    }

    fn configure_provider(host: &mut Host, server: &MockServer) {
        host.account_user_key = Some(("http://127.0.0.1".into(), "user-a".into()));
        host.model_provider = ModelProviderConfig {
            mode: "openai".into(),
            base_url: server.base_url.clone(),
            api_key: "sk-loopback".into(),
            model: "test-model".into(),
            timeout_secs: 20,
            ..Default::default()
        };
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn tool_loop_writes_file_and_only_final_answer_posts() {
        let write_json = serde_json::json!({
            "tool": "File:Write",
            "path": "out/hello.txt",
            "content": "工具写入的内容"
        });
        let reply1 = format!("先调用工具。\nOA_TOOL {write_json}\n");
        let reply2 = "文件已经写好，这是最终答复。";
        let server = spawn_mock(vec![reply1, reply2.into()]).await;

        let tmp = tempfile::tempdir().unwrap();
        let work = tmp.path().join("work");
        fs::create_dir_all(&work).unwrap();
        let mut host = Host::open_loopback_for_test(tmp.path().to_path_buf()).unwrap();
        configure_provider(&mut host, &server);
        let job = seed_agent_and_policy(&mut host, &work, true);
        host.launch_workbench_chat(job).unwrap();
        assert_eq!(host.tool_loops.len(), 1);

        let mut final_text = None;
        for _ in 0..300 {
            host.tick().await.unwrap();
            if host.running.is_none() && host.tool_loops.is_empty() {
                let v = host
                    .chats
                    .as_ref()
                    .unwrap()
                    .view("user-a", "agent/a1", 0)
                    .unwrap();
                let posted: Vec<_> = v
                    .messages
                    .iter()
                    .filter(|m| !m.author.is_empty() && m.state == ChatState::Posted as i32)
                    .collect();
                if !posted.is_empty() {
                    final_text = Some(posted.last().unwrap().text.clone());
                    break;
                }
            }
            tokio::time::sleep(Duration::from_millis(40)).await;
        }
        assert_eq!(final_text.as_deref(), Some(reply2));
        assert_eq!(
            fs::read_to_string(work.join("out/hello.txt")).unwrap(),
            "工具写入的内容"
        );
        let v = host
            .chats
            .as_ref()
            .unwrap()
            .view("user-a", "agent/a1", 0)
            .unwrap();
        let assistant_msgs: Vec<_> = v.messages.iter().filter(|m| !m.author.is_empty()).collect();
        assert_eq!(
            assistant_msgs.len(),
            1,
            "intermediate tool rounds must not publish"
        );
        assert!(!assistant_msgs[0].text.contains("OA_TOOL"));

        let bodies = server
            .bodies
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .clone();
        assert!(
            bodies.len() >= 2,
            "expected at least two model rounds, got {}",
            bodies.len()
        );
        assert!(
            bodies[0].contains("OA_TOOL") && !bodies[0].contains("你无法读取设备文件或调用工具")
        );
        assert!(
            bodies[1].contains("已原子写入") || bodies[1].contains("工具执行结果"),
            "round 2 must include tool feedback"
        );
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn cancelling_during_tool_execution_kills_bash_process_group() {
        let cmd_json = serde_json::json!({
            "tool": "bash",
            "command": "echo $$ > shell.pid; sleep 30",
            "timeout_secs": 120
        });
        let reply1 = format!("运行命令。\nOA_TOOL {cmd_json}\n");
        let server = spawn_mock(vec![reply1]).await;

        let tmp = tempfile::tempdir().unwrap();
        let work = tmp.path().join("work");
        fs::create_dir_all(&work).unwrap();
        let mut host = Host::open_loopback_for_test(tmp.path().to_path_buf()).unwrap();
        configure_provider(&mut host, &server);
        let job = seed_agent_and_policy(&mut host, &work, true);
        let job_seq = job.sequence;
        host.launch_workbench_chat(job).unwrap();

        let mut pid = 0i32;
        for _ in 0..150 {
            host.tick().await.unwrap();
            if let Ok(s) = fs::read_to_string(work.join("shell.pid")) {
                if let Ok(p) = s.trim().parse::<i32>() {
                    let executing = host
                        .tool_loops
                        .values()
                        .next()
                        .is_some_and(|l| l.executing.is_some());
                    if executing {
                        pid = p;
                        break;
                    }
                }
            }
            tokio::time::sleep(Duration::from_millis(30)).await;
        }
        assert!(pid > 0, "bash child never started writing pid file");

        let entry = host.tool_loops.remove(&conv_key(job_seq)).unwrap();
        host.cancel_loop_job(entry).await.unwrap();
        assert!(host.tool_loops.is_empty());

        let mut gone = false;
        for _ in 0..40 {
            let alive = unsafe { libc::kill(pid, 0) } == 0;
            if !alive {
                gone = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        assert!(gone, "bash process {pid} still alive after loop cancel");
        let v = host
            .chats
            .as_ref()
            .unwrap()
            .view("user-a", "agent/a1", 0)
            .unwrap();
        let last = v
            .messages
            .iter()
            .rev()
            .find(|m| !m.author.is_empty())
            .unwrap();
        assert_eq!(last.state, ChatState::ReplyStopped as i32);
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn policy_disabled_does_not_enter_tool_loop() {
        let tmp = tempfile::tempdir().unwrap();
        let work = tmp.path().join("work");
        fs::create_dir_all(&work).unwrap();
        let mut host = Host::open_loopback_for_test(tmp.path().to_path_buf()).unwrap();
        let job = seed_agent_and_policy(&mut host, &work, false);
        assert!(!host.try_launch_tool_loop(&job));
        assert!(host.tool_loops.is_empty());
    }
}

#[cfg(test)]
mod remote_envelope_tests {
    use super::*;
    use onagents_core::wire::{ConversationAction, ConversationCommand};

    fn at_now() -> u32 {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs() as u32
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn remote_reply_wakes_waiter_and_incoming_request_respects_device_permission() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().join("work");
        fs::create_dir_all(&root).unwrap();
        fs::write(root.join("a.txt"), "device-content").unwrap();
        let mut host = Host::open_loopback_for_test(tmp.path().to_path_buf()).unwrap();
        host.account_user_key = Some(("http://127.0.0.1".into(), "user-a".into()));

        let (tx, rx) = oneshot::channel::<String>();
        lock(&host.remote_waiters).insert("req-1".into(), tx);
        let reply = serde_json::to_vec(&RemoteToolReply {
            request_id: "req-1".into(),
            output: "远端结果".into(),
        })
        .unwrap();
        host.receive_tool_envelope("peer-dev", &reply);
        assert_eq!(rx.await.unwrap(), "远端结果");
        assert!(lock(&host.remote_waiters).is_empty());

        let req = serde_json::to_vec(&RemoteToolRequest {
            request_id: "req-deny".into(),
            tool: BasicToolRequest::FileRead {
                path: "a.txt".into(),
                offset: None,
                limit: None,
            },
        })
        .unwrap();
        host.receive_tool_envelope("peer-dev", &req);
        host.pump_chat_tools().await;
        let items = host
            .chats
            .as_ref()
            .unwrap()
            .deliveries("user-a", at_now())
            .unwrap();
        let tool_items: Vec<_> = items
            .iter()
            .filter(|i| i.kind == onagents_storage::AGENT_TOOL_KIND)
            .collect();
        assert_eq!(
            tool_items.len(),
            1,
            "expected one refusal envelope in outbox"
        );
        let body: RemoteToolReply = serde_json::from_slice(&tool_items[0].body).unwrap();
        assert_eq!(body.request_id, "req-deny");
        assert!(body.output.contains("未开启"));
        assert_eq!(tool_items[0].peer, "peer-dev");

        let allow_req = serde_json::to_vec(&RemoteToolRequest {
            request_id: "req-ok".into(),
            tool: BasicToolRequest::FileRead {
                path: "a.txt".into(),
                offset: None,
                limit: None,
            },
        })
        .unwrap();
        host.chats
            .as_mut()
            .unwrap()
            .apply_with_directory(
                &ConversationCommand {
                    owner: "user-a".into(),
                    action: ConversationAction::SetDeviceToolPermission as i32,
                    thread: String::new(),
                    tool_permission: Some(onagents_core::wire::DeviceToolPermission {
                        allow_remote: true,
                        allow_shell: false,
                        allow_write: false,
                        root_dir: root.display().to_string(),
                    }),
                    ..Default::default()
                },
                "perm-on",
                &[3u8; 32],
                true,
                &Default::default(),
            )
            .unwrap();

        host.receive_tool_envelope("peer-dev", &allow_req);
        let mut found_ok = false;
        for _ in 0..100 {
            host.pump_chat_tools().await;
            let items = host
                .chats
                .as_ref()
                .unwrap()
                .deliveries("user-a", at_now())
                .unwrap();
            for item in &items {
                if item.kind == onagents_storage::AGENT_TOOL_KIND {
                    if let Ok(r) = serde_json::from_slice::<RemoteToolReply>(&item.body) {
                        if r.request_id == "req-ok" && r.output.contains("device-content") {
                            found_ok = true;
                        }
                    }
                }
            }
            if found_ok {
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert!(
            found_ok,
            "expected allowed remote File:Read result in outbox"
        );
    }
}
