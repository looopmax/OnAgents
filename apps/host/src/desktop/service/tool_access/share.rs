use super::*;
use onagents_storage::AttachmentPreview;
use AccessKind::*;

impl Host {
    fn current_output(&self, source: &ToolAccessCommand) -> Result<(String, &Output), String> {
        let live = self
            .tools
            .live
            .get(&source.receipt)
            .filter(|v| v.revision == source.revision && !v.elapsed())
            .ok_or(GONE)?;
        let State::Preview(output) = &live.state else {
            return Err(GONE.into());
        };
        let scope = self.access_scope(source)?;
        if live.scope != scope.key {
            return Err(STALE.into());
        }
        Ok((scope.key, output))
    }

    pub(in crate::desktop::service) fn prune_attachments(&self) {
        if let Ok(store) = &self.chats {
            for (id, source) in store.attachment_sources() {
                if self.current_output(&source).is_err() {
                    store.retire_attachment(&id);
                }
            }
        }
    }

    fn share_preview(&self, source: &ToolAccessCommand) -> Result<AttachmentPreview, String> {
        let (scope, output) = self.current_output(source)?;
        let receipt = self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .tool_receipt(&scope, &source.receipt)?;
        if receipt.phase() != AccessReady || receipt.expires <= now() {
            return Err(GONE.into());
        }
        let name = match receipt.kind() {
            AccessRead => receipt.target,
            AccessCount => "字数统计.txt".to_owned(),
            AccessSort => "排序结果.txt".to_owned(),
            AccessWeb => "网页摘录.txt".to_owned(),
            _ => return Err(INVALID.into()),
        };
        let (media_type, bytes) = match &output.thumbnail {
            Some(small) => ("image/png", small),
            None => (output.media_type, &output.bytes),
        };
        Ok(AttachmentPreview {
            scope,
            name,
            media_type: media_type.into(),
            bytes: bytes.clone(),
        })
    }

    pub(in crate::desktop::service) async fn attachment_request(
        &mut self,
        cmd: &AttachmentCommand,
        id: &str,
    ) -> Result<Reply, String> {
        let session = SessionFile::load(&self.account_path).map_err(|_| STALE)?;
        if self.stopping()
            || session.user_id != cmd.owner
            || self.account_user_key.as_ref() != Some(&session_key(&session))
        {
            return Err(STALE.into());
        }
        self.reap_tools().await?;
        self.prune_attachments();
        let dir = self
            .supabase
            .as_ref()
            .map(AccountSync::directory)
            .unwrap_or_default();
        let preview = cmd
            .source
            .as_ref()
            .map(|s| self.share_preview(s))
            .transpose()?;
        let reply = self
            .chats
            .as_ref()
            .map_err(Clone::clone)?
            .attachment_command(cmd, id, &dir, preview, true)?;
        self.next_chat_check = Instant::now();
        Ok(Reply {
            version: PROTOCOL_VERSION,
            attachment: Some(reply),
            ..Default::default()
        })
    }
}
