//! Activity is reported by the Host even if the Flutter client is gone.
//! A missed heartbeat, a screen lock and an application pause are not sleep.
use onagents_core::wire::DeviceActivity;

#[cfg(target_os = "macos")]
mod macos;

pub(super) fn current(busy: bool) -> DeviceActivity {
    #[cfg(target_os = "linux")]
    if linux::suspending() {
        return DeviceActivity::ActivitySuspending;
    }
    #[cfg(target_os = "macos")]
    if macos::suspending() {
        return DeviceActivity::ActivitySuspending;
    }
    if busy {
        DeviceActivity::ActivityBusy
    } else {
        DeviceActivity::ActivityIdle
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use dbus::{blocking::Connection, message::MatchRule};
    use std::{
        sync::OnceLock,
        time::{Duration, Instant},
    };
    use tokio::sync::watch;

    // One read-only system subscription per process. D-Bus I/O never blocks
    // the runtime and no inhibitor holds up suspend. Delivery is best effort.
    static SLEEP: OnceLock<watch::Receiver<Option<Instant>>> = OnceLock::new();

    pub(super) fn suspending() -> bool {
        let signal = SLEEP.get_or_init(|| {
            let (tx, rx) = watch::channel(None);
            let _ = std::thread::Builder::new()
                .name("power-events".into())
                .spawn(move || {
                    let _ = listen(&tx);
                    // A missing system bus or a lost connection is not a sleep event.
                    tx.send_replace(None);
                });
            rx
        });
        recent(*signal.borrow(), Instant::now())
    }

    // If suspend was cancelled or a wake notification was lost, the Host
    // must go back to publishing ordinary heartbeats while it is running.
    fn recent(when: Option<Instant>, now: Instant) -> bool {
        when.is_some_and(|t| now.saturating_duration_since(t) < Duration::from_secs(10))
    }

    fn listen(tx: &watch::Sender<Option<Instant>>) -> Result<(), dbus::Error> {
        let connection = Connection::new_system()?;
        let rule = MatchRule::new_signal("org.freedesktop.login1.Manager", "PrepareForSleep")
            .with_sender("org.freedesktop.login1")
            .with_path("/org/freedesktop/login1");
        let updates = tx.clone();
        connection.add_match(rule, move |(preparing,): (bool,), _, message| {
            // Only broadcasts filtered by the bus match rule are trusted.
            // Targeted messages can otherwise bypass the sender filter.
            if message.destination().is_none() {
                updates.send_replace(preparing.then(Instant::now));
            }
            true
        })?;
        loop {
            connection.process(Duration::from_secs(60))?;
        }
    }

    #[test]
    fn cancelled_or_missing_wake_cannot_pin_a_running_host_asleep() {
        let at = Instant::now();
        assert!(recent(Some(at), at));
        assert!(!recent(None, at));
        assert!(!recent(Some(at), at + Duration::from_secs(10)));
    }
}
