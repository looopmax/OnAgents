//! Authority and routing for one personal space. No network, platform, database
//! or async dependencies. Only the manager assigns membership revisions.
#![forbid(unsafe_code)]
use onagents_core::wire::{HostRole, LinkedHost};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

pub mod agents;
pub mod mailbox;
pub mod wire {
    include!(concat!(env!("OUT_DIR"), "/onagents.hosts.v1.rs"));
}
use wire::{Entry, Profile, Roster};

pub const PROTOCOL: u32 = 1;
pub const MAX_HOSTS: usize = 16;
const MAX_RETIREMENTS: usize = 64;
pub const MAX_CERT: usize = 1024;
pub const INVALID: &str = "空间身份或成员版本不匹配。";
pub const FULL: &str = "当前空间最多关联 16 台设备。";
pub const UNAVAILABLE: &str = "无法读取设备信任记录，请检查本机数据目录。";

/// Public identity for an exact DER certificate. A ticket digest is also
/// used as the generation of a binding, never as proof of possession.
pub fn fingerprint(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}
fn hex(id: &str, length: usize) -> bool {
    id.len() == length
        && id
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
pub fn valid_space(id: &str) -> bool {
    hex(id, 32)
}

pub fn valid_profile(p: &Profile) -> bool {
    onagents_core::device::valid_profile(&p.name, &p.platform)
}

pub fn peer(id: &str, profile: &Profile, online: bool) -> LinkedHost {
    LinkedHost {
        host_id: id.to_owned(),
        name: profile.name.clone(),
        platform: profile.platform.clone(),
        online,
        model_ready: online && profile.model_ready,
    }
}

#[derive(Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Binding {
    pub certificate: Vec<u8>,
    pub membership_id: String,
}

impl Binding {
    pub fn id(&self) -> String {
        fingerprint(&self.certificate)
    }
    pub fn valid(&self) -> bool {
        (1..=MAX_CERT).contains(&self.certificate.len()) && hex(&self.membership_id, 64)
    }
}

/// A cached name is not a credential. A participant receives only the
/// manager as a durable binding. Peer routing pins are transient.
#[derive(Clone, Serialize, Deserialize, PartialEq)]
#[serde(deny_unknown_fields)]
pub struct Book {
    pub local_id: String,
    pub space_id: String,
    pub manager_id: String,
    pub trust_version: u32,
    pub paused: bool,
    pub endpoint: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    retired_managers: Vec<String>,
    // A legacy participant may have cached the current version while its
    // decoder ignored the designation. A known empty pin is an explicit choice.
    #[serde(
        default,
        skip_serializing_if = "Option::is_none",
        deserialize_with = "read_designation"
    )]
    recovery_manager_id: Option<String>,
    // Local-only gate on future pairing. An empty pin closes that space.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    retired_spaces: BTreeMap<String, String>,
    bindings: BTreeMap<String, Binding>,
    cached: BTreeMap<String, LinkedHost>,
}

// Only an absent field denotes the legacy format. Reject a present null.
fn read_designation<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<String>, D::Error> {
    String::deserialize(d).map(Some)
}

impl Book {
    pub fn standalone(local_id: String) -> Self {
        Self {
            local_id,
            space_id: String::new(),
            manager_id: String::new(),
            trust_version: 0,
            paused: false,
            endpoint: String::new(),
            retired_managers: Vec::new(),
            recovery_manager_id: None,
            retired_spaces: BTreeMap::new(),
            bindings: BTreeMap::new(),
            cached: BTreeMap::new(),
        }
    }

    pub fn role(&self) -> HostRole {
        if self.manager_id.is_empty() {
            HostRole::Standalone
        } else if self.manager_id == self.local_id {
            HostRole::Manager
        } else {
            HostRole::Participant
        }
    }

    /// Local retirement is durable across subsequent spaces. Never advertise
    /// this history in a peer roster or silently evict an older certificate.
    pub fn retired(&self, id: &str) -> bool {
        self.retired_managers.iter().any(|pin| pin == id)
    }

    pub fn latest_retired_manager(&self) -> &str {
        self.retired_managers.last().map_or("", String::as_str)
    }

