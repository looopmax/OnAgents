//! The only unsafe boundary. All byte buffers are borrowed for one synchronous
//! call. The caller never owns a Rust allocation or receives a Rust pointer.
#![deny(unsafe_op_in_unsafe_fn)]

use super::{Error, Mobile};
use onagents_bridge::{MAX_COMMAND, MAX_REPLY};
use std::{
    panic::{catch_unwind, AssertUnwindSafe},
    path::Path,
    ptr, slice,
    sync::{LazyLock, Mutex},
};

static PROCESS: LazyLock<Mutex<Mobile>> = LazyLock::new(Mutex::default);
const MAX_PATH: usize = 4096;
const MAX_DEVICE_NAME: usize = 4096;

/// # Safety
/// The VM and the retained JNI global application reference must outlive the process.
#[cfg(target_os = "android")]
#[no_mangle]
pub unsafe extern "C" fn oa_mobile_v1_android_context(
    vm: *mut std::ffi::c_void,
    application: *mut std::ffi::c_void,
) -> i32 {
    static INIT: std::sync::Once = std::sync::Once::new();
    if vm.is_null() || application.is_null() {
        return Error::Invalid as i32;
    }
    let mut retained = 0;
    INIT.call_once(|| {
        // SAFETY: the JNI bridge keeps this one global reference for process life.
        unsafe { onagents_network::transport::install_android_jni_context(vm, application) };
        retained = 1;
    });
    retained
}

unsafe fn with_name<T>(
    name: *const u8,
    len: usize,
    call: impl FnOnce(Option<&str>) -> Result<T, Error>,
) -> Result<T, Error> {
    if len == 0 {
        return call(None);
    }
    if name.is_null() || len > MAX_DEVICE_NAME {
        return Err(Error::Invalid);
    }
    // SAFETY: the caller lends a bounded readable buffer until call returns.
    let bytes = unsafe { slice::from_raw_parts(name, len) };
    let value = std::str::from_utf8(bytes).map_err(|_| Error::Invalid)?;
    if value.contains('\0') {
        return Err(Error::Invalid);
    }
    call(Some(value))
}

pub(super) fn guarded<T>(call: impl FnOnce(&mut Mobile) -> Result<T, Error>) -> Result<T, Error> {
    let mut host = PROCESS.lock().map_err(|_| Error::Internal)?;
    catch_unwind(AssertUnwindSafe(|| call(&mut host))).unwrap_or_else(|_| {
        // Never let an unwind cross the ABI, or reuse partially mutated state.
        host.visible = false;
        host.controller = None;
        host.chats = None;
        host.harness = None;
        Err(Error::Internal)
    })
}

/// # Safety
/// directory must point to directory_len readable bytes during this call.
#[no_mangle]
pub unsafe extern "C" fn oa_mobile_v1_enter(directory: *const u8, directory_len: usize) -> i64 {
    // SAFETY: forwarded directory contract and no optional bytes.
    unsafe { oa_mobile_v1_enter_with_device_name(directory, directory_len, ptr::null(), 0) }
}

/// # Safety
/// Directory and name must be readable for their stated lengths during the call.
#[no_mangle]
pub unsafe extern "C" fn oa_mobile_v1_enter_with_device_name(
    directory: *const u8,
    directory_len: usize,
    name: *const u8,
    name_len: usize,
) -> i64 {
    if directory.is_null() || !(1..=MAX_PATH).contains(&directory_len) {
        return Error::Invalid as i64;
    }
    // SAFETY: caller guarantees the input lifetime, with a bounded length above.
    let bytes = unsafe { slice::from_raw_parts(directory, directory_len) };
    guarded(|host| {
        let path = std::str::from_utf8(bytes).map_err(|_| Error::Invalid)?;
        if path.contains('\0') {
            return Err(Error::Invalid);
        }
        // SAFETY: name is borrowed from the caller for this synchronous call.
        unsafe {
            with_name(name, name_len, |system| {
                host.enter_with_device_name(Path::new(path), system)
            })
        }
    })
    .unwrap_or_else(|error| error as i64)
}

#[no_mangle]
pub extern "C" fn oa_mobile_v1_leave(owner: i64) -> i32 {
    guarded(|host| host.leave(owner)).map_or_else(|error| error as i32, |_| 0)
}

#[no_mangle]
pub extern "C" fn oa_mobile_v1_restart(owner: i64) -> i32 {
    guarded(|host| host.restart(owner)).map_or_else(|error| error as i32, |_| 0)
}

/// # Safety
/// Name must be readable for name_len bytes during the call.
#[no_mangle]
pub unsafe extern "C" fn oa_mobile_v1_restart_with_device_name(
    owner: i64,
    name: *const u8,
    name_len: usize,
) -> i32 {
    guarded(|host| {
        // SAFETY: name is borrowed from the caller for this synchronous call.
        unsafe {
            with_name(name, name_len, |system| {
                host.restart_with_device_name(owner, system)
            })
        }
    })
    .map_or_else(|error| error as i32, |_| 0)
}

/// # Safety
/// body and output must designate separate, valid buffers for the duration
/// of this call. The caller has exclusive write access to output.
#[no_mangle]
pub unsafe extern "C" fn oa_mobile_v1_exchange(
    owner: i64,
    body: *const u8,
    body_len: usize,
    output: *mut u8,
    capacity: usize,
) -> i32 {
    // Refuse a short buffer *before* submission. No sizing round trip may
    // execute a write, including STOP_HOST.
    if body.is_null()
        || !(1..=MAX_COMMAND).contains(&body_len)
        || output.is_null()
        || capacity < MAX_REPLY
    {
        return Error::Invalid as i32;
    }
    // SAFETY: caller provides a stable, bounded input.
    let bytes = unsafe { slice::from_raw_parts(body, body_len) };
    guarded(|host| {
        let reply = host.exchange(owner, bytes)?;
        if !(1..=MAX_REPLY).contains(&reply.len()) {
            return Err(Error::Internal);
        }
        // SAFETY: output has room for MAX_REPLY and the Vec is Rust-owned.
        unsafe { ptr::copy_nonoverlapping(reply.as_ptr(), output, reply.len()) };
        Ok(reply.len() as i32)
    })
    .unwrap_or_else(|error| error as i32)
}
