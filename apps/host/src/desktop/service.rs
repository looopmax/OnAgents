//! Drive the portable Harness with desktop workers and account sync.
mod backup;
mod chat;
mod chat_tools;
mod harnesses;
mod inspection;
mod metering;
mod models;
mod peer;
mod queue;
mod review;
mod task_copies;
mod tool_access;
use super::{
    bridge_sync::{BridgeSyncRunner, BridgeTransport},
    engine, model,
    provider::ModelProviderConfig,
};
use onagents_bridge::Request;
use onagents_core::{model_hint, wire::*, PROTOCOL_VERSION};
use onagents_models::Call;
use onagents_network::{
    account::SessionFile,
    links::Links,
    punch::DEFAULT_STUN_SERVERS,
    sync::{AccountSync, SyncConfig},
};
use onagents_runtime::{Action, Dispatch, Environment, Harness, Invocation, TextTicket, Ticket};
use onagents_storage::{AgentWorkspaces, ChatJob, ConversationStore, HostStore, Sqlite};
use onagents_tools::linux::LinuxFiles;
use sha2::{Digest, Sha256};
use std::{
    fs,
    path::PathBuf,
    time::{Duration, Instant},
};
use tokio::{sync::watch, task::JoinHandle};

enum Worker {
    Design {
        job: Box<onagents_storage::DesignJob>,
        ticket: TextTicket,
    },
    Incoming {
        job: Box<onagents_storage::IncomingChat>,
        harness_id: String,
        revision: u32,
        member_id: String,
        name: String,
        ticket: TextTicket,
    },
    Workspace(Ticket, Box<ModelProviderConfig>),
    Conversation {
        job: Box<ChatJob>,
        ticket: TextTicket,
    },
}

enum Delivered {
    Inference(onagents_models::Completion),
    Adapter(String),
}

impl Delivered {
    fn native(result: Result<Self, String>) -> Result<onagents_models::Completion, String> {
        match result? {
            Self::Inference(v) => Ok(v),
            Self::Adapter(_) => Err("该任务不能使用外部适配器。".into()),
        }
    }
}
type Delivery = Result<(Delivered, Option<(u64, u64)>), String>;
struct Run {
    worker: Worker,
    partial: watch::Receiver<String>,
    usage_id: Option<i64>,
    limit_detail: tokio::sync::oneshot::Receiver<String>,
    handle: JoinHandle<Delivery>,
}

struct Installation {
    activity_id: String,
    offline: bool,
    progress: watch::Receiver<(InstallStage, u32)>,
    handle: JoinHandle<Result<(), String>>,
}

pub struct Host {
    harness: Harness<Sqlite, LinuxFiles>,
    chats: Result<ConversationStore, String>,
    dir: PathBuf,
    model: Model,
    probe_resources: fn(&std::path::Path, &mut Model),
    model_provider: ModelProviderConfig,
    provider_path: PathBuf,
    provider_stamp: Option<(std::time::SystemTime, u64)>,
    next_provider_check: Instant,
    provider_revision: u64,
    model_activity: i64,
    provider_epoch: std::time::SystemTime,
    running: Option<Run>,
    workspace_queue: queue::WorkspaceQueue,
    next_work_source: usize,
    next_account_source: usize,
    links: Result<Links, String>,
    supabase: Option<AccountSync>,
    bridge_sync: BridgeSyncRunner,
    task_copies: task_copies::Copies,
    last_continuation_notice: String,
    device: DeviceProfile,
    account_path: PathBuf,
    account_stamp: Option<(std::time::SystemTime, u64)>,
    account_user_key: Option<(String, String)>,
    next_account_check: Instant,
    next_chat_check: Instant,
    installing: Option<Installation>,
    probe: Option<harnesses::Probe>,
    tools: tool_access::Tools,
    checkpoint: Instant,
    // Session only. Never persist bookmark data in the conversation store.
    agent_folders: std::collections::BTreeMap<String, (String, Vec<u8>)>,
    tool_loops: std::collections::BTreeMap<String, chat_tools::ActiveLoop>,
    tool_out_tx: tokio::sync::mpsc::UnboundedSender<(String, String, Vec<u8>)>,
    tool_out_rx: tokio::sync::mpsc::UnboundedReceiver<(String, String, Vec<u8>)>,
    remote_waiters: std::sync::Arc<
        std::sync::Mutex<std::collections::HashMap<String, tokio::sync::oneshot::Sender<String>>>,
    >,
    incoming_tool_reqs: Vec<(String, Vec<u8>)>,
    tool_inflight: std::sync::Arc<std::sync::atomic::AtomicUsize>,
}

fn file_stamp(path: &std::path::Path) -> Option<(std::time::SystemTime, u64)> {
    let meta = std::fs::metadata(path).ok()?;
    Some((meta.modified().ok()?, meta.len()))
}

type AccountKey = (String, String);

fn stun_servers(configured: Option<&std::ffi::OsStr>, project: &str) -> Vec<String> {
    match configured {
        // Local HTTP projects and offline fixtures must not contact public nodes.
        None if project.starts_with("https://") => DEFAULT_STUN_SERVERS
            .iter()
            .copied()
            .map(str::to_owned)
            .collect(),
        None => Vec::new(),
        Some(value) => value
            .to_str()
            .unwrap_or_default()
            .split(',')
            .map(str::trim)
            .filter(|server| !server.is_empty())
            .take(8)
            .map(str::to_owned)
            .collect(),
    }
}

fn session_key(session: &SessionFile) -> AccountKey {
    (session.supabase_url.clone(), session.user_id.clone())
}

fn sync_scope(key: &AccountKey) -> String {
    let mut hash = Sha256::new();
    hash.update(key.0.as_bytes());
    hash.update([0]);
    hash.update(key.1.as_bytes());
    format!("{:x}", hash.finalize())
}

impl Host {
    pub fn open(dir: PathBuf) -> Result<Self, String> {
        let workspaces = AgentWorkspaces::new(dir.clone());
        let store = Sqlite::open(&workspaces.default_path())?;
        let device = store.device_profile()?;
        let account_path = dir.join("supabase-account.json");
        let chats = ConversationStore::open(&dir.join("conversations.sqlite3"));
        let bridge_sync = BridgeSyncRunner::open(&dir)?;
        let (tool_out_tx, tool_out_rx) = tokio::sync::mpsc::unbounded_channel();
        let mut host = Self {
            chats,
            links: Err("请先使用 GitHub 登录。".into()),
            supabase: None,
            bridge_sync,
            task_copies: Default::default(),
            last_continuation_notice: String::new(),
            device,
            account_path,
            account_stamp: None,
            account_user_key: None,
            next_chat_check: Instant::now(),
            next_account_check: Instant::now(),
            harness: Harness::new(store, LinuxFiles),
            model_provider: ModelProviderConfig::load(&dir.join("model-provider.json")),
            provider_path: dir.join("model-provider.json"),
            provider_stamp: file_stamp(&dir.join("model-provider.json")),
            next_provider_check: Instant::now(),
            provider_revision: 0,
            model_activity: 0,
            provider_epoch: std::time::SystemTime::now(),
            model: model::status(&dir),
            probe_resources: model::resources,
            dir,
            running: None,
            workspace_queue: Default::default(),
            next_work_source: 0,
            next_account_source: 0,
            installing: None,
            probe: None,
            tools: Default::default(),
            checkpoint: Instant::now(),
            agent_folders: Default::default(),
            tool_loops: Default::default(),
            tool_out_tx,
            tool_out_rx,
            remote_waiters: Default::default(),
            incoming_tool_reqs: Vec::new(),
            tool_inflight: Default::default(),
        };
        host.reload_account_if_changed()?;
        Ok(host)
    }

    fn publish_device(&mut self, device: &DeviceProfile) {
        if let Ok(links) = &mut self.links {
            links.update_device(device);
        }
        self.device = device.clone();
        self.refresh_catalog();
    }

    fn refresh_catalog(&mut self) {
        if let (Some(sync), Some((_, owner)), Ok(chats)) =
            (&mut self.supabase, &self.account_user_key, &self.chats)
        {
            if let Ok(book) = chats.view(owner, "", 0) {
                sync.update_profiles(
                    &self.device.name,
                    onagents_network::directory::profiles(&book.agents),
                );
            }
        }
    }

    fn launch(&mut self, invocation: Invocation) {
        let Invocation {
            ticket,
            call,
            remaining,
        } = invocation;
        let provider = self.model_provider.active_provider();
        self.launch_with_provider(
            Worker::Workspace(ticket, Box::new(provider.clone())),
            call,
            remaining,
            provider,
        )
    }

