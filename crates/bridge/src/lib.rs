//! Protobuf body codec shared by local IPC and in-process embeddings. Framing
//! and caller authentication are the transport's responsibility.
#![forbid(unsafe_code)]
use onagents_core::{
    wire::{Command, Reply},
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
    digest: [u8; 32],
}

impl Request {
    pub fn decode(body: &[u8]) -> Result<Self, String> {
        if !(1..=MAX_COMMAND).contains(&body.len()) {
            return Err("命令大小超出限制。".into());
        }
        let command = Command::decode(body).map_err(|_| "命令格式无效。")?;
        if command.version != PROTOCOL_VERSION {
            return Err("客户端和本机服务版本不兼容。".into());
        }
        Ok(Self {
            command,
            digest: Sha256::digest(body).into(),
        })
    }

    pub fn command(&self) -> &Command {
        &self.command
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
}
