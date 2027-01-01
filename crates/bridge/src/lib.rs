//! Protobuf body codec shared by local IPC and in-process embeddings. Framing
//! and caller authentication are the transport's responsibility.
#![forbid(unsafe_code)]
use onagents_core::{
    wire::{
        ArchiveAction, ArchiveControl, ChatSearch, Command, ConversationAction,
        ConversationCommand, DeviceNameCommand, InspectionCommand, LinkFrame, Operation, Reply,
        ResumeEdit,
    },
    PROTOCOL_VERSION,
};
use onagents_runtime::{Dispatch, Environment, FileAccess, Harness, Repository};
use prost::Message;
use sha2::{Digest, Sha256};

pub const MAX_COMMAND: usize = 64 * 1024;
pub const MAX_REPLY: usize = 1024 * 1024;

/// Hash the received bytes before decoding. Unknown fields and different
/// serializations must not be silently treated as an identical retry.
pub struct Request {
    command: Command,
    // Keep the transient local grant out of all domain commands and forwarding.
    model_bookmark: Vec<u8>,
    digest: [u8; 32],
}

impl Request {
    pub fn decode(body: &[u8]) -> Result<Self, String> {
        if !(1..=MAX_COMMAND).contains(&body.len()) {
            return Err("命令大小超出限制。".into());
        }
        let mut command = Command::decode(body).map_err(|_| "命令格式无效。")?;
        if command.version != PROTOCOL_VERSION {
            return Err("客户端和本机服务版本不兼容。".into());
        }
        let model_bookmark = std::mem::take(&mut command.model_bookmark);
        if !model_bookmark.is_empty()
            && (command.operation != Operation::ImportModel as i32
                || command.text.is_empty()
                || model_bookmark.len() > 16 * 1024)
        {
            return Err("模型文件授权无效，请重新选择。".into());
        }
        Ok(Self {
            model_bookmark,
            command,
            digest: Sha256::digest(body).into(),
        })
    }

    pub fn model_bookmark(&self) -> &[u8] {
        &self.model_bookmark
    }

    pub fn digest(&self) -> &[u8; 32] {
        &self.digest
    }

    pub fn command(&self) -> &Command {
        &self.command
    }