    pub fn requires_manual_pairing(&self) -> bool {
        !self.retired_managers.is_empty()
    }

    pub fn disconnected(&self) -> Self {
        Self {
            retired_managers: self.retired_managers.clone(),
            retired_spaces: self.retired_spaces.clone(),
            ..Self::standalone(self.local_id.clone())
        }
    }

    pub fn retire_manager(&self, id: &str) -> Result<Self, String> {
        if !hex(id, 64)
            || id == self.local_id
            || self.retired(id)
            || self.retired_managers.len() >= MAX_RETIREMENTS
            || self.role() == HostRole::Participant && id != self.manager_id
            || self.role() == HostRole::Manager && self.cached().next().is_some()
        {
            return Err(INVALID.into());
        }
        let mut next = self.disconnected();
        next.retired_managers.push(id.to_owned());
        if self.role() == HostRole::Participant {
            next.retired_spaces
                .insert(self.space_id.clone(), self.recovery_manager_id().to_owned());
        }
        Ok(next)
    }

    /// Admission still requires normal invitation and binding checks.
    /// Neither a matching space number nor the retired pin grants authority.
    pub fn accepts_manager(&self, space: &str, id: &str) -> bool {
        valid_space(space)
            && hex(id, 64)
            && !self.retired(id)
            && self.retired_spaces.get(space).is_none_or(|pin| pin == id)
    }

    pub fn recovery_manager_id(&self) -> &str {
        self.recovery_manager_id.as_deref().unwrap_or_default()
    }

    pub fn set_recovery_manager(&mut self, id: &str) -> Result<(), String> {
        if self.role() != HostRole::Manager
            || self.paused
            || !self.recovery_manager_id().is_empty()
            || id == self.local_id
            || self.retired(id)
            || !self.contains(id)
            || !self.binding(id).is_some_and(|b| b.valid() && b.id() == id)
        {
            return Err(INVALID.into());
        }
        self.trust_version = self.trust_version.checked_add(1).ok_or(INVALID)?;
        self.recovery_manager_id = Some(id.to_owned());
        Ok(())
    }

    pub fn clear_recovery_manager(&mut self, id: &str) -> Result<(), String> {
        if self.role() != HostRole::Manager || id.is_empty() || self.recovery_manager_id() != id {
            return Err(INVALID.into());
        }
        self.trust_version = self.trust_version.checked_add(1).ok_or(INVALID)?;
        self.recovery_manager_id = None;
        Ok(())
    }

    /// A local owner may confirm only the explicit designation last received
    /// from the pinned manager. Offline peers may still have older rosters.
    pub fn recover_management(&self, lost: &str) -> Result<Self, String> {
        if self.role() != HostRole::Participant
            || !self.paused
            || self.recovery_manager_id() != self.local_id
            || self.manager_id != lost
        {
            return Err(INVALID.into());
        }
        self.validate(&self.local_id)?;
        let mut next = self.retire_manager(lost)?;
        next.space_id.clone_from(&self.space_id);
        next.manager_id.clone_from(&self.local_id);
        next.trust_version = self.trust_version.checked_add(1).ok_or(INVALID)?;
        next.paused = true;
        Ok(next)
    }

    pub fn create(&mut self, space: String) -> Result<(), String> {
        if self.role() != HostRole::Standalone
            || !valid_space(&space)
            || self.retired_spaces.contains_key(&space)
        {
            return Err(INVALID.into());
        }
        self.space_id = space;
        self.manager_id.clone_from(&self.local_id);
        self.trust_version = 1;
        Ok(())
    }

    pub fn bindings(&self) -> impl Iterator<Item = &Binding> {
        self.bindings.values()
    }
    pub fn cached(&self) -> impl Iterator<Item = &LinkedHost> {
        self.cached.values()
    }
    pub fn binding(&self, id: &str) -> Option<&Binding> {
        self.bindings.get(id)
    }
    pub fn contains(&self, id: &str) -> bool {
        self.cached.contains_key(id)
    }
    pub fn full(&self) -> bool {
        self.cached.len() + 1 >= MAX_HOSTS
    }

