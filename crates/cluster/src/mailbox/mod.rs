//! Deterministic, bounded sender and receiver state machines. The embedding
//! adapter mutates a copy and MUST durably commit it before returning a
//! receipt or launching a model. This module performs no I/O.
mod item;
use super::{
    agents::{Catalog, Routes, MAX_PUBLISHED},
    fingerprint, hex,
    wire::{exchange::Method, receipt::Outcome, Advert, Exchange, Header, Party, Receipt},
    Book, INVALID,
};
use item::{text_ok, valid_body, Item};
use onagents_core::wire::{
    AgentCard, Collaboration, CollaborationAction as Action, CollaborationControl as Control,
    Delivery, DeliveryDetail, DeliveryPhase as Phase, Member,
};
use prost::Message;
use serde::{Deserialize, Serialize};
use std::borrow::Cow;
use std::collections::{BTreeMap, BTreeSet};

pub const TTL: u32 = 24 * 60 * 60;
pub const MAX_TEXT: usize = 4096;
pub const MAX_RESULT: usize = 8192;
const LIMIT: usize = 64;
const PER_SENDER: usize = 16;
const STALE: &str = "这项协作已变化，请刷新后重试。";
const NO_AGENT: &str = "智能体已下线或已更换，请重新选择。";

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Scope {
    host: String,
    space: String,
    admission: String,
}
impl Scope {
    fn current(book: &Book) -> Self {
        let Some(admission) = book.admission(&book.local_id) else {
            return Self::default();
        };
        Self {
            host: book.local_id.clone(),
            space: book.space_id.clone(),
            admission,
        }
    }
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Publication {
    id: String,
    digest: String,
}

#[derive(Default, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Mailbox {
    scope: Scope,
    published: BTreeMap<String, Publication>,
    items: BTreeMap<String, Item>,
}

pub struct Reservation {
    pub id: String,
    pub member_slot: String,
    pub member: Member,
    pub text: String,
}

impl Mailbox {
    /// Older embedders reject unknown fields in an item. A shared store
    /// can commit the legacy body and this local ordering index atomically.
    pub fn split_approval_order(&self) -> (Cow<'_, Self>, BTreeMap<String, u64>) {
        let mut body = Cow::Borrowed(self);
        let mut order = BTreeMap::new();
        if self
            .items
            .values()
            .any(|item| item.approval_order.is_some())
        {
            for (id, item) in &mut body.to_mut().items {
                if let Some(n) = item.approval_order.take() {
                    order.insert(id.clone(), n);
                }
            }
        }
        (body, order)
    }

    /// An index can only order existing receiver-side approvals. It can
    /// never change a phase, grant permission or restore a removed job.
    pub fn with_approval_order(mut self, order: BTreeMap<String, u64>) -> Result<Self, String> {
        for (id, n) in order {
            let item = self
                .items
                .get_mut(&id)
                .filter(|i| {
                    !i.outgoing && i.phase == Phase::Authorized && i.approval_order.is_none()
                })
                .ok_or(INVALID)?;
            item.approval_order = Some(n);
        }
        Ok(self)
    }

    pub fn validate(&self, book: &Book) -> Result<(), String> {
        if *self == Self::default() {
            return Ok(());
        }
        let mut ids = BTreeSet::new();
        let mut approvals = BTreeSet::new();
        if self.scope != Scope::current(book)
            || self.scope.space.is_empty()
            || self.published.len() > MAX_PUBLISHED
            || self.published.iter().any(|(slot, p)| {
                slot.is_empty()
                    || slot.len() > 64
                    || !hex(&p.id, 32)
                    || !hex(&p.digest, 64)
                    || !ids.insert(&p.id)
            })
            || self.items.len() > 2 * LIMIT
            || self.items.iter().any(|(id, i)| {
                !i.valid(&self.scope)
                    || *id != i.header.id()
                    || i.approval_order.is_some_and(|n| !approvals.insert(n))
            })
            || approvals.len() > LIMIT
            || self
                .items
                .values()
                .filter(|i| !i.outgoing && i.phase == Phase::Executing)
                .count()
                > 1
        {
            return Err(INVALID.into());
        }
        Ok(())
    }

