//! Account discovery and authenticated mail shared by the desktop Host and
//! the foreground controller. No transport, session tokens or model execution.
#![forbid(unsafe_code)]
pub mod directory;
pub mod envelope;
mod keys;
pub use keys::iroh_secret;
pub mod live;
mod proof;
pub use proof::{Identity, Route};
use serde::{Deserialize, Serialize};
fn is_zero(value: &i64) -> bool {
    *value == 0
}
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct DeviceRow {
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub id: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub user_id: String,
    #[serde(default)]
    pub cert_sha256: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub relay_pubkey: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub iroh_endpoint_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub iroh_binding_sig: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub iroh_key_version: Option<i64>,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub platform: String,
    #[serde(default)]
    pub endpoints: Vec<String>,
    #[serde(default)]
    pub space_id: String,
    #[serde(default)]
    pub last_seen_at: i64,
    /// Missing on older servers. Treat unknown values as an ordinary heartbeat.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub activity: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub activity_at: Option<i64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub revoked_at: Option<i64>,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub created_at: i64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct AgentRow {
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub id: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub user_id: String,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub agent_key: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub workspace_id: String,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub created_at: i64,
}
