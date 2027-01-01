//! Only a fresh, authenticated account directory may authorize iroh mail.
//! Space membership RPCs never share this endpoint.
use super::*;
use crate::{account::iroh_directory, transport::Transport};

pub(super) struct Endpoint {
    pub(super) transport: Option<Transport>,
    local_key: Option<String>,
    registered: bool,
    versions: BTreeMap<String, i64>,
    verified: BTreeMap<String, String>,
    pub(super) allowed: BTreeMap<String, String>,
    active: bool,
}

impl Endpoint {
    pub(super) fn open(
        path: &Path,
        session: &SessionFile,
        local_key: Option<String>,
    ) -> Result<Self, String> {
        let transport = local_key
            .as_ref()
            .map(|_| Transport::open(&AccountSync::iroh_key_path(path, session)))
            .transpose()?;
        Ok(Self {
            transport,
            local_key,
            registered: false,
            versions: BTreeMap::new(),
            verified: BTreeMap::new(),
            allowed: BTreeMap::new(),
            active: false,
        })
    }

    pub(super) fn observe(
        &mut self,
        owner: &str,
        pin: &str,
        rows: &[DeviceRow],
        links: &Links,
        tx: &mpsc::UnboundedSender<MainCmd>,
    ) {
        self.registered = false;
        self.verified.clear();
        let Some(transport) = self.transport.as_ref() else {
            return;
        };
        let Some(local) = rows
            .iter()
            .find(|row| active_device(row, owner) && row.cert_sha256 == pin)
        else {
            return;
        };
        let endpoint = transport.endpoint_id();
        let mut registration = local.clone();
        match iroh_directory::ensure_binding(
            &mut registration,
            &endpoint,
            |route, body, expires| links.sign_account_mail(route, body, expires),
        ) {
            Ok(true) => {
                // The authenticated read-back, never a queued PATCH, grants access.
                let _ = tx.send(MainCmd::PublishEndpoint(Box::new(registration)));
                return;
            }
            Err(_) => return,
            Ok(false) => self.registered = true,
        }
        for row in rows.iter().filter(|row| active_device(row, owner)) {
            let min = self.versions.get(&row.id).copied().unwrap_or(1);
            if let Some(id) = iroh_directory::verified(row, owner, min) {
                self.versions
                    .insert(row.id.clone(), row.iroh_key_version.unwrap_or(min));
                if row.cert_sha256 != pin && id != endpoint {
                    self.verified.insert(row.id.clone(), id.to_owned());
                }
            }
        }
    }

    pub(super) fn authorize(&mut self, roster: &Roster, links: &Links) {
        let Some(transport) = &self.transport else {
            return;
        };
        let mut allowed = BTreeMap::new();
        let view = roster.view(now_unix());
        let keys = roster.live_keys();
        self.active = self.registered
            && view.ready
            && !view.sync_paused
            && !links.view().paused
            && !links.requires_manual_pairing()
            && keys.get(&view.local_device_id) == self.local_key.as_ref();
        if self.active {
            for peer in view.devices {
                if let Some(id) = self.verified.get(&peer.id).filter(|_| {
                    keys.contains_key(&peer.id) && links.allows_account_mail(&peer.host_id)
                }) {
                    allowed.insert(peer.host_id, id.clone());
                }
            }
        }
        if self.allowed != allowed {
            transport.set_peers(allowed.clone());
            self.allowed = allowed;
        }
    }
}

impl AccountSync {
    /// Device certificates can be reused by several account books. Scope the
    /// endpoint key to the project and owner even on a shared desktop.
    pub fn iroh_key_path(path: &Path, session: &SessionFile) -> PathBuf {
        use sha2::{Digest, Sha256};
        let mut hash = Sha256::new();
        hash.update(session.supabase_url.as_bytes());
        hash.update([0]);
        hash.update(session.user_id.as_bytes());
        path.with_file_name(format!("iroh-{:x}.key", hash.finalize()))
    }

    pub fn iroh_endpoint_id(&self) -> Option<String> {
        self.mail.transport.as_ref().map(Transport::endpoint_id)
    }

    pub fn iroh_registered(&self) -> bool {
        self.mail.active
    }

    pub fn iroh_bound(&self) -> bool {
        self.mail.transport.as_ref().is_some_and(Transport::bound)
    }

    pub fn iroh_ready(&self, pin: &str) -> bool {
        self.mail.allowed.contains_key(pin)
            && self.mail.transport.as_ref().is_some_and(|t| t.ready(pin))
    }

    pub fn send_receipt(&self, pin: &str, _id: &str, frame: &[u8]) -> bool {
        #[cfg(any(test, feature = "test-loopback"))]
        if crate::transport::fixture::drop_receipt(_id) {
            return true;
        }
        self.send_mail(pin, frame)
    }

    pub fn send_mail(&self, pin: &str, frame: &[u8]) -> bool {
        self.mail.allowed.contains_key(pin)
            && self
                .mail
                .transport
                .as_ref()
                .is_some_and(|t| t.send(pin, frame))
    }

    pub fn receive_mail(&self) -> Option<(String, Vec<u8>)> {
        self.mail
            .transport
            .as_ref()?
            .receive()
            .filter(|(pin, _)| self.mail.allowed.contains_key(pin))
    }
}