    pub fn device_models(
        &self,
    ) -> Result<Option<(&onagents_core::wire::ModelCommand, &[u8; 32])>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::DeviceModels as i32 && cmd.device_models.is_none() {
            return Ok(None);
        }
        let op = cmd.device_models.as_ref().ok_or("缺少设备模型操作。")?;
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 64
            || cmd
                != &(Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::DeviceModels as i32,
                    device_models: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("设备模型操作不可混用。".into());
        }
        Ok(Some((op, &self.digest)))
    }

    /// Preview operations must be separate from any local approval or prompt.
    pub fn attachment(&self) -> Result<Option<&onagents_core::wire::AttachmentCommand>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::DeviceAttachment as i32 && cmd.attachment.is_none() {
            return Ok(None);
        }
        let op = cmd.attachment.as_ref().ok_or("缺少附件操作。")?;
        if cmd.command_id.len() != 32
            || !cmd.command_id.bytes().all(|v| v.is_ascii_hexdigit())
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    operation: Operation::DeviceAttachment.into(),
                    command_id: cmd.command_id.clone(),
                    attachment: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("附件操作不可混用。".into());
        }
        Ok(Some(op))
    }

    /// A local approval never rides alongside a prompt, adapter selection
    /// or another peer operation. Its id also names a safe recovery file.
    pub fn tool_access(&self) -> Result<Option<&onagents_core::wire::ToolAccessCommand>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::ReviewTool as i32 && cmd.tool_access.is_none() {
            return Ok(None);
        }
        let op = cmd.tool_access.as_ref().ok_or("缺少审批操作。")?;
        if cmd.command_id.len() != 32
            || !cmd.command_id.bytes().all(|b| b.is_ascii_hexdigit())
            || cmd
                != &(Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::ReviewTool as i32,
                    tool_access: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("工具操作不能与其他操作混用。".into());
        }
        Ok(Some(op))
    }

    /// Do not admit mixed task, credential, inspection or peer operations.
    pub fn harness(
        &self,
    ) -> Result<Option<(&onagents_core::wire::HarnessCommand, &[u8; 32])>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::ManageHarnesses as i32 && cmd.harness.is_none() {
            return Ok(None);
        }
        let op = cmd.harness.as_ref().ok_or("缺少设备管理操作。")?;
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 64
            || cmd
                != &(Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::ManageHarnesses as i32,
                    harness: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("设备管理操作不可混用。".into());
        }
        Ok(Some((op, &self.digest)))
    }

    pub fn archive(&self) -> Result<Option<&ArchiveControl>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::AccountBackup as i32 && cmd.archive.is_none() {
            return Ok(None);
        }
        let op = cmd.archive.as_ref().ok_or("缺少备份操作。")?;
        let hex =
            |value: &str, size| value.len() == size && value.bytes().all(|c| c.is_ascii_hexdigit());
        let code = hex(&op.recovery_code, 64);
        let file = !op.path.is_empty() && op.archive_id.is_empty();
        let saved = op.path.is_empty() && hex(&op.archive_id, 32);
        let edit = !op.new_code.is_empty() || op.retire_origin;
        let allowed = match op.action() {
            ArchiveAction::ArchiveList => {
                op.path.is_empty()
                    && op.archive_id.is_empty()
                    && op.recovery_code.is_empty()
                    && !edit
                    && op.offset == 0
            }
            ArchiveAction::ArchiveCreate | ArchiveAction::ArchiveRestore => {
                file && code && !edit && op.offset == 0
            }
            ArchiveAction::ArchiveRead => saved && code && !edit,
            ArchiveAction::ArchiveRotate => {
                saved && code && hex(&op.new_code, 64) && op.offset == 0
            }
        };
        if !allowed
            || cmd.command_id.is_empty()
            || cmd.command_id.len() > 64
            || op.owner.is_empty()
            || op.owner.len() > 64
            || op.path.len() > 4096
            || op.archive_id.len() > 32
            || op.recovery_code.len() > 64
            || op.new_code.len() > 64
            || ArchiveAction::try_from(op.action).is_err()
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::AccountBackup as i32,
                    archive: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("无效的备份操作。".into());
        }
        Ok(Some(op))
    }

    // Peer display names have a separate route. Reject every mixed command
    // before it can be treated as a grant, task, pairing or chat action.
    pub fn device_name(&self) -> Result<Option<(&DeviceNameCommand, &[u8; 32])>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::DeviceName as i32 && cmd.device_name.is_none() {
            return Ok(None);
        }
        let op = cmd.device_name.as_ref().ok_or("缺少设备名称操作。")?;
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 64
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::DeviceName as i32,
                    device_name: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("无效的设备名称操作。".into());
        }
        Ok(Some((op, &self.digest)))
    }

    /// Host inspection is a local owner command, never an agent tool.
    pub fn inspection(&self) -> Result<Option<(&InspectionCommand, &[u8; 32])>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::InspectHost as i32 && cmd.inspection.is_none() {
            return Ok(None);
        }
        let op = cmd.inspection.as_ref().ok_or("缺少设备操作。")?;
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 64
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::InspectHost as i32,
                    inspection: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("无效的设备状态操作。".into());
        }
        Ok(Some((op, &self.digest)))
    }

    /// Only foreground adapters may consume this operation. It is mutually
    /// exclusive with normal tasks, account conversations and peer commands.
    pub fn account_link(&self) -> Result<Option<&LinkFrame>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::AccountLink as i32 && cmd.account_link.is_none() {
            return Ok(None);
        }
        let frame = cmd.account_link.as_ref().ok_or("缺少同步内容。")?;
        if *cmd
            != (Command {
                version: PROTOCOL_VERSION,
                operation: Operation::AccountLink as i32,
                account_link: Some(frame.clone()),
                ..Default::default()
            })
        {
            return Err("无效的本机同步命令。".into());
        }
        Ok(Some(frame))
    }

    /// Only the local owner may request the private chat journal. Reject an
    /// envelope containing any task, pairing or filesystem control fields.
    pub fn conversation(&self) -> Result<Option<(&ConversationCommand, &[u8; 32])>, String> {
        let cmd = self.command();
        if cmd.operation != Operation::Conversation as i32 && cmd.conversation.is_none() {
            return Ok(None);
        }
        let op = cmd.conversation.as_ref().ok_or("缺少会话操作。")?;
        let mut expected = ConversationCommand {
            action: op.action,
            owner: op.owner.clone(),
            thread: op.thread.clone(),
            ..Default::default()
        };
        match ConversationAction::try_from(op.action).map_err(|_| "未知的会话操作。")? {
            ConversationAction::UpdateChatResume => {
                let e = op.resume_edit.as_ref().ok_or("缺少接续操作。")?;
                let mut local = ResumeEdit {
                    operation: e.operation.clone(),
                    ..Default::default()
                };
                match e.operation.as_str() {
                    "drafts" if op.thread.is_empty() => local.allow_drafts = e.allow_drafts,
                    "select" if !op.thread.is_empty() => {}
                    "position" if !op.thread.is_empty() => local.message = e.message,
                    "resolve"
                        if e.revision.len() <= 4096 && !e.keep.is_empty() && e.keep.len() <= 96 =>
                    {
                        local.kind = e.kind.clone();
                        local.revision = e.revision.clone();
                        local.keep = e.keep.clone();
                    }
                    _ => return Err("无效的接续操作。".into()),
                }
                expected.resume_edit = Some(local);
            }
            ConversationAction::ReadChat => {
                if op.resume_edit.is_some() {
                    expected.resume_edit = Some(ResumeEdit {
                        operation: "preview".into(),
                        ..Default::default()
                    })
                }
                expected.before = op.before;
                if op.before == 0
                    && (op.thread.starts_with("group/")
                        || (op.thread.starts_with("agent/")
                            && !op.goal_id.is_empty()
                            && op.visible_through == Some(0)))
                {
                    expected.visible_through = op.visible_through;
                    if op.visible_through == Some(0) {
                        expected.goal_id.clone_from(&op.goal_id);
                    }
                }
            }
            ConversationAction::SearchChat => {
                if !op.thread.is_empty() || !op.search.as_ref().is_some_and(ChatSearch::is_valid) {
                    return Err("请检查搜索内容与范围。".into());
                }
                expected.search.clone_from(&op.search);
            }
            ConversationAction::SaveAgent => {
                if op
                    .agent
                    .as_ref()
                    .and_then(|a| a.tuning.as_ref())
                    .is_some_and(|p| !op.edit_tuning || !p.valid())
                {
                    return Err("请检查本机智能体的推理参数。".into());
                }
                expected.edit_tuning = op.edit_tuning;
                expected.agent.clone_from(&op.agent);
            }
            ConversationAction::FetchAgentSettings => {}
            ConversationAction::UpdateAgentSettings => {
                expected.settings.clone_from(&op.settings);
            }
            ConversationAction::SaveGroup => expected.group.clone_from(&op.group),
            ConversationAction::SendCitation => {
                let c = op.citation.as_ref().ok_or("请重新预览引用。")?;
                let src = c.source.as_ref().ok_or("请选择原文。")?;
                let bound = if op.thread.starts_with("agent/") {
                    c.remote.is_none()
                        && c.revision > 0
                        && c.recipient.len() == 64
                        && c.recipient.bytes().all(|b| b.is_ascii_hexdigit())
                } else if op.thread.starts_with("group/") {
                    c.remote.is_none() && c.revision > 0 && c.recipient.is_empty()
                } else {
                    c.revision == 0
                        && c.recipient.is_empty()
                        && c.remote.as_ref().is_some_and(|a| {
                            !a.device_id.is_empty() && op.thread == format!("remote/{}", a.id)
                        })
                };
                if !bound
                    || !src.is_valid()
                    || src.source == 0
                    || src.thread == op.thread
                    || c.stamp.len() != 32
                {
                    return Err("引用内容或接收方有变化，请重新预览。".into());
                }
                expected.citation.clone_from(&op.citation);
            }
            ConversationAction::SetGroupMemory => {
                expected.group_memory.clone_from(&op.group_memory);
                if op.group_memory.is_none() || !op.thread.starts_with("group/") {
                    return Err("请重新打开群记忆。".into());
                }
            }
            ConversationAction::SetGroupMemoEnabled => {
                if !op.thread.starts_with("group/") {
                    return Err("请在群聊中使用协同备忘录。".into());
                }
                expected.memo_enabled = op.memo_enabled;
            }
            ConversationAction::SaveGroupMemoMain => {
                if !op.thread.starts_with("group/") || op.memo_main.is_none() {
                    return Err("请重新打开协同备忘录。".into());
                }
                expected.memo_main.clone_from(&op.memo_main);
            }
            ConversationAction::SaveGroupMemoWork => {
                if !op.thread.starts_with("group/") || op.memo_work.is_none() {
                    return Err("请重新打开工作文档。".into());
                }
                expected.memo_work.clone_from(&op.memo_work);
            }
            ConversationAction::ReadGroupMemoDoc => {
                if !op.thread.starts_with("group/")
                    || op.memo_doc_id.is_empty()
                    || op.memo_doc_id.len() > 32
                {
                    return Err("工作文档标识无效。".into());
                }
                expected.memo_doc_id.clone_from(&op.memo_doc_id);
            }
            ConversationAction::DecideAgentTool => {
                if !(op.thread.starts_with("agent/") || op.thread.starts_with("group/"))
                    || op.tool_approval_id.len() != 32
                    || !op.tool_approval_id.bytes().all(|b| b.is_ascii_hexdigit())
                {
                    return Err("请重新核对工具请求。".into());
                }
                expected.tool_approval_id.clone_from(&op.tool_approval_id);
                expected.approve_tool = op.approve_tool;
            }
            ConversationAction::SaveAgentToolPolicy => {
                if !op.thread.starts_with("agent/") || op.tool_policy.is_none() {
                    return Err("请在本机智能体设置中配置基础工具。".into());
                }
                if !op.agent_directory_bookmark.is_empty() {
                    let policy = op.tool_policy.as_ref().unwrap();
                    if !cfg!(target_os = "macos")
                        || op.agent_directory_bookmark.len() > 16 * 1024
                        || !policy.enabled
                        || !policy.target_device_id.is_empty()
                        || !std::path::Path::new(&policy.root_dir).is_absolute()
                    {
                        return Err("请重新选择本机工具目录。".into());
                    }
                    expected
                        .agent_directory_bookmark
                        .clone_from(&op.agent_directory_bookmark);
                }
                expected.tool_policy.clone_from(&op.tool_policy);
            }
            ConversationAction::SetDeviceToolPermission => {
                if !op.thread.is_empty() || op.tool_permission.is_none() {
                    return Err("设备工具权限设置无效。".into());
                }
                expected.tool_permission.clone_from(&op.tool_permission);
            }
            ConversationAction::SetTaskSync
            | ConversationAction::CheckTaskCopies
            | ConversationAction::DeleteTaskCopies => {
                let policy = op.task_sync.as_ref().ok_or("缺少任务同步设置。")?;
                if !op.thread.is_empty()
                    || policy.revision == 0
                    || policy.binding.len() != 32
                    || !policy.binding.bytes().all(|b| b.is_ascii_hexdigit())
                    || policy.enabled != op.confirm_task_upload
                    || (op.action() != ConversationAction::SetTaskSync && policy.enabled)
                {
                    return Err("请在本机确认任务同步范围。".into());
                }
                expected.task_sync.clone_from(&op.task_sync);
                expected.confirm_task_upload = op.confirm_task_upload;
                if op.action() == ConversationAction::DeleteTaskCopies {
                    if op.copy_review_id.len() != 32
                        || !op.copy_review_id.bytes().all(|b| b.is_ascii_hexdigit())
                    {
                        return Err("请先核对本机云端副本。".into());
                    }
                    expected.copy_review_id.clone_from(&op.copy_review_id);
                }
            }
            ConversationAction::TransferGroup => {
                expected.target.clone_from(&op.target);
                expected.group_revision = op.group_revision;
            }
            ConversationAction::SavePreferences => expected.preferences.clone_from(&op.preferences),
            ConversationAction::StartGoal => {
                expected.allow_consult = op.allow_consult;
                expected.execution_limits.clone_from(&op.execution_limits);
                expected.text.clone_from(&op.text);
            }
            ConversationAction::AdjustGoal => {
                expected.goal_id.clone_from(&op.goal_id);
                expected.adjustment.clone_from(&op.adjustment);
            }
            ConversationAction::SaveDraft => {
                expected.text.clone_from(&op.text);
                if op.resume_draft_base.as_ref().is_none_or(|s| s.len() <= 96) {
                    expected.resume_draft_base.clone_from(&op.resume_draft_base);
                }
            }
            ConversationAction::StopGoal => {
                expected.goal_id.clone_from(&op.goal_id);
                expected.goal_version = op.goal_version;
            }
            ConversationAction::DiscardGoal => expected.goal_id.clone_from(&op.goal_id),
            ConversationAction::AcceptGoal | ConversationAction::ReviseGoal => {
                expected.goal_id.clone_from(&op.goal_id);
                expected.goal_version = op.goal_version;
                if op.action() == ConversationAction::ReviseGoal {
                    expected.text.clone_from(&op.text);
                }
            }
            ConversationAction::PrepareGoal => {
                expected.text.clone_from(&op.text);
                expected.goal_options.clone_from(&op.goal_options);
                expected.allow_consult = op.allow_consult;
                expected.execution_limits.clone_from(&op.execution_limits);
            }
            ConversationAction::ApproveGoal => {
                expected.goal_id.clone_from(&op.goal_id);
                expected.answer.clone_from(&op.answer);
                expected.allow_files = op.allow_files;
                expected.skip_questions = op.skip_questions;
            }
            ConversationAction::SourceFact
            | ConversationAction::SaveFact
            | ConversationAction::RemoveFact => {
                let edit = op.fact.as_ref().ok_or("缺少记忆操作。")?;
                let shape = match op.action() {
                    ConversationAction::SourceFact => {
                        edit.source != 0
                            && edit.id == 0
                            && edit.title.is_empty()
                            && edit.text.is_empty()
                            && edit.kind == 0
                    }
                    ConversationAction::RemoveFact => {
                        edit.id != 0
                            && edit.source == 0
                            && edit.title.is_empty()
                            && edit.text.is_empty()
                            && edit.kind == 0
                    }
                    _ => edit.source != 0 && !edit.title.is_empty() && !edit.text.is_empty(),
                };
                if !op.thread.starts_with("agent/") || edit.revision == 0 || !shape {
                    return Err("请重新确认记忆的来源和用途。".into());
                }
                expected.fact.clone_from(&op.fact);
            }
            ConversationAction::SendChat => {
                if let Some(selection) = &op.fact_selection {
                    if !op.thread.starts_with("agent/")
                        || selection.revision == 0
                        || selection.agent_revision == 0
                        || selection.recipient.len() != 64
                        || !selection.recipient.bytes().all(|b| b.is_ascii_hexdigit())
                        || !(1..=3).contains(&selection.ids.len())
                        || selection.ids.contains(&0)
                    {
                        return Err("请重新选择本次私聊使用的记忆。".into());
                    }
                    expected.fact_selection.clone_from(&op.fact_selection);
                }
                expected.text.clone_from(&op.text);
                expected.target.clone_from(&op.target);
            }
            ConversationAction::CancelReply => expected.pending = op.pending,
        }
        if cmd.command_id.is_empty()
            || cmd.command_id.len() > 96
            || *op != expected
            || *cmd
                != (Command {
                    version: PROTOCOL_VERSION,
                    command_id: cmd.command_id.clone(),
                    operation: Operation::Conversation as i32,
                    conversation: Some(op.clone()),
                    ..Default::default()
                })
        {
            return Err("无效的本机会话命令。".into());
        }
        Ok(Some((op, &self.digest)))
    }

    /// Legacy frames must not reach the internal account pairing controls.
    pub fn reject_legacy_pairing(&self) -> Result<(), String> {
        let cmd = self.command();
        if cmd.operation == Operation::ManageHosts as i32 || cmd.hosts.is_some() {
            return Err("已移除手工设备关联。".into());
        }
        Ok(())
    }

    /// Identical entry point for framed IPC and in-process byte buffers.
    pub fn submit<S: Repository, F: FileAccess>(
        &self,
        harness: &mut Harness<S, F>,
        env: Environment,
    ) -> Result<Dispatch, String> {
        harness.submit(&self.command, &self.digest, env)
    }
}

