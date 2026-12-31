use super::*;

impl Host {
    pub(super) fn reserve_usage(
        &self,
        worker: &Worker,
        provider: &ModelProviderConfig,
    ) -> Result<i64, String> {
        let (account, task, member_id, member) = match worker {
            Worker::Workspace(ticket, _) => {
                let task = self
                    .harness
                    .snapshot(ticket.task_id(), 0, None)?
                    .selected
                    .ok_or("找不到执行任务。")?;
                let (member_id, member) = match (task.team.as_ref(), task.step()) {
                    (Some(t), Step::Collect | Step::Answer) => {
                        (format!("{}/researcher", t.id), t.researcher.as_ref())
                    }
                    (Some(t), Step::Question) => {
                        (format!("{}/reviewer", t.id), t.reviewer.as_ref())
                    }
                    (Some(t), Step::Write) => (format!("{}/editor", t.id), t.editor.as_ref()),
                    _ => ("primary".to_owned(), task.member.as_ref()),
                };
                (
                    None,
                    format!("本机任务 #{}", ticket.task_id()),
                    member_id,
                    member.map(|m| m.name.clone()).unwrap_or_default(),
                )
            }
            Worker::Conversation { job, .. } => {
                let goal = self
                    .chats
                    .as_ref()
                    .map_err(Clone::clone)?
                    .active_goal_for_job(job)?;
                let task = goal.map_or_else(
                    || format!("对话回复 #{}", job.sequence),
                    |g| format!("群目标 {g}"),
                );
                (
                    Some(&job.owner),
                    task,
                    job.agent.id.clone(),
                    job.agent
                        .member
                        .as_ref()
                        .map(|m| m.name.clone())
                        .unwrap_or_default(),
                )
            }
            Worker::Design { job, .. } => (
                Some(&job.owner),
                format!("目标准备 {}", job.id),
                job.agent.id.clone(),
                job.agent
                    .member
                    .as_ref()
                    .map(|m| m.name.clone())
                    .unwrap_or_default(),
            ),
            Worker::Incoming {
                job,
                member_id,
                name,
                ..
            } => (
                Some(&job.owner),
                format!("远端委派 {}", job.request),
                member_id.clone(),
                name.clone(),
            ),
            Worker::Isolated {
                id,
                member_id,
                name,
                ..
            } => (
                None,
                format!("设备协作 {id}"),
                member_id.clone(),
                name.clone(),
            ),
        };
        let scope = match account {
            None => String::new(),
            Some(owner) => sync_scope(
                self.account_user_key
                    .as_ref()
                    .filter(|key| key.1 == *owner)
                    .ok_or("账户已切换。")?,
            ),
        };
        let adapter = worker.adapter_id();
        let model = if let Some(id) = adapter {
            format!("ACP · {id}")
        } else if provider.is_openai() {
            provider.model.chars().take(128).collect()
        } else {
            self.model.name.clone()
        };
        let options = provider.model_options();
        let limits = if provider.is_openai() {
            options.api
        } else {
            options.local
        };
        let model_id = limits
            .and_then(|v| v.initial)
            .map(|v| v.model_id)
            .unwrap_or_default();
        let model_id = if let Some(id) = adapter {
            format!("{:x}", Sha256::digest(format!("acp/{id}")))
        } else {
            model_id
        };
        let member_id = format!("{:x}", Sha256::digest(format!("{scope}\0{member_id}")));
        self.harness.repository().reserve_usage(
            &scope,
            &InferenceUsageEntry {
                task,
                member,
                member_id,
                model,
                model_id,
                external: adapter.is_some() || provider.is_openai(),
                ..Default::default()
            },
        )
    }
}
