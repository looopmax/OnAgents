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
