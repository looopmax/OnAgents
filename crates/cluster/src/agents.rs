//! Local profile selection and temporary routes. The authenticated manager
//! supplies the latter. Persisting a route or trusting a cached display name
//! would allow a stale peer to receive a new message after re-admission.
use super::{
    fingerprint, hex,
    wire::{Advert, Party, Roster, Route},
    Book, INVALID, MAX_CERT, MAX_HOSTS,
};
use onagents_core::{
    agents::LocalAgent,
    device::valid_name,
    wire::{AgentCard, HostRole, Member},
};
use prost::Message;
use std::collections::{BTreeMap, BTreeSet};

pub const MAX_PUBLISHED: usize = 4;

#[derive(Clone, PartialEq, Default)]
pub struct Catalog(BTreeMap<String, Profile>);

#[derive(Clone, PartialEq)]
pub(crate) struct Profile {
    pub member: Member,
    pub group: String,
    pub digest: String,
}

impl Catalog {
    /// Only profiles owned by the embedding workspace are eligible. Neither
    /// a remote message nor a publication request may supply instructions.
    pub fn from_local<'a>(
        agents: impl IntoIterator<Item = LocalAgent<'a>>,
    ) -> Result<Self, String> {
        let mut profiles = BTreeMap::new();
        for LocalAgent {
            slot,
            group,
            member: m,
        } in agents
        {
            if profiles.len() >= 64
                || slot.is_empty()
                || slot.len() > 64
                || slot.chars().any(char::is_control)
                || profiles.contains_key(&slot)
                || group.len() > 160
            {
                return Err(INVALID.into());
            }
            // A private profile with an unsuitable display name stays local.
            if valid_name(&m.name)
                && m.name.chars().count() <= 24
                && m.avatar <= 4
                && !m.instructions.trim().is_empty()
                && m.instructions.chars().count() <= 800
                && !m.instructions.contains('\0')
            {
                profiles.insert(
                    slot,
                    Profile {
                        digest: fingerprint(&m.encode_to_vec()),
                        group,
                        member: m.clone(),
                    },
                );
            }
        }
        Ok(Self(profiles))
    }
    pub(crate) fn get(&self, slot: &str) -> Option<&Profile> {
        self.0.get(slot)
    }
    pub(crate) fn slots(&self) -> impl Iterator<Item = (&String, &Profile)> {
        self.0.iter()
    }
}

pub fn valid_adverts(agents: &[Advert]) -> bool {
    let mut seen = BTreeSet::new();
    agents.len() <= MAX_PUBLISHED
        && agents.iter().all(|a| {
            hex(&a.agent_id, 32)
                && seen.insert(&a.agent_id)
                && valid_name(&a.name)
                && a.name.chars().count() <= 24
                && a.avatar <= 4
        })
}

impl Book {
    /// Publish only the generation tag, never the private Presence binding.
    pub fn admission(&self, id: &str) -> Option<String> {
        if self.role() == HostRole::Standalone {
            return None;
        }
        if id == self.manager_id {
            return Some(fingerprint(self.space_id.as_bytes()));
        }
        let source = if id == self.local_id {
            &self.manager_id
        } else if self.role() == HostRole::Manager {
            id
        } else {
            return None;
        };
        self.binding(source)
            .map(|b| fingerprint(b.membership_id.as_bytes()))
    }
}

impl Party {
    pub fn address(&self) -> String {
        fingerprint(&self.encode_to_vec())
    }
    pub(crate) fn valid(&self) -> bool {
        hex(&self.host_id, 64) && hex(&self.agent_id, 32) && hex(&self.admission, 64)
    }
}

#[derive(Clone, PartialEq)]
struct Remote {
    admission: String,
    name: String,
    online: bool,
    route: Option<Route>,
}

