//! One ACP connection, one negotiated protocol, no ambient workspace access.
//! The SDK owns negotiation, validation and JSON-RPC framing. Both versions
//! use the same file-free Harness and the locally selected model.
mod v1;
mod v2;

use super::{engine, model, provider::ModelProviderConfig};
use agent_client_protocol::{Agent, ConnectTo, Error, Stdio};
use onagents_core::wire::{
    AcpService, ChatAgent, ChatMessage, ChatState, InstallStage, Member, Model,
};
use onagents_runtime::{ChatHistory, Environment, Harness};
use onagents_storage::Sqlite;
use onagents_tools::NoFiles;
use serde_json::Value;
use std::{
    io,
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
};

const RELEASE: &str = env!("CARGO_PKG_VERSION");
const MAX_SESSIONS: usize = 64;

pub(super) fn description(
    provider: &ModelProviderConfig,
    model: &Model,
    installing: bool,
) -> AcpService {
    let ready = if provider.is_openai() {
        provider.is_openai_ready()
    } else {
        model.engine && !installing && model.stage() == InstallStage::Ready
    };
    AcpService::text_v1_v2(RELEASE, ready)
}

fn prompt_text(blocks: &Value) -> Result<String, Error> {
    let mut text = String::new();
    for block in blocks.as_array().ok_or_else(Error::invalid_params)? {
        if !text.is_empty() {
            text.push('\n');
        }
        match block["type"].as_str() {
            Some("text") => {
                text.push_str(block["text"].as_str().ok_or_else(Error::invalid_params)?)
            }
            // Resource links are required input. Treat them as a reference
            // in the user's message, never as authorization to open a URI.
            Some("resource_link") => {
                let name = block["name"].as_str().ok_or_else(Error::invalid_params)?;
                let uri = block["uri"].as_str().ok_or_else(Error::invalid_params)?;
                if name.trim().is_empty()
                    || name.chars().any(char::is_control)
                    || reqwest::Url::parse(uri).is_err()
                    || uri.chars().any(char::is_whitespace)
                    || uri.chars().any(char::is_control)
                {
                    return Err(Error::invalid_params());
                }
                text.push_str(&format!("[资源引用：{name} · {uri}]"));
            }
            _ => return Err(Error::invalid_params()),
        }
        // Every Unicode scalar occupies at most four UTF-8 bytes.
        if text.len() > 4 * 1500 {
            return Err(Error::invalid_params());
        }
    }
    if text.trim().is_empty() || text.chars().count() > 1500 || text.contains('\0') {
        return Err(Error::invalid_params());
    }
    Ok(text)
}

fn remember(history: &mut Vec<ChatMessage>, prompt: String, answer: String) {
    for (author, text) in [("", prompt), ("onagents", answer)] {
        history.push(ChatMessage {
            author: author.into(),
            text,
            state: ChatState::Posted as i32,
            ..Default::default()
        });
    }
    // Match the eight complete pairs the Harness can use. Cancelled turns
    // remain visible in the v2 transcript but never become model context.
    if history.len() > 16 {
        history.drain(..2);
    }
}

#[derive(Clone)]
struct Backend {
    dir: PathBuf,
    prefix: String,
    serial: Arc<AtomicU64>,
    slot: Arc<tokio::sync::Semaphore>,
}

impl Backend {
    fn new(dir: PathBuf) -> io::Result<Self> {
        let db =
            Sqlite::open_with_device_name(Path::new(":memory:"), None).map_err(io::Error::other)?;
        let prefix = db.device_profile().map_err(io::Error::other)?.id;
        Ok(Self {
            dir,
            prefix,
            serial: Arc::new(AtomicU64::new(0)),
            slot: Arc::new(tokio::sync::Semaphore::new(1)),
        })
    }

    fn session_id(&self) -> String {
        format!(
            "{}-{}",
            self.prefix,
            self.serial.fetch_add(1, Ordering::Relaxed)
        )
    }

    fn profile(&self) -> AcpService {
        AcpService::text_v1_v2(RELEASE, false)
    }

