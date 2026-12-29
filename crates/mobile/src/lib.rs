//! One foreground workspace per application process. Platform glue supplies
//! a private directory, serializes lifecycle events and schedules calls away
//! from the UI thread. All command semantics stay in the shared Harness.
#![deny(unsafe_code)]

#[allow(unsafe_code)]
mod ffi;

use onagents_bridge::{encode_reply, error_reply, Request};
use onagents_core::{
    wire::{HostCapabilities, Reply},
    PROTOCOL_VERSION,
};
use onagents_runtime::{Action, Environment, Harness};
use onagents_storage::{ConversationStore, Sqlite};
use onagents_tools::NoFiles;
use std::path::{Path, PathBuf};

type Local = Harness<Sqlite, NoFiles>;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
enum Error {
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
}

impl Mobile {
    fn enter(&mut self, directory: &Path) -> Result<i64, Error> {
        if !directory.is_absolute() {
            return Err(Error::Invalid);
        }
        let directory = directory.canonicalize().map_err(|_| Error::Storage)?;
        if self.directory.as_ref().is_some_and(|p| p != &directory) {
            return Err(Error::Invalid);
        }
        let next = self.generation.checked_add(1).ok_or(Error::Internal)?;
        if !self.stopped && self.harness.is_none() {
            self.harness = Some(open(&directory)?);
        }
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
        self.check(owner)?;
        if self.harness.is_none() {
            let directory = self.directory.as_ref().ok_or(Error::Inactive)?;
            self.harness = Some(open(directory)?);
        }
        self.stopped = false;
        Ok(())
    }

    fn close(&mut self) -> Result<(), Error> {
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
            if let Some((op, digest)) = request.conversation()? {
                if op.action() == onagents_core::wire::ConversationAction::StartGoal {
                    return Err("当前设备尚未接入目标执行器。".into());
                }
                if self.chats.is_none() {
                    let dir = self.directory.as_ref().ok_or("缺少工作区。")?;
                    self.chats = Some(ConversationStore::open(&dir.join("conversations.sqlite3"))?);
                }
                let chats = self.chats.as_mut().ok_or("无法访问会话。")?;
                chats.apply(op, &request.command().command_id, digest, false)?;
                return Ok(Reply {
                    version: PROTOCOL_VERSION,
                    conversation: Some(chats.view(&op.owner, &op.thread, op.before)?),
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

fn open(directory: &Path) -> Result<Local, Error> {
    let storage = Sqlite::open(&directory.join("workspace.sqlite3")).map_err(|_| Error::Storage)?;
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