    fn launch_with_provider(
        &mut self,
        worker: Worker,
        call: Call,
        remaining: Duration,
        provider_cfg: ModelProviderConfig,
    ) {
        let preview = matches!(worker, Worker::Workspace(..) | Worker::Conversation { .. });
        let model = self.dir.join(model::ACTIVE);
        let (output, partial) = watch::channel(String::new());
        let allowance = match &worker {
            Worker::Workspace(t, _) => {
                self.workspace_allowance(t.task_id(), provider_cfg.is_openai(), true)
            }
            _ => Ok(None),
        };
        let limited = allowance
            .as_ref()
            .ok()
            .and_then(|v| *v)
            .map(|s| Duration::from_secs(s.into()));
        let remaining = limited.map_or(remaining, |cap| remaining.min(cap));
        let reservation = allowance.and_then(|_| self.reserve_usage(&worker, &provider_cfg));
        let usage_id = reservation.as_ref().ok().copied();
        let adapter = worker.adapter_turn();
        let (limit_tx, limit_detail) = tokio::sync::oneshot::channel();
        let handle = tokio::spawn(async move {
            reservation?;
            let fut = async move {
                let mut send_part = |text: &str| {
                    if preview {
                        output.send_replace(text.to_owned());
                    }
                };
                if let Some((id, owner, agent, thread)) = adapter {
                    let result = super::connectors::prompt(
                        &id,
                        &owner,
                        &agent,
                        &thread,
                        &call.prompt,
                        Default::default(),
                    )
                    .await?;
                    return Ok((Delivered::Adapter(result), None));
                }
                if provider_cfg.is_openai() {
                    engine::infer_openai_measured(&provider_cfg, call, &mut send_part, |detail| {
                        let _ = limit_tx.send(detail);
                    })
                    .await
                    .map(|(reply, usage)| (Delivered::Inference(reply), usage))
                } else {
                    engine::infer(&model, call, provider_cfg.tuning, &mut send_part)
                        .await
                        .map(|reply| {
                            let usage = (
                                u64::from(reply.input_tokens),
                                u64::from(reply.output_tokens),
                            );
                            (Delivered::Inference(reply), Some(usage))
                        })
                }
            };
            tokio::time::timeout(remaining, fut).await.map_err(|_| {
                if limited.is_some() {
                    "预算暂停 · 本轮执行时限已到。"
                } else {
                    "已达到任务的 15 分钟执行上限。"
                }
            })?
        });
        self.model_activity += 1;
        self.running = Some(Run {
            worker,
            usage_id,
            limit_detail,
            partial,
            handle,
        });
        self.checkpoint = Instant::now();
    }

    fn conditions(&mut self, cmd: &Command) -> Environment {
        self.provider_conditions(cmd, &self.model_provider.active_provider())
    }

    fn provider_conditions(
        &mut self,
        cmd: &Command,
        provider: &ModelProviderConfig,
    ) -> Environment {
        (self.probe_resources)(&self.dir, &mut self.model);
        let bytes = if cmd.operation() == Operation::DownloadModel {
            model::SIZE - model::partial_size(&self.dir)
        } else {
            model::SIZE
        };
        Environment {
            installing: self.installing.as_ref().map(|i| i.activity_id.clone()),
            can_install: model::preflight(&self.model, bytes),
            can_run: if provider.is_openai() {
                if provider.is_openai_ready() {
                    Ok(())
                } else {
                    Err(model_hint::CONFIGURE.into())
                }
            } else if self.model.stage() != InstallStage::Ready || self.installing.is_some() {
                Err(model_hint::INSTALL.into())
            } else {
                model::preflight(&self.model, 0)
            },
        }
    }

    fn snapshot(&self, id: u32, offset: u32) -> Result<Snapshot, String> {
        let mut view = if let Some(Run {
            worker: Worker::Workspace(ticket, _),
            partial,
            ..
        }) = &self.running
        {
            self.harness
                .snapshot(id, offset, Some((*ticket, &partial.borrow())))?
        } else {
            self.harness.snapshot(id, offset, None)?
        };
        let mut model = self.model.clone();
        if let Some(i) = &self.installing {
            view.activity_id.clone_from(&i.activity_id);
            let (stage, bytes) = *i.progress.borrow();
            model.set_stage(stage);
            model.received = bytes;
        }
        view.capabilities = Some(HostCapabilities {
            inference: true,
            model_management: true,
            nearby_discovery: false,
            conversations: true,
            account_link: false,
            host_inspection: true,
            device_naming: true,
            harness_management: true,
            account_backup: true,
            model_control: true,
            scoped_tools: cfg!(target_os = "macos"),
            device_attachments: true,
            task_tools: true,
            device_only: true,
        });
        view.hosts = Some(self.directory());
        view.acp = Some(super::acp::description(
            &self.model_provider,
            &model,
            self.installing.is_some(),
        ));
        view.local_model = Some(model.clone());
        view.task_recipient = Some(self.task_recipient());
        view.inference_queue = Some(self.workspace_queue_view(id)?);
        view.inference_usage = self.harness.repository().inference_usage("")?;
        view.api_default = self.model_provider.is_openai();
        view.api_ready = self.model_provider.api_configured();
        if self.model_provider.is_openai() {
            let ready = self.model_provider.is_openai_ready();
            model.set_stage(if ready {
                InstallStage::Ready
            } else {
                InstallStage::Missing
            });
            model.name = format!("OpenAI 兼容 · {}", self.model_provider.model);
            model.error = if ready {
                String::new()
            } else {
                "请在「模型设置」中配置接口地址与模型名称。".into()
            };
        }
        view.model = Some(model);
        Ok(view)
    }

    fn directory(&self) -> HostDirectory {
        match &self.links {
            Ok(links) => {
                // Automatic pairing credentials and legacy controls stay inside AccountSync.
                let state = links.view();
                HostDirectory {
                    host_id: state.host_id,
                    role: state.role,
                    manager_id: state.manager_id,
                    peers: state.peers,
                    paused: state.paused,
                    ..Default::default()
                }
            }
            Err(message) => HostDirectory {
                notice: message.clone(),
                ..Default::default()
            },
        }
    }

    fn begin_install(
        &mut self,
        activity_id: String,
        source: Option<String>,
        grant: Option<tool_access::bookmark::Grant>,
    ) {
        self.model_activity += 1;
        self.model.error.clear();
        let offline = source.is_some();
        let initial = if offline {
            (InstallStage::Copying, 0)
        } else {
            (InstallStage::Downloading, model::partial_size(&self.dir))
        };
        let (output, progress) = watch::channel(initial);
        let dir = self.dir.clone();
        let handle = tokio::spawn(async move {
            // Pin the descriptor and release external access before any
            // verification or inference process can start. Errors drop it too.
            let input = source
                .map(|path| {
                    let path = if grant.is_some() {
                        tool_access::bookmark::selection_path(&path)
                    } else {
                        std::borrow::Cow::Borrowed(path.as_str())
                    };
                    model::open_import(std::path::Path::new(path.as_ref()), grant.is_some())
                })
                .transpose()?;
            drop(grant);
            model::install(&dir, input, |stage, n| {
                output.send_replace((stage, n));
            })
            .await
        });
        self.installing = Some(Installation {
            activity_id,
            offline,
            progress,
            handle,
        });
    }
    async fn cancel_install(&mut self) {
        if let Some(job) = self.installing.take() {
            self.model_activity += 1;
            job.handle.abort();
            let _ = job.handle.await;
            if job.offline {
                let _ = fs::remove_file(self.dir.join(model::IMPORT));
            }
            if self.model.stage() != InstallStage::Ready {
                self.model.received = model::partial_size(&self.dir);
            }
        }
    }

    async fn cancel_run(&mut self) {
        if let Some(run) = &self.running {
            match &run.worker {
                Worker::Conversation { job, .. } => {
                    self.tool_loops.remove(&chat_tools::conv_key(job.sequence));
                }
                Worker::Incoming { job, .. } => {
                    self.tool_loops.remove(&chat_tools::inbox_key(&job.request));
                }
                _ => {}
            }
        }
        if let Some(run) = self.running.take() {
            self.model_activity += 1;
            run.handle.abort();
            let _ = run.handle.await;
            match run.worker {
                Worker::Design { job, ticket } => {
                    let failure = self.harness.end_text(ticket, Err("已取消提问。".into()));
                    if let Ok(store) = &mut self.chats {
                        store.finish_design(&job, failure);
                    }
                }
                Worker::Incoming { job, ticket, .. } => {
                    let _ = self
                        .harness
                        .end_text(ticket, Err("已停止远端回复。".into()));
                    if let Ok(store) = &mut self.chats {
                        if let Err(error) = store.finish_incoming(&job, None) {
                            self.chats = Err(error);
                        }
                    }
                    self.next_chat_check = Instant::now();
                }
                Worker::Conversation { job, ticket } => {
                    let _ = self.harness.end_text(ticket, Err("已停止回复。".into()));
                    if let Ok(store) = &mut self.chats {
                        if let Err(error) = store.cancel(&job) {
                            self.chats = Err(error);
                        }
                    }
                }
                Worker::Workspace(..) => {}
            }
        }
    }

