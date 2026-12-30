//! Combine direct-transport failures and fresh account heartbeats for the
//! local owner. Never forward raw network errors, addresses or peer notices.
use super::*;
use onagents_core::wire::{AccountDirectory, HostDirectory, HostLinkIssue};

pub(super) struct Attempt {
    pub(super) peer: String,
    at: Instant,
    issue: HostLinkIssue,
}

impl Attempt {
    pub(super) fn failed(peer: String, error: io::ErrorKind) -> Self {
        let issue = match error {
            io::ErrorKind::TimedOut => HostLinkIssue::LinkPunchTimeout,
            io::ErrorKind::PermissionDenied => HostLinkIssue::LinkUdpDenied,
            _ => HostLinkIssue::NoLinkIssue,
        };
        Self {
            peer,
            at: Instant::now(),
            issue,
        }
    }
}

impl AccountSync {
    pub fn describe_connection(&self, view: &mut HostDirectory) {
        if view.role() != HostRole::Participant
            || view.paused
            || !view.checking_address.is_empty()
            || view
                .peers
                .iter()
                .any(|p| p.host_id == view.manager_id && p.online)
        {
            return;
        }
        describe(view, &self.directory(), self.last_attempt.as_ref());
    }
}

fn describe(view: &mut HostDirectory, directory: &AccountDirectory, last: Option<&Attempt>) {
    use HostLinkIssue::*;
    // A rejected certificate or an OS denial is more specific than a lost
    // heartbeat. A stale/paused account directory says nothing about liveness.
    if matches!(
        view.link_issue(),
        LinkIdentity | LinkUdpDenied | LinkNoRoute
    ) {
        return;
    }
    let recent = last
        .filter(|a| a.peer == view.manager_id && a.at.elapsed() < Duration::from_secs(30))
        .map(|a| a.issue);
    if recent == Some(LinkUdpDenied) {
        view.set_link_issue(LinkUdpDenied);
        return;
    }
    if directory.ready && !directory.sync_paused {
        if let Some(peer) = directory
            .devices
            .iter()
            .find(|d| d.host_id == view.manager_id && !d.online)
        {
            view.set_link_issue(if peer.activity() == DeviceActivity::ActivitySuspending {
                LinkSleeping
            } else {
                LinkOffline
            });
            return;
        }
    }
    if recent == Some(LinkPunchTimeout) {
        view.set_link_issue(LinkPunchTimeout);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use onagents_core::wire::AccountDevice;
    use HostLinkIssue::*;

    #[test]
    fn network_advice_is_specific_to_a_recent_failure_of_the_selected_manager() {
        let mut view = HostDirectory {
            manager_id: "a".into(),
            ..Default::default()
        };
        let mut directory = AccountDirectory {
            ready: true,
            devices: vec![AccountDevice {
                host_id: "a".into(),
                online: true,
                ..Default::default()
            }],
            ..Default::default()
        };
        let mut event = Attempt::failed("b".into(), io::ErrorKind::TimedOut);
        describe(&mut view, &directory, Some(&event));
        assert_eq!(view.link_issue(), NoLinkIssue);
        event.peer = "a".into();
        describe(&mut view, &directory, Some(&event));
        assert_eq!(view.link_issue(), LinkPunchTimeout);
        view.set_link_issue(LinkTimeout);
        event.at = Instant::now() - Duration::from_secs(31);
        describe(&mut view, &directory, Some(&event));
        assert_eq!(view.link_issue(), LinkTimeout);
        directory.devices[0].online = false;
        directory.sync_paused = true;
        describe(&mut view, &directory, None);
        assert_eq!(view.link_issue(), LinkTimeout);
        directory.sync_paused = false;
        describe(&mut view, &directory, None);
        assert_eq!(view.link_issue(), LinkOffline);
        directory.devices[0].set_activity(DeviceActivity::ActivitySuspending);
        describe(&mut view, &directory, None);
        assert_eq!(view.link_issue(), LinkSleeping);
        let denied = Attempt::failed("a".into(), io::ErrorKind::PermissionDenied);
        describe(&mut view, &directory, Some(&denied));
        assert_eq!(view.link_issue(), LinkUdpDenied);
        view.set_link_issue(LinkIdentity);
        describe(&mut view, &directory, Some(&denied));
        assert_eq!(view.link_issue(), LinkIdentity);
    }
}
