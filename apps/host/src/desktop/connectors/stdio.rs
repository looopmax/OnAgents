//! A bounded reader is needed before deserializing any third-party stdout.
//! Use the SDK's initialize types for both wire versions. No filesystem, MCP,
//! terminal or permission grant is advertised.
use super::launch;
use agent_client_protocol::{schema::ProtocolVersion, v1::schema as v1, v2::schema as v2};
use serde_json::{json, Value};
use std::{os::unix::fs::PermissionsExt, time::Duration};
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    process::{Child, ChildStdin, ChildStdout},
};

const INVALID: &str = "ACP 程序发送了无效或不支持的消息。";
const LIMIT: &str = "ACP 程序输出超过上限。";
struct Turn<'a> {
    session: &'a str,
    text: String,
    bytes: usize,
    frames: u32,
    complete: bool,
}
impl Turn<'_> {
    fn update(&mut self, params: &Value) -> Result<(), String> {
        if self.session.is_empty() || params["sessionId"].as_str() != Some(self.session) {
            return Ok(());
        }
        let u = &params["update"];
        match u["sessionUpdate"].as_str() {
            Some("agent_message_chunk") if u["content"]["type"] == "text" => {
                let s = u["content"]["text"].as_str().ok_or(INVALID)?;
                if self.text.len().saturating_add(s.len()) > 32768 {
                    return Err(LIMIT.into());
                }
                self.text.push_str(s);
            }
            Some("state_update") if u["state"] == "idle" && !u["stopReason"].is_null() => {
                if u["stopReason"] != "end_turn" {
                    return Err("ACP 程序未完成本次回复。".into());
                }
                self.complete = true;
            }
            _ => {}
        }
        Ok(())
    }
}
pub(super) struct Link {
    input: ChildStdin,
    output: BufReader<ChildStdout>,
    child: Child,
    dir: tempfile::TempDir,
    next: u64,
    pub version: u8,
    pub release: String,
    pub session: String,
}
impl Drop for Link {
    fn drop(&mut self) {
        if let Some(pid) = self.child.id() {
            // The child was created as leader of its own process group.
            unsafe {
                libc::kill(-(pid as i32), libc::SIGKILL);
            }
            let _ = self.child.start_kill();
        }
    }
}
impl Link {
    #[cfg(all(test, target_os = "macos"))]
    pub(super) fn pid(&self) -> u32 {
        self.child.id().expect("active ACP child")
    }

