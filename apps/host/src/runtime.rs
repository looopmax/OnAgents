use crate::{
    collaboration::{Flow, Next},
    discovery::Discovery,
    engine::{self, Call, Mode},
    files, model,
    store::{Conditions, Effect, Record, Store, LIMIT_MS},
    wire::*,
};
use std::{
    fs,
    path::PathBuf,
    time::{Duration, Instant},
};
use tokio::{sync::watch, task::JoinHandle};

struct Run {
    activity_id: String,
    id: u32,
    rev: u32,
    spent: Duration,
    start: Instant,
    flow: Flow,
    partial: watch::Receiver<String>,
    handle: JoinHandle<Result<engine::Completion, String>>,
}

impl Run {
    fn elapsed(&self) -> Duration {
        self.spent + self.start.elapsed()
    }
    fn new(rec: Record, model: PathBuf, activity_id: String) -> Result<Self, String> {
        let start = Instant::now();
        let spent = Duration::from_millis(rec.spent_ms);
        let id = rec.row().id;
        let rev = rec.row().revision;
        // Read the frozen file set only after durable approval. Each later
        // step is a bounded in-memory handoff and cannot reopen any source.
        let docs = if crate::agent_loop::designing(&rec.task) || rec.files.is_empty() {
            vec![]
        } else {
            files::read_approved(&rec.files)?
        };
        let (flow, mut call) = Flow::begin(rec.task, docs)?;
        call.history = rec.context;
        let (output, partial) = watch::channel(String::new());
        let handle = Self::launch(model, call, spent + start.elapsed(), output);
        Ok(Self {
            activity_id,
            id,
            rev,
            spent,
            start,
            flow,
            partial,
            handle,
        })
    }

    fn launch(
        model: PathBuf,
        call: Call,
        spent: Duration,
        output: watch::Sender<String>,
    ) -> JoinHandle<Result<engine::Completion, String>> {
        tokio::spawn(async move {
            let remaining = Duration::from_millis(LIMIT_MS).saturating_sub(spent);
            let public = call.mode == Mode::Text;
            tokio::time::timeout(
                remaining,
                engine::infer(&model, call, |text| {
                    if public {
                        output.send_replace(text.to_owned());
                    }
                }),
            )
            .await
            .map_err(|_| "已达到任务的 15 分钟执行上限。")?
        })
    }
}

struct Installation {
    activity_id: String,
    offline: bool,
    progress: watch::Receiver<(InstallStage, u32)>,
    handle: JoinHandle<Result<(), String>>,
}

pub struct Host {
    store: Store,
    dir: PathBuf,
    model: Model,
    running: Option<Run>,
    discovery: Option<Discovery>,
    installing: Option<Installation>,
    checkpoint: Instant,
    pub stopping: bool,
}

impl Host {
    pub fn open(dir: PathBuf) -> Result<Self, String> {
        Ok(Self {
            store: Store::open(&dir.join("workspace.sqlite3"))?,
            model: model::status(&dir),
            dir,
            running: None,
            discovery: None,
            installing: None,
            checkpoint: Instant::now(),
            stopping: false,
        })
    }

    fn busy(&self) -> u32 {
        self.running.as_ref().map_or(0, |r| r.id)
    }

    fn activity_id(&self) -> String {
        self.running
            .as_ref()
            .map(|r| &r.activity_id)
            .or_else(|| self.installing.as_ref().map(|i| &i.activity_id))
            .cloned()
            .unwrap_or_default()
    }

    fn conditions(&mut self, cmd: &Command) -> Conditions {
        model::resources(&self.dir, &mut self.model);
        let bytes = if cmd.operation() == Operation::DownloadModel {
            model::SIZE - model::partial_size(&self.dir)
        } else {
            model::SIZE
        };
        Conditions {
            busy: self.busy(),
            activity_id: self.activity_id(),
            discovery_id: self
                .discovery
                .as_ref()
                .map(|d| d.id.clone())
                .unwrap_or_default(),
            installing: self.installing.is_some(),
            can_install: model::preflight(&self.model, bytes),
            can_run: if self.model.stage() != InstallStage::Ready || self.installing.is_some() {
                Err("请先在本机安装并验证模型。".into())
            } else {
                model::preflight(&self.model, 0)
            },
        }
    }

    fn snapshot(&self, id: u32, offset: u32) -> Result<Snapshot, String> {
        let mut view = self.store.snapshot(id, offset)?;
        let mut model = self.model.clone();
        if let Some(i) = &self.installing {
            let (stage, bytes) = *i.progress.borrow();
            model.set_stage(stage);
            model.received = bytes;
        }
        view.discovery = self.discovery.as_ref().map(Discovery::view);
        view.model = Some(model);
        view.busy_task = self.busy();
        view.activity_id = self.activity_id();
        if let (Some(r), Some(task)) = (&self.running, &mut view.selected) {
            if task.row.as_ref().is_some_and(|row| row.id == r.id) {
                task.partial = r.partial.borrow().clone();
                task.set_step(r.flow.step);
                task.turns.clone_from(&r.flow.turns);
            }
        }
        Ok(view)
    }

