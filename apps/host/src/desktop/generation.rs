//! Per-agent preferences are local. Only a numeric projection is passed
//! to a local inference worker. A change of model or endpoint suspends the
//! old override, even when the user follows a device-wide default.
use super::provider::ModelProviderConfig;
use onagents_core::wire::{AgentTuning, ChatAgent, ChatBackend, ChatModelLimits, ChatModelOptions};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Debug, Copy, Clone, PartialEq, Serialize, Deserialize)]
pub(super) struct Generation {
    pub temperature_tenths: u32,
    pub max_input: u32,
    pub max_output: u32,
}

impl Generation {
    pub fn local_valid(&self) -> bool {
        self.temperature_tenths <= 20
            && (512..=AgentTuning::LOCAL_INPUT).contains(&self.max_input)
            && (16..=AgentTuning::MAX_OUTPUT).contains(&self.max_output)
    }
}

impl From<&AgentTuning> for Generation {
    fn from(value: &AgentTuning) -> Self {
        Self {
            temperature_tenths: value.temperature_tenths,
            max_input: value.max_input,
            max_output: value.max_output,
        }
    }
}

impl ModelProviderConfig {
    fn limits(&self, api: bool) -> Option<ChatModelLimits> {
        let (model_id, name, max_input, temperature_tenths, max_output) = if api {
            if !self.api_configured() {
                return None;
            }
            let mut endpoint = reqwest::Url::parse(&self.chat_url()).ok()?;
            if !matches!(endpoint.scheme(), "http" | "https") || !endpoint.has_host() {
                return None;
            }
            // Query strings, user info and credentials are not identity fields.
            endpoint.set_query(None);
            endpoint.set_fragment(None);
            endpoint.set_username("").ok()?;
            endpoint.set_password(None).ok()?;
            let name = self.model.trim();
            let key = format!("api\0{}\0{}", endpoint.as_str(), name);
            (
                format!("{:x}", Sha256::digest(key)),
                name.chars().filter(|c| !c.is_control()).take(96).collect(),
                AgentTuning::API_INPUT,
                (self.temperature.clamp(0., 2.) * 10.).round() as u32,
                self.max_tokens.clamp(16, AgentTuning::MAX_OUTPUT),
            )
        } else {
            (
                super::model::SHA256.to_owned(),
                "Qwen3-1.7B · GGUF".into(),
                AgentTuning::LOCAL_INPUT,
                0,
                AgentTuning::MAX_OUTPUT,
            )
        };
        Some(ChatModelLimits {
            initial: Some(AgentTuning {
                model_id,
                temperature_tenths,
                max_output,
                max_input,
                api,
            }),
            name,
            input_ceiling: max_input,
            output_ceiling: AgentTuning::MAX_OUTPUT,
        })
    }

    pub(super) fn model_options(&self) -> ChatModelOptions {
        ChatModelOptions {
            local: self.limits(false),
            api: self.limits(true),
            api_default: self.is_openai(),
        }
    }

    pub(super) fn for_chat(&self, agent: &ChatAgent) -> Self {
        let mut provider = self.active_provider();
        match agent.backend() {
            ChatBackend::DeviceDefault => {}
            ChatBackend::DeviceApi => provider.mode = "openai".into(),
            ChatBackend::DeviceGguf => provider.mode = "local_gguf".into(),
        }
        provider.tuning = None;
        let Some(tuning) = agent.tuning.as_ref() else {
            return provider;
        };
        if tuning.valid()
            && provider.is_openai() == tuning.api
            && provider
                .limits(tuning.api)
                .and_then(|limits| limits.initial)
                .is_some_and(|initial| initial.model_id == tuning.model_id)
        {
            provider.tuning = Some(Generation::from(tuning));
        }
        provider
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use prost::Message;

    #[test]
    fn bindings_exclude_credentials_and_reject_wrong_backends_and_model_changes() {
        let cfg = ModelProviderConfig {
            model: "model-a".into(),
            api_key: "credential-not-for-ui".into(),
            temperature: 0.4,
            base_url: "https://example.test/private/v1".into(),
            ..Default::default()
        };
        let options = cfg.model_options();
        let raw = String::from_utf8_lossy(&options.encode_to_vec()).to_string();
        assert!(!raw.contains("credential") && !raw.contains("example.test"));
        let mut agent = ChatAgent {
            tuning: options.api.unwrap().initial,
            ..Default::default()
        };
        let p = agent.tuning.as_mut().unwrap();
        assert_eq!(p.temperature_tenths, 4);
        assert_eq!(p.max_input, AgentTuning::API_INPUT);
        p.max_input = 3500;
        p.max_output = 192;
        p.temperature_tenths = 13;
        let other = ChatAgent::default();
        assert_eq!(cfg.for_chat(&agent).tuning.unwrap().max_output, 192);
        assert!(cfg.for_chat(&other).tuning.is_none());
        assert!(cfg.tuning.is_none());
        let mut changed = cfg.clone();
        changed.api_key = "new secret".into();
        assert_eq!(changed.for_chat(&agent).tuning, cfg.for_chat(&agent).tuning);
        changed.model = "model-b".into();
        assert!(changed.for_chat(&agent).tuning.is_none());
        changed.model = cfg.model.clone();
        changed.base_url = "https://other.invalid/v1".into();
        assert!(changed.for_chat(&agent).tuning.is_none());
        agent.backend = ChatBackend::DeviceGguf as i32;
        assert!(cfg.for_chat(&agent).tuning.is_none());
        agent.tuning = options.local.unwrap().initial;
        assert!(cfg.for_chat(&agent).tuning.unwrap().local_valid());
        agent.backend = ChatBackend::DeviceDefault as i32;
        assert!(cfg.for_chat(&agent).tuning.is_none());
        let mut local = cfg.clone();
        local.mode = "local_gguf".into();
        assert!(local.for_chat(&agent).tuning.is_some());
        agent.tuning.as_mut().unwrap().max_output = 0;
        assert!(local.for_chat(&agent).tuning.is_none());
    }
}
