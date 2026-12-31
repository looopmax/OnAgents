//! Hot-reloadable local provider record. The Apple app stores an opaque
//! Keychain reference in place of the legacy 0600 JSON file.

use serde::{Deserialize, Serialize};
use std::{fs, path::Path};

#[derive(Clone, Serialize, Deserialize, PartialEq)]
pub struct ModelProviderConfig {
    #[serde(default = "default_mode")]
    pub mode: String,
    #[serde(default = "default_base_url")]
    pub base_url: String,
    #[serde(default)]
    pub api_key: String,
    #[serde(default = "default_model")]
    pub model: String,
    #[serde(default = "default_temperature")]
    pub temperature: f32,
    #[serde(default = "default_max_tokens")]
    pub max_tokens: u32,
    #[serde(default = "default_timeout_secs")]
    pub timeout_secs: u64,
    // Ephemeral, supplied by the authenticated owner's ChatAgent.
    #[serde(skip)]
    pub(super) tuning: Option<super::generation::Generation>,
}

fn default_mode() -> String {
    "openai".into()
}
fn default_base_url() -> String {
    "https://api.openai.com/v1".into()
}
fn default_model() -> String {
    "gpt-4o-mini".into()
}
fn default_temperature() -> f32 {
    0.7
}
fn default_max_tokens() -> u32 {
    1024
}
fn default_timeout_secs() -> u64 {
    180
}

impl std::fmt::Debug for ModelProviderConfig {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("ModelProviderConfig")
            .field("api_configured", &self.api_configured())
            .finish_non_exhaustive()
    }
}

impl Default for ModelProviderConfig {
    fn default() -> Self {
        Self {
            mode: default_mode(),
            base_url: default_base_url(),
            api_key: String::new(),
            model: default_model(),
            temperature: default_temperature(),
            max_tokens: default_max_tokens(),
            timeout_secs: default_timeout_secs(),
            tuning: None,
        }
    }
}

impl ModelProviderConfig {
    pub(super) fn protected(
        path: &Path,
        vault: &dyn onagents_credentials::Vault,
    ) -> Result<Option<Self>, String> {
        use onagents_credentials::{Kind, Store};
        Store::new(Kind::Provider, vault).read_or_create(
            path,
            || Ok(None),
            |raw| serde_json::from_slice(raw).map_err(|_| "模型配置不可用。".into()),
        )
    }

    pub fn load(path: &Path) -> Self {
        if onagents_credentials::enabled() {
            return Self::protected(path, &onagents_credentials::System)
                .unwrap_or_else(|_| {
                    eprintln!("无法读取模型配置，请检查系统钥匙串和存储权限。");
                    None
                })
                .unwrap_or_default();
        }
        fs::read(path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default()
    }

    pub(super) fn switch(&self, path: &Path, external: bool) -> Result<(), String> {
        use onagents_credentials::{Kind, Secret, Store, System};
        const CHANGED: &str = "模型配置已变化，请重新确认。";
        let check = |raw: Option<&[u8]>| {
            let current = raw
                .map(serde_json::from_slice::<Self>)
                .transpose()
                .map_err(|_| CHANGED)?
                .unwrap_or_default();
            if current != *self {
                return Err(CHANGED.to_owned());
            }
            Ok(())
        };
        let next = Self {
            mode: if external { "openai" } else { "local_gguf" }.into(),
            ..self.clone()
        };
        let bytes = Secret::new(serde_json::to_vec(&next).map_err(|_| CHANGED)?);
        if onagents_credentials::enabled() {
            return Store::new(Kind::Provider, &System).write_if(path, Some(&bytes), check);
        }
        // Isolated CLI and non-Apple Hosts use the existing 0600 file.
        use std::io::Write;
        let raw = match fs::read(path) {
            Ok(value) => Some(Secret::new(value)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
            _ => return Err(CHANGED.into()),
        };
        check(raw.as_ref().map(|v| v.as_slice()))?;
        let temp = path.with_extension(format!("{}.switch", std::process::id()));
        let mut options = fs::OpenOptions::new();
        options.create_new(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut output = options.open(&temp).map_err(|_| CHANGED)?;
        if output
            .write_all(&bytes)
            .and_then(|_| output.sync_all())
            .and_then(|_| fs::rename(&temp, path))
            .is_err()
        {
            let _ = fs::remove_file(temp);
            return Err(CHANGED.into());
        }
        Ok(())
    }

    pub fn is_openai(&self) -> bool {
        self.mode == "openai"
    }

    pub fn is_openai_ready(&self) -> bool {
        self.is_openai() && self.api_configured()
    }

    pub fn api_configured(&self) -> bool {
        !self.base_url.trim().is_empty()
            && !self.model.trim().is_empty()
            && !self.api_key.trim().is_empty()
            && self.temperature.is_finite()
            && self.max_tokens > 0
    }

    pub fn chat_url(&self) -> String {
        let b = self.base_url.trim().trim_end_matches('/');
        if b.ends_with("/chat/completions") {
            return b.to_owned();
        }
        // If only scheme://host[:port] given, default to /v1/chat/completions.
        let after_scheme = b.split_once("://").map(|(_, rest)| rest).unwrap_or(b);
        if !after_scheme.contains('/') {
            format!("{b}/v1/chat/completions")
        } else {
            format!("{b}/chat/completions")
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chat_url_variants() {
        let mut c = ModelProviderConfig {
            base_url: "https://api.openai.com/v1/".into(),
            ..Default::default()
        };
        assert_eq!(c.chat_url(), "https://api.openai.com/v1/chat/completions");
        c.base_url = "http://127.0.0.1:11434/v1".into();
        assert_eq!(c.chat_url(), "http://127.0.0.1:11434/v1/chat/completions");
        c.base_url = "https://api.deepseek.com".into();
        assert_eq!(c.chat_url(), "https://api.deepseek.com/v1/chat/completions");
        c.base_url = "http://localhost:8000/custom/chat/completions".into();
        assert_eq!(
            c.chat_url(),
            "http://localhost:8000/custom/chat/completions"
        );
    }

    #[test]
    fn partial_json_loads_defaults_and_readiness() {
        let cfg: ModelProviderConfig =
            serde_json::from_str(r#"{"base_url":"http://127.0.0.1:9/v1","api_key":"k"}"#).unwrap();
        assert_eq!(cfg.model, "gpt-4o-mini");
        assert_eq!(cfg.timeout_secs, 180);
        assert!(cfg.is_openai_ready());
        assert!(
            !ModelProviderConfig::default().is_openai_ready(),
            "default blank api_key not ready"
        );
        assert!(!ModelProviderConfig {
            model: " ".into(),
            ..Default::default()
        }
        .is_openai_ready());
        assert!(!ModelProviderConfig {
            mode: "local_gguf".into(),
            ..Default::default()
        }
        .is_openai_ready());
    }
}
