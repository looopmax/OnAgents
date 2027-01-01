//! Direct agent-to-agent data plane. No path here parses a local command
//! from the wire or owns a model, file grant or workspace repository.
use super::*;
use onagents_cluster::{
    agents::valid_adverts,
    wire::{Advert, Exchange, Roster, Route},
};
#[cfg(test)]
use onagents_core::agents::LocalAgent;
use onagents_core::wire::{Collaboration, CollaborationAction as Local, CollaborationControl};
use transport::Query;

mod delivery;
mod directory;

pub(super) fn now() -> u32 {
    now_secs().min(u32::MAX as u64) as u32
}

struct Flight {
    client: Client,
    packet: Exchange,
    id: String,
}
struct Answer {
    at: Instant,
    peer: String,
    packet: Exchange,
    response: Response,
}

#[derive(Default)]
pub(super) struct Mesh {
    pub routes: Routes,
    // The marked heartbeat must have STARTED after a protected action. A
    // cached roster or a response already in flight cannot authorize it.
    pub dialed: Option<Instant>,
    pub verified: Option<Instant>,
    barrier: Option<Instant>,
    waiting: Vec<(Instant, Query)>,
    flights: BTreeMap<String, Flight>,
    answers: Vec<Answer>,
    attempts: BTreeMap<String, (Instant, u32)>,
    maintained: u32,
    notice: String,
}

