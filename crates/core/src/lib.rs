//! Shared value types and declarative interaction validation. No transports or I/O.
#![forbid(unsafe_code)]
pub mod agent_ui;
pub mod agents;
pub mod device;
pub mod schema;
pub use schema::local::v3 as wire;
pub use schema::ui::v1 as ui;
pub const PROTOCOL_VERSION: u32 = 3;

impl wire::Operation {
    /// Commands that can enter a new local model generation. Retries and
    /// revisions must be checked against the model the user just saw, too.
    pub fn may_run_task(self) -> bool {
        matches!(
            self,
            Self::Start | Self::Approve | Self::Revise | Self::Retry | Self::SubmitInput
        )
    }
}

impl wire::ChatSearch {
    /// Keep the read-only path independent from thread selection and writes.
    pub fn is_valid(&self) -> bool {
        let id = |s: &str| {
            !s.is_empty()
                && s.len() <= 64
                && s.bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
        };
        let author = |s: &str| id(s) || s.strip_prefix("remote/").is_some_and(id);
        self.text.trim() == self.text
            && (1..=64).contains(&self.text.chars().count())
            && !self.text.chars().any(|c| {
                c.is_control() || matches!(c,'\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
            })
            && (self.device_id.is_empty() || id(&self.device_id))
            && self
                .author
                .as_deref()
                .is_none_or(|s| s.is_empty() || author(s))
            && (self.thread.is_empty()
                || self
                    .thread
                    .split_once('/')
                    .is_some_and(|(kind, s)| matches!(kind, "agent" | "remote" | "group") && id(s)))
            && (self.until == 0 || self.until > self.since)
            && (self.source == 0 || (self.before == 0 && !self.thread.is_empty()))
    }
}
