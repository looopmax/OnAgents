//! Restricted account-device model controls. Resolve every identifier on the
//! execution Host and use the same Harness transitions as local operations.
use super::tool_access::bookmark;
use super::*;
use prost::Message;
use ModelAction::*;
use ModelState::*;

pub(super) fn import_grant(request: &Request) -> Result<Option<bookmark::Grant>, String> {
    if request.model_bookmark().is_empty() {
        return Ok(None);
    }
    let path = bookmark::selection_path(&request.command().text);
    if std::path::Path::new(path.as_ref())
        .extension()
        .is_none_or(|s| s != "gguf")
    {
        return Err("请选择本地 .gguf 文件。".into());
    }
    bookmark::resolve(request.model_bookmark(), &path)
        .map(Some)
        .map_err(|_| "模型文件的访问权限已失效，请重新选择 GGUF 文件。".into())
}

fn result(state: ModelState) -> ModelReport {
    ModelReport {
        state: state.into(),
        ..Default::default()
    }
}

impl Host {
    fn model_revision(&mut self) -> i64 {
        self.refresh_provider(file_stamp(&self.provider_path));
        // Every generation, installation and provider edit bumps the high bits.
        // Finishing a busy interval also invalidates a pending confirmation.
        self.model_activity * 8
            + i64::from(self.running.is_some())
            + i64::from(self.installing.is_some()) * 2
            + i64::from(self.model.stage() == InstallStage::Ready) * 4
    }

    fn model_report(&mut self) -> ModelReport {
        (self.probe_resources)(&self.dir, &mut self.model);
        let model = &self.model;
        let (stage, received) = self
            .installing
            .as_ref()
            .map_or((model.stage(), model.received), |job| {
                *job.progress.borrow()
            });
        let idle =
            self.running.is_none() && self.installing.is_none() && self.workspace_queue.is_empty();
        let can_stop = self
            .installing
            .as_ref()
            .is_some_and(|job| !job.offline && !job.handle.is_finished())
            || self.running.as_ref().is_some_and(|run| {
                matches!(
                    run.worker,
                    Worker::Workspace(..) | Worker::Conversation { .. }
                ) && !run.handle.is_finished()
            });
        let mut report = ModelReport {
            api_ready: self.model_provider.api_configured(),
            api_default: self.model_provider.is_openai(),
            running: self.running.is_some(),
            installing: self.installing.is_some(),
            stage: stage.into(),
            received: received.min(model.size),
            size: model.size,
            disk_mib: model.disk_mib,
            memory_mib: model.memory_mib,
            required_memory_mib: model.required_memory_mib,
            can_install: idle
                && stage != InstallStage::Ready
                && model::preflight(
                    model,
                    model::SIZE.saturating_sub(model::partial_size(&self.dir)),
                )
                .is_ok(),
            can_stop,
            engine: model.engine,
            ..result(ModelAllowed)
        };
        if let Some(key) = &self.account_user_key {
            if let Ok(rows) = self.harness.repository().inference_usage(&sync_scope(key)) {
                report.usage_ready = true;
                for row in rows {
                    report.recent_calls += row.calls;
                    report.missing_usage += row.missing_usage;
                    report.input_tokens += row.input_tokens;
                    report.output_tokens += row.output_tokens;
                }
            }
        }
        report
    }