impl Links {
    /// Accept only the registered profiles from the trusted local embedding.
    #[cfg(test)]
    pub(crate) fn update_agents<'a>(
        &mut self,
        profiles: impl IntoIterator<Item = LocalAgent<'a>>,
    ) -> Result<(), String> {
        let catalog = Catalog::from_local(profiles).inspect_err(|_| {
            self.catalog = None;
            self.reset_routes();
        })?;
        if self.catalog.as_ref() == Some(&catalog) {
            return Ok(());
        }
        if let Some(retired) = &mut self.retirement {
            // A local profile edit must not restore a withdrawn slot on retry.
            retired.state.reconcile(
                &retired.book,
                Some(&catalog),
                &Routes::default(),
                now(),
                false,
            );
            self.catalog = Some(catalog);
            self.change += 1;
            return Ok(());
        }
        let mut state = self.mailbox.clone();
        state.reconcile(&self.book, Some(&catalog), &Routes::default(), now(), false);
        if let Err(reason) = self.save(state) {
            self.catalog = None;
            self.reset_routes();
            self.notice = reason.clone();
            return Err(reason);
        }
        self.catalog = Some(catalog);
        self.change += 1;
        self.publications_changed();
        Ok(())
    }

    fn save(&mut self, next: Mailbox) -> Result<(), String> {
        if next != self.mailbox {
            self.store.save_mailbox(None, &next)?;
            self.mailbox = next;
        }
        Ok(())
    }

    pub(super) fn maintain_mailbox(&mut self, time: u32) {
        if self.mesh.maintained == time {
            return;
        }
        self.mesh.maintained = time;
        if !self.mailbox.enabled() && self.catalog.is_none() {
            return;
        }
        let mut next = self.mailbox.clone();
        next.reconcile(
            &self.book,
            self.catalog.as_ref(),
            &Routes::default(),
            time,
            false,
        );
        if let Err(error) = self.save_observed(None, next) {
            self.mesh.notice = error;
        }
    }

    pub(in crate::links) fn participating(&self) -> bool {
        self.retirement.is_none()
            && !self.directory_only
            && !self.book.paused
            && self.catalog.is_some()
            && self.mailbox.enabled()
    }
    pub(super) fn adverts(&self) -> Vec<Advert> {
        if !self.participating() {
            return vec![];
        }
        self.catalog
            .as_ref()
            .map(|catalog| self.mailbox.adverts(catalog))
            .unwrap_or_default()
    }
    fn publications_changed(&mut self) {
        self.reset_routes();
        if self.book.role() == HostRole::Participant {
            self.client = Client::default();
            self.last_sync = None;
            self.next = Instant::now();
        }
    }
    pub(super) fn reset_routes(&mut self) {
        self.mesh = Mesh::default();
        if self.book.role() == HostRole::Participant {
            self.reconfigure();
        }
    }

    pub(super) fn collaboration_view(&self) -> Option<Collaboration> {
        let catalog = self.catalog.as_ref()?;
        if self.book.role() == HostRole::Standalone
            || self.directory_only && !self.mailbox.has_history() && !self.mailbox.enabled()
        {
            return None;
        }
        let mut view = self.effective_mailbox().view(catalog, &self.mesh.routes);
        view.notice = self.mesh.notice.clone();
        Some(view)
    }

    /// Local owner only. A detail read never mutates state. Ordinary sync
    /// carries only bounded summaries, not all the original texts and drafts.
    #[cfg(test)]
    pub(crate) fn manage(&mut self, control: &HostControl) -> Result<HostDirectory, String> {
        if let Some(cmd) = &control.collaboration {
            if cmd.action() == Local::ReadDelivery {
                let expected = HostControl {
                    action: HostAction::Collaborate.into(),
                    expected_change: self.token(),
                    collaboration: Some(CollaborationControl {
                        action: cmd.action,
                        id: cmd.id.clone(),
                        ..Default::default()
                    }),
                    ..Default::default()
                };
                if *control != expected {
                    return Err(STALE.into());
                }
                let mut directory = self.view();
                directory.collaboration.as_mut().ok_or(STALE)?.detail = Some(
                    self.effective_mailbox()
                        .detail(&cmd.id, &self.mesh.routes)?,
                );
                return Ok(directory);
            }
        }
        self.control(control)?;
        Ok(self.view())
    }
    pub(super) fn collaborate(&mut self, cmd: &CollaborationControl) -> Result<(), String> {
        let catalog = self.catalog.as_ref().ok_or(STALE)?;
        if self.directory_only && cmd.action() == Local::PublishAgent {
            return Err(DIRECTORY_ONLY.into());
        }
        if cmd.action() == Local::AllowRun && !self.profile.model_ready {
            return Err("请先在本机安装并验证模型。".into());
        }
        let nonce = format!("{:032x}", u128::from_be_bytes(random()?));
        let mut next = self.mailbox.clone();
        next.control(&self.book, catalog, &self.mesh.routes, cmd, &nonce, now())?;
        let prepared = if cmd.action() == Local::PublishAgent
            && self.book.role() == HostRole::Participant
            && !self.mailbox.enabled()
        {
            self.prepare_listener(self.endpoint())?
        } else {
            None
        };
        self.save(next)?;
        if let Some(server) = prepared {
            self.server = Some(server);
        }
        self.change += 1;
        self.mesh.notice.clear();
        if matches!(cmd.action(), Local::PublishAgent | Local::HideAgent) {
            self.publications_changed();
        } else {
            self.mesh.barrier = Some(Instant::now());
            self.mesh.attempts.remove(&cmd.id);
            self.next = Instant::now();
        }
        Ok(())
    }

    fn verified(&self) -> bool {
        // A suspended embedding may resume between tick() and reserve().
        self.mesh.verified.is_some_and(|start| {
            start.elapsed() < ONLINE && self.mesh.barrier.is_none_or(|at| start >= at)
        })
    }
    /// Called only by an embedding with an idle local compute slot. Persist
    /// the reservation before returning it, and never auto-retry a lost run.
    #[cfg(test)]
    pub(crate) fn reserve(&mut self) -> Result<Option<Reservation>, String> {
        if !self.verified()
            || !self.profile.model_ready
            || !self.mailbox.authorized()
            || !self.participating()
        {
            return Ok(None);
        }
        let mut state = self.mailbox.clone();
        let Some(run) = state.reserve(
            self.catalog.as_ref().ok_or(STALE)?,
            &self.mesh.routes,
            now(),
        ) else {
            return Ok(None);
        };
        self.save(state)?;
        Ok(Some(run))
    }

    #[cfg(test)]
    pub(crate) fn is_running(&self, id: &str) -> bool {
        // Ownership is durable. Loss of directory capability blocks all new
        // reservations and transfers, but must not strand an existing job.
        // Pause, expiry and revocation retire it through reconcile().
        self.effective_mailbox().running() == Some(id)
    }
    #[cfg(test)]
    pub(crate) fn finish(&mut self, id: &str, result: Option<&str>) -> Result<(), String> {
        if self.retirement.is_some() {
            return Err(STALE.into());
        }
        let mut state = self.mailbox.clone();
        state.finish(id, result, now())?;
        self.save(state)
    }
}

#[cfg(test)]
impl Mesh {
    pub(super) fn retrying(&self, id: &str) -> bool {
        self.attempts
            .get(id)
            .is_some_and(|(_, errors)| *errors != 0)
    }
}