    async fn infer(
        &self,
        session: &str,
        history: &[ChatMessage],
        prompt: &str,
    ) -> Result<String, Error> {
        let _slot = self
            .slot
            .acquire()
            .await
            .map_err(|_| Error::internal_error())?;
        let provider = ModelProviderConfig::load(&self.dir.join("model-provider.json"));
        let unavailable =
            || Error::internal_error().data("Configure a usable default model in OnAgents");
        let model_path = self.dir.join(model::ACTIVE);
        if provider.is_openai() {
            if !provider.is_openai_ready() {
                return Err(unavailable());
            }
        } else {
            let dir = self.dir.clone();
            let model = tokio::task::spawn_blocking(move || model::inspect(&dir))
                .await
                .map_err(|_| unavailable())?;
            if model.stage() != InstallStage::Ready || model::preflight(&model, 0).is_err() {
                return Err(unavailable());
            }
        }
        // Each cancellable future owns its reservation. Dropping that future
        // destroys the in-memory journal and the HTTP request / worker together.
        let store = Sqlite::open_with_device_name(Path::new(":memory:"), None)
            .map_err(|_| Error::internal_error())?;
        let mut harness = Harness::new(store, NoFiles);
        let agent = ChatAgent {
            member: Some(Member {
                name: "OnAgents".into(),
                instructions:
                    "根据用户的消息提供帮助。资源引用只含名称与地址，不能假定已读取其内容。".into(),
                ..Default::default()
            }),
            role: "助理".into(),
            ..Default::default()
        };
        let turn = harness
            .begin_chat(
                session,
                &agent,
                ChatHistory::Direct(history),
                prompt,
                Environment::embedded(Ok(())),
            )
            .map_err(|_| Error::invalid_params())?;
        let task = async {
            if provider.is_openai() {
                engine::infer_openai(&provider, turn.call, |_| {}).await
            } else {
                engine::infer(&model_path, turn.call, None, |_| {}).await
            }
        };
        let result = tokio::time::timeout(turn.remaining, task)
            .await
            .unwrap_or_else(|_| Err("Timeout".into()));
        // Do not copy provider errors (potential endpoints or credentials) to a client.
        harness
            .end_text(turn.ticket, result)
            .map_err(|_| Error::internal_error().data("The model could not complete this prompt"))
    }
}

pub(super) async fn serve(dir: PathBuf) -> io::Result<()> {
    let backend = Backend::new(dir)?;
    Agent
        .protocol_router()
        .with_v1(v1::builder(backend.clone()))
        .with_v2(v2::builder(backend))
        .connect_to(Stdio::new())
        .await
        .map_err(|_| io::Error::other("ACP connection closed with an error"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn references_preserve_the_provided_uri_and_reject_invalid_blocks() {
        let link = json!({"type":"resource_link","name":"示例","uri":"file:///tmp/absent.txt"});
        let blocks = json!([{"type":"text","text":"解释"}, link]);
        assert_eq!(
            prompt_text(&blocks).unwrap(),
            "解释\n[资源引用：示例 · file:///tmp/absent.txt]"
        );
        for invalid in [
            json!(null),
            json!([]),
            json!([{"type":"text","text":"  "}]),
            json!([{"type":"text","text":"a\0b"}]),
            json!([{"type":"unknown"}]),
            json!([{"type":"resource_link","name":"n","uri":":::bad"}]),
            json!([{"type":"resource_link","name":"a\nb","uri":"test:item"}]),
            json!([{"type":"resource_link","name":"n","uri":"test:unsafe string"}]),
            json!([{"type":"image","data":"YQ==","mimeType":"image/png"}]),
        ] {
            assert!(prompt_text(&invalid).is_err());
        }
    }

    #[test]
    fn prompt_limit_counts_unicode_and_separators() {
        let part = |n| json!({"type":"text","text":"界".repeat(n)});
        assert_eq!(
            prompt_text(&json!([part(1500)])).unwrap().chars().count(),
            1500
        );
        assert!(prompt_text(&json!([part(750), part(750)])).is_err());
        assert!(prompt_text(&json!([part(6001)])).is_err());
    }

    #[test]
    fn only_the_last_eight_complete_turns_form_model_context() {
        let mut history = Vec::new();
        for n in 1..=11 {
            remember(&mut history, format!("ask {n}"), format!("answer {n}"));
        }
        assert_eq!(history.len(), 16);
        let (turns, remainder) = history.as_chunks::<2>();
        assert!(remainder.is_empty());
        for (i, [ask, answer]) in turns.iter().enumerate() {
            assert!(ask.author.is_empty());
            assert_eq!(ask.text, format!("ask {}", i + 4));
            assert_eq!(answer.author, "onagents");
            assert_eq!(answer.text, format!("answer {}", i + 4));
        }
    }

    #[test]
    fn advertised_readiness_tracks_default_provider_and_install_stage() {
        let local = ModelProviderConfig {
            mode: "local_gguf".into(),
            ..Default::default()
        };
        let ready = Model {
            stage: InstallStage::Ready as i32,
            engine: true,
            ..Default::default()
        };
        let service = description(&local, &ready, false);
        assert!(service.model_ready);
        assert_eq!(service.supported_protocol_versions, [1, 2]);
        assert!(!description(&local, &ready, true).model_ready);
        assert!(!description(&local, &Model::default(), false).model_ready);
        let mut remote = ModelProviderConfig {
            mode: "openai".into(),
            ..Default::default()
        };
        assert!(!description(&remote, &ready, false).model_ready);
        remote.api_key = "isolated-test".into();
        assert!(description(&remote, &Model::default(), false).model_ready);
    }
}
