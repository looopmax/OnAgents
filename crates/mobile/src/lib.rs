//! One foreground workspace per application process. Platform glue supplies
//! a private directory, serializes lifecycle events and schedules calls away
//! from the UI thread. All command semantics stay in the shared Harness.
#![deny(unsafe_code)]

pub mod basic_tools;
#[allow(unsafe_code)]
mod ffi;
pub mod js_tool;
mod link;
#[cfg(unix)]
#[allow(unsafe_code)]
mod sh_runner;

use onagents_bridge::{encode_reply, error_reply, Request};
use onagents_core::{
    wire::{HostCapabilities, LinkAction, Reply},
    PROTOCOL_VERSION,
};
use onagents_runtime::{Action, Environment, Harness};
use onagents_storage::{ConversationStore, Sqlite};
use onagents_tools::NoFiles;
use std::path::{Path, PathBuf};

type Local = Harness<Sqlite, NoFiles>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum Error {
    Invalid = -1,
    Inactive = -2,
    Stopped = -3,
    Storage = -4,
    Internal = -5,
}

#[derive(Default)]
struct Mobile {
    directory: Option<PathBuf>,
    generation: i64,
    visible: bool,
    stopped: bool,
    harness: Option<Local>,
    chats: Option<ConversationStore>,
    controller: Option<link::Controller>,
}

impl Mobile {
    fn enter(&mut self, directory: &Path) -> Result<i64, Error> {
        self.enter_with_device_name(directory, None)
    }

    fn enter_with_device_name(
        &mut self,
        directory: &Path,
        system_name: Option<&str>,
    ) -> Result<i64, Error> {
        if !directory.is_absolute() {
            return Err(Error::Invalid);
        }
        let directory = directory.canonicalize().map_err(|_| Error::Storage)?;
        if self.directory.as_ref().is_some_and(|p| p != &directory) {
            return Err(Error::Invalid);
        }
        let next = self.generation.checked_add(1).ok_or(Error::Internal)?;
        if !self.stopped && self.harness.is_none() {
            self.harness = Some(open(&directory, system_name)?);
        }
        self.controller = None;
        self.directory = Some(directory);
        self.generation = next;
        self.visible = true;
        Ok(next)
    }

    fn check(&self, owner: i64) -> Result<(), Error> {
        if !self.visible || owner <= 0 || owner != self.generation {
            return Err(Error::Inactive);
        }
        Ok(())
    }

    fn restart(&mut self, owner: i64) -> Result<(), Error> {
        self.restart_with_device_name(owner, None)
    }

    fn restart_with_device_name(
        &mut self,
        owner: i64,
        system_name: Option<&str>,
    ) -> Result<(), Error> {
        self.check(owner)?;
        if self.harness.is_none() {
            let directory = self.directory.as_ref().ok_or(Error::Inactive)?;
            self.harness = Some(open(directory, system_name)?);
        }
        self.stopped = false;
        Ok(())
    }

    fn close(&mut self) -> Result<(), Error> {
        self.controller = None;
        self.chats = None;
        if let Some(mut session) = self.harness.take() {
            session.shutdown().map_err(|_| Error::Storage)?;
        }
        Ok(())
    }

    fn leave(&mut self, owner: i64) -> Result<(), Error> {
        if owner <= 0 || owner != self.generation {
            return Err(Error::Inactive);
        }
        self.visible = false;
        self.close()
    }