    fn effective_model_ready(&self) -> bool {
        if self.model_provider.is_openai() {
            self.model_provider.is_openai_ready()
        } else {
            self.model.stage() == InstallStage::Ready && self.installing.is_none()
        }
    }

    fn reload_provider_if_changed(&mut self) {
        if Instant::now() < self.next_provider_check {
            return;
        }
        self.next_provider_check = Instant::now() + Duration::from_secs(1);
        let stamp = file_stamp(&self.provider_path);
        if stamp == self.provider_stamp {
            return;
        }
        self.refresh_provider(stamp);
    }

    fn refresh_provider(&mut self, stamp: Option<(std::time::SystemTime, u64)>) {
        self.provider_stamp = stamp;
        let next = ModelProviderConfig::load(&self.provider_path);
        if next != self.model_provider {
            self.model_activity += 1;
            self.provider_revision = self.provider_revision.wrapping_add(1);
            self.model_provider = next;
        }
    }

    fn task_recipient(&self) -> TaskRecipient {
        self.recipient_for(&self.model_provider)
    }

    fn recipient_for(&self, provider: &ModelProviderConfig) -> TaskRecipient {
        // An opaque configuration revision, never derived from a credential,
        // URL or prompt. Restarting the Host also invalidates open dialogs.
        let revision = format!(
            "{}|{:?}|{}|{}|{}",
            self.device.id,
            self.provider_epoch,
            std::process::id(),
            self.provider_revision,
            provider.is_openai()
        );
        let external = provider.is_openai();
        let label = if external {
            reqwest::Url::parse(&provider.chat_url())
                .ok()
                .filter(|u| matches!(u.scheme(), "http" | "https") && u.has_host())
                .map(|u| u.origin().ascii_serialization())
                .unwrap_or_else(|| "未配置的模型接口".into())
        } else {
            "本机模型".into()
        };
        TaskRecipient {
            binding: format!("{:x}", Sha256::digest(revision)),
            label,
            external,
        }
    }

    fn check_task_recipient(&mut self, cmd: &Command) -> Result<(), String> {
        if !cmd.operation().may_run_task() {
            return Ok(());
        }
        // Read through the periodic cache before touching a selected file.
        // Atomic replacements can keep the same mtime and byte length.
        self.refresh_provider(file_stamp(&self.provider_path));
        let required = cmd.tools.is_some()
            || (cmd.operation() == Operation::Approve && self.model_provider.is_openai());
        if (required || !cmd.expected_recipient.is_empty())
            && cmd.expected_recipient != self.task_recipient().binding
        {
            return Err("模型接收方已变化或客户端版本过旧，请刷新并核对接收方后重试。".into());
        }
        Ok(())
    }

    async fn refresh_account(&mut self) -> Result<(), String> {
        let previous = self.account_user_key.clone();
        let result = self.reload_account_if_changed();
        if previous != self.account_user_key {
            if let Some((_, owner)) = previous {
                if matches!(
                    self.running.as_ref().map(|r| &r.worker),
                    Some(
                        Worker::Conversation { .. }
                            | Worker::Incoming { .. }
                            | Worker::Design { .. }
                    )
                ) {
                    self.cancel_run().await;
                }
                if let Ok(store) = &mut self.chats {
                    store.stop_account_goals(&owner)?;
                }
            }
        }
        result
    }

    /// Hot-swap AccountSync when an external session file is written (for
    /// example after UI login) without restarting Host or touching Harness.
    fn reload_account_if_changed(&mut self) -> Result<(), String> {
        let stamp = file_stamp(&self.account_path);
        if stamp == self.account_stamp && Instant::now() < self.next_account_check {
            return Ok(());
        }
        self.next_account_check = Instant::now() + Duration::from_secs(1);
        let changed = stamp != self.account_stamp;
        self.account_stamp = stamp;
        let session = SessionFile::load(&self.account_path).ok();
        let key = session.as_ref().map(session_key);
        // Rotating credentials for the same project/user must not interrupt work.
        if key == self.account_user_key && (key.is_none() || self.supabase.is_some()) {
            if changed {
                self.bridge_sync.reconnect();
                self.refresh_catalog();
            }
            return Ok(());
        }

        // Tear down A *before* opening B, including when B's setup fails.
        self.clear_adapters();
        self.tools = Default::default();
        self.supabase = None;
        self.links = Err("请先使用 GitHub 登录。".into());
        self.account_user_key = None;
        self.agent_folders.clear();
        self.tool_loops.clear();
        self.bridge_sync.reset_account();
        self.task_copies = Default::default();
        if let Ok(store) = &mut self.chats {
            store.clear_account_controls()?;
        }
        self.next_chat_check = Instant::now();
        self.last_continuation_notice.clear();
        self.harness.repository().set_sync_scope("")?;
        if let (Some(session), Some(key)) = (session, key) {
            let scope = sync_scope(&key);
            self.links = HostStore::open_account(&self.dir.join("hosts.sqlite3"), &scope)
                .and_then(|storage| Links::open(Box::new(storage), &self.device));
            let Ok(links) = self.links.as_ref() else {
                // Keep the local workspace available when the device key is unreadable.
                return Ok(());
            };
            if let Ok(sync) = AccountSync::open(
                links,
                &self.device,
                session,
                &self.account_path,
                SyncConfig {
                    stun_servers: stun_servers(
                        std::env::var_os("ONAGENTS_STUN_SERVERS").as_deref(),
                        &key.0,
                    ),
                    relay_pubkey: Some(self.bridge_sync.relay_public_key_b64()),
                    ..SyncConfig::default()
                },
            ) {
                self.harness.repository().set_sync_scope(&scope)?;
                let policy = self
                    .harness
                    .repository()
                    .task_sync_policy()?
                    .ok_or("无法读取本机的任务同步设置。")?;
                self.bridge_sync.set_task_sync(policy.enabled);
                self.supabase = Some(sync);
                self.account_user_key = Some(key);
            }
        }
        self.refresh_catalog();
        Ok(())
    }

