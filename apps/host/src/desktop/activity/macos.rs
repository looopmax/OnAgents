//! The standalone Host has no AppKit event loop. Listen to the root power
//! domain on a dedicated thread even when no Flutter process is running.
use std::{
    ffi::c_void,
    ptr,
    sync::OnceLock,
    time::{Duration, Instant},
};
use tokio::sync::watch;

static SLEEP: OnceLock<watch::Receiver<Option<Instant>>> = OnceLock::new();

pub(super) fn suspending() -> bool {
    let signal = SLEEP.get_or_init(|| {
        let (tx, rx) = watch::channel(None);
        let _ = std::thread::Builder::new()
            .name("host-power".into())
            .spawn(move || {
                // Sandbox denial or a stopped run loop must not imply sleep.
                let _ = listen(&tx, || unsafe { CFRunLoopRun() });
                tx.send_replace(None);
            });
        rx
    });
    recent(*signal.borrow(), Instant::now())
}

fn recent(when: Option<Instant>, now: Instant) -> bool {
    when.is_some_and(|at| now.saturating_duration_since(at) < Duration::from_secs(10))
}

// IOMessage.h: iokit_common_msg = err_system(0x38) | err_sub(0) | message.
const CAN_SLEEP: u32 = 0xe0000270;
const WILL_SLEEP: u32 = 0xe0000280;
const WILL_NOT_SLEEP: u32 = 0xe0000290;
const WILL_POWER_ON: u32 = 0xe0000320;
const HAS_POWERED_ON: u32 = 0xe0000300;

fn handle(tx: &watch::Sender<Option<Instant>>, message: u32, allow: impl FnOnce()) {
    match message {
        // An idle sleep query can still be cancelled by another application.
        CAN_SLEEP => allow(),
        WILL_SLEEP => {
            // Never hold up system sleep waiting for an outbound heartbeat.
            allow();
            tx.send_replace(Some(Instant::now()));
        }
        WILL_NOT_SLEEP | WILL_POWER_ON | HAS_POWERED_ON => {
            tx.send_replace(None);
        }
        _ => {}
    }
}

struct Observer<'a> {
    connection: u32,
    tx: &'a watch::Sender<Option<Instant>>,
}

unsafe extern "C" fn notification(
    context: *mut c_void,
    _: u32,
    message: u32,
    argument: *mut c_void,
) {
    // The source only runs on the registering thread during listen().
    let observer = unsafe { &*context.cast::<Observer<'_>>() };
    handle(observer.tx, message, || unsafe {
        IOAllowPowerChange(observer.connection, argument as isize);
    });
}

fn listen(tx: &watch::Sender<Option<Instant>>, run: impl FnOnce()) -> bool {
    let mut observer = Observer { connection: 0, tx };
    let mut port = ptr::null_mut();
    let mut notifier = 0;
    // IOPMLib.h: registration returns an owned connection, notifier and port.
    // Keep the callback context at a stable address until all are released.
    unsafe {
        observer.connection = IORegisterForSystemPower(
            ptr::addr_of_mut!(observer).cast(),
            &mut port,
            notification,
            &mut notifier,
        );
        if observer.connection == 0 {
            return false;
        }
        let source = IONotificationPortGetRunLoopSource(port);
        if !source.is_null() {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
            run();
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        }
        IODeregisterForSystemPower(&mut notifier);
        IOServiceClose(observer.connection);
        IONotificationPortDestroy(port);
        !source.is_null()
    }
}

#[link(name = "IOKit", kind = "framework")]
extern "C" {
    fn IORegisterForSystemPower(
        context: *mut c_void,
        port: *mut *mut c_void,
        callback: unsafe extern "C" fn(*mut c_void, u32, u32, *mut c_void),
        notifier: *mut u32,
    ) -> u32;
    fn IOAllowPowerChange(connection: u32, argument: isize) -> i32;
    fn IODeregisterForSystemPower(notifier: *mut u32) -> i32;
    fn IOServiceClose(connection: u32) -> i32;
    fn IONotificationPortGetRunLoopSource(port: *mut c_void) -> *const c_void;
    fn IONotificationPortDestroy(port: *mut c_void);
}

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    static kCFRunLoopDefaultMode: *const c_void;
    fn CFRunLoopGetCurrent() -> *const c_void;
    fn CFRunLoopAddSource(loop_ref: *const c_void, source: *const c_void, mode: *const c_void);
    fn CFRunLoopRemoveSource(loop_ref: *const c_void, source: *const c_void, mode: *const c_void);
    fn CFRunLoopRun();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn register_native_power_source_without_requesting_sleep() {
        let (tx, rx) = watch::channel(None);
        assert!(listen(&tx, || {}));
        assert!(rx.borrow().is_none());
    }

    #[test]
    fn only_committed_sleep_is_published_and_wake_clears_it() {
        let (tx, rx) = watch::channel(None);
        let mut acknowledgements = 0;
        handle(&tx, CAN_SLEEP, || acknowledgements += 1);
        assert!(rx.borrow().is_none());
        for wake in [WILL_NOT_SLEEP, WILL_POWER_ON, HAS_POWERED_ON] {
            handle(&tx, WILL_SLEEP, || acknowledgements += 1);
            let at = rx.borrow().unwrap();
            assert!(recent(Some(at), at));
            assert!(!recent(Some(at), at + Duration::from_secs(10)));
            handle(&tx, wake, || panic!("unexpected acknowledgement"));
            assert!(rx.borrow().is_none());
        }
        assert_eq!(acknowledgements, 4);
    }
}