    pub fn admit(&mut self, binding: Binding, info: &Profile) -> Result<(), String> {
        let id = binding.id();
        if self.role() != HostRole::Manager
            || self.paused
            || self.local_id == id
            || self.retired(&id)
            || self.contains(&id)
            || !binding.valid()
            || !valid_profile(info)
        {
            return Err(INVALID.into());
        }
        if self.full() {
            return Err(FULL.into());
        }
        self.trust_version = self.trust_version.checked_add(1).ok_or(INVALID)?;
        self.cached.insert(id.clone(), peer(&id, info, false));
        self.bindings.insert(id, binding);
        Ok(())
    }

    pub fn revoke(&mut self, id: &str) -> Result<(), String> {
        if self.role() != HostRole::Manager || !self.bindings.contains_key(id) {
            return Err(INVALID.into());
        }
        self.trust_version = self.trust_version.checked_add(1).ok_or(INVALID)?;
        if self.recovery_manager_id() == id {
            self.recovery_manager_id = None;
        }
        self.bindings.remove(id);
        self.cached.remove(id);
        Ok(())
    }

    /// Invoked for *every* authenticated request, including an already-open
    /// stream after revocation and a later re-admission of the same key.
    pub fn permits(&self, space: &str, cert: &[u8], binding: &str) -> bool {
        !self.paused
            && self.role() == HostRole::Manager
            && self.space_id == space
            && self
                .binding(&fingerprint(cert))
                .is_some_and(|b| b.certificate == cert && b.membership_id == binding)
    }

    pub fn update_name(&mut self, id: &str, profile: &Profile) -> Result<bool, String> {
        if self.role() != HostRole::Manager || !valid_profile(profile) {
            return Err(INVALID.into());
        }
        let row = self.cached.get_mut(id).ok_or(INVALID)?;
        let next = peer(id, profile, false);
        let changed = *row != next;
        *row = next;
        Ok(changed)
    }

    pub fn roster(&self, me: &Profile, live: impl Fn(&str) -> Option<Profile>) -> Roster {
        let mut entries = vec![Entry {
            host_id: self.local_id.clone(),
            profile: Some(me.clone()),
            online: true,
            ..Default::default()
        }];
        for (id, old) in &self.cached {
            let status = live(id);
            entries.push(Entry {
                host_id: id.clone(),
                online: status.is_some(),
                profile: status.or_else(|| {
                    Some(Profile {
                        name: old.name.clone(),
                        platform: old.platform.clone(),
                        model_ready: false,
                    })
                }),
                ..Default::default()
            });
        }
        Roster {
            manager_id: self.manager_id.clone(),
            trust_version: self.trust_version,
            recovery_manager_id: self.recovery_manager_id().to_owned(),
            entries,
            ..Default::default()
        }
    }

    /// Only the pinned manager can replace a participant's cached membership.
    /// This never installs a direct trust binding to another participant.
    pub fn receive(
        &mut self,
        manager: &Binding,
        space: &str,
        endpoint: &str,
        roster: &Roster,
    ) -> Result<Vec<LinkedHost>, String> {
        let owner = manager.id();
        let fresh = self.role() == HostRole::Standalone;
        if !manager.valid()
            || self.paused
            || !self.accepts_manager(space, &owner)
            || owner == self.local_id
            || endpoint.is_empty()
            || endpoint.len() > 64
            || roster.manager_id != owner
            || !(2..=MAX_HOSTS).contains(&roster.entries.len())
            || roster.trust_version < 2
            || (!fresh
                && (self.role() != HostRole::Participant
                    || self.space_id != space
                    || self.binding(&owner) != Some(manager)
                    || roster.trust_version < self.trust_version))
        {
            return Err(INVALID.into());
        }
        let mut seen = BTreeSet::new();
        let mut cache = BTreeMap::new();
        let mut live = Vec::new();
        for entry in &roster.entries {
            let id = &entry.host_id;
            let p = entry
                .profile
                .as_ref()
                .filter(|p| valid_profile(p))
                .ok_or(INVALID)?;
            if !hex(id, 64)
                || self.retired(id)
                || !seen.insert(id.as_str())
                || (!entry.online && (id == &owner || id == &self.local_id))
            {
                return Err(INVALID.into());
            }
            if id != &self.local_id {
                cache.insert(id.clone(), peer(id, p, false));
                live.push(peer(id, p, entry.online));
            }
        }
        if !seen.contains(owner.as_str())
            || !seen.contains(self.local_id.as_str())
            || (!roster.recovery_manager_id.is_empty()
                && (roster.recovery_manager_id == owner
                    || !seen.contains(roster.recovery_manager_id.as_str())))
            || (self.trust_version == roster.trust_version
                && (self.cached.keys().ne(cache.keys())
                    || self
                        .recovery_manager_id
                        .as_ref()
                        .is_some_and(|pin| pin != &roster.recovery_manager_id)))
        {
            return Err(INVALID.into());
        }
        self.space_id = space.to_owned();
        self.manager_id.clone_from(&owner);
        self.trust_version = roster.trust_version;
        self.recovery_manager_id = Some(roster.recovery_manager_id.clone());
        self.endpoint = endpoint.to_owned();
        self.bindings.insert(owner, manager.clone());
        self.cached = cache;
        Ok(live)
    }