    pub async fn open(p: &launch::Program, version: u8, network: bool) -> Result<Self, String> {
        // The sandbox and session/new must name the same directory even
        // when TMPDIR begins with a macOS symlink such as /var or /tmp.
        let parent = std::env::temp_dir()
            .canonicalize()
            .map_err(|_| "无法创建隔离目录。")?;
        let dir = tempfile::Builder::new()
            .prefix("onagents-acp-")
            .permissions(std::fs::Permissions::from_mode(0o700))
            .tempdir_in(parent)
            .map_err(|_| "无法创建隔离目录。")?;
        let mut child = launch::spawn(p, &dir, network)?;
        let input = child.stdin.take().ok_or(INVALID)?;
        let output = BufReader::new(child.stdout.take().ok_or(INVALID)?);
        let mut client = Self {
            input,
            output,
            child,
            dir,
            next: 0,
            version,
            release: String::new(),
            session: String::new(),
        };
        let params = if version == 1 {
            serde_json::to_value(v1::InitializeRequest::new(ProtocolVersion::V1))
        } else {
            serde_json::to_value(v2::InitializeRequest::new(
                ProtocolVersion::V2,
                v2::Implementation::new("onagents", "1"),
            ))
        }
        .map_err(|_| INVALID)?;
        let (reply, _) = tokio::time::timeout(
            Duration::from_secs(8),
            client.request("initialize", params, ""),
        )
        .await
        .map_err(|_| "ACP 握手超时。")??;
        let release = if version == 1 {
            let hello: v1::InitializeResponse =
                serde_json::from_value(reply).map_err(|_| INVALID)?;
            if hello.protocol_version != ProtocolVersion::V1 {
                return Err(INVALID.into());
            }
            hello.agent_info.map(|i| i.version).unwrap_or_default()
        } else {
            let hello: v2::InitializeResponse =
                serde_json::from_value(reply).map_err(|_| INVALID)?;
            if hello.protocol_version != ProtocolVersion::V2 || hello.capabilities.session.is_none()
            {
                return Err(INVALID.into());
            }
            hello.info.version
        };
        // Do not expose arbitrary paths or tokens returned in vendor metadata.
        if !release.is_empty()
            && release.len() <= 32
            && release.bytes().all(|b| b.is_ascii_digit() || b == b'.')
        {
            client.release = release
        }
        Ok(client)
    }
    pub async fn new_session(&mut self) -> Result<(), String> {
        let (result, _) = self
            .request(
                "session/new",
                json!({"cwd":self.dir.path().join("workspace"),"mcpServers":[]}),
                "",
            )
            .await?;
        let id = result["sessionId"]
            .as_str()
            .filter(|s| !s.is_empty() && s.len() <= 512 && !s.chars().any(char::is_control))
            .ok_or(INVALID)?;
        self.session = id.to_owned();
        Ok(())
    }
    pub async fn prompt(&mut self, text: &str) -> Result<String, String> {
        let id = self.session.clone();
        let (_, reply) = self
            .request(
                "session/prompt",
                json!({"sessionId":id,"prompt":[{"type":"text","text":text}]}),
                &id,
            )
            .await?;
        if reply.trim().is_empty() {
            return Err("ACP 程序未返回文本。".into());
        }
        Ok(reply)
    }
    pub async fn cancel(&mut self) {
        if !self.session.is_empty() {
            let frame = json!({"jsonrpc":"2.0","method":"session/cancel","params":{"sessionId":self.session}});
            let _ = tokio::time::timeout(Duration::from_millis(100), self.write(frame)).await;
        }
    }
    async fn write(&mut self, frame: Value) -> Result<(), String> {
        let mut data = serde_json::to_vec(&frame).map_err(|_| INVALID)?;
        data.push(b'\n');
        self.input
            .write_all(&data)
            .await
            .map_err(|_| "ACP 程序已经退出。")?;
        self.input
            .flush()
            .await
            .map_err(|_| "ACP 程序已经退出。".into())
    }
    async fn frame(&mut self) -> Result<(Value, usize), String> {
        let mut bytes = Vec::new();
        loop {
            let chunk = self.output.fill_buf().await.map_err(|_| INVALID)?;
            if chunk.is_empty() {
                return Err("ACP 程序已经退出。".into());
            }
            let line = chunk.iter().position(|b| *b == b'\n');
            let count = line.map_or(chunk.len(), |i| i + 1);
            if bytes.len().saturating_add(count) > 65536 {
                return Err(LIMIT.into());
            }
            bytes.extend_from_slice(&chunk[..count]);
            self.output.consume(count);
            if line.is_some() {
                return Ok((
                    serde_json::from_slice(&bytes).map_err(|_| INVALID)?,
                    bytes.len(),
                ));
            }
        }
    }
    async fn request(
        &mut self,
        method: &str,
        params: Value,
        session: &str,
    ) -> Result<(Value, String), String> {
        self.next += 1;
        let id = self.next;
        self.write(json!({"jsonrpc":"2.0","id":id,"method":method,"params":params}))
            .await?;
        let mut turn = Turn {
            session,
            text: String::new(),
            bytes: 0,
            frames: 0,
            complete: false,
        };
        let mut response = None;
        loop {
            let (frame, n) = self.frame().await?;
            turn.bytes += n;
            turn.frames += 1;
            if turn.bytes > 2 * 1024 * 1024 || turn.frames > 4096 {
                return Err(LIMIT.into());
            }
            if frame["jsonrpc"] != "2.0" {
                return Err(INVALID.into());
            }
            let remote = &frame["id"];
            if let Some(callback) = frame["method"].as_str() {
                if !remote.is_null() {
                    let reply = if callback == "session/request_permission" {
                        json!({"jsonrpc":"2.0","id":remote,"result":{"outcome":{"outcome":"cancelled"}}})
                    } else {
                        json!({"jsonrpc":"2.0","id":remote,"error":{"code":-32601,"message":"Capability unavailable"}})
                    };
                    self.write(reply).await?;
                } else if callback == "session/update" {
                    turn.update(&frame["params"])?
                }
            } else if remote.as_u64() == Some(id) {
                if !frame["error"].is_null() {
                    return Err("ACP 程序拒绝了请求，请检查其可用状态。".into());
                }
                let value = frame
                    .get("result")
                    .filter(|r| r.is_object())
                    .ok_or(INVALID)?;
                if method == "session/prompt"
                    && self.version == 1
                    && value["stopReason"] != "end_turn"
                {
                    return Err("ACP 程序未完成本次回复。".into());
                }
                if method == "session/prompt"
                    && self.version == 2
                    && value["messageId"].as_str().is_none()
                {
                    return Err(INVALID.into());
                }
                response = Some(value.clone());
            }
            if response.is_some()
                && (method != "session/prompt" || self.version == 1 || turn.complete)
            {
                return Ok((response.take().ok_or(INVALID)?, turn.text));
            }
        }
    }
}
