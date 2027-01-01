//! Same-account transport and automatic peer links.
pub mod account;
pub mod direct;
pub use onagents_mail::{directory, envelope, live};
pub mod links;
pub mod punch;
pub mod sync;
pub mod transport;