    async fn cancel_install(&mut self) {
        if let Some(job) = self.installing.take() {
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
        if let Some(run) = self.running.take() {
            run.handle.abort();
            let _ = run.handle.await;
        }
    }

    fn checkpoint(&mut self) -> Result<(), String> {
        if let Some(run) = &self.running {
            self.store.checkpoint(run.id, run.rev, run.elapsed())?;
        }
        self.checkpoint = Instant::now();
        Ok(())
    }

    pub async fn tick(&mut self) -> Result<(), String> {
        // Network availability cannot take down inference or the local IPC listener.
        if self.discovery.as_mut().is_some_and(|d| !d.tick()) {
            self.discovery = None;
        }
        if self
            .running
            .as_ref()
            .is_some_and(|r| r.handle.is_finished())
        {
            let mut run = self.running.take().unwrap();
            let elapsed = run.elapsed();
            let next = (&mut run.handle)
                .await
                .unwrap_or_else(|_| Err("推理进程意外退出。".into()))
                .and_then(|output| run.flow.advance(output));
            let result = match next {
                Ok(Next::Run(call)) => {
                    match self
                        .store
                        .reserve_next(run.id, run.rev, elapsed, run.flow.step)
                    {
                        Ok(()) => {
                            let (output, partial) = watch::channel(String::new());
                            run.partial = partial;
                            run.handle = Run::launch(
                                self.dir.join(model::ACTIVE),
                                call,
                                run.elapsed(),
                                output,
                            );
                            self.running = Some(run);
                            self.checkpoint = Instant::now();
                            return Ok(());
                        }
                        Err(reason) => Err(reason),
                    }
                }
                Ok(Next::Finish(answer)) => Ok(answer),
                Err(reason) => Err(reason),
            };
            self.store.complete(run.id, run.rev, elapsed, result)?;
        } else if self.running.is_some() && self.checkpoint.elapsed() > Duration::from_secs(2) {
            self.checkpoint()?;
        }
        if self
            .installing
            .as_ref()
            .is_some_and(|i| i.handle.is_finished())
        {
            let job = self.installing.take().unwrap();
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
        Ok(())
    }

    pub async fn handle(&mut self, cmd: Command, digest: &[u8]) -> Result<Reply, String> {
        if cmd.version != 3 {
            return Err("客户端和本机服务版本不兼容。".into());
        }
        if self.stopping {
            return Err("服务正在停止。".into());
        }
        if cmd.operation() == Operation::StopHost {
            self.checkpoint()?;
        }
        let conditions = self.conditions(&cmd);
        let (id, effect) = self.store.apply(&cmd, digest, conditions)?;
        let offset = if cmd.operation() == Operation::Start {
            0
        } else {
            cmd.offset
        };
        match effect {
            Effect::None => {}
            Effect::Discover(profile) => {
                self.discovery =
                    Some(Discovery::open(cmd.command_id, &profile).map_err(|_| {
                        "无法开启发现，请连接可信的局域网并检查组播权限。".to_owned()
                    })?);
            }
            Effect::EndDiscovery => self.discovery = None,
            Effect::Run(rec) => {
                self.checkpoint = Instant::now();
                let (id, rev) = (rec.row().id, rec.row().revision);
                let spent = Duration::from_millis(rec.spent_ms);
                match Run::new(*rec, self.dir.join(model::ACTIVE), cmd.command_id) {
                    Ok(run) => self.running = Some(run),
                    Err(reason) => self.store.complete(id, rev, spent, Err(reason))?,
                }
            }
            Effect::Cancel => self.cancel_run().await,
            Effect::Install(source) => {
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
                    model::install(&dir, source.map(PathBuf::from), |stage, n| {
                        output.send_replace((stage, n));
                    })
                    .await
                });
                self.installing = Some(Installation {
                    activity_id: cmd.command_id,
                    offline,
                    progress,
                    handle,
                });
            }
            Effect::CancelInstall => self.cancel_install().await,
            Effect::Stop => {
                self.stopping = true;
                self.cancel_run().await;
                self.cancel_install().await;
            }
        }
        Ok(Reply {
            version: 3,
            stopping: self.stopping,
            snapshot: if self.stopping {
                None
            } else {
                Some(self.snapshot(id, offset)?)
            },
            ..Default::default()
        })
    }
}