pub fn error_reply(error: String) -> Reply {
    Reply {
        version: PROTOCOL_VERSION,
        error,
        ..Default::default()
    }
}

pub fn encode_reply(reply: &Reply) -> Vec<u8> {
    if reply.encoded_len() > MAX_REPLY {
        return error_reply("回复超过本机传输上限。".into()).encode_to_vec();
    }
    reply.encode_to_vec()
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_core::wire::HostControl;
    #[test]
    fn model_grant_is_bounded_local_import_input_only() {
        let mut command = Command {
            version: PROTOCOL_VERSION,
            operation: Operation::ImportModel as i32,
            text: "/tmp/model.gguf".into(),
            model_bookmark: vec![42; 16 * 1024],
            ..Default::default()
        };
        let request = Request::decode(&command.encode_to_vec()).unwrap();
        assert_eq!(request.model_bookmark(), command.model_bookmark);
        assert!(request.command().model_bookmark.is_empty());
        assert_eq!(request.command().text, command.text);
        command.model_bookmark.push(0);
        assert!(Request::decode(&command.encode_to_vec()).is_err());
        command.model_bookmark.truncate(1);
        for op in [Operation::DownloadModel, Operation::Start, Operation::Sync] {
            command.set_operation(op);
            assert!(Request::decode(&command.encode_to_vec()).is_err());
        }
        command.set_operation(Operation::ImportModel);
        command.text.clear();
        assert!(Request::decode(&command.encode_to_vec()).is_err());
    }

    #[test]
    fn receipt_digest_includes_unknown_fields() {
        let mut bytes = Command {
            version: PROTOCOL_VERSION,
            ..Default::default()
        }
        .encode_to_vec();
        let a = Request::decode(&bytes).unwrap();
        bytes.extend([0xF8, 0x07, 1]);
        let b = Request::decode(&bytes).unwrap();
        assert_eq!(a.command(), b.command());
        assert_ne!(a.digest, b.digest);
    }

    #[test]
    fn management_refuses_mixed_envelopes_and_invalid_receipts() {
        let command = Command {
            version: PROTOCOL_VERSION,
            operation: Operation::ManageHarnesses as i32,
            command_id: "9".repeat(64),
            harness: Some(Default::default()),
            ..Default::default()
        };
        let parse = |c: &Command| Request::decode(&c.encode_to_vec()).unwrap();
        let request = parse(&command);
        let (_, digest) = request.harness().unwrap().unwrap();
        assert_eq!(digest, request.digest());
        for invalid in [
            Command {
                command_id: String::new(),
                ..command.clone()
            },
            Command {
                command_id: "A".repeat(65),
                ..command.clone()
            },
            Command {
                operation: Operation::Sync as i32,
                ..command.clone()
            },
            Command {
                harness: None,
                ..command.clone()
            },
            Command {
                inspection: Some(Default::default()),
                ..command.clone()
            },
            Command {
                conversation: Some(Default::default()),
                ..command.clone()
            },
            Command {
                device_name: Some(Default::default()),
                ..command.clone()
            },
            Command {
                text: "side effect".into(),
                ..command.clone()
            },
        ] {
            assert!(parse(&invalid).harness().is_err());
        }
    }

    #[test]
    fn device_name_is_exclusive_and_requires_a_bounded_receipt() {
        let parse = |cmd: &Command| Request::decode(&cmd.encode_to_vec()).unwrap();
        let clean = Command {
            version: PROTOCOL_VERSION,
            operation: Operation::DeviceName as i32,
            command_id: "a".repeat(64),
            device_name: Some(DeviceNameCommand::default()),
            ..Default::default()
        };
        let request = parse(&clean);
        let (op, digest) = request.device_name().unwrap().unwrap();
        assert_eq!(op, clean.device_name.as_ref().unwrap());
        assert_eq!(digest, &request.digest);
        assert!(parse(&Command {
            version: PROTOCOL_VERSION,
            ..Default::default()
        })
        .device_name()
        .unwrap()
        .is_none());
        for invalid in [
            Command {
                command_id: String::new(),
                ..clean.clone()
            },
            Command {
                command_id: "a".repeat(65),
                ..clean.clone()
            },
            Command {
                device_name: None,
                ..clean.clone()
            },
            Command {
                operation: Operation::Start as i32,
                ..clean.clone()
            },
            Command {
                operation: i32::MAX,
                ..clean.clone()
            },
            Command {
                text: "forged".into(),
                ..clean.clone()
            },
            Command {
                device_id: "local".into(),
                ..clean.clone()
            },
            Command {
                inspection: Some(InspectionCommand::default()),
                ..clean.clone()
            },
            Command {
                conversation: Some(ConversationCommand::default()),
                ..clean.clone()
            },
            Command {
                account_link: Some(LinkFrame::default()),
                ..clean.clone()
            },
            Command {
                hosts: Some(HostControl::default()),
                ..clean.clone()
            },
        ] {
            let request = parse(&invalid);
            assert!(request.device_name().is_err());
            assert!(!matches!(request.inspection(), Ok(Some(_))));
            assert!(!matches!(request.conversation(), Ok(Some(_))));
        }
    }

    #[test]
    fn inspection_cannot_also_dispatch_or_mix_with_chat() {
        let parse = |cmd: &Command| Request::decode(&cmd.encode_to_vec()).unwrap();
        let mut cmd = Command {
            version: PROTOCOL_VERSION,
            operation: Operation::InspectHost as i32,
            inspection: Some(InspectionCommand::default()),
            command_id: "id".into(),
            ..Default::default()
        };
        assert!(parse(&cmd).inspection().unwrap().is_some());
        cmd.text = "unrelated".into();
        assert!(parse(&cmd).inspection().is_err());
        cmd.text.clear();
        cmd.conversation = Some(ConversationCommand::default());
        assert!(parse(&cmd).inspection().is_err());
        assert!(parse(&cmd).conversation().is_err());
        cmd.conversation = None;
        cmd.set_operation(Operation::Start);
        assert!(parse(&cmd).inspection().is_err());
    }

    #[test]
    fn citation_binds_a_source_and_one_destination_and_refuses_a_mixed_send() {
        let accepts = |op: &ConversationCommand| {
            let request = Command {
                version: PROTOCOL_VERSION,
                command_id: "citation".into(),
                operation: Operation::Conversation.into(),
                conversation: Some(op.clone()),
                ..Default::default()
            };
            matches!(
                Request::decode(&request.encode_to_vec())
                    .unwrap()
                    .conversation(),
                Ok(Some(_))
            )
        };
        let mut op = ConversationCommand {
            action: ConversationAction::SendCitation.into(),
            owner: "owner".into(),
            thread: "agent/one".into(),
            citation: Some(onagents_core::wire::CitationSelection {
                source: Some(ChatSearch {
                    text: "核对".into(),
                    thread: "group/g".into(),
                    source: 7,
                    ..Default::default()
                }),
                stamp: vec![2; 32],
                revision: 1,
                recipient: "a".repeat(64),
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(accepts(&op));
        op.text = "替换".into();
        assert!(!accepts(&op));
        op.text.clear();
        op.set_action(ConversationAction::SendChat);
        assert!(!accepts(&op));
        op.set_action(ConversationAction::SendCitation);
        op.thread = "group/g".into();
        op.citation.as_mut().unwrap().recipient.clear();
        assert!(!accepts(&op));
        op.thread = "group/other".into();
        assert!(accepts(&op));
        op.citation
            .as_mut()
            .unwrap()
            .source
            .as_mut()
            .unwrap()
            .before = 9;
        assert!(!accepts(&op));
    }

    #[test]
    fn search_never_selects_a_thread_or_smuggles_another_action() {
        let accepts = |op: &ConversationCommand| {
            let cmd = Command {
                version: PROTOCOL_VERSION,
                command_id: "search".into(),
                operation: Operation::Conversation.into(),
                conversation: Some(op.clone()),
                ..Default::default()
            };
            Request::decode(&cmd.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok()
        };
        let valid = ConversationCommand {
            owner: "owner".into(),
            action: ConversationAction::SearchChat.into(),
            search: Some(ChatSearch {
                text: "发布".into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(accepts(&valid));
        for bad in [
            ConversationCommand {
                thread: "agent/m".into(),
                ..valid.clone()
            },
            ConversationCommand {
                text: "send".into(),
                ..valid.clone()
            },
            ConversationCommand {
                action: ConversationAction::SendChat.into(),
                ..valid.clone()
            },
            ConversationCommand {
                action: ConversationAction::ReadChat.into(),
                ..valid.clone()
            },
            ConversationCommand {
                visible_through: Some(0),
                ..valid.clone()
            },
            ConversationCommand {
                search: None,
                ..valid.clone()
            },
        ] {
            assert!(!accepts(&bad));
        }
        let q = valid.search.clone().unwrap();
        for bad in [
            ChatSearch::default(),
            ChatSearch {
                text: "a\nb".into(),
                ..q.clone()
            },
            ChatSearch {
                text: "字".repeat(65),
                ..q.clone()
            },
            ChatSearch {
                since: 20,
                until: 20,
                ..q.clone()
            },
            ChatSearch {
                thread: "group/../m".into(),
                ..q.clone()
            },
            ChatSearch {
                author: Some("group/x".into()),
                ..q.clone()
            },
            ChatSearch {
                source: 3,
                ..q.clone()
            },
            ChatSearch {
                source: 3,
                thread: "agent/m".into(),
                before: 4,
                ..q.clone()
            },
        ] {
            assert!(!accepts(&ConversationCommand {
                search: Some(bad),
                ..valid.clone()
            }));
        }
    }

    #[test]
    fn private_facts_are_never_group_input_or_background_draft_data() {
        use onagents_core::wire::{FactEdit, FactSelection};
        let accepts = |op: &ConversationCommand| {
            let cmd = Command {
                version: PROTOCOL_VERSION,
                command_id: "local".into(),
                operation: Operation::Conversation.into(),
                conversation: Some(op.clone()),
                ..Default::default()
            };
            Request::decode(&cmd.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok()
        };
        let mut op = ConversationCommand {
            thread: "agent/one".into(),
            owner: "owner".into(),
            action: ConversationAction::SendChat.into(),
            text: "one reply".into(),
            fact_selection: Some(FactSelection {
                revision: 1,
                agent_revision: 1,
                recipient: "a".repeat(64),
                ids: vec![4],
            }),
            ..Default::default()
        };
        assert!(accepts(&op));
        for thread in ["group/one", "remote/one", ""] {
            op.thread = thread.into();
            assert!(!accepts(&op));
        }
        op.thread = "agent/one".into();
        op.set_action(ConversationAction::SaveDraft);
        assert!(!accepts(&op));
        op.text.clear();
        op.set_action(ConversationAction::SourceFact);
        op.fact = Some(FactEdit {
            revision: 1,
            source: 3,
            ..Default::default()
        });
        assert!(!accepts(&op));
        op.fact_selection = None;
        assert!(accepts(&op));
        op.fact.as_mut().unwrap().text = "extra content".into();
        assert!(!accepts(&op));
        op.set_action(ConversationAction::RemoveFact);
        assert!(!accepts(&op));
        op.fact = Some(FactEdit {
            revision: 1,
            id: 4,
            ..Default::default()
        });
        assert!(accepts(&op));
        op.allow_files = true;
        assert!(!accepts(&op));
    }

    #[test]
    fn membership_messages_never_smuggle_workspace_commands() {
        let parse = |cmd: &Command| Request::decode(&cmd.encode_to_vec()).unwrap();
        let mut cmd = Command {
            version: PROTOCOL_VERSION,
            command_id: "local-only".into(),
            operation: Operation::ManageHosts.into(),
            task_id: 7,
            offset: 20,
            hosts: Some(HostControl::default()),
            ..Default::default()
        };
        assert!(parse(&cmd).reject_legacy_pairing().is_err());
        cmd.text = "unexpected payload".into();
        assert!(parse(&cmd).reject_legacy_pairing().is_err());
        cmd.text.clear();
        cmd.command_id.clear();
        assert!(parse(&cmd).reject_legacy_pairing().is_err());
        cmd.command_id = "id".into();
        cmd.operation = Operation::Sync.into();
        assert!(parse(&cmd).reject_legacy_pairing().is_err());
        cmd.hosts = None;
        parse(&cmd).reject_legacy_pairing().unwrap();
        cmd.operation = Operation::ManageHosts.into();
        assert!(parse(&cmd).reject_legacy_pairing().is_err());
    }

    #[test]
    fn task_sync_requires_an_explicit_local_choice_and_cannot_mix_with_chat() {
        let mut op = ConversationCommand {
            owner: "owner".into(),
            action: ConversationAction::SetTaskSync.into(),
            task_sync: Some(onagents_core::wire::TaskSyncPolicy {
                binding: "a".repeat(32),
                device_only: true,
                revision: 1,
                enabled: true,
            }),
            ..Default::default()
        };
        let allows = |op: &ConversationCommand| {
            let command = Command {
                command_id: "set-sync".into(),
                version: PROTOCOL_VERSION,
                operation: Operation::Conversation.into(),
                conversation: Some(op.clone()),
                ..Default::default()
            };
            Request::decode(&command.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok()
        };
        assert!(!allows(&op));
        op.confirm_task_upload = true;
        assert!(allows(&op));
        op.thread = "agent/owner".into();
        assert!(!allows(&op));
        op.thread.clear();
        op.task_sync.as_mut().unwrap().enabled = false;
        assert!(!allows(&op));
        op.confirm_task_upload = false;
        assert!(allows(&op));
        op.text = "payload".into();
        assert!(!allows(&op));
        op.text.clear();
        op.set_action(ConversationAction::CheckTaskCopies);
        assert!(allows(&op));
        op.task_sync.as_mut().unwrap().enabled = true;
        op.confirm_task_upload = true;
        assert!(!allows(&op));
        op.task_sync.as_mut().unwrap().enabled = false;
        op.confirm_task_upload = false;
        op.target = "another-device".into();
        assert!(!allows(&op));
        op.target.clear();
        op.set_action(ConversationAction::DeleteTaskCopies);
        assert!(!allows(&op));
        op.copy_review_id = "a".repeat(32);
        assert!(allows(&op));
        op.thread = "group/1".into();
        assert!(!allows(&op));
        op.thread.clear();
        op.set_action(ConversationAction::CheckTaskCopies);
        assert!(!allows(&op));
        op.set_action(ConversationAction::ReadChat);
        assert!(!allows(&op));
    }

    #[test]
    fn only_a_local_explicit_profile_save_can_include_agent_tuning() {
        use onagents_core::wire::{AgentTuning, ChatAgent};
        let mut cmd = ConversationCommand {
            owner: "first".into(),
            thread: "agent/one".into(),
            action: ConversationAction::SaveAgent.into(),
            edit_tuning: true,
            agent: Some(ChatAgent {
                id: "one".into(),
                tuning: Some(AgentTuning {
                    model_id: "f".repeat(64),
                    api: false,
                    max_input: 2048,
                    max_output: 512,
                    temperature_tenths: 8,
                }),
                ..Default::default()
            }),
            ..Default::default()
        };
        let valid = |op: &ConversationCommand| {
            let envelope = Command {
                command_id: "model".into(),
                version: PROTOCOL_VERSION,
                operation: Operation::Conversation as i32,
                conversation: Some(op.clone()),
                ..Default::default()
            };
            Request::decode(&envelope.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok_and(|op| op.is_some())
        };
        assert!(valid(&cmd));
        cmd.edit_tuning = false;
        assert!(!valid(&cmd));
        cmd.edit_tuning = true;
        cmd.agent
            .as_mut()
            .unwrap()
            .tuning
            .as_mut()
            .unwrap()
            .max_input = 6145;
        assert!(!valid(&cmd));
        cmd.agent = None;
        cmd.set_action(ConversationAction::SendChat);
        cmd.text = "文字".into();
        assert!(!valid(&cmd));
        cmd.text.clear();
        cmd.thread = "remote/one".into();
        cmd.set_action(ConversationAction::FetchAgentSettings);
        assert!(!valid(&cmd));
    }

    #[test]
    fn private_chat_rejects_mixed_controls_and_ambiguous_payloads() {
        let mut command = Command {
            command_id: "read".into(),
            version: PROTOCOL_VERSION,
            operation: Operation::Conversation as i32,
            conversation: Some(ConversationCommand {
                owner: "first".into(),
                thread: "agent/1".into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        let allowed = |cmd: &Command| {
            Request::decode(&cmd.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok_and(|op| op.is_some())
        };
        assert!(allowed(&command));
        command.task_id = 42;
        assert!(!allowed(&command));
        command.task_id = 0;
        command.conversation.as_mut().unwrap().text = "mixed".into();
        assert!(!allowed(&command));
        command.conversation.as_mut().unwrap().action = ConversationAction::SendChat as i32;
        assert!(allowed(&command));
        command.operation = Operation::Sync as i32;
        assert!(!allowed(&command));
    }

    #[test]
    fn only_the_latest_local_group_page_accepts_a_visible_cursor() {
        let valid = |thread: &str, before: u32, through: u32, action: ConversationAction| {
            let request = Command {
                command_id: "read".into(),
                version: PROTOCOL_VERSION,
                operation: Operation::Conversation as i32,
                conversation: Some(ConversationCommand {
                    owner: "account".into(),
                    thread: thread.into(),
                    before,
                    visible_through: Some(through),
                    action: action as i32,
                    ..Default::default()
                }),
                ..Default::default()
            };
            Request::decode(&request.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok_and(|op| op.is_some())
        };
        use ConversationAction::*;
        assert!(valid("group/team", 0, 0, ReadChat));
        assert!(valid("group/team", 0, 42, ReadChat));
        assert!(!valid("group/team", 1, 42, ReadChat));
        assert!(!valid("agent/team", 0, 42, ReadChat));
        assert!(!valid("remote/team", 0, 0, ReadChat));
        assert!(!valid("group/team", 0, 42, SaveDraft));
    }

    #[test]
    fn private_result_reads_are_local_and_do_not_move_the_read_cursor() {
        let allowed = |thread: &str, through, before, goal: &str| {
            let command = Command {
                version: PROTOCOL_VERSION,
                operation: Operation::Conversation as i32,
                command_id: "read".into(),
                conversation: Some(ConversationCommand {
                    owner: "account".into(),
                    thread: thread.into(),
                    action: ConversationAction::ReadChat as i32,
                    goal_id: goal.into(),
                    visible_through: through,
                    before,
                    ..Default::default()
                }),
                ..Default::default()
            };
            Request::decode(&command.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok_and(|op| op.is_some())
        };
        assert!(allowed("agent/a", Some(0), 0, "report"));
        assert!(!allowed("agent/a", None, 0, "report"));
        assert!(!allowed("agent/a", Some(0), 1, "report"));
        assert!(!allowed("agent/a", Some(1), 0, "report"));
        assert!(!allowed("agent/a", Some(0), 0, ""));
        assert!(!allowed("remote/a", Some(0), 0, "report"));
    }

    #[test]
    fn only_a_local_review_approval_accepts_a_file_grant() {
        let request = |action: ConversationAction, options: bool| {
            let op = ConversationCommand {
                owner: "user".into(),
                thread: "group/books".into(),
                goal_id: "review".into(),
                action: action as i32,
                allow_files: true,
                goal_options: options.then(Default::default),
                ..Default::default()
            };
            let command = Command {
                version: PROTOCOL_VERSION,
                operation: Operation::Conversation as i32,
                command_id: "cmd".into(),
                conversation: Some(op),
                ..Default::default()
            };
            Request::decode(&command.encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok_and(|v| v.is_some())
        };
        for action in [
            ConversationAction::PrepareGoal,
            ConversationAction::StartGoal,
            ConversationAction::DiscardGoal,
            ConversationAction::StopGoal,
            ConversationAction::SendChat,
        ] {
            assert!(!request(action, false));
        }
        assert!(request(ConversationAction::ApproveGoal, false));
        assert!(!request(ConversationAction::ApproveGoal, true));
    }

    #[test]
    fn wrong_versions_and_oversized_messages_fail_closed() {
        for body in [vec![], vec![8, 1], vec![0xff], vec![0; MAX_COMMAND + 1]] {
            assert!(Request::decode(&body).is_err());
        }
        let body = encode_reply(&error_reply("x".repeat(MAX_REPLY)));
        assert!(body.len() < MAX_REPLY);
        assert_eq!(
            Reply::decode(body.as_slice()).unwrap().version,
            PROTOCOL_VERSION
        );
    }

    #[test]
    fn group_memo_commands_validate_whitelist_and_thread() {
        let base = ConversationCommand {
            owner: "user".into(),
            thread: "group/memo".into(),
            ..Default::default()
        };
        let make = |op: &ConversationCommand| Command {
            version: PROTOCOL_VERSION,
            operation: Operation::Conversation as i32,
            command_id: "cmd-memo".into(),
            conversation: Some(op.clone()),
            ..Default::default()
        };
        for (action, body) in [
            (ConversationAction::SetGroupMemoEnabled, 1u32),
            (ConversationAction::SaveGroupMemoMain, 2),
            (ConversationAction::SaveGroupMemoWork, 3),
            (ConversationAction::ReadGroupMemoDoc, 4),
        ] {
            let mut op = base.clone();
            op.action = action as i32;
            match body {
                1 => op.memo_enabled = true,
                2 => {
                    op.memo_main = Some(onagents_core::wire::GroupMemoMainEdit {
                        text: "新背景".into(),
                        base_rev: 1,
                    })
                }
                3 => {
                    op.memo_work = Some(onagents_core::wire::GroupMemoWorkEdit {
                        title: "工作".into(),
                        status: "doing".into(),
                        plan: "计划".into(),
                        ..Default::default()
                    })
                }
                _ => op.memo_doc_id = "w1".into(),
            }
            assert!(Request::decode(&make(&op).encode_to_vec())
                .unwrap()
                .conversation()
                .unwrap()
                .is_some());

            let mut mixed = op.clone();
            mixed.text = "不该混入".into();
            assert!(Request::decode(&make(&mixed).encode_to_vec())
                .unwrap()
                .conversation()
                .is_err());

            let mut wrong_thread = op.clone();
            wrong_thread.thread = "agent/a".into();
            assert!(Request::decode(&make(&wrong_thread).encode_to_vec())
                .unwrap()
                .conversation()
                .is_err());
        }
    }

    #[test]
    fn basic_tool_commands_validate_whitelist_and_thread() {
        use onagents_core::wire::{AgentToolPolicy, DeviceToolPermission};
        let make = |op: &ConversationCommand| Command {
            version: PROTOCOL_VERSION,
            operation: Operation::Conversation as i32,
            command_id: "cmd-tools".into(),
            conversation: Some(op.clone()),
            ..Default::default()
        };
        let mut review = ConversationCommand {
            owner: "user".into(),
            thread: "agent/a1".into(),
            action: ConversationAction::DecideAgentTool as i32,
            tool_approval_id: "a".repeat(32),
            ..Default::default()
        };
        let valid = |cmd: &ConversationCommand| {
            Request::decode(&make(cmd).encode_to_vec())
                .unwrap()
                .conversation()
                .is_ok()
        };
        assert!(valid(&review));
        review.approve_tool = true;
        review.thread = "group/g1".into();
        assert!(valid(&review));
        review.text = "混入正文".into();
        assert!(!valid(&review));
        review.text.clear();
        review.tool_approval_id.clear();
        assert!(!valid(&review));

        let mut policy_op = ConversationCommand {
            owner: "user".into(),
            thread: "agent/a1".into(),
            action: ConversationAction::SaveAgentToolPolicy as i32,
            tool_policy: Some(AgentToolPolicy {
                enabled: true,
                allow_shell: true,
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(Request::decode(&make(&policy_op).encode_to_vec())
            .unwrap()
            .conversation()
            .unwrap()
            .is_some());
        let mut mixed = policy_op.clone();
        mixed.text = "混入正文".into();
        assert!(Request::decode(&make(&mixed).encode_to_vec())
            .unwrap()
            .conversation()
            .is_err());
        policy_op.thread = "group/g1".into();
        assert!(Request::decode(&make(&policy_op).encode_to_vec())
            .unwrap()
            .conversation()
            .is_err());

        let mut perm_op = ConversationCommand {
            owner: "user".into(),
            thread: String::new(),
            action: ConversationAction::SetDeviceToolPermission as i32,
            tool_permission: Some(DeviceToolPermission {
                allow_remote: true,
                ..Default::default()
            }),
            ..Default::default()
        };
        assert!(Request::decode(&make(&perm_op).encode_to_vec())
            .unwrap()
            .conversation()
            .unwrap()
            .is_some());
        perm_op.thread = "agent/a1".into();
        assert!(Request::decode(&make(&perm_op).encode_to_vec())
            .unwrap()
            .conversation()
            .is_err());
    }
}