    fn exchange(&mut self, owner: i64, body: &[u8]) -> Result<Vec<u8>, Error> {
        self.check(owner)?;
        if self.stopped {
            return Err(Error::Stopped);
        }
        let harness = self.harness.as_mut().ok_or(Error::Storage)?;
        let reply = (|| {
            let request = Request::decode(body)?;
            if let Some(frame) = request.account_link()? {
                let dir = self.directory.as_ref().ok_or("缺少工作区。")?;
                let state = if frame.action() == LinkAction::LinkOpen {
                    let next = link::Controller::open(dir, frame)?;
                    if self.chats.is_none() {
                        self.chats =
                            Some(ConversationStore::open(&dir.join("conversations.sqlite3"))?);
                    }
                    if let (Some(previous), Some(db)) = (&self.controller, &mut self.chats) {
                        db.clear_account_controls()?;
                        if previous.owner() != next.owner() {
                            db.stop_account_goals(previous.owner())?;
                        }
                    }
                    let result = next.opening();
                    self.controller = Some(next);
                    result
                } else {
                    let link = self.controller.as_mut().ok_or("请重新连接账号。")?;
                    let result = link.exchange(
                        harness.repository(),
                        self.chats.as_mut().ok_or("无法访问会话。")?,
                        frame,
                    )?;
                    if frame.action() == LinkAction::LinkClose {
                        self.controller = None;
                    }
                    result
                };
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    account_link: Some(state),
                    ..Default::default()
                });
            }
            if let Some((op, digest)) = request.device_models()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                if op.owner != link.owner() || op.device_id.is_empty() {
                    return Err("请选择同账号的执行设备。".into());
                }
                let db = self.chats.as_mut().ok_or("无法访问设备状态。")?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    device_models: Some(db.manage_models(
                        op,
                        &request.command().command_id,
                        digest,
                        &link.view(),
                        None,
                    )?),
                    ..Default::default()
                });
            }
            if let Some(op) = request.attachment()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                if op.owner != link.owner() {
                    return Err("账号已更改。".into());
                }
                let db = self.chats.as_ref().ok_or("无法访问附件。")?;
                let answer = db.attachment_command(
                    op,
                    &request.command().command_id,
                    &link.view(),
                    None,
                    false,
                )?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    attachment: Some(answer),
                    ..Default::default()
                });
            }
            if request.tool_access()?.is_some() {
                return Err("请在执行设备上审批本机操作。".into());
            }
            if let Some((op, digest)) = request.harness()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                if op.owner != link.owner() || op.device_id.is_empty() {
                    return Err("请选择同账号的执行设备。".into());
                }
                let db = self.chats.as_mut().ok_or("无法访问设备状态。")?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    harness: Some(db.manage_harnesses(
                        op,
                        &request.command().command_id,
                        digest,
                        &link.view(),
                        None,
                    )?),
                    ..Default::default()
                });
            }
            if let Some((op, digest)) = request.device_name()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                if op.owner != link.owner() {
                    return Err("设备所属账号已切换。".into());
                }
                let db = self.chats.as_mut().ok_or("无法访问设备状态。")?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    device_name: Some(db.device_name(
                        op,
                        &request.command().command_id,
                        digest,
                        &link.view(),
                    )?),
                    ..Default::default()
                });
            }
            if let Some((op, digest)) = request.inspection()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                if op.owner != link.owner() {
                    return Err("设备所属账户已切换。".into());
                }
                let db = self.chats.as_mut().ok_or("无法访问设备状态。")?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    inspection: Some(db.inspect_host(
                        op,
                        &request.command().command_id,
                        digest,
                        &link.view(),
                        false,
                    )?),
                    ..Default::default()
                });
            }
            if let Some((op, digest)) = request.conversation()? {
                let link = self.controller.as_ref().ok_or("请先连接已登录的账号。")?;
                let db = self.chats.as_mut().ok_or("无法访问会话。")?;
                let view = link.conversation(db, op, &request.command().command_id, digest)?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    conversation: Some(view),
                    ..Default::default()
                });
            }
            dispatch(harness, &request)
        })()
        .unwrap_or_else(error_reply);
        if reply.stopping {
            // Only an accepted STOP_HOST is sticky. Closing the Activity or
            // losing visibility releases the writer without setting this bit.
            self.stopped = true;
            self.close()?;
        } else if harness.stopping() {
            self.close()?;
            return Err(Error::Storage);
        }
        Ok(encode_reply(&reply))
    }
}

/// Safe owner for native process adapters written in Rust. The C exports
/// use this same process-wide slot, so an old connection cannot release a
/// newer writer when it is dropped.
pub struct ForegroundSession(i64);

impl ForegroundSession {
    pub fn enter(directory: &Path) -> Result<Self, Error> {
        ffi::guarded(|host| host.enter(directory)).map(Self)
    }

    pub fn restart(&self) -> Result<(), Error> {
        ffi::guarded(|host| host.restart(self.0))
    }

    pub fn exchange(&self, command: &[u8]) -> Result<Vec<u8>, Error> {
        if !(1..=onagents_bridge::MAX_COMMAND).contains(&command.len()) {
            return Err(Error::Invalid);
        }
        let response = ffi::guarded(|host| host.exchange(self.0, command))?;
        if !(1..=onagents_bridge::MAX_REPLY).contains(&response.len()) {
            return Err(Error::Internal);
        }
        Ok(response)
    }
}

impl Drop for ForegroundSession {
    fn drop(&mut self) {
        let _ = ffi::guarded(|host| host.leave(self.0));
    }
}

fn open(directory: &Path, system_name: Option<&str>) -> Result<Local, Error> {
    let storage = Sqlite::open_with_device_name(&directory.join("workspace.sqlite3"), system_name)
        .map_err(|_| Error::Storage)?;
    Ok(Harness::new(storage, NoFiles))
}

fn dispatch(harness: &mut Local, request: &Request) -> Result<Reply, String> {
    let environment = Environment::embedded(Err("此设备未接入本机推理。".into()));
    let work = request.submit(harness, environment)?;
    let mut reply = Reply {
        version: PROTOCOL_VERSION,
        ..Default::default()
    };
    match work.action {
        Action::None | Action::Cancel => {
            let mut snapshot = harness.snapshot(work.selected, work.offset, None)?;
            snapshot.capabilities = Some(HostCapabilities {
                account_link: true,
                device_only: true,
                host_inspection: true,
                device_naming: true,
                harness_management: true,
                model_control: true,
                device_attachments: true,
                conversations: true,
                ..Default::default()
            });
            reply.snapshot = Some(snapshot);
        }
        Action::Stop => reply.stopping = true,
        // Unsupported actions must be rejected before committing a receipt.
        Action::Infer(_)
        | Action::Install { .. }
        | Action::CancelInstall
        | Action::Discover { .. }
        | Action::EndDiscovery => {
            harness.shutdown()?;
            return Err("本机服务能力不匹配。".into());
        }
    }
    Ok(reply)
}

#[cfg(test)]
mod tests;
