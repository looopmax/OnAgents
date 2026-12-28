//! Drive the portable Harness with Linux workers, installation and discovery.
use super::{engine, model};
use onagents_bridge::Request;
use onagents_core::{wire::*, PROTOCOL_VERSION};
use onagents_models::Completion;
use onagents_network::{links::Links, Discovery};
use onagents_runtime::{Action, Dispatch, Environment, Harness, Invocation, Ticket};
use onagents_storage::{HostStore, Sqlite};
use onagents_tools::linux::LinuxFiles;
use std::{
    fs,
    path::PathBuf,
    time::{Duration, Instant},
};
use tokio::{sync::watch, task::JoinHandle};

struct Run {
    ticket: Ticket,
    partial: watch::Receiver<String>,
    handle: JoinHandle<Result<Completion, String>>,
}

struct Installation {
    activity_id: String,
    offline: bool,
    progress: watch::Receiver<(InstallStage, u32)>,
    handle: JoinHandle<Result<(), String>>,
}

pub struct Host {
    harness: Harness<Sqlite, LinuxFiles>,
    dir: PathBuf,
    model: Model,
    running: Option<Run>,
    discovery: Option<Discovery>,
    links: Result<Links, String>,
    installing: Option<Installation>,
    checkpoint: Instant,
}

impl Host {
    pub fn open(dir: PathBuf) -> Result<Self, String> {
        let store = Sqlite::open(&dir.join("workspace.sqlite3"))?;
        let device = store.device_profile()?;
        // Corrupt trust state fails closed without taking down local tasks.
        let links = HostStore::open(&dir.join("hosts.sqlite3"))
            .and_then(|storage| Links::open(Box::new(storage), &device));
        Ok(Self {
            links,
            harness: Harness::new(store, LinuxFiles),
            model: model::status(&dir),
            dir,
            running: None,
            discovery: None,
            installing: None,
            checkpoint: Instant::now(),
        })
    }

    fn launch(&mut self, invocation: Invocation) {
        let Invocation {
            ticket,
            call,
            remaining,
        } = invocation;
        let model = self.dir.join(model::ACTIVE);
        let (output, partial) = watch::channel(String::new());
        let handle = tokio::spawn(async move {
            tokio::time::timeout(
                remaining,
                engine::infer(&model, call, |text| {
                    output.send_replace(text.to_owned());
                }),
            )
            .await
            .map_err(|_| "已达到任务的 15 分钟执行上限。")?
        });
        self.running = Some(Run {
            ticket,
            partial,
            handle,
        });
        self.checkpoint = Instant::now();
    }

    fn conditions(&mut self, cmd: &Command) -> Environment {
        model::resources(&self.dir, &mut self.model);
        let bytes = if cmd.operation() == Operation::DownloadModel {
            model::SIZE - model::partial_size(&self.dir)
        } else {
            model::SIZE
        };
        Environment {
            discovery: Ok(self.discovery.as_ref().map(|d| d.id.clone())),
            installing: self.installing.as_ref().map(|i| i.activity_id.clone()),
            can_install: model::preflight(&self.model, bytes),
            can_run: if self.model.stage() != InstallStage::Ready || self.installing.is_some() {
                Err("请先在本机安装并验证模型。".into())
            } else {
                model::preflight(&self.model, 0)
            },
        }
    }

    fn snapshot(&self, id: u32, offset: u32) -> Result<Snapshot, String> {
        let mut view = if let Some(r) = &self.running {
            self.harness
                .snapshot(id, offset, Some((r.ticket, &r.partial.borrow())))?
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
        view.discovery = self.discovery.as_ref().map(Discovery::view);
        view.capabilities = Some(HostCapabilities {
            inference: true,
            model_management: true,
            nearby_discovery: true,
        });
        view.hosts = Some(self.directory());
        view.model = Some(model);
        Ok(view)
    }

    fn directory(&self) -> HostDirectory {
        match &self.links {
            Ok(links) => links.view(),
            Err(message) => HostDirectory {
                notice: message.clone(),
                ..Default::default()
            },
        }
    }

    // Only local, uid-checked IPC reaches this method. The remote transport
    // decodes a separate schema and has no handle to this Host or its Harness.
    fn manage(&mut self, cmd: &Command) -> Result<Reply, String> {
        if self.stopping()
            || cmd.command_id.is_empty()
            || cmd.command_id.len() > 96
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::ManageHosts as i32,
                    task_id: cmd.task_id,
                    offset: cmd.offset,
                    hosts: cmd.hosts.clone(),
                    ..Default::default()
                })
        {
            return Err("无效的本机设备管理命令。".into());
        }
        let mut view = self.snapshot(cmd.task_id, cmd.offset)?;
        self.links
            .as_mut()
            .map_err(|e| e.clone())?
            .control(cmd.hosts.as_ref().ok_or("缺少设备管理操作。")?)?;
        view.hosts = Some(self.directory());
        Ok(Reply {
            version: PROTOCOL_VERSION,
            snapshot: Some(view),
            ..Default::default()
        })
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

    pub fn stopping(&self) -> bool {
        self.harness.stopping()
    }

    pub async fn shutdown(&mut self) -> Result<(), String> {
        self.cancel_run().await;
        self.cancel_install().await;
        self.discovery = None;
        self.links = Err("本机服务已停止。".into());
        self.harness.shutdown()
    }

    pub async fn tick(&mut self) -> Result<(), String> {
        if let Ok(links) = &mut self.links {
            links.set_model_ready(
                self.model.stage() == InstallStage::Ready && self.installing.is_none(),
            );
            links.tick().await;
        }
        // Network availability cannot take down inference or the local IPC listener.
        if self.discovery.as_mut().is_some_and(|d| !d.tick()) {
            self.discovery = None;
        }
        if self
            .running
            .as_ref()
            .is_some_and(|r| r.handle.is_finished())
        {
            let run = self.running.take().unwrap();
            let result = run
                .handle
                .await
                .unwrap_or_else(|_| Err("推理进程意外退出。".into()));
            if let Some(invocation) = self.harness.advance(run.ticket, result)? {
                self.launch(invocation);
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

    pub async fn handle(&mut self, request: &Request) -> Result<Reply, String> {
        let cmd = request.command();
        if cmd.operation == Operation::ManageHosts as i32 {
            return self.manage(cmd);
        }
        let env = self.conditions(cmd);
        let Dispatch {
            selected: id,
            offset,
            action,
        } = request.submit(&mut self.harness, env)?;
        match action {
            Action::None => {}
            Action::Discover {
                activity_id,
                profile,
            } => {
                self.discovery =
                    Some(Discovery::open(activity_id, &profile).map_err(|_| {
                        "无法开启发现，请连接可信的局域网并检查组播权限。".to_owned()
                    })?);
            }
            Action::EndDiscovery => self.discovery = None,
            Action::Infer(invocation) => self.launch(invocation),
            Action::Cancel => self.cancel_run().await,
            Action::Install {
                activity_id,
                source,
            } => {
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
                    activity_id,
                    offline,
                    progress,
                    handle,
                });
            }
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
                    if let (Ok(links), Some(device)) = (&mut self.links, &view.device) {
                        links.update_device(device);
                    }
                }
                Some(view)
            },
            ..Default::default()
        })
    }
}
