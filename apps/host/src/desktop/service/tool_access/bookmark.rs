//! An ephemeral bookmark from the parent app is valid only for the
//! user-selected directory. Never resolve on a worker or store the bookmark.
#[cfg(target_os = "macos")]
use core_foundation::{base::TCFType, data::CFData, url::*};
const DENIED: &str = "所选目录的访问权限已失效，请通过系统窗口重新选择。";

// NSOpenPanel can return /tmp or /var while the bookmark resolves under
// /private. Expand only these two system aliases. Never follow a user link
// or simplify traversal components before the no-follow open.
pub(super) fn selection_path(path: &str) -> std::borrow::Cow<'_, str> {
    if matches!(path, "/tmp" | "/var") || path.starts_with("/tmp/") || path.starts_with("/var/") {
        return format!("/private{path}").into();
    }
    path.into()
}

pub(super) struct Grant(#[cfg(target_os = "macos")] CFURL);

// SAFETY: each grant exclusively owns an immutable CFURL under the create
// rule. No raw pointer escapes this module, there is no mutable access or
// shared reference across threads. Start/Stop grant process-wide access.
// The Host can move between Tokio workers while holding this owned handle.
#[cfg(target_os = "macos")]
unsafe impl Send for Grant {}

#[cfg(target_os = "macos")]
impl Drop for Grant {
    fn drop(&mut self) {
        // SAFETY: balanced with the successful matching Start below. CFURL
        // owns the retained object and is dropped after this call.
        unsafe {
            CFURLStopAccessingSecurityScopedResource(self.0.as_concrete_TypeRef());
        }
    }
}

#[cfg(target_os = "macos")]
pub(super) fn resolve(bytes: &[u8], expected: &str) -> Result<Grant, String> {
    use std::{path::Path, ptr};
    if !Path::new(expected).is_absolute() {
        return Err(DENIED.into());
    }
    let data = CFData::from_buffer(bytes);
    // kCFURLBookmarkResolutionWithoutImplicitStartAccessing (macOS 11.2).
    // The pinned core-foundation-sys exposes only the earlier option bits.
    let options = kCFURLBookmarkResolutionWithoutUIMask
        | kCFURLBookmarkResolutionWithoutMountingMask
        | (1 << 15);
    let mut stale = 0;
    // SAFETY: data owns the bytes for the whole call. All optional output
    // pointers are null except for the stack-allocated Boolean.
    let raw = unsafe {
        CFURLCreateByResolvingBookmarkData(
            ptr::null(),
            data.as_concrete_TypeRef(),
            options,
            ptr::null(),
            ptr::null(),
            &mut stale,
            ptr::null_mut(),
        )
    };
    if raw.is_null() {
        return Err(DENIED.into());
    }
    // SAFETY: the create rule transfers ownership of this non-null CFURL.
    let url: CFURL = unsafe { TCFType::wrap_under_create_rule(raw) };
    if stale != 0 || url.to_path().as_deref() != Some(Path::new(expected)) {
        return Err(DENIED.into());
    }
    // SAFETY: the grant owns this exact URL until it stops access.
    if unsafe { CFURLStartAccessingSecurityScopedResource(url.as_concrete_TypeRef()) } == 0 {
        return Err(DENIED.into());
    }
    Ok(Grant(url))
}

#[cfg(not(target_os = "macos"))]
pub(super) fn resolve(_: &[u8], _: &str) -> Result<Grant, String> {
    Err(DENIED.into())
}

#[cfg(test)]
mod tests {
    #[test]
    fn only_expands_known_system_aliases_at_component_boundaries() {
        use super::selection_path;
        for path in [
            "/tmp",
            "/tmp/dir",
            "/var",
            "/var/folders/abc",
            "/tmp/../other",
        ] {
            assert_eq!(selection_path(path), format!("/private{path}"));
        }
        for path in [
            "/private/tmp/a",
            "/tmp-files",
            "/variable",
            "/Volumes/data/tmp",
            "tmp/a",
            "",
        ] {
            assert_eq!(selection_path(path), path);
        }
    }

    #[test]
    fn unrecognized_bookmark_cannot_authorize_a_path() {
        assert!(super::resolve(b"bad", "/private/tmp").is_err());
    }
}