    pub fn handle_sync_rpc(
        &mut self,
        req: &serde_json::Value,
    ) -> Result<serde_json::Value, String> {
        let method = req.get("method").and_then(|x| x.as_str()).unwrap_or("");
        let params = req.get("params").unwrap_or(req);
        // Check the file on the read path too, including within one tick of logout.
        let current = SessionFile::load(&self.account_path)
            .ok()
            .as_ref()
            .map(session_key);
        if current.is_none() || current != self.account_user_key || self.supabase.is_none() {
            return match method {
                "status" => Ok(serde_json::json!({
                    "online": false,
                    "session_pushes": 0,
                    "device_only": true,
                    "live_connected": false,
                    "live_state": "signed_out",
                    "live_error": "",
                    "confirmed_routes": {},
                    "task_sync_enabled": false,
                })),
                "list_remote_sessions" | "list_remote_session_events" => Ok(serde_json::json!([])),
                _ => Err("请先使用 GitHub 登录。".into()),
            };
        }
        if !self.bridge_sync.task_sync_enabled() {
            match method {
                "list_remote_sessions" | "list_remote_session_events" => {
                    return Ok(serde_json::json!([]))
                }
                "send_peer_continuation" => return Err("本机已关闭任务同步。".into()),
                _ => {}
            }
        }
        match method {
            "status" => {
                let (live_state, live_error) = self.bridge_sync.live_status();
                let mut iroh_ready_devices = Vec::new();
                if let Some(sync) = &self.supabase {
                    let roster = sync.directory();
                    if roster.ready && !roster.sync_paused {
                        for peer in roster.devices {
                            if sync.iroh_ready(&peer.host_id) {
                                iroh_ready_devices.push(peer.id);
                            }
                        }
                    }
                }
                let peer_keys: std::collections::BTreeMap<String, String> =
                    self.peer_public_key_map();
                Ok(serde_json::json!({
                    "online": self.supabase.is_some(),
                    "device_uuid": self.bridge_sync.device_uuid,
                    "relay_public_key_b64": self.bridge_sync.relay_public_key_b64(),
                    "task_sync_enabled": self.bridge_sync.task_sync_enabled(),
                    "session_pushes": self.bridge_sync.session_pushes,
                    "session_events_pulled": self.bridge_sync.session_events_pulled,
                    "last_error": self.bridge_sync.last_error,
                    "pending_continuations": self.harness.repository().pending_followups()?,
                    "device_only": true,
                    "live_connected":live_state == "connected",
                    "live_state": live_state,
                    "live_error": live_error,
                    "confirmed_routes":self.bridge_sync.confirmed_routes(),
                    "iroh_ready_devices":iroh_ready_devices,
                    "transport":"iroh",
                    "iroh_endpoint_id":self.supabase.as_ref().and_then(AccountSync::iroh_endpoint_id),
                    "last_continuation_notice": self.last_continuation_notice,
                    "peer_public_keys": peer_keys,
                }))
            }
            "list_remote_sessions" => {
                let limit = params
                    .get("limit")
                    .and_then(|x| x.as_u64())
                    .unwrap_or(100)
                    .clamp(1, 200) as usize;
                let rows = self.harness.repository().list_remote_sessions(limit)?;
                serde_json::to_value(rows).map_err(|_| "序列化会话列表失败。".into())
            }
            "list_remote_session_events" => {
                let suid = params
                    .get("session_uid")
                    .and_then(|x| x.as_str())
                    .unwrap_or("");
                if suid.is_empty() || suid.len() > 128 {
                    return Err("session_uid 无效。".into());
                }
                let limit = params
                    .get("limit")
                    .and_then(|x| x.as_u64())
                    .unwrap_or(200)
                    .clamp(1, 500) as usize;
                let rows = self
                    .harness
                    .repository()
                    .list_remote_session_events(suid, limit)?;
                serde_json::to_value(rows).map_err(|_| "序列化会话事件失败。".into())
            }
            "send_peer_continuation" => {
                let suid = params
                    .get("session_uid")
                    .and_then(|x| x.as_str())
                    .unwrap_or("");
                let text = params.get("text").and_then(|x| x.as_str()).unwrap_or("");
                if suid.is_empty() || suid.len() > 128 {
                    return Err("session_uid 无效。".into());
                }
                let remote_owner = self
                    .harness
                    .repository()
                    .list_remote_sessions(500)?
                    .into_iter()
                    .find(|s| s.session_uid == suid)
                    .map(|s| s.origin_device_id);
                if let Some(owner) = remote_owner {
                    if self.bridge_sync.device_uuid.as_deref() != Some(owner.as_str()) {
                        if !self.supabase.as_ref().is_some_and(|s| {
                            let view = s.directory();
                            view.ready && view.devices.iter().any(|d| d.id == owner)
                        }) {
                            return Err("请先核对原设备的账号目录。".into());
                        }
                        let id = self
                            .harness
                            .repository()
                            .queue_task_followup(suid, &owner, text)?;
                        self.next_chat_check = Instant::now();
                        return Ok(serde_json::json!({"routed":"device","envelope_id":id}));
                    }
                }
                self.harness.repository().queue_local_followup(suid, text)?;
                self.pump_continuations();
                Ok(serde_json::json!({ "routed": "local" }))
            }
            _ => Err(format!("未知的同步接口方法：{method}")),
        }
    }

    fn peer_public_key_map(&self) -> std::collections::BTreeMap<String, String> {
        self.bridge_sync.peer_pubkey_snapshot()
    }

    pub fn stopping(&self) -> bool {
        self.harness.stopping()
    }

    pub async fn shutdown(&mut self) -> Result<(), String> {
        self.tools = Default::default();
        self.cancel_run().await;
        self.cancel_install().await;
        self.task_copies = Default::default();
        self.supabase = None;
        self.bridge_sync.reset_account();
        self.links = Err("本机服务已停止。".into());
        self.harness.shutdown()
    }

    pub async fn tick(&mut self) -> Result<(), String> {
        self.refresh_account().await?;
        self.reap_tools().await?;
        self.reload_provider_if_changed();
        let model_ready_for_links = self.effective_model_ready();
        if let (Some(sync), Ok(links)) = (&mut self.supabase, &mut self.links) {
            links.set_model_ready(model_ready_for_links);
            links.tick().await;
            sync.update_activity(super::activity::current(
                self.running.is_some() || self.installing.is_some(),
            ));
            sync.tick(links);
        }
        if self
            .running
            .as_ref()
            .is_some_and(|r| r.handle.is_finished())
        {
            let mut run = self.running.take().unwrap();
            self.model_activity += 1;
            let result = run
                .handle
                .await
                .unwrap_or_else(|_| Err("推理进程意外退出。".into()))
                .and_then(|(reply, usage)| {
                    if let (Some(id), Some((input, output))) = (run.usage_id, usage) {
                        self.harness
                            .repository()
                            .complete_usage(id, input, output)?;
                    }
                    Ok(reply)
                });
            match run.worker {
                Worker::Design { job, ticket } => {
                    let result = self.end_chat_delivery(ticket, result);
                    if let Ok(store) = &mut self.chats {
                        store.finish_design(&job, result);
                    }
                }
                Worker::Incoming { job, ticket, .. } => {
                    let result = self.end_chat_delivery(ticket, result);
                    if !self.handle_tool_incoming_result(&job, result.clone()) {
                        if let Ok(store) = &mut self.chats {
                            if let Err(error) = store.finish_incoming(&job, result.as_deref().ok())
                            {
                                self.chats = Err(error);
                            }
                        }
                    }
                    self.next_chat_check = Instant::now();
                }
                Worker::Conversation { job, ticket } => {
                    let result = self.end_chat_delivery(ticket, result);
                    let detail = if job.thread.starts_with("agent/")
                        && result.as_deref().err().map(String::as_str)
                            == Some(model_hint::RATE_LIMIT)
                    {
                        run.limit_detail.try_recv().ok()
                    } else {
                        None
                    };
                    if !self.handle_tool_conversation_result(&job, result.clone()) {
                        if let Ok(store) = &mut self.chats {
                            if let Err(error) = store.finish(&job, result) {
                                self.chats = Err(error);
                            }
                        }
                    }
                    // Both ordinary replies and the tool loop have now resolved
                    // the same message. Keep diagnostics out of its body.
                    if let (Ok(store), Some(detail)) = (&self.chats, detail) {
                        if store.record_rate_limit(&job, &detail).is_err() {
                            eprintln!("未能保存本机限流诊断。");
                        }
                    }
                }
                Worker::Workspace(ticket, provider) => {
                    let result = Delivered::native(result);
                    if result
                        .as_ref()
                        .is_err_and(|e| e == "预算暂停 · 本轮执行时限已到。")
                    {
                        self.harness
                            .repository()
                            .pause_workspace_timeout(ticket.task_id())?;
                    }
                    if let Some(inv) = self.harness.advance(ticket, result)? {
                        // A hot reload applies only to the next generation. An
                        // active grant must never cross provider boundaries.
                        let cfg = (*provider).clone();
                        self.launch_with_provider(
                            Worker::Workspace(inv.ticket, provider),
                            inv.call,
                            inv.remaining,
                            cfg,
                        );
                    }
                }
            }
        } else if self.running.is_some() && self.checkpoint.elapsed() > Duration::from_secs(2) {
            self.harness.checkpoint()?;
            self.checkpoint = Instant::now();
        }
        if self
            .installing
            .as_ref()
            .is_some_and(|i| i.handle.is_finished())
        {
            let job = self.installing.take().unwrap();
            self.model_activity += 1;
            let staged = self.dir.join(if job.offline {
                model::IMPORT
            } else {
                model::PART
            });
            let result = job
                .handle
                .await
                .unwrap_or_else(|_| Err("安装进程意外退出。".into()))
                .and_then(|_| {
                    fs::rename(&staged, self.dir.join(model::ACTIVE))
                        .and_then(|_| fs::File::open(&self.dir)?.sync_all())
                        .map_err(|_| "模型未能启用。请检查磁盘权限。".to_owned())
                });
            match result {
                Ok(()) => {
                    self.model.set_stage(InstallStage::Ready);
                    self.model.received = model::SIZE;
                    self.model.error.clear();
                    if job.offline {
                        let _ = fs::remove_file(self.dir.join(model::PART));
                    }
                }
                Err(error) => {
                    if job.offline {
                        let _ = fs::remove_file(staged);
                    }
                    self.model.error = error;
                    if self.model.stage() != InstallStage::Ready {
                        self.model.received = model::partial_size(&self.dir);
                    }
                }
            }
        }
        if let (Some(sync), Some(key)) = (&self.supabase, &self.account_user_key) {
            self.bridge_sync.tick(sync, key, &self.account_path);
        }
        self.task_copies.poll(
            self.harness.repository(),
            self.bridge_sync.device_uuid.as_deref(),
        );
        if let Err(reason) = self.process_mail().await {
            self.bridge_sync.last_error = reason;
        }
        // Each source keeps its own ordering. After admission, the next idle
        // slot starts at the following source, even when new jobs keep arriving.
        self.pump_chat_tools().await;
        let tools_busy = !self.tool_loops.is_empty();
        let first = self.next_work_source;
        for offset in 0..3 {
            let source = (first + offset) % 3;
            let free = self.running.is_none() && self.installing.is_none() && !tools_busy;
            match source {
                0 => {
                    if !tools_busy {
                        self.pump_workspace_queue()?;
                    }
                }
                1 => {
                    if free && !self.workspace_queue.is_empty() {
                        self.next_chat_check = Instant::now();
                    }
                    if let Err(reason) = self.pump_account_chat().await {
                        self.bridge_sync.last_error = reason;
                    }
                }
                2 if free => self.pump_continuations(),
                _ => {}
            }
            if free && self.running.is_some() {
                self.next_work_source = (source + 1) % 3;
            }
        }
        Ok(())
    }

