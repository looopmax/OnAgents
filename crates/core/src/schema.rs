// Keep generated package paths intact so the UI wire format can be consumed
// independently of the local transport.
pub mod ui {
    pub mod v1 {
        include!(concat!(env!("OUT_DIR"), "/onagents.ui.v1.rs"));
    }
}
pub mod local {
    pub mod v3 {
        include!(concat!(env!("OUT_DIR"), "/onagents.local.v3.rs"));
    }
}
