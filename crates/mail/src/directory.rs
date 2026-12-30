//! Same-account discovery is independent of space membership. No route,
//! credentials, model settings, or instructions cross this boundary.
use crate::{AgentRow, DeviceRow};
use onagents_core::{
    device::{valid_name, valid_profile},
    wire::{AccountAgent, AccountDevice, AccountDirectory, ChatAgent, DeviceActivity},
};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::time::{Duration, Instant};

const HEARTBEAT_TTL: i64 = 50;
// A sleep event can outlive a heartbeat. It is only a recent declaration,
// never proof that a machine stayed asleep or a substitute for reachability.
const SLEEP_NOTICE_TTL: i64 = 15 * 60;
const DIRECTORY_TTL: Duration = Duration::from_secs(60);
const MAX_DEVICES: usize = 64;
const MAX_PER_DEVICE: usize = 64;
const PREFIX: &str = "chat_";

/// Only the locally generated ID is used. A rename must not change a route.
pub fn chat_key(local: &str) -> String {
    let digest = format!("{:x}", Sha256::digest(local.as_bytes()));
    format!("{PREFIX}{}", &digest[..40])
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct PublishedProfile {
    pub key: String,
    pub name: String,
}

pub fn profiles(agents: &[ChatAgent]) -> Vec<PublishedProfile> {
    agents
        .iter()
        .filter_map(|a| {
            let m = a.member.as_ref()?;
            if !a.account_visible() || a.id.is_empty() || !valid_name(&m.name) {
                return None;
            }
            Some(PublishedProfile {
                key: chat_key(&a.id),
                name: m.name.clone(),
            })
        })
        .collect()
}

fn managed(row: &AgentRow) -> bool {
    row.agent_key
        .strip_prefix(PREFIX)
        .is_some_and(|suffix| suffix.len() == 40 && suffix.bytes().all(|c| c.is_ascii_hexdigit()))
        && row.workspace_id == row.agent_key
}

pub fn changed_profiles(
    desired: &[PublishedProfile],
    current: &[AgentRow],
    owner: &str,
    device: &str,
) -> Vec<AgentRow> {
    let known: BTreeMap<_, _> = current
        .iter()
        .filter(|r| r.user_id == owner && r.device_id == device)
        .map(|r| (r.agent_key.as_str(), r))
        .collect();
    let mut rows = Vec::new();
    for profile in desired {
        if known
            .get(profile.key.as_str())
            .is_some_and(|r| r.name == profile.name && managed(r))
        {
            continue;
        }
        rows.push(AgentRow {
            device_id: device.into(),
            user_id: owner.into(),
            agent_key: profile.key.clone(),
            workspace_id: profile.key.clone(),
            name: profile.name.clone(),
            ..Default::default()
        });
    }
    // Retire only our own managed profiles without deleting historical IDs.
    // Callers never reconcile if the local catalog couldn't be read.
    for row in known.values().filter(|row| managed(row)) {
        if !desired.iter().any(|p| p.key == row.agent_key) {
            rows.push(AgentRow {
                device_id: device.into(),
                user_id: owner.into(),
                agent_key: row.agent_key.clone(),
                workspace_id: "retired".into(),
                name: row.name.clone(),
                ..Default::default()
            });
        }
    }
    rows
}

fn usable_id(id: &str) -> bool {
    (1..=64).contains(&id.len())
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
}

pub fn active_device(row: &DeviceRow, owner: &str) -> bool {
    !owner.is_empty()
        && row.user_id == owner
        && usable_id(&row.id)
        && row.revoked_at.is_none()
        && row.cert_sha256.len() == 64
        && row.cert_sha256.bytes().all(|c| c.is_ascii_hexdigit())
}

fn reported_activity(row: &DeviceRow) -> DeviceActivity {
    // An older client may update last_seen_at without clearing these
    // optional columns. Never accept an event from an earlier heartbeat.
    if row.activity_at != Some(row.last_seen_at) {
        return DeviceActivity::ActivityUnknown;
    }
    match row.activity.as_deref() {
        Some("idle") => DeviceActivity::ActivityIdle,
        Some("busy") => DeviceActivity::ActivityBusy,
        Some("suspending") => DeviceActivity::ActivitySuspending,
        _ => DeviceActivity::ActivityUnknown,
    }
}

#[derive(Default)]
pub struct Roster {
    local: String,
    peers: Vec<(AccountDevice, i64)>,
    // Cloud row id -> opaque local profile key, never exposed in the UI.
    local_keys: BTreeMap<String, String>,
    // Encryption keys are selected together with each signing fingerprint.
    // Keep this out of the account directory passed to the UI.
    live_keys: BTreeMap<String, String>,
    observed: Option<Instant>,
    unavailable: bool,
}

impl Roster {
    /// Keep names and routes for reading existing conversations only.
    /// No cached membership is sufficient to authorize new work.
    pub fn pause(&mut self) {
        self.live_keys.clear();
        self.unavailable = true;
        self.observed = None;
    }

    fn fresh(&self) -> bool {
        self.observed.is_some_and(|t| t.elapsed() < DIRECTORY_TTL)
    }

    pub fn live_keys(&self) -> BTreeMap<String, String> {
        if !self.fresh() {
            return BTreeMap::new();
        }
        self.live_keys.clone()
    }

    pub fn local_id(&self, agent_key: &str) -> Option<&str> {
        if !self.fresh() {
            return None;
        }
        self.local_keys
            .iter()
            .find(|(_, k)| k.as_str() == agent_key)
            .map(|(id, _)| id.as_str())
    }

    pub fn local_key(&self, agent_id: &str) -> Option<&str> {
        if !self.fresh() {
            return None;
        }
        self.local_keys.get(agent_id).map(String::as_str)
    }

    pub fn observe(
        &mut self,
        owner: &str,
        cert: &str,
        devices: &[DeviceRow],
        agents: Option<&[AgentRow]>,
    ) {
        // The backing table guarantees unique IDs. A malformed directory
        // must never combine one row's certificate with another row's key.
        let mut ids = BTreeSet::new();
        if devices.iter().any(|row| !ids.insert(&row.id)) {
            self.pause();
            return;
        }
        let Some(local) = devices
            .iter()
            .find(|d| active_device(d, owner) && d.cert_sha256 == cert)
        else {
            *self = Self::default();
            return;
        };
        if self.local != local.id {
            *self = Self {
                local: local.id.clone(),
                ..Self::default()
            };
        }
        let mut keys = BTreeMap::new();
        let mut add_key = |row: &DeviceRow| {
            if let Some(key) = row.relay_pubkey.as_ref().filter(|key| key.len() == 44) {
                keys.insert(row.id.clone(), key.clone());
            }
        };
        add_key(local);
        let mut seen = BTreeSet::new();
        let mut next = Vec::new();
        for row in devices {
            if !active_device(row, owner)
                || row.cert_sha256 == cert
                || row.id == self.local
                || !valid_profile(&row.name, &row.platform)
                || !seen.insert(&row.cert_sha256)
            {
                continue;
            }
            add_key(row);
            let mut list = if let Some(rows) = agents {
                let mut ids = BTreeSet::new();
                rows.iter()
                    .filter(|r| {
                        r.user_id == owner
                            && r.device_id == row.id
                            && managed(r)
                            && usable_id(&r.id)
                            && valid_name(&r.name)
                            && ids.insert(&r.id)
                    })
                    .take(MAX_PER_DEVICE)
                    .map(|r| AccountAgent {
                        id: r.id.clone(),
                        device_id: row.id.clone(),
                        name: r.name.clone(),
                        avatar: (Sha256::digest(r.id.as_bytes())[0] % 5) as u32,
                    })
                    .collect()
            } else {
                self.peers
                    .iter()
                    .find(|(d, _)| d.id == row.id && d.host_id == row.cert_sha256)
                    .map(|(d, _)| d.agents.clone())
                    .unwrap_or_default()
            };
            list.sort_by(|a, b| (&a.name, &a.id).cmp(&(&b.name, &b.id)));
            next.push((
                AccountDevice {
                    id: row.id.clone(),
                    host_id: row.cert_sha256.clone(),
                    name: row.name.clone(),
                    platform: row.platform.clone(),
                    online: false,
                    activity: reported_activity(row) as i32,
                    last_seen_at: u32::try_from(row.last_seen_at).unwrap_or_default(),
                    agents: list,
                },
                row.last_seen_at,
            ));
            if next.len() >= MAX_DEVICES {
                break;
            }
        }
        next.sort_by(|a, b| (&a.0.name, &a.0.id).cmp(&(&b.0.name, &b.0.id)));
        if let Some(rows) = agents {
            self.live_keys = keys;
            self.observed = Some(Instant::now());
            self.unavailable = false;
            self.local_keys = rows
                .iter()
                .filter(|r| {
                    r.user_id == owner
                        && r.device_id == self.local
                        && managed(r)
                        && usable_id(&r.id)
                })
                .map(|r| (r.id.clone(), r.agent_key.clone()))
                .collect();
        } else {
            self.pause();
        }
        self.peers = next;
    }

    pub fn view(&self, now: i64) -> AccountDirectory {
        let ready = self.fresh();
        AccountDirectory {
            local_device_id: self.local.clone(),
            ready,
            sync_paused: self.unavailable || (self.observed.is_some() && !ready),
            devices: self
                .peers
                .iter()
                .map(|(d, last_seen)| {
                    let mut device = d.clone();
                    let age = now.saturating_sub(*last_seen);
                    let valid = ready && *last_seen > 0 && age >= -10;
                    let suspending = device.activity() == DeviceActivity::ActivitySuspending;
                    device.online = valid && age <= HEARTBEAT_TTL && !suspending;
                    if !(device.online || (valid && suspending && age <= SLEEP_NOTICE_TTL)) {
                        device.set_activity(DeviceActivity::ActivityUnknown);
                    }
                    device
                })
                .collect(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn device(id: &str, owner: &str) -> DeviceRow {
        DeviceRow {
            id: id.into(),
            user_id: owner.into(),
            cert_sha256: id.repeat(64),
            name: "书房".into(),
            platform: "Linux".into(),
            last_seen_at: 100,
            ..Default::default()
        }
    }

    fn agent(device: &str, id: &str) -> AgentRow {
        AgentRow {
            id: id.into(),
            device_id: device.into(),
            user_id: "one".into(),
            name: "同名".into(),
            agent_key: chat_key(id),
            workspace_id: chat_key(id),
            ..Default::default()
        }
    }
    #[test]
    fn encryption_keys_require_unique_active_rows_in_the_same_directory() {
        let mut roster = Roster::default();
        let mut rows = [
            device("a", "one"),
            device("b", "one"),
            device("c", "two"),
            device("d", "one"),
        ];
        for row in &mut rows {
            row.relay_pubkey = Some(row.id.repeat(44));
        }
        rows[3].revoked_at = Some(20);
        let cert = rows[0].cert_sha256.clone();
        roster.observe("one", &cert, &rows, Some(&[]));
        assert_eq!(
            roster.live_keys(),
            BTreeMap::from([("a".into(), "a".repeat(44)), ("b".into(), "b".repeat(44))])
        );
        roster.observe("one", &cert, &rows, None);
        assert!(roster.live_keys().is_empty());
        rows[2].id = "b".into();
        roster.observe("one", &cert, &rows, Some(&[]));
        assert!(!roster.view(113).ready);
        assert!(roster.live_keys().is_empty());
        rows[2].id = "c".into();
        roster.observe("one", &cert, &rows, Some(&[]));
        roster.observed = Some(Instant::now() - DIRECTORY_TTL);
        assert!(roster.live_keys().is_empty());
    }

    #[test]
    fn activity_expires_and_is_never_inferred_from_an_offline_device() {
        use DeviceActivity::*;
        let mut roster = Roster::default();
        let mut devices = [device("a", "one"), device("b", "one")];
        let cert = devices[0].cert_sha256.clone();
        let check = |roster: &Roster, now: i64, expected, online| {
            let device = &roster.view(now).devices[0];
            assert_eq!((device.activity(), device.online), (expected, online));
        };
        for (reported, expected) in [
            (None, ActivityUnknown),
            (Some("future"), ActivityUnknown),
            (Some("idle"), ActivityIdle),
            (Some("busy"), ActivityBusy),
        ] {
            devices[1].activity = reported.map(str::to_string);
            devices[1].activity_at = Some(100);
            roster.observe("one", &cert, &devices, Some(&[]));
            check(&roster, 150, expected, true);
            check(&roster, 151, ActivityUnknown, false);
            check(&roster, 89, ActivityUnknown, false);
        }
        devices[1].activity = Some("suspending".into());
        roster.observe("one", &cert, &devices, Some(&[]));
        check(&roster, 100, ActivitySuspending, false);
        check(&roster, 100 + SLEEP_NOTICE_TTL, ActivitySuspending, false);
        check(&roster, 101 + SLEEP_NOTICE_TTL, ActivityUnknown, false);
        roster.pause();
        check(&roster, 100, ActivityUnknown, false);
        devices[1].last_seen_at = 120;
        roster.observe("one", &cert, &devices, Some(&[]));
        check(&roster, 120, ActivityUnknown, true);
        devices[1].activity = Some("idle".into());
        devices[1].activity_at = Some(120);
        roster.observe("one", &cert, &devices, Some(&[]));
        check(&roster, 120, ActivityIdle, true);
    }

    #[test]
    fn stale_or_partial_rosters_are_read_only_until_a_complete_refresh() {
        let mut roster = Roster::default();
        let initial = roster.view(110);
        assert!(!initial.ready && !initial.sync_paused);
        let devices = [device("a", "one"), device("b", "one")];
        let rows = [agent("a", "self"), agent("b", "other")];
        let cert = &devices[0].cert_sha256;
        roster.observe("one", cert, &devices, Some(&rows));
        let current = roster.view(110);
        assert!(current.ready && !current.sync_paused && current.devices[0].online);
        assert_eq!(current.devices[0].last_seen_at, 100);
        assert!(!roster.view(151).devices[0].online);
        assert!(roster.view(151).ready);
        roster.observed = Some(Instant::now() - DIRECTORY_TTL);
        for partial in [false, true] {
            if partial {
                roster.observe("one", cert, &devices, None);
            }
            let stale = roster.view(110);
            assert!(!stale.ready && stale.sync_paused && !stale.devices[0].online);
            assert_eq!(stale.devices[0].agents, current.devices[0].agents);
            assert_eq!(roster.local_id(&chat_key("self")), None);
            assert_eq!(roster.local_key("self"), None);
            roster.observe("one", cert, &devices, Some(&rows));
            assert_eq!(roster.view(110), current);
            assert_eq!(roster.local_id(&chat_key("self")), Some("self"));
        }
        roster.observe("one", cert, &devices[1..], None);
        assert_eq!(roster.view(110), initial);
    }

    #[test]
    fn join_requires_same_owner_active_device_and_public_chat_profile() {
        let mut roster = Roster::default();
        let mut revoked = device("d", "one");
        revoked.revoked_at = Some(7);
        let devices = [
            device("a", "one"),
            device("b", "one"),
            device("c", "two"),
            revoked,
        ];
        let mut rows = vec![
            agent("a", "self"),
            agent("b", "p1"),
            agent("b", "p2"),
            agent("c", "p3"),
            agent("d", "p4"),
        ];
        let mut foreign = agent("b", "p5");
        foreign.user_id = "two".into();
        rows.push(foreign);
        let mut coordinator = agent("b", "p6");
        coordinator.agent_key = "default_exec".into();
        rows.push(coordinator);
        let cert = &devices[0].cert_sha256;
        roster.observe("one", cert, &devices, Some(&rows));
        let view = roster.view(119);
        assert!(view.ready && view.devices[0].online);
        assert_eq!(view.devices.len(), 1);
        assert_eq!(view.devices[0].agents.len(), 2);
        assert_eq!(roster.local_key("self"), Some(chat_key("self").as_str()));
        assert_eq!(roster.local_key("p1"), None);
        roster.observe("one", cert, &devices, None);
        assert!(!roster.view(160).devices[0].online);
        assert_eq!(roster.view(160).devices[0].agents.len(), 2);
        roster.observe("one", cert, &devices[..1], None);
        assert!(roster.view(120).devices.is_empty());
        roster.observe("one", cert, &[], None);
        assert!(!roster.view(120).ready);
        assert!(roster.local_key("self").is_none());
    }

    #[test]
    fn local_visibility_filters_before_registration_and_keeps_the_route_when_relisted() {
        let mut a = ChatAgent {
            id: "editor".into(),
            member: Some(onagents_core::wire::Member {
                name: "编辑".into(),
                ..Default::default()
            }),
            ..Default::default()
        };
        let legacy = profiles(std::slice::from_ref(&a));
        assert_eq!(legacy.len(), 1);
        a.hidden_from_account = Some(true);
        assert!(profiles(std::slice::from_ref(&a)).is_empty());
        a.hidden_from_account = Some(false);
        assert_eq!(profiles(&[a]), legacy);
    }

    #[test]
    fn reconcile_changes_only_managed_profiles_of_this_device() {
        let profiles = [PublishedProfile {
            key: chat_key("one"),
            name: "改名".into(),
        }];
        let mut unowned = agent("a", "legacy");
        unowned.workspace_id = "default".into();
        let current = [
            agent("a", "one"),
            agent("a", "two"),
            agent("b", "one"),
            unowned,
        ];
        let changes = changed_profiles(&profiles, &current, "one", "a");
        assert_eq!(changes.len(), 2);
        assert_eq!(changes[0].name, "改名");
        assert_eq!(changes[0].agent_key, current[0].agent_key);
        assert_eq!(changes[1].workspace_id, "retired");
        assert!(changes.iter().all(|r| r.device_id == "a"));
        assert!(changed_profiles(&profiles, &changes, "one", "a").is_empty());
    }
}
