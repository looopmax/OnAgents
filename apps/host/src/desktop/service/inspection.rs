//! Owner-side Host status. Never serialize a Snapshot, provider or job.
use super::*;

impl Host {
    pub(super) fn inspect(
        &mut self,
        cmd: &InspectionCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<Reply, String> {
        let session =
            SessionFile::load(&self.account_path).map_err(|_| "请先使用 GitHub 登录。")?;
        if self.stopping()
            || session.user_id != cmd.owner
            || self.account_user_key.as_ref() != Some(&session_key(&session))
        {
            return Err("本机服务或账号状态已变化，请刷新后再试。".into());
        }
        let directory = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let status = self
            .chats
            .as_mut()
            .map_err(|e| e.clone())?
            .inspect_host(cmd, id, digest, &directory, true)?;
        if cmd.action() == InspectionAction::RequestHostStatus {
            self.next_chat_check = Instant::now();
        }
        Ok(Reply {
            version: PROTOCOL_VERSION,
            inspection: Some(status),
            ..Default::default()
        })
    }
}

pub(super) fn report(
    model: &Model,
    provider: &ModelProviderConfig,
    worker: Option<&Worker>,
    installing: bool,
) -> HostReport {
    let work = match worker {
        Some(Worker::Workspace(..)) => HostWork::WorkTask,
        Some(Worker::Conversation { job, .. }) if job.thread.starts_with("group/") => {
            HostWork::WorkGroup
        }
        Some(Worker::Incoming { job, .. }) if job.group.is_some() => HostWork::WorkGroup,
        Some(Worker::Conversation { .. } | Worker::Incoming { .. }) => HostWork::WorkChat,
        Some(Worker::Design { .. } | Worker::Isolated { .. }) => HostWork::WorkCollaboration,
        None if installing => HostWork::WorkInstalling,
        None => HostWork::WorkIdle,
    };
    let api_default = provider.is_openai();
    let api_configured = provider.api_configured();
    // The model field is entered by the owner. Do not expose identifiers
    // that look like paths, endpoints, credentials or copied configuration.
    let default_model = if api_default {
        let id = provider.model.trim();
        let lower = id.to_ascii_lowercase();
        if !api_configured
            || id.len() > 64
            || !id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
            || id.contains(provider.api_key.trim())
            || id.contains(provider.base_url.trim())
            || ["sk-", "ghp_", "github_pat_", "sb_", "bearer", "eyj"]
                .iter()
                .any(|s| lower.starts_with(s))
        {
            String::new()
        } else {
            id.to_owned()
        }
    } else {
        model.name.clone()
    };
    HostReport {
        default_model,
        api_default,
        api_configured,
        local_supported: model.engine,
        local_ready: model.engine && !installing && model.stage() == InstallStage::Ready,
        work: work as i32,
        acp: Some(super::super::acp::description(provider, model, installing)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn report_omits_credentials_paths_and_errors_and_does_not_probe_a_model() {
        let mut api = ModelProviderConfig {
            base_url: "https://private.invalid".into(),
            api_key: "private-key".into(),
            model: "sample-model".into(),
            ..Default::default()
        };
        let local = Model {
            name: "local model".into(),
            engine: true,
            stage: InstallStage::Ready as i32,
            error: "private error".into(),
            file_name: "/home/private/model".into(),
            ..Default::default()
        };
        let summary = report(&local, &api, None, false);
        assert_eq!(summary.default_model, "sample-model");
        assert!(summary.api_configured && summary.local_ready && summary.api_default);
        let rendered = format!("{summary:?}");
        assert!(!rendered.contains("private"));
        for name in [
            "file:///secret",
            "/work/local",
            "https://example.invalid",
            "private-key",
            "prefix-private-key",
            "sk-example",
            "github_pat_bad",
            "\nmultiple\nlines",
        ] {
            api.model = name.into();
            assert!(report(&local, &api, None, false).default_model.is_empty());
        }
        api.mode = "local_gguf".into();
        let setup = report(&local, &api, None, true);
        assert_eq!(setup.default_model, "local model");
        assert_eq!(setup.work(), HostWork::WorkInstalling);
        assert!(setup.local_supported && !setup.local_ready);
    }
}
