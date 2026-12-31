use super::*;

impl Host {
    pub(super) fn reserve_usage(
        &self,
        worker: &Worker,
        provider: &ModelProviderConfig,
    ) -> Result<i64, String> {
        let (account, task, member) = match worker {
            Worker::Workspace(ticket, _) => {
                let task = self
                    .harness
                    .snapshot(ticket.task_id(), 0, None)?
                    .selected
                    .ok_or("找不到执行任务。")?;
                let member = match (task.team.as_ref(), task.step()) {
                    (Some(t), Step::Collect | Step::Answer) => t.researcher.as_ref(),
                    (Some(t), Step::Question) => t.reviewer.as_ref(),
                    (Some(t), Step::Write) => t.editor.as_ref(),
                    _ => task.member.as_ref(),
                };
                (
                    None,
                    format!("本机任务 #{}", ticket.task_id()),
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
                job.agent
                    .member
                    .as_ref()
                    .map(|m| m.name.clone())
                    .unwrap_or_default(),
            ),
            Worker::Incoming { job, name, .. } => (
                Some(&job.owner),
                format!("远端委派 {}", job.request),
                name.clone(),
            ),
            Worker::Isolated { id, name, .. } => (None, format!("设备协作 {id}"), name.clone()),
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
        let model = if provider.is_openai() {
            provider.model.chars().take(128).collect()
        } else {
            self.model.name.clone()
        };
        self.harness.repository().reserve_usage(
            &scope,
            &task,
            &member,
            &model,
            provider.is_openai(),
        )
    }
}