    pub fn validate(&self, local: &str) -> Result<(), String> {
        if self.local_id != local
            || !hex(local, 64)
            || self.retired_managers.len() > MAX_RETIREMENTS
            || self.retired_spaces.len() > self.retired_managers.len()
            || self
                .retired_spaces
                .iter()
                .any(|(space, pin)| !valid_space(space) || !pin.is_empty() && !hex(pin, 64))
            || !self.recovery_manager_id().is_empty()
                && (self.recovery_manager_id() == self.manager_id
                    || self.recovery_manager_id() != local
                        && !self.contains(self.recovery_manager_id()))
            || self.retired_managers.iter().collect::<BTreeSet<_>>().len()
                != self.retired_managers.len()
            || self.retired_managers.iter().any(|id| {
                !hex(id, 64) || id == local || self.contains(id) || id == &self.manager_id
            })
            || self.cached.len() >= MAX_HOSTS
            || self.cached.contains_key(local)
            || self.cached.iter().any(|(id, p)| {
                !hex(id, 64)
                    || id != &p.host_id
                    || p.online
                    || p.model_ready
                    || !valid_profile(&Profile {
                        name: p.name.clone(),
                        platform: p.platform.clone(),
                        model_ready: false,
                    })
            })
            || self
                .bindings
                .iter()
                .any(|(id, b)| !b.valid() || b.id() != *id || !self.contains(id))
        {
            return Err(INVALID.into());
        }
        if self.role() == HostRole::Standalone {
            return if self == &self.disconnected() {
                Ok(())
            } else {
                Err(INVALID.into())
            };
        }
        if !self.accepts_manager(&self.space_id, &self.manager_id) || self.trust_version == 0 {
            return Err(INVALID.into());
        }
        match self.role() {
            HostRole::Manager
                if self.endpoint.is_empty() && self.bindings.len() == self.cached.len() =>
            {
                Ok(())
            }
            HostRole::Participant
                if self.bindings.len() == 1
                    && self.bindings.contains_key(&self.manager_id)
                    && !self.endpoint.is_empty()
                    && self.endpoint.len() <= 64
                    && self.trust_version >= 2 =>
            {
                Ok(())
            }
            _ => Err(INVALID.into()),
        }
    }
}

/// The key is never part of a public roster, protobuf view or debug output.
pub struct Registration {
    pub certificate: Vec<u8>,
    pub key: Vec<u8>,
    pub book: Book,
}

/// The adapter commits a replacement before advertising a membership change.
pub trait Repository: Send {
    fn load(&self) -> Result<Option<Registration>, String>;
    fn initialize(&mut self, registration: &Registration) -> Result<(), String>;
    fn commit(&mut self, book: &Book) -> Result<(), String>;
    /// Optional for presence-only embedders. Advertising is impossible without
    /// durable writes. A book change and its invalidations share a transaction.
    fn read_mailbox(&self) -> Result<Option<mailbox::Mailbox>, String> {
        Ok(None)
    }
    fn save_mailbox(
        &mut self,
        _book: Option<&Book>,
        _state: &mailbox::Mailbox,
    ) -> Result<(), String> {
        Err(UNAVAILABLE.into())
    }
}

#[cfg(test)]
mod tests;