    pub(super) fn manage_models(
        &mut self,
        op: &ModelCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<Reply, String> {
        let session = SessionFile::load(&self.account_path).map_err(|_| "请登录。")?;
        if self.stopping()
            || session.user_id != op.owner
            || self.account_user_key.as_ref() != Some(&session_key(&session))
        {
            return Err("账号已变化，请重新打开设备。".into());
        }
        let dir = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let revision = self.model_revision();
        if op.action() == ModelAllow
            && op.scope() != ModelRead
            && !permitted(op.scope(), &self.model_report())
        {
            return Err("当前模型状态无法执行此操作，请刷新后重试。".into());
        }
        let mut report = self.chats.as_mut().map_err(|e| e.clone())?.manage_models(
            op,
            id,
            digest,
            &dir,
            Some(revision),
        )?;
        if report.state() == ModelAllowed
            && matches!(op.action(), ModelAccess | ModelAllow | ModelRevoke)
        {
            report = ModelReport {
                token: report.token,
                scope: report.scope,
                seconds: report.seconds,
                ..self.model_report()
            };
        }
        self.next_chat_check = Instant::now();
        Ok(Reply {
            version: PROTOCOL_VERSION,
            device_models: Some(report),
            ..Default::default()
        })
    }

    pub(super) async fn receive_models(
        &mut self,
        owner: &str,
        roster: &AccountDirectory,
        peer: &str,
        body: &[u8],
    ) -> Result<(), String> {
        if self.stopping()
            || !SessionFile::load(&self.account_path)
                .is_ok_and(|s| self.account_user_key.as_ref() == Some(&session_key(&s)))
        {
            return Ok(());
        }
        let revision = self.model_revision();
        let Some(permit) = self.chats.as_mut().map_err(|e| e.clone())?.receive_models(
            owner,
            roster,
            peer,
            body,
            Some(revision),
        )?
        else {
            return Ok(());
        };
        let report = match permit.authorized() {
            Some(ModelRead) => self.model_report(),
            Some(action) => result(if !permitted(action, &self.model_report()) {
                ModelChanged
            } else if self.apply_model(action).await.is_ok() {
                ModelApplied
            } else {
                ModelFailed
            }),
            None => result(ModelDenied),
        };
        self.next_chat_check = Instant::now();
        self.chats
            .as_mut()
            .map_err(|e| e.clone())?
            .answer_models(permit, report)
    }

    async fn apply_model(&mut self, action: ModelAction) -> Result<(), String> {
        if matches!(action, ModelUseApi | ModelUseLocal) {
            self.model_provider
                .switch(&self.provider_path, action == ModelUseApi)?;
            self.refresh_provider(file_stamp(&self.provider_path));
            if self.model_provider.is_openai() != (action == ModelUseApi)
                || !self.effective_model_ready()
            {
                return Err("切换失败。".into());
            }
            return Ok(());
        }
        let mut cmd = Command {
            version: PROTOCOL_VERSION,
            command_id: format!(
                "model-{:x}",
                Sha256::digest(format!("{:?}-{}", self.provider_epoch, self.model_activity))
            )[..48]
                .into(),
            ..Default::default()
        };
        match action {
            ModelInstall => cmd.set_operation(Operation::DownloadModel),
            ModelStop => {
                if let Some(job) = &self.installing {
                    cmd.set_operation(Operation::CancelInstall);
                    cmd.expected_activity = job.activity_id.clone();
                } else if let Some(Run {
                    worker: Worker::Workspace(ticket, _),
                    ..
                }) = &self.running
                {
                    cmd.set_operation(Operation::Cancel);
                    cmd.task_id = ticket.task_id();
                    cmd.revision = self
                        .harness
                        .snapshot(cmd.task_id, 0, None)?
                        .selected
                        .ok_or("任务已结束。")?
                        .row
                        .ok_or("任务已结束。")?
                        .revision;
                } else if matches!(
                    &self.running,
                    Some(Run {
                        worker: Worker::Conversation { .. },
                        ..
                    })
                ) {
                    self.cancel_run().await;
                    return Ok(());
                } else {
                    return Err("任务已变化。".into());
                }
            }
            _ => return Err("无效操作。".into()),
        }
        let request = Request::decode(&cmd.encode_to_vec())?;
        let env = self.conditions(&cmd);
        match request.submit(&mut self.harness, env)?.action {
            Action::Install {
                activity_id,
                source: None,
            } => self.begin_install(activity_id, None, None),
            Action::CancelInstall => self.cancel_install().await,
            Action::Cancel => self.cancel_run().await,
            _ => return Err("任务已变化。".into()),
        }
        Ok(())
    }
}

fn permitted(action: ModelAction, report: &ModelReport) -> bool {
    let idle = !report.running && !report.installing;
    match action {
        ModelInstall => report.can_install,
        ModelStop => report.can_stop,
        ModelUseApi => idle && !report.api_default && report.api_ready,
        ModelUseLocal => {
            idle && report.api_default && report.stage() == InstallStage::Ready && report.engine
        }
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn invalid_model_bookmark_is_rejected_before_work_is_scheduled() {
        let mut cmd = Command {
            version: PROTOCOL_VERSION,
            operation: Operation::ImportModel as i32,
            text: "/private/tmp/synthetic.gguf".into(),
            ..Default::default()
        };
        let parse = |c: &Command| Request::decode(&c.encode_to_vec()).unwrap();
        assert!(import_grant(&parse(&cmd)).unwrap().is_none());
        cmd.model_bookmark = b"invalid".to_vec();
        let Err(reason) = import_grant(&parse(&cmd)) else {
            panic!("unexpected model grant");
        };
        assert!(!reason.contains(&cmd.text));
        assert!(reason.contains("重新选择"));
        cmd.text = "/private/tmp/wrong.txt".into();
        assert!(import_grant(&parse(&cmd)).is_err());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn remote_install_and_cancel_share_the_harness_and_accept_no_source() {
        let root = tempfile::tempdir().unwrap();
        let mut host = Host::open(root.path().to_path_buf()).unwrap();
        let absent = host.model_report();
        assert!(!permitted(ModelUseLocal, &absent));
        assert!(!permitted(ModelStop, &absent));
        // Sparse complete staging file prevents any network access. Cancel
        // before yielding to the verifier on this single-thread executor.
        let stage = root.path().join(model::PART);
        fs::File::create(&stage)
            .unwrap()
            .set_len(model::SIZE.into())
            .unwrap();
        host.model.engine = true;
        // A busy runner must exercise both branches regardless of its free RAM.
        host.probe_resources = |_, m| {
            m.memory_mib = 0;
            m.disk_mib = 1024;
        };
        assert!(!host.model_report().can_install);
        assert!(host
            .apply_model(ModelInstall)
            .await
            .unwrap_err()
            .contains("内存"));
        assert!(host.installing.is_none());
        host.probe_resources = |_, m| {
            m.memory_mib = m.required_memory_mib;
            m.disk_mib = 1024;
        };
        assert!(host.model_report().can_install);
        let before = host.model_revision();
        host.apply_model(ModelInstall).await.unwrap();
        assert_ne!(before, host.model_revision());
        let progress = host.model_report();
        assert!(progress.installing && progress.can_stop && !progress.can_install);
        assert_eq!(progress.received, model::SIZE);
        assert!(!permitted(ModelUseApi, &progress));
        host.apply_model(ModelStop).await.unwrap();
        assert!(host.installing.is_none());
        assert!(stage.exists());
        assert!(!root.path().join(model::ACTIVE).exists());
        assert_ne!(before, host.model_revision());
        assert!(host.apply_model(ModelStop).await.is_err());
    }

    #[test]
    fn switch_preserves_credentials_and_rejects_a_concurrent_edit() {
        let root = tempfile::tempdir().unwrap();
        let path = root.path().join("model-provider.json");
        let provider = ModelProviderConfig {
            api_key: "fixture-key".into(),
            base_url: "http://127.0.0.1:8".into(),
            model: "private-label".into(),
            ..Default::default()
        };
        fs::write(&path, serde_json::to_vec(&provider).unwrap()).unwrap();
        provider.switch(&path, false).unwrap();
        let current = ModelProviderConfig::load(&path);
        assert!(!current.is_openai());
        assert_eq!(current.api_key, provider.api_key);
        assert_eq!(current.base_url, provider.base_url);
        assert_eq!(current.model, provider.model);
        let edited = ModelProviderConfig {
            api_key: "new-fixture-key".into(),
            ..current.clone()
        };
        fs::write(&path, serde_json::to_vec(&edited).unwrap()).unwrap();
        assert!(current.switch(&path, true).is_err());
        assert_eq!(ModelProviderConfig::load(&path), edited);
    }
}