    pub fn has_history(&self) -> bool {
        !self.items.is_empty()
    }

    pub fn enabled(&self) -> bool {
        !self.published.is_empty()
    }
    fn party(&self, p: &Publication) -> Party {
        Party {
            host_id: self.scope.host.clone(),
            admission: self.scope.admission.clone(),
            agent_id: p.id.clone(),
        }
    }
    fn agent<'a>(&'a self, local: &Party, catalog: &'a Catalog) -> Option<(&'a str, &'a Member)> {
        let (slot, p) = self
            .published
            .iter()
            .find(|(_, p)| self.party(p) == *local)?;
        Some((
            slot.as_str(),
            &catalog.get(slot).filter(|m| m.digest == p.digest)?.member,
        ))
    }
    pub fn adverts(&self, catalog: &Catalog) -> Vec<Advert> {
        self.published
            .iter()
            .filter_map(|(slot, p)| {
                let m = &catalog.get(slot).filter(|m| m.digest == p.digest)?.member;
                Some(Advert {
                    agent_id: p.id.clone(),
                    name: m.name.clone(),
                    avatar: m.avatar,
                })
            })
            .collect()
    }

    pub fn view(&self, catalog: &Catalog, routes: &Routes) -> Collaboration {
        let local = catalog
            .slots()
            .map(|(slot, p)| AgentCard {
                address: self
                    .published
                    .get(slot)
                    .filter(|a| a.digest == p.digest)
                    .map(|a| self.party(a).address())
                    .unwrap_or_default(),
                host_id: self.scope.host.clone(),
                slot: slot.clone(),
                group: p.group.clone(),
                name: p.member.name.clone(),
                avatar: p.member.avatar,
            })
            .collect();
        let mut entries: Vec<_> = self
            .items
            .iter()
            .map(|(id, i)| i.view(id, routes))
            .collect();
        entries.sort_by(|a, b| b.created_at.cmp(&a.created_at).then(a.id.cmp(&b.id)));
        Collaboration {
            local,
            peers: routes.cards(),
            entries,
            connected: routes.belongs_to(&self.scope.space, &self.scope.host) && self.enabled(),
            active_id: self.running().unwrap_or_default().into(),
            ..Default::default()
        }
    }

    pub fn detail(&self, id: &str, routes: &Routes) -> Result<DeliveryDetail, String> {
        let i = self.items.get(id).ok_or(STALE)?;
        Ok(DeliveryDetail {
            delivery: Some(i.view(id, routes)),
            text: i.text.clone(),
            result: i.result.clone(),
        })
    }

    /// Expired entries remain readable for up to a week. Under pressure only
    /// entries past the protocol deadline may be removed, never a live dedup key.
    fn room(&mut self, outgoing: bool, peer: &str, now: u32) -> bool {
        let active = |i: &&Item| i.header.expires_at() > now;
        if !outgoing
            && self
                .items
                .values()
                .filter(active)
                .filter(|i| !i.outgoing && i.peer().host_id == peer)
                .count()
                >= PER_SENDER
        {
            return false;
        }
        if self
            .items
            .values()
            .filter(|i| i.outgoing == outgoing)
            .count()
            < LIMIT
        {
            return true;
        }
        let oldest = self
            .items
            .iter()
            .filter(|(_, i)| i.outgoing == outgoing && i.header.expires_at() <= now)
            .min_by_key(|(_, i)| i.header.created_at)
            .map(|(id, _)| id.clone());
        if let Some(id) = oldest {
            self.items.remove(&id);
            true
        } else {
            false
        }
    }

    /// The actor calls this on restart, book/profile changes and fresh roster
    /// receipt. An uncertain running call is never automatically re-executed.
    pub fn reconcile(
        &mut self,
        book: &Book,
        catalog: Option<&Catalog>,
        routes: &Routes,
        now: u32,
        restart: bool,
    ) {
        if self.scope != Scope::current(book) {
            *self = Self::default();
            return;
        }
        if let Some(catalog) = catalog {
            self.published
                .retain(|slot, p| catalog.get(slot).is_some_and(|m| m.digest == p.digest));
        }
        let live = routes.belongs_to(&self.scope.space, &self.scope.host);
        self.items
            .retain(|_, i| i.header.created_at.saturating_add(7 * TTL) > now);
        for i in self.items.values_mut().filter(|i| !i.terminal()) {
            let remote = i.peer();
            if !book.contains(&remote.host_id)
                || !self.published.values().any(|p| p.id == i.local().agent_id)
                || (live && routes.retired(remote))
                || book
                    .admission(&remote.host_id)
                    .is_some_and(|a| a != remote.admission)
            {
                i.transition(Phase::Invalidated);
            } else if i.header.expires_at() <= now {
                i.transition(Phase::Expired);
            } else if !i.outgoing && (restart || book.paused) && i.phase == Phase::Executing {
                i.transition(Phase::RunFailed);
            }
        }
    }

    /// Only trusted local owner controls can create a publication or run.
    pub fn control(
        &mut self,
        book: &Book,
        catalog: &Catalog,
        routes: &Routes,
        cmd: &Control,
        random: &str,
        now: u32,
    ) -> Result<(), String> {
        let action = Action::try_from(cmd.action).map_err(|_| STALE)?;
        let scope = Scope::current(book);
        let visible = !book.paused && routes.belongs_to(&scope.space, &scope.host);
        if scope.space.is_empty() || !hex(random, 32) {
            return Err(STALE.into());
        }
        let mut expected = Control {
            action: cmd.action,
            ..Default::default()
        };
        match action {
            Action::PublishAgent | Action::HideAgent => expected.slot.clone_from(&cmd.slot),
            Action::SendNote | Action::RequestWork => {
                expected.origin.clone_from(&cmd.origin);
                expected.target.clone_from(&cmd.target);
                expected.text.clone_from(&cmd.text);
            }
            Action::AllowRun | Action::RefuseWork | Action::Withdraw | Action::ShareResult => {
                expected.id.clone_from(&cmd.id);
                expected.revision = cmd.revision;
            }
            _ => return Err(STALE.into()),
        }
        if expected != *cmd {
            return Err(STALE.into());
        }
        match action {
            Action::PublishAgent if !book.paused => {
                if self.published.len() >= MAX_PUBLISHED {
                    return Err("本机最多同时开放 4 个智能体。".into());
                }
                let profile = catalog.get(&cmd.slot).ok_or(NO_AGENT)?;
                if self.published.contains_key(&cmd.slot)
                    || self.published.values().any(|p| p.id == random)
                    || (self.scope != Scope::default() && self.scope != scope)
                {
                    return Err(STALE.into());
                }
                self.scope = scope;
                self.published.insert(
                    cmd.slot.clone(),
                    Publication {
                        id: random.into(),
                        digest: profile.digest.clone(),
                    },
                );
            }
            Action::HideAgent => {
                self.published.remove(&cmd.slot).ok_or(STALE)?;
            }
            Action::SendNote | Action::RequestWork if visible && self.scope == scope => {
                let origin = self
                    .published
                    .values()
                    .map(|p| self.party(p))
                    .find(|p| p.address() == cmd.origin)
                    .ok_or(NO_AGENT)?;
                let target = routes.resolve(&cmd.target).ok_or(NO_AGENT)?;
                let (peer_name, peer_agent) = routes.names(&target).ok_or(NO_AGENT)?;
                let local_agent = self.agent(&origin, catalog).ok_or(NO_AGENT)?.1.name.clone();
                let header = Header {
                    space_id: scope.space,
                    origin: Some(origin),
                    target: Some(target.clone()),
                    nonce: random.into(),
                    created_at: now,
                    body_hash: fingerprint(cmd.text.as_bytes()),
                    work: action == Action::RequestWork,
                };
                if !header.valid() || !valid_body(&header, &cmd.text) {
                    return Err("请输入纯文本，最多 1,500 字且不超过 4 KiB。".into());
                }
                let id = header.id();
                if self.items.contains_key(&id) {
                    return Err(STALE.into());
                }
                if !self.room(true, &target.host_id, now) {
                    return Err("24 小时发件额度已满，请稍后再试。".into());
                }
                self.items.insert(
                    id,
                    Item {
                        header,
                        outgoing: true,
                        phase: Phase::Queued,
                        approval_order: None,
                        revision: 1,
                        text: cmd.text.clone(),
                        result: String::new(),
                        peer_name: peer_name.into(),
                        peer_agent: peer_agent.into(),
                        local_agent,
                    },
                );
            }
            _ => {
                // Only the receiver's local approval establishes order. A
                // sender cannot jump the queue by changing its wall clock.
                let approval_order = if action == Action::AllowRun {
                    let last = self
                        .items
                        .values()
                        .filter_map(|i| i.approval_order)
                        .max()
                        .unwrap_or(0);
                    Some(
                        last.checked_add(1)
                            .filter(|&n| n < u64::MAX)
                            .ok_or(INVALID)?,
                    )
                } else {
                    None
                };
                let i = self
                    .items
                    .get_mut(&cmd.id)
                    .filter(|i| {
                        i.revision == cmd.revision && !i.terminal() && i.header.expires_at() > now
                    })
                    .ok_or(STALE)?;
                match action {
                    Action::Withdraw if i.outgoing && i.phase != Phase::Withdrawing => {
                        i.transition(Phase::Withdrawing)
                    }
                    Action::RefuseWork if !i.outgoing => i.transition(Phase::Refused),
                    Action::AllowRun | Action::ShareResult if !i.outgoing => {
                        if !visible || routes.names(i.peer()).is_none() {
                            return Err(NO_AGENT.into());
                        }
                        let next = match (action, i.phase) {
                            (Action::AllowRun, Phase::AwaitingApproval) => Phase::Authorized,
                            (Action::ShareResult, Phase::PrivateDraft) => Phase::Shared,
                            _ => return Err(STALE.into()),
                        };
                        i.transition(next);
                        i.approval_order = approval_order;
                    }
                    _ => return Err(STALE.into()),
                }
            }
        }
        self.reconcile(book, Some(catalog), routes, now, false);
        Ok(())
    }

    /// The direct transport provides the authenticated origin fingerprint.
    /// Retries and cancellation share one key, even if withdrawal arrives first.
    pub fn receive(
        &mut self,
        catalog: &Catalog,
        routes: &Routes,
        sender: &str,
        packet: &Exchange,
        now: u32,
    ) -> Result<Receipt, String> {
        let h = packet
            .header
            .as_ref()
            .filter(|h| {
                h.valid()
                    && h.space_id == self.scope.space
                    && h.created_at <= now.saturating_add(30)
                    && h.expires_at() > now
            })
            .ok_or(INVALID)?;
        let origin = h
            .origin
            .as_ref()
            .filter(|o| o.host_id == sender)
            .ok_or(INVALID)?;
        let target = h.target.as_ref().ok_or(INVALID)?;
        if !routes.belongs_to(&self.scope.space, &self.scope.host) {
            return Err(INVALID.into());
        }
        let (peer_name, peer_agent) = routes.names(origin).ok_or(INVALID)?;
        let local_agent = self.agent(target, catalog).ok_or(INVALID)?.1.name.clone();
        let method = packet.method();
        match method {
            Method::Deliver if valid_body(h, &packet.text) => {}
            Method::Withdraw | Method::Poll if packet.text.is_empty() => {}
            _ => return Err(INVALID.into()),
        }
        let id = h.id();
        if let Some(i) = self.items.get_mut(&id) {
            if i.outgoing || &i.header != h {
                return Err(INVALID.into());
            }
            if method == Method::Withdraw && !i.terminal() {
                i.transition(Phase::Withdrawn);
            }
            return i.receipt();
        }
        if method == Method::Poll || !self.room(false, sender, now) {
            let outcome = if method == Method::Poll {
                Outcome::Missing
            } else {
                Outcome::Full
            };
            return Ok(Receipt {
                id,
                outcome: outcome.into(),
                result: String::new(),
            });
        }
        let phase = if method == Method::Withdraw {
            Phase::Withdrawn
        } else if h.work {
            Phase::AwaitingApproval
        } else {
            Phase::Delivered
        };
        let item = Item {
            header: h.clone(),
            outgoing: false,
            phase,
            approval_order: None,
            revision: 1,
            text: packet.text.clone(),
            result: String::new(),
            peer_name: peer_name.into(),
            peer_agent: peer_agent.into(),
            local_agent,
        };
        let receipt = item.receipt()?;
        self.items.insert(id, item);
        Ok(receipt)
    }

    pub fn pending<'a>(
        &'a self,
        routes: &'a Routes,
        now: u32,
    ) -> impl Iterator<Item = (&'a String, &'a str)> {
        self.items
            .iter()
            .filter(move |(_, i)| {
                i.outgoing
                    && !i.terminal()
                    && i.header.expires_at() > now
                    && routes.names(i.peer()).is_some()
            })
            .map(|(id, i)| (id, i.peer().host_id.as_str()))
    }
    pub fn packet(&self, id: &str) -> Option<Exchange> {
        self.items.get(id)?.exchange()
    }
    pub fn acknowledge(
        &mut self,
        routes: &Routes,
        sent: &Exchange,
        receipt: &Receipt,
        now: u32,
    ) -> Result<(), String> {
        let i = self
            .items
            .get_mut(&receipt.id)
            .filter(|i| {
                i.header.expires_at() > now
                    && routes.belongs_to(&self.scope.space, &self.scope.host)
                    && routes.names(i.peer()).is_some()
            })
            .ok_or(INVALID)?;
        i.apply(sent, receipt)
    }
    pub fn running(&self) -> Option<&str> {
        self.items
            .iter()
            .find(|(_, i)| !i.outgoing && i.phase == Phase::Executing)
            .map(|(id, _)| id.as_str())
    }
    pub fn authorized(&self) -> bool {
        self.items
            .values()
            .any(|i| !i.outgoing && i.phase == Phase::Authorized)
    }
    /// FIFO for approved, reachable requests. No remote input can take the
    /// place of a persisted local approval. One compute slot per Harness.
    pub fn reserve(&mut self, catalog: &Catalog, routes: &Routes, now: u32) -> Option<Reservation> {
        if self.running().is_some() || !routes.belongs_to(&self.scope.space, &self.scope.host) {
            return None;
        }
        let (id, i) = self
            .items
            .iter()
            .filter(|(_, i)| {
                !i.outgoing
                    && i.phase == Phase::Authorized
                    && i.header.expires_at() > now
                    && routes.names(i.peer()).is_some()
            })
            // Pre-upgrade approvals run first in their previous order.
            .min_by_key(|(_, i)| (i.approval_order, i.header.created_at))?;
        let (member_slot, member) = self.agent(i.local(), catalog)?;
        let run = Reservation {
            member_slot: member_slot.to_owned(),
            id: id.clone(),
            text: i.text.clone(),
            member: member.clone(),
        };
        self.items.get_mut(&run.id)?.transition(Phase::Executing);
        Some(run)
    }

    pub fn finish(&mut self, id: &str, result: Option<&str>, now: u32) -> Result<(), String> {
        if self.running() != Some(id) {
            return Err(STALE.into());
        }
        let i = self.items.get_mut(id).ok_or(STALE)?;
        if i.header.expires_at() <= now {
            i.transition(Phase::Expired);
        } else if let Some(text) = result.filter(|s| text_ok(s, MAX_RESULT)) {
            i.transition(Phase::PrivateDraft);
            i.result = text.into();
        } else {
            i.transition(Phase::RunFailed);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests;