#[derive(Default, Clone, PartialEq)]
pub struct Routes {
    space: String,
    owner: String,
    peers: BTreeMap<String, Remote>,
}
impl Routes {
    /// Call only on a manager-built roster or one just authenticated and
    /// accepted by Book::receive. Address and TLS parsing belong to the adapter.
    pub fn verified(book: &Book, roster: &Roster) -> Result<Self, String> {
        if book.paused
            || book.role() == HostRole::Standalone
            || roster.manager_id != book.manager_id
            || roster.trust_version != book.trust_version
            || roster.entries.len() > MAX_HOSTS
            || roster.entries.len() != book.cached().count() + 1
        {
            return Err(INVALID.into());
        }
        let mut peers = BTreeMap::new();
        let mut me = false;
        for row in &roster.entries {
            let id = &row.host_id;
            let p = row
                .profile
                .as_ref()
                .filter(|p| super::valid_profile(p))
                .ok_or(INVALID)?;
            if !hex(&row.admission, 64)
                || book
                    .admission(id)
                    .is_some_and(|current| current != row.admission)
            {
                return Err(INVALID.into());
            }
            if id == &book.local_id {
                if me || !row.online {
                    return Err(INVALID.into());
                }
                me = true;
                continue;
            }
            if !book.contains(id) || peers.contains_key(id) {
                return Err(INVALID.into());
            }
            if let Some(r) = &row.route {
                if !row.online
                    || !(1..=MAX_CERT).contains(&r.certificate.len())
                    || fingerprint(&r.certificate) != *id
                    || r.endpoint.is_empty()
                    || r.endpoint.len() > 64
                    || r.agents.is_empty()
                    || !valid_adverts(&r.agents)
                {
                    return Err(INVALID.into());
                }
            }
            peers.insert(
                id.clone(),
                Remote {
                    admission: row.admission.clone(),
                    name: p.name.clone(),
                    online: row.online,
                    route: row.route.clone(),
                },
            );
        }
        if !me {
            return Err(INVALID.into());
        }
        Ok(Self {
            space: book.space_id.clone(),
            owner: book.local_id.clone(),
            peers,
        })
    }

    pub fn live(&self) -> impl Iterator<Item = (&String, &Route)> {
        self.peers
            .iter()
            .filter_map(|(id, p)| p.route.as_ref().map(|r| (id, r)))
    }
    pub fn route(&self, id: &str) -> Option<&Route> {
        self.peers.get(id)?.route.as_ref()
    }
    pub fn cards(&self) -> Vec<AgentCard> {
        self.all()
            .map(|(party, a)| AgentCard {
                address: party.address(),
                host_id: party.host_id,
                name: a.name.clone(),
                avatar: a.avatar,
                ..Default::default()
            })
            .collect()
    }
    fn all(&self) -> impl Iterator<Item = (Party, &Advert)> {
        self.live().flat_map(|(id, r)| {
            let generation = &self.peers[id].admission;
            r.agents.iter().map(move |a| {
                (
                    Party {
                        host_id: id.clone(),
                        admission: generation.clone(),
                        agent_id: a.agent_id.clone(),
                    },
                    a,
                )
            })
        })
    }
    pub(crate) fn belongs_to(&self, space: &str, local: &str) -> bool {
        self.space == space && self.owner == local
    }
    pub(crate) fn resolve(&self, address: &str) -> Option<Party> {
        self.all()
            .find(|(p, _)| p.address() == address)
            .map(|(p, _)| p)
    }
    pub(crate) fn names(&self, party: &Party) -> Option<(&str, &str)> {
        let row = self
            .peers
            .get(&party.host_id)
            .filter(|p| p.admission == party.admission)?;
        let agent = row
            .route
            .as_ref()?
            .agents
            .iter()
            .find(|a| a.agent_id == party.agent_id)?;
        Some((&row.name, &agent.name))
    }
    /// Absence during disconnect is not revocation. An authenticated fresh
    /// roster can positively establish a changed admission or withdrawn slot.
    pub(crate) fn retired(&self, party: &Party) -> bool {
        self.peers.get(&party.host_id).is_some_and(|p| {
            p.admission != party.admission || (p.online && self.names(party).is_none())
        })
    }
}
