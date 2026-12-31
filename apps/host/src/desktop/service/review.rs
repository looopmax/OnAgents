//! Owner IPC only. A relay post is never decoded as a review, an answer or
//! a grant. All paths are resolved by the local Harness file adapter.
use super::*;

impl Host {
    pub(super) async fn review_goal(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
    ) -> Result<bool, String> {
        match cmd.action() {
            ConversationAction::PrepareGoal => {
                let dir = self.group_directory()?;
                let design = self.chats.as_mut().map_err(|e| e.clone())?.prepare_goal(
                    cmd,
                    id,
                    digest,
                    &dir,
                    |paths| self.harness.inspect_goal(paths),
                )?;
                if let Some(job) = design {
                    let provider = self.chat_provider(&job.agent);
                    let env = self.provider_conditions(&Command::default(), &provider);
                    let member = job.agent.member.as_ref().ok_or("无法使用这位本机成员。")?;
                    let design = self.harness.begin_goal_design(
                        &format!("review-{}", job.id),
                        member,
                        &job.objective,
                        env,
                    );
                    match design {
                        Ok(run) => self.launch_with_provider(
                            Worker::Design {
                                job: Box::new(job),
                                ticket: run.ticket,
                            },
                            run.call,
                            run.remaining.min(
                                cmd.execution_limits.as_ref().map_or(run.remaining, |l| {
                                    Duration::from_secs(l.seconds.into())
                                }),
                            ),
                            provider,
                        ),
                        Err(error) => self
                            .chats
                            .as_mut()
                            .map_err(|e| e.clone())?
                            .finish_design(&job, Err(error)),
                    }
                }
            }
            ConversationAction::DiscardGoal => {
                self.chats
                    .as_mut()
                    .map_err(|e| e.clone())?
                    .discard_goal(cmd, id, digest)?;
                if matches!(self.running.as_ref().map(|r| &r.worker),
                    Some(Worker::Design { job, .. }) if job.owner==cmd.owner
                        && job.thread==cmd.thread && job.id==cmd.goal_id)
                {
                    self.cancel_run().await;
                }
            }
            ConversationAction::ApproveGoal => {
                let dir = self.group_directory()?;
                self.chats.as_mut().map_err(|e| e.clone())?.approve_goal(
                    cmd,
                    id,
                    digest,
                    &dir,
                    |selection| self.harness.read_goal(selection),
                )?;
                self.next_chat_check = Instant::now();
            }
            _ => return Ok(false),
        }
        Ok(true)
    }
}
