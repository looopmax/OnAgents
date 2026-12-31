//! An ephemeral bookmark from the parent app is valid only for the
//! user-selected item. Never resolve on a worker or store the bookmark.
use super::{scoped, AccessKind, ToolAccessCommand, INVALID};
#[cfg(target_os = "macos")]
use core_foundation::{base::TCFType, data::CFData, url::*};
use std::borrow::Cow;
const DENIED: &str = "所选文件或目录的访问权限已失效，请通过系统窗口重新选择。";

// NSOpenPanel can return /tmp or /var while the bookmark resolves under
// /private. Expand only these two system aliases. Never follow a user link
// or simplify traversal components before the no-follow open.
pub(in crate::desktop::service) fn selection_path(path: &str) -> Cow<'_, str> {
    if matches!(path, "/tmp" | "/var") || path.starts_with("/tmp/") || path.starts_with("/var/") {
        return format!("/private{path}").into();
    }
    path.into()
}

pub(in crate::desktop::service) struct Grant(#[cfg(target_os = "macos")] CFURL);

pub(super) fn for_selection(
    cmd: &ToolAccessCommand,
) -> Result<(Cow<'_, str>, Option<Grant>), String> {
    use AccessKind::{AccessCount, AccessRead, AccessSort, AccessWeb};
    let file = !cmd.file_bookmark.is_empty();
    let folder = !cmd.directory_bookmark.is_empty();
    if !file && !folder {
        return Ok((Cow::Borrowed(&cmd.directory), None));
    }
    if cmd.directory.is_empty()
        || cmd.directory.len() > 4096
        || cmd.kind() == AccessWeb
        || (file && folder)
        || cmd.directory_bookmark.len() > 16 * 1024
        || cmd.file_bookmark.len() > 16 * 1024
    {
        return Err(INVALID.into());
    }
    let dir = selection_path(&cmd.directory);
    let grant = if file {
        if !matches!(cmd.kind(), AccessRead | AccessCount | AccessSort) {
            return Err(INVALID.into());
        }
        let path = scoped::single_file_path(&dir, &cmd.target)?;
        resolve(&cmd.file_bookmark, &path)?
    } else {
        resolve(&cmd.directory_bookmark, &dir)?
    };
    Ok((dir, Some(grant)))
}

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
pub(in crate::desktop::service) fn resolve(bytes: &[u8], expected: &str) -> Result<Grant, String> {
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
pub(in crate::desktop::service) fn resolve(_: &[u8], _: &str) -> Result<Grant, String> {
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
    fn file_grants_reject_mutation_mixed_scope_and_traversal_before_resolution() {
        use super::{for_selection, AccessKind::*, ToolAccessCommand, INVALID};
        let mut cmd = ToolAccessCommand {
            directory: "/tmp/demo".into(),
            target: "note.md".into(),
            file_bookmark: vec![1],
            ..Default::default()
        };
        for kind in [AccessWrite, AccessRemove, AccessWeb, AccessUnspecified] {
            cmd.kind = kind.into();
            assert_eq!(for_selection(&cmd).err().as_deref(), Some(INVALID));
        }
        cmd.kind = AccessRead.into();
        cmd.directory_bookmark = vec![1];
        assert_eq!(for_selection(&cmd).err().as_deref(), Some(INVALID));
        cmd.directory_bookmark.clear();
        cmd.file_bookmark.resize(16 * 1024 + 1, 0);
        assert_eq!(for_selection(&cmd).err().as_deref(), Some(INVALID));
        cmd.file_bookmark.truncate(1);
        for name in [
            "",
            "../other.md",
            "/abs",
            "a/b",
            ".hidden",
            "onagents-previous-1.md",
        ] {
            cmd.target = name.into();
            assert!(for_selection(&cmd).is_err_and(|e| e != super::DENIED));
        }
    }

    #[test]
    fn unrecognized_bookmark_cannot_authorize_a_path() {
        assert!(super::resolve(b"bad", "/private/tmp").is_err());
    }
}