    async fn conversation(
        &mut self,
        op: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<Reply, String> {
        if self.stopping() {
            return Err("本机服务正在停止。".into());
        }
        // Scope each read and write to the current login, including the
        // subsecond interval before the account worker sees a logout.
        let session =
            SessionFile::load(&self.account_path).map_err(|_| "请先使用 GitHub 登录。")?;
        if self.account_user_key.as_ref() != Some(&session_key(&session)) {
            self.next_account_check = Instant::now();
            self.refresh_account().await?;
        }
        if session.user_id != op.owner {
            return Err("会话所属账户已切换，请重新登录。".into());
        }
        self.chats
            .as_ref()
            .map_err(Clone::clone)?
            .resume_before_send(op)?;
        if op.action() == ConversationAction::SearchChat {
            let directory = self.group_directory()?;
            let view = self
                .chats
                .as_ref()
                .map_err(Clone::clone)?
                .search_chat(op, &directory)?;
            return Ok(Reply {
                version: PROTOCOL_VERSION,
                conversation: Some(view),
                ..Default::default()
            });
        }
        // A user can send immediately after changing the active provider,
        // before the background timer reloads the file. Show and use the same
        // new profile, without retargeting any in-flight generation.
        if matches!(
            op.action(),
            ConversationAction::ReadChat | ConversationAction::SendChat
        ) {
            let stamp = file_stamp(&self.provider_path);
            if stamp != self.provider_stamp {
                self.refresh_provider(stamp);
            }
        }
        if op.action() == ConversationAction::SaveAgent && op.edit_tuning {
            self.refresh_provider(file_stamp(&self.provider_path));
            let agent = op.agent.as_ref().ok_or("请选择智能体。")?;
            if agent.tuning.is_some() && self.chat_provider(agent).tuning.is_none() {
                return Err("当前模型或参数范围已更改，请重新选择推理参数。".into());
            }
        }
        if op.action() == ConversationAction::SendCitation && op.thread.starts_with("agent/") {
            self.refresh_provider(file_stamp(&self.provider_path));
            let selection = op.citation.as_ref().ok_or("请先核对引用内容。")?;
            let agent = self
                .chats
                .as_ref()
                .map_err(Clone::clone)?
                .private_agent(&op.owner, &op.thread)?;
            if self.agent_recipient(&agent).binding != selection.recipient {
                return Err("模型接收方已变更，请重新预览引用。".into());
            }
        }
        if let Some(selection) = &op.fact_selection {
            self.refresh_provider(file_stamp(&self.provider_path));
            let agent = self
                .chats
                .as_ref()
                .map_err(Clone::clone)?
                .private_agent(&op.owner, &op.thread)?;
            let shown = self.agent_recipient(&agent);
            if op.action() != ConversationAction::SendChat
                || agent.revision != selection.agent_revision
                || shown.binding != selection.recipient
            {
                return Err("智能体或模型接收方已变更，请重新确认本次选择的记忆。".into());
            }
        }
        let bound = self.account_user_key.as_ref() == Some(&session_key(&session))
            && self.supabase.is_some();
        self.task_copies.poll(
            self.harness.repository(),
            self.bridge_sync.device_uuid.as_deref(),
        );
        let handled = if op.action() == ConversationAction::DecideAgentTool {
            self.decide_agent_tool(op)?;
            true
        } else if matches!(
            op.action(),
            ConversationAction::CheckTaskCopies | ConversationAction::DeleteTaskCopies
        ) {
            let transport = self
                .supabase
                .as_ref()
                .filter(|_| bound)
                .ok_or("请确认当前账号和设备。")?;
            self.task_copies.request(
                op,
                id,
                self.harness.repository(),
                self.bridge_sync.device_uuid.as_deref(),
                transport,
            )?;
            true
        } else if op.action() == ConversationAction::SetTaskSync {
            if self.task_copies.busy() {
                return Err("正在核对云端副本，请稍后再调整任务同步。".into());
            }
            let requested = op.task_sync.as_ref().ok_or("缺少任务同步设置。")?;
            if !bound || requested.enabled != op.confirm_task_upload || !op.thread.is_empty() {
                return Err("请在本机确认账号和任务同步范围。".into());
            }
            let policy = self
                .harness
                .repository()
                .set_task_sync(requested, id, digest)?;
            self.task_copies = Default::default();
            self.bridge_sync.set_task_sync(policy.enabled);
            if !policy.enabled {
                self.last_continuation_notice.clear();
            }
            true
        } else {
            self.review_goal(op, id, digest).await? || self.account_chat(op, id, digest)?
        };
        if !handled && op.action == ConversationAction::CancelReply as i32 {
            let key = chat_tools::conv_key(op.pending);
            if let Some(entry) = self.tool_loops.remove(&key) {
                self.cancel_loop_job(entry).await?;
            } else {
                let matches = matches!(&self.running, Some(Run {
                    worker: Worker::Conversation{job,..}, ..
                }) if job.owner == op.owner && job.thread == op.thread && job.sequence == op.pending);
                if !matches {
                    return Err("这条回复已结束。".into());
                }
                self.cancel_run().await;
            }
        } else if !handled {
            let available =
                self.running.is_none() && self.installing.is_none() && self.tool_loops.is_empty();
            let directory = if matches!(
                op.action(),
                ConversationAction::SendCitation
                    | ConversationAction::UpdateChatResume
                    | ConversationAction::SaveDraft
                    | ConversationAction::SendChat
                    | ConversationAction::StartGoal
                    | ConversationAction::ReviseGoal
                    | ConversationAction::AcceptGoal
                    | ConversationAction::StopGoal
                    | ConversationAction::AdjustGoal
            ) || op.thread.starts_with("group/")
                && matches!(
                    op.action(),
                    ConversationAction::SaveGroup
                        | ConversationAction::SetGroupMemory
                        | ConversationAction::SetGroupMemoEnabled
                        | ConversationAction::SaveGroupMemoMain
                        | ConversationAction::SaveGroupMemoWork
                        | ConversationAction::SaveAgentToolPolicy
                        | ConversationAction::TransferGroup
                ) {
                self.next_chat_check = Instant::now();
                self.group_directory()?
            } else {
                Default::default()
            };
            let mut clean;
            let mut selection = None;
            let op = if op.action() == ConversationAction::SaveAgentToolPolicy
                && !op.agent_directory_bookmark.is_empty()
            {
                let policy = op.tool_policy.as_ref().ok_or("缺少工具配置")?;
                let path = tool_access::bookmark::selection_path(&policy.root_dir);
                let _grant = tool_access::bookmark::resolve(&op.agent_directory_bookmark, &path)?;
                if !std::path::Path::new(path.as_ref()).is_dir() {
                    return Err("请选择可访问的目录。".into());
                }
                clean = op.clone();
                selection = Some((
                    policy.root_dir.clone(),
                    std::mem::take(&mut clean.agent_directory_bookmark),
                ));
                &clean
            } else {
                op
            };
            let job = self
                .chats
                .as_mut()
                .map_err(|e| e.clone())?
                .apply_with_directory(op, id, digest, available, &directory)?;
            if op.action() == ConversationAction::SaveAgentToolPolicy {
                self.refresh_agent_tool_policy(&op.owner, &op.thread)?;
                if let Some(folder) = selection {
                    self.agent_folders.insert(op.thread.clone(), folder);
                } else if let Some(policy) = &op.tool_policy {
                    if !policy.enabled
                        || !policy.target_device_id.is_empty()
                        || self
                            .agent_folders
                            .get(&op.thread)
                            .is_some_and(|(path, _)| path != &policy.root_dir)
                    {
                        self.agent_folders.remove(&op.thread);
                    }
                }
            }
            if matches!(
                op.action(),
                ConversationAction::StopGoal | ConversationAction::AdjustGoal
            ) {
                self.abort_stopped_chat().await?;
            }
            if op.action() == ConversationAction::SaveAgent {
                self.refresh_catalog();
            }
            if let Some(job) = job {
                self.launch_workbench_chat(job)?;
            }
        }
        let mut view = self.chats.as_ref().map_err(Clone::clone)?.view_for(op)?;
        if op.action() != ConversationAction::SourceFact && op.goal_id.is_empty() {
            view.chat_resume = Some(
                self.chats
                    .as_ref()
                    .map_err(Clone::clone)?
                    .resume_view(&op.owner, &op.thread)?,
            );
        }
        if let Some(facts) = view.facts.as_mut() {
            let agent = view
                .agents
                .iter()
                .find(|a| op.thread.strip_prefix("agent/") == Some(a.id.as_str()))
                .ok_or("无法核对记忆所属的智能体。")?;
            facts.recipient = Some(self.agent_recipient(agent));
        }
        if let Some(Run {
            worker: Worker::Conversation { job, .. },
            partial,
            ..
        }) = &self.running
        {
            if job.owner == op.owner && job.thread == op.thread && job.sequence == view.pending {
                view.partial = partial.borrow().clone();
            }
        }
        let mounts = self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .mounted_harnesses(&op.owner)?;
        view.harness_count = 1 + mounts.len() as u32;
        if !mounts.is_empty() {
            let installed = super::connectors::installed();
            view.available_harnesses = mounts
                .into_iter()
                .filter_map(|(id, enabled)| (enabled && installed.contains(&id)).then_some(id))
                .collect();
        }
        view.model_options = Some(self.model_provider.model_options());
        view.supports_inference_queue = true;
        view.group_queue = self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .group_inference_queue(&op.owner)?;
        if let Some(key) = &self.account_user_key {
            view.inference_usage = self
                .harness
                .repository()
                .inference_usage(&sync_scope(key))?;
        }
        view.device_only = true;
        view.supports_search = true;
        view.supports_goal_review = true;
        view.supports_memo = true;
        view.supports_agent_tools = true;
        view.supports_tool_approval = true;
        view.tool_approval = self.pending_agent_tool(&op.owner, &op.thread);
        if bound {
            view.task_sync = self.harness.repository().task_sync_policy()?;
            view.task_copies = Some(self.task_copies.snapshot(self.harness.repository())?);
        }
        view.supports_account_visibility = true;
        view.supports_remote_settings = true;
        view.account_directory = Some(
            self.supabase
                .as_ref()
                .filter(|_| self.account_user_key.as_ref() == Some(&session_key(&session)))
                .map(AccountSync::directory)
                .unwrap_or_default(),
        );
        Ok(Reply {
            version: PROTOCOL_VERSION,
            conversation: Some(view),
            ..Default::default()
        })
    }

    pub async fn handle(&mut self, request: &Request) -> Result<Reply, String> {
        request.reject_legacy_pairing()?;
        self.refresh_account().await?;
        let cmd = request.command();
        if let Some((op, digest)) = request.device_models()? {
            return self.manage_models(op, &cmd.command_id, digest);
        }
        if let Some(op) = request.attachment()? {
            return self.attachment_request(op, &cmd.command_id).await;
        }
        if let Some(op) = request.tool_access()? {
            return self.tool_request(op, &cmd.command_id).await;
        }
        if let Some((op, digest)) = request.harness()? {
            return self.manage_harnesses(op, &cmd.command_id, digest).await;
        }
        if let Some(op) = request.archive()? {
            return self.account_backup(op).await;
        }
        if cmd.operation() == Operation::InferenceQueue || cmd.queue_control.is_some() {
            return self.control_workspace_queue(request);
        }
        if cmd.execution_limits.is_some() {
            return self.enqueue_workspace(request);
        }
        if !cmd.command_id.is_empty() && self.harness.repository().is_queued_id(&cmd.command_id)? {
            return Err("该命令编号已用于执行队列。".into());
        }
        if cmd.task_id > 0 && cmd.operation().may_run_task() {
            self.refresh_provider(file_stamp(&self.provider_path));
            self.workspace_allowance(cmd.task_id, self.model_provider.is_openai(), false)?;
        }

        if let Some((op, digest)) = request.device_name()? {
            let session = SessionFile::load(&self.account_path).map_err(|_| "请先登录。")?;
            if self.stopping()
                || session.user_id != op.owner
                || self.account_user_key.as_ref() != Some(&session_key(&session))
            {
                return Err("账号或设备连接已变化，请刷新后重试。".into());
            }
            let directory = self
                .supabase
                .as_ref()
                .ok_or("设备目录未连接。")?
                .directory();
            let result = self.chats.as_mut().map_err(|e| e.clone())?.device_name(
                op,
                &cmd.command_id,
                digest,
                &directory,
            )?;
            if op.action() != DeviceNameAction::CheckDeviceName {
                self.next_chat_check = Instant::now();
            }
            return Ok(Reply {
                version: PROTOCOL_VERSION,
                device_name: Some(result),
                ..Default::default()
            });
        }
        if let Some((op, digest)) = request.inspection()? {
            return self.inspect(op, &cmd.command_id, digest);
        }
        if let Some((op, digest)) = request.conversation()? {
            return self.conversation(op, &cmd.command_id, digest).await;
        }
        self.check_task_recipient(cmd)?;
        let env = self.conditions(cmd);
        let grant = models::import_grant(request)?;
        let Dispatch {
            selected: id,
            offset,
            action,
        } = request.submit(&mut self.harness, env)?;
        match action {
            Action::None => {}
            Action::Infer(invocation) => self.launch(invocation),
            Action::Cancel => self.cancel_run().await,
            Action::Install {
                activity_id,
                source,
            } => self.begin_install(activity_id, source, grant),
            Action::CancelInstall => self.cancel_install().await,
            Action::Stop => {
                self.cancel_run().await;
                self.cancel_install().await;
            }
        }
        Ok(Reply {
            version: PROTOCOL_VERSION,
            stopping: self.harness.stopping(),
            snapshot: if self.harness.stopping() {
                None
            } else {
                let view = self.snapshot(id, offset)?;
                if cmd.operation() == Operation::RenameDevice {
                    if let Some(device) = &view.device {
                        self.publish_device(device);
                    }
                }
                Some(view)
            },
            ..Default::default()
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stun_defaults_only_when_unset_and_custom_nodes_replace_them() {
        let project = "https://example.invalid";
        assert_eq!(
            stun_servers(None, project),
            [
                "stun.cloudflare.com:3478",
                "stun3.l.google.com:19302",
                "stun.miwifi.com:3478"
            ]
        );
        for disabled in ["", " , , "] {
            assert!(stun_servers(Some(disabled.as_ref()), project).is_empty());
        }
        assert_eq!(
            stun_servers(
                Some(" 127.0.0.1:3478, , host.example:3479 ".as_ref()),
                project
            ),
            ["127.0.0.1:3478", "host.example:3479"]
        );
        let nodes = "a:1,b:2,c:3,d:4,e:5,f:6,g:7,h:8,i:9";
        assert_eq!(stun_servers(Some(nodes.as_ref()), project).len(), 8);
        let local = "http://127.0.0.1:54321";
        assert!(stun_servers(None, local).is_empty());
        assert_eq!(
            stun_servers(Some("127.0.0.1:3478".as_ref()), local),
            ["127.0.0.1:3478"]
        );
    }

    fn write_session(path: &std::path::Path, rt: &str, at: &str) {
        let s = SessionFile {
            provider: onagents_network::account::LoginProvider::Github,
            supabase_url: "http://127.0.0.1:9".into(),
            anon_key: "key".into(),
            refresh_token: rt.into(),
            access_token: at.into(),
            expires_at: (std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_secs() as i64)
                + 3600,
            user_id: "00000000-0000-0000-0000-000000000001".into(),
        };
        s.save(path).unwrap();
    }

    #[tokio::test]
    async fn stale_grants_fail_before_the_next_periodic_reload_even_for_key_only_changes() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        let initial = host.task_recipient();
        let mut approve = Command {
            operation: Operation::Approve.into(),
            expected_recipient: initial.binding,
            ..Default::default()
        };
        let provider = r#"{"mode":"openai","base_url":"https://u:p@example.org:444/private?api=hidden","api_key":"test-key","model":"a"}"#;
        fs::write(&host.provider_path, provider).unwrap();
        host.next_provider_check = Instant::now() + Duration::from_secs(30);
        assert!(host.check_task_recipient(&approve).is_err());
        let new = host.snapshot(0, 0).unwrap().task_recipient.unwrap();
        assert_eq!(new.label, "https://example.org:444");
        assert!(new.external);
        approve.expected_recipient = new.binding;
        host.check_task_recipient(&approve).unwrap();
        fs::write(
            &host.provider_path,
            provider.replace("test-key", "next-key"),
        )
        .unwrap();
        assert!(host.check_task_recipient(&approve).is_err());
        for op in [
            Operation::Retry,
            Operation::SubmitInput,
            Operation::Revise,
            Operation::Start,
        ] {
            approve.set_operation(op);
            assert!(host.check_task_recipient(&approve).is_err());
        }
        approve.set_operation(Operation::Approve);
        approve.expected_recipient.clear();
        assert!(host.check_task_recipient(&approve).is_err());
        approve.set_operation(Operation::Start);
        host.check_task_recipient(&approve).unwrap();
        approve.tools = Some(TaskTools {
            calculation: true,
            documents: false,
        });
        assert!(host.check_task_recipient(&approve).is_err());
        approve.expected_recipient = host.task_recipient().binding;
        host.check_task_recipient(&approve).unwrap();
    }

    #[tokio::test]
    async fn model_provider_file_hot_reloads_and_enables_openai_without_gguf() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        assert!(host.model_provider.is_openai());
        let custom = r#"{"mode":"openai","base_url":"http://127.0.0.1:12345/v1","api_key":"k","model":"my-model"}"#;
        fs::write(&host.provider_path, custom).unwrap();
        host.next_provider_check = Instant::now();
        host.reload_provider_if_changed();
        assert_eq!(host.model_provider.model, "my-model");
        assert_eq!(host.model_provider.api_key, "k");
        assert!(
            host.effective_model_ready(),
            "openai mode ready without local GGUF"
        );
        fs::write(
            &host.provider_path,
            r#"{"mode":"local_gguf","base_url":"","model":""}"#,
        )
        .unwrap();
        host.next_provider_check = Instant::now();
        host.reload_provider_if_changed();
        assert!(!host.model_provider.is_openai());
        assert!(
            !host.effective_model_ready(),
            "local_gguf without model file not ready"
        );
    }

    #[tokio::test]
    async fn tuning_survives_reopen_but_stale_model_edits_fail_before_a_profile_write() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        write_session(&host.account_path, "rt", "at");
        let owner = "00000000-0000-0000-0000-000000000001";
        let mut device = ModelProviderConfig {
            api_key: "test".into(),
            base_url: "http://127.0.0.1:9/v1".into(),
            model: "fixture-first".into(),
            ..Default::default()
        };
        fs::write(&host.provider_path, serde_json::to_vec(&device).unwrap()).unwrap();
        host.refresh_provider(file_stamp(&host.provider_path));
        let mut tuning = host
            .model_provider
            .model_options()
            .api
            .unwrap()
            .initial
            .unwrap();
        tuning.max_output = 256;
        let mut cmd = ConversationCommand {
            action: ConversationAction::SaveAgent.into(),
            edit_tuning: true,
            owner: owner.into(),
            thread: "agent/one".into(),
            agent: Some(ChatAgent {
                id: "one".into(),
                role: "编辑".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: "小棠".into(),
                    instructions: "只回复一句话。".into(),
                    avatar: 1,
                }),
                tuning: Some(tuning.clone()),
                ..Default::default()
            }),
            ..Default::default()
        };
        let saved = host
            .conversation(&cmd, "create", &[1; 32])
            .await
            .unwrap()
            .conversation
            .unwrap();
        assert_eq!(saved.agents[0].tuning.as_ref(), Some(&tuning));
        drop(host);
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        let read = |host: &Host| {
            host.chats
                .as_ref()
                .unwrap()
                .private_agent(owner, "agent/one")
                .unwrap()
        };
        assert_eq!(
            host.chat_provider(&read(&host)).tuning.unwrap().max_output,
            256
        );
        device.model = "fixture-next".into();
        fs::write(&host.provider_path, serde_json::to_vec(&device).unwrap()).unwrap();
        cmd.agent.as_mut().unwrap().revision = 1;
        cmd.agent.as_mut().unwrap().role = "新角色".into();
        let error = host
            .conversation(&cmd, "stale", &[2; 32])
            .await
            .unwrap_err();
        assert!(error.contains("当前模型"));
        assert_eq!(read(&host).role, "编辑");
        assert!(host.chat_provider(&read(&host)).tuning.is_none());
        cmd.agent.as_mut().unwrap().tuning = None;
        host.conversation(&cmd, "reset", &[3; 32]).await.unwrap();
        assert!(read(&host).tuning.is_none());
        assert_eq!(read(&host).revision, 2);
    }

    #[tokio::test]
    async fn private_fact_grant_uses_agent_override_and_fails_before_journaling_a_stale_send() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        write_session(&host.account_path, "rt", "at");
        let owner = "00000000-0000-0000-0000-000000000001";
        let mut cmd = ConversationCommand {
            action: ConversationAction::SaveAgent.into(),
            owner: owner.into(),
            thread: "agent/one".into(),
            agent: Some(ChatAgent {
                id: "one".into(),
                role: "编辑".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: "小棠".into(),
                    instructions: "只回复一句话。".into(),
                    avatar: 1,
                }),
                backend: ChatBackend::DeviceGguf.into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        let saved = host
            .conversation(&cmd, "create", &[1; 32])
            .await
            .unwrap()
            .conversation
            .unwrap();
        let recipient = saved.facts.unwrap().recipient.unwrap();
        assert!(!recipient.external);
        assert!(host.task_recipient().external);
        assert_ne!(recipient.binding, host.task_recipient().binding);
        let grant = ConversationCommand {
            action: ConversationAction::SendChat.into(),
            thread: cmd.thread.clone(),
            owner: cmd.owner.clone(),
            text: "只使用已选记忆".into(),
            fact_selection: Some(FactSelection {
                revision: 1,
                agent_revision: 1,
                recipient: recipient.binding,
                ids: vec![1],
            }),
            ..Default::default()
        };
        cmd.agent.as_mut().unwrap().revision = 1;
        cmd.agent
            .as_mut()
            .unwrap()
            .set_backend(ChatBackend::DeviceApi);
        let changed = host
            .conversation(&cmd, "replace", &[2; 32])
            .await
            .unwrap()
            .conversation
            .unwrap();
        let updated = changed.facts.unwrap().recipient.unwrap();
        assert!(updated.external);
        let failed = host
            .conversation(&grant, "stale", &[3; 32])
            .await
            .unwrap_err();
        assert!(failed.contains("接收方"));
        let mut new = grant;
        new.fact_selection.as_mut().unwrap().agent_revision = 2;
        new.fact_selection.as_mut().unwrap().recipient = updated.binding;
        fs::write(
            &host.provider_path,
            r#"{"mode":"openai","api_key":"test","base_url":"http://127.0.0.1:9"}"#,
        )
        .unwrap();
        let failed = host
            .conversation(&new, "rotated", &[4; 32])
            .await
            .unwrap_err();
        assert!(failed.contains("接收方"));
        let view = host
            .chats
            .as_ref()
            .unwrap()
            .view(owner, &cmd.thread, 0)
            .unwrap();
        assert!(view.messages.is_empty() && host.running.is_none());
    }

    #[tokio::test]
    async fn private_rate_limit_uses_request_profile_after_switch() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let origin = format!("http://{}", listener.local_addr().unwrap());
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        write_session(&host.account_path, "rt", "at");
        let mut cfg = ModelProviderConfig {
            provider_name: "一号接口".into(),
            model: "org/model-one".into(),
            base_url: format!("{origin}/private-path/v1"),
            api_key: "secret-token".into(),
            ..Default::default()
        };
        fs::write(&host.provider_path, serde_json::to_vec(&cfg).unwrap()).unwrap();
        let mut op = ConversationCommand {
            action: ConversationAction::SaveAgent.into(),
            owner: "00000000-0000-0000-0000-000000000001".into(),
            thread: "agent/one".into(),
            agent: Some(ChatAgent {
                id: "one".into(),
                role: "编辑".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: "助手".into(),
                    instructions: "简单回答".into(),
                    ..Default::default()
                }),
                ..Default::default()
            }),
            ..Default::default()
        };
        host.conversation(&op, "a", &[1; 32]).await.unwrap();
        op.agent = None;
        op.set_action(ConversationAction::SendChat);
        op.text = "private-input".into();
        host.conversation(&op, "b", &[2; 32]).await.unwrap();
        assert!(host.running.is_some());
        let (mut stream, _) = tokio::time::timeout(Duration::from_secs(5), listener.accept())
            .await
            .unwrap()
            .unwrap();
        let mut buf = [0; 8192];
        assert!(stream.read(&mut buf).await.unwrap() > 0);
        cfg.provider_name = "二号接口".into();
        cfg.model = "other".into();
        fs::write(&host.provider_path, serde_json::to_vec(&cfg).unwrap()).unwrap();
        op.set_action(ConversationAction::ReadChat);
        op.text.clear();
        host.conversation(&op, "read", &[3; 32]).await.unwrap();
        assert_eq!(host.model_provider.model, "other");
        stream.write_all(b"HTTP/1.1 429 Too Many Requests\r\nRetry-After: 24\r\nContent-Length: 12\r\nConnection: close\r\n\r\nsecret-token").await.unwrap();
        stream.shutdown().await.unwrap();
        tokio::time::timeout(Duration::from_secs(5), async {
            while host.running.is_some() {
                tokio::time::sleep(Duration::from_millis(10)).await;
                host.tick().await.unwrap();
            }
        })
        .await
        .unwrap();
        let view = host
            .chats
            .as_ref()
            .unwrap()
            .view(&op.owner, &op.thread, 0)
            .unwrap();
        let reply = view.messages.last().unwrap();
        assert_eq!(reply.text, model_hint::RATE_LIMIT);
        assert_eq!(
            reply.rate_limit_detail,
            format!("服务商：一号接口\n服务地址：{origin}\n模型：org/model-one\n建议重试：24 秒后")
        );
        cfg.model = "bad\nsecret-token".into();
        cfg.provider_name = "secret-token".into();
        assert_eq!(
            cfg.rate_limit_detail(Some("private-header")),
            format!("服务商：127.0.0.1\n服务地址：{origin}\n模型：已隐藏")
        );
    }

    #[tokio::test]
    async fn private_chat_requires_the_current_account_and_keeps_model_changes() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        let owner = "00000000-0000-0000-0000-000000000001";
        let mut op = ConversationCommand {
            action: ConversationAction::SaveAgent.into(),
            owner: owner.into(),
            thread: "agent/one".into(),
            agent: Some(ChatAgent {
                id: "one".into(),
                member: Some(Member {
                    name: "测试助手".into(),
                    instructions: "只写简短的摘要".into(),
                    avatar: 0,
                }),
                role: "编辑".into(),
                style: "auto".into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(host.conversation(&op, "a", &[0; 32]).await.is_err());
        let path = host.account_path.clone();
        write_session(&path, "rt", "at");
        op.owner = "wrong".into();
        assert!(host.conversation(&op, "a", &[0; 32]).await.is_err());
        op.owner = owner.into();
        let result = host.conversation(&op, "a", &[0; 32]).await.unwrap();
        assert_eq!(result.conversation.unwrap().agents[0].revision, 1);
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        fs::remove_file(&path).unwrap();
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.conversation(&op, "a", &[0; 32]).await.is_err());
        write_session(&path, "second", "at");
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        let agent = op.agent.as_mut().unwrap();
        agent.revision = 1;
        agent.backend = ChatBackend::DeviceGguf as i32;
        let result = host.conversation(&op, "b", &[1; 32]).await.unwrap();
        let book = result.conversation.unwrap();
        assert_eq!(book.agents[0].revision, 2);
        assert_eq!(book.agents[0].backend(), ChatBackend::DeviceGguf);
        assert!(host.directory().collaboration.is_none());
    }

    #[tokio::test]
    async fn local_task_consent_survives_rotation_but_not_account_changes() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        let path = host.account_path.clone();
        write_session(&path, "rt", "at");
        let mut op = ConversationCommand {
            owner: "00000000-0000-0000-0000-000000000001".into(),
            ..Default::default()
        };
        let initial = host
            .conversation(&op, "read", &[0; 32])
            .await
            .unwrap()
            .conversation
            .unwrap()
            .task_sync
            .unwrap();
        assert!(!initial.enabled);
        op.set_action(ConversationAction::SetTaskSync);
        op.task_sync = Some(TaskSyncPolicy {
            enabled: true,
            ..initial.clone()
        });
        assert!(host.conversation(&op, "on", &[1; 32]).await.is_err());
        assert!(!host.bridge_sync.task_sync_enabled());
        op.confirm_task_upload = true;
        let granted = host
            .conversation(&op, "on", &[2; 32])
            .await
            .unwrap()
            .conversation
            .unwrap()
            .task_sync
            .unwrap();
        assert!(granted.enabled && host.bridge_sync.task_sync_enabled());
        write_session(&path, "rotated", "second");
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.bridge_sync.task_sync_enabled());
        let mut switched = SessionFile::load(&path).unwrap();
        switched.user_id = "00000000-0000-0000-0000-000000000099".into();
        switched.save(&path).unwrap();
        assert!(host.conversation(&op, "x", &[3; 32]).await.is_err());
        assert!(!host.bridge_sync.task_sync_enabled());
        op.owner.clone_from(&switched.user_id);
        assert!(host.conversation(&op, "x", &[3; 32]).await.is_err());
        let current = host
            .harness
            .repository()
            .task_sync_policy()
            .unwrap()
            .unwrap();
        assert_ne!(current.binding, initial.binding);
        assert!(!current.enabled);
        let follow = serde_json::json!({"method":"send_peer_continuation","params":{"session_uid":"s_1","text":"test"}});
        assert!(host
            .handle_sync_rpc(&follow)
            .unwrap_err()
            .contains("关闭任务同步"));
        fs::remove_file(&path).unwrap();
        assert!(host.conversation(&op, "old", &[4; 32]).await.is_err());
        assert!(!host.bridge_sync.task_sync_enabled());
    }

    #[tokio::test]
    async fn session_file_hot_reloads_account_sync_without_restart() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        assert!(host.supabase.is_none());
        assert!(host.links.is_err());
        assert!(!dir.path().join("hosts.sqlite3").exists());
        let path = host.account_path.clone();
        write_session(&path, "rt-one", "at-one");
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.supabase.is_some());
        assert_eq!(
            host.account_user_key.as_ref().map(|k| k.1.clone()),
            Some("00000000-0000-0000-0000-000000000001".into())
        );
        let ptr1 = host.supabase.as_ref().unwrap().instance_id();
        let first_id = host.directory().host_id;
        assert_eq!(first_id.len(), 64);

        // Self token rotation (both access and refresh token change) for same user
        // must preserve the account, profile directory and local jobs.
        write_session(&path, "rt-rotated", "at-rotated");
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        let ptr2 = host.supabase.as_ref().unwrap().instance_id();
        assert_eq!(
            ptr1, ptr2,
            "self refresh_token rotation must not rebuild AccountSync"
        );

        // Different user_id (account switch) replaces session owner.
        let mut switched: SessionFile = SessionFile::load(&path).unwrap();
        switched.user_id = "00000000-0000-0000-0000-000000000099".into();
        switched.save(&path).unwrap();
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        let ptr3 = host.supabase.as_ref().unwrap().instance_id();
        assert_eq!(host.directory().host_id, first_id);
        assert_ne!(ptr2, ptr3, "account switch must rebuild AccountSync");

        fs::write(&path, br#"{"provider":"email"}"#).unwrap();
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.supabase.is_none());
        assert!(host.account_user_key.is_none());
        assert!(host.links.is_err());

        write_session(&path, "rt-three", "at-three");
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.supabase.is_some());

        fs::remove_file(&path).unwrap();
        host.next_account_check = Instant::now();
        host.reload_account_if_changed().unwrap();
        assert!(host.supabase.is_none());
        assert!(host.account_user_key.is_none());
        assert!(host.links.is_err());
        // The account ledger lease must already be released while Host remains open.
        HostStore::open(&dir.path().join("hosts.sqlite3")).unwrap();
    }

    #[tokio::test]
    async fn sync_rpc_methods_validate_and_report() {
        let dir = tempfile::tempdir().unwrap();
        let mut host = Host::open(dir.path().to_path_buf()).unwrap();
        let st = host
            .handle_sync_rpc(&serde_json::json!({"method": "status"}))
            .unwrap();
        assert_eq!(st["session_pushes"], 0);
        assert_eq!(st["live_connected"], false);
        assert_eq!(st["live_state"], "signed_out");
        assert_eq!(st["live_error"], "");
        assert_eq!(st["confirmed_routes"], serde_json::json!({}));
        let list = host
            .handle_sync_rpc(
                &serde_json::json!({"method": "list_remote_sessions", "params": {"limit": 10}}),
            )
            .unwrap();
        assert_eq!(list.as_array().unwrap().len(), 0);
        let bad = host.handle_sync_rpc(&serde_json::json!({"method": "bogus"}));
        assert!(bad.is_err());
        let bad_relay = host.handle_sync_rpc(&serde_json::json!({"method": "relay_send", "params": {"to_device_id": "", "text": "hi"}}));
        assert!(bad_relay.is_err());
    }
}
