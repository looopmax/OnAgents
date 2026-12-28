//! Keep grants transactional. A verified loss of authority, however, must
//! stop the worker even if the transaction recording it cannot commit yet.
use super::*;

pub(super) struct Retirement {
    pub(super) book: Book,
    pub(super) state: Mailbox,
    retry: Instant,
}

impl Links {
    pub(super) fn effective_mailbox(&self) -> &Mailbox {
        self.retirement.as_ref().map_or(&self.mailbox, |r| &r.state)
    }

    pub(super) fn commit(&mut self, next: Book) -> Result<(), String> {
        self.commit_directory(next, None)
    }

    // Only a verified roster can retire work on the strength of a remote
    // membership or agent change. A failed local edit is never replayed.
    pub(super) fn commit_directory(
        &mut self,
        mut next: Book,
        verified: Option<&Routes>,
    ) -> Result<(), String> {
        let changed = next != self.book;
        if !changed && verified.is_none_or(|routes| routes == &self.mesh.routes) {
            return Ok(());
        }
        let mut state = self.mailbox.clone();
        state.reconcile(
            &next,
            self.catalog.as_ref(),
            verified.unwrap_or(&Routes::default()),
            mesh::now(),
            false,
        );
        if state != self.mailbox {
            if let Err(reason) = self.store.save_mailbox(changed.then_some(&next), &state) {
                if verified.is_some()
                    && self.mailbox.running().is_some()
                    && state.running().is_none()
                {
                    // Suspend the network, not the local workspace. Expose
                    // only the denial until the atomic write succeeds. Never
                    // install a failed address probe or reuse its live routes.
                    next.endpoint.clone_from(&self.book.endpoint);
                    self.stop_transient();
                    self.retirement = Some(Retirement {
                        book: next,
                        state,
                        retry: Instant::now() + Duration::from_secs(1),
                    });
                    self.change += 1;
                    self.notice = reason.clone();
                }
                return Err(reason);
            }
            self.mailbox = state;
        } else if changed {
            self.store.commit(&next)?;
        }
        self.install_book(next);
        Ok(())
    }

    fn install_book(&mut self, next: Book) {
        if self.book.trust_version != next.trust_version
            || self.book.paused != next.paused
            || self.book.space_id != next.space_id
            || self.book.endpoint != next.endpoint
        {
            self.change += 1;
        }
        if self.book.space_id != next.space_id {
            self.directory_only = false;
        }
        self.book = next;
    }

    pub(super) fn retry_retirement(&mut self) -> bool {
        let Some(pending) = &mut self.retirement else {
            return true;
        };
        if Instant::now() < pending.retry {
            return false;
        }
        let book = (pending.book != self.book).then_some(&pending.book);
        if let Err(reason) = self.store.save_mailbox(book, &pending.state) {
            pending.retry = Instant::now() + Duration::from_secs(1);
            self.notice = reason;
            return false;
        }
        let saved = self.retirement.take().unwrap();
        self.install_book(saved.book);
        self.mailbox = saved.state;
        self.change += 1;
        self.notice.clear();
        true
    }
}
