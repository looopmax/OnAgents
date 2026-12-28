//! Shared value types and declarative interaction validation. No transports or I/O.
#![forbid(unsafe_code)]
pub mod agent_ui;
pub mod agents;
pub mod device;
pub mod schema;
pub use schema::local::v3 as wire;
pub use schema::ui::v1 as ui;
pub const PROTOCOL_VERSION: u32 = 3;
