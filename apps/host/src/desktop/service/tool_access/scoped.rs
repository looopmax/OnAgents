#![forbid(unsafe_code)]
//! The scope is one pinned file, or a directory with one immediate child. The host retains
//! a capability, never a model-supplied path, across the approval boundary.
use rustix::fs::{mkdirat, openat, renameat_with, Mode, OFlags, RenameFlags, CWD};
use rustix::io::Errno;
use std::fs::File;
use std::io::{Read, Write};
use std::os::unix::fs::MetadataExt;
use std::path::Path;

pub const TEXT_MAX: usize = 32 * 1024;
pub const IMAGE_MAX: usize = 512 * 1024;
const CHANGED: &str = "目录或文件已变化，请重新选择并批准。";
const DENIED: &str = "无法访问所选目录或文件。请检查权限、文件类型和符号链接。";
const CONFLICT: &str = "目标名称已被占用，请检查目录及保留的副本。";
const DIR: OFlags = OFlags::RDONLY
    .union(OFlags::DIRECTORY)
    .union(OFlags::CLOEXEC)
    .union(OFlags::NOFOLLOW);
const READ: OFlags = OFlags::RDONLY
    .union(OFlags::CLOEXEC)
    .union(OFlags::NONBLOCK)
    .union(OFlags::NOFOLLOW);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ModeOfUse {
    Read,
    Write,
    Remove,
}

#[derive(Debug, PartialEq, Eq)]
struct Version {
    node: (u64, u64),
    length: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

impl Version {
    fn from(file: &File) -> Result<Self, String> {
        let m = file.metadata().map_err(|_| DENIED)?;
        if !m.is_file() || m.nlink() != 1 || m.len() > IMAGE_MAX as u64 {
            return Err(DENIED.into());
        }
        Ok(Self {
            node: (m.dev(), m.ino()),
            length: m.len(),
            modified: (m.mtime(), m.mtime_nsec()),
            changed: (m.ctime(), m.ctime_nsec()),
        })
    }
}

fn sane(name: &str) -> bool {
    !name.is_empty() && name.len() <= 255 && !matches!(name, "." | "..")
        && !name.contains(['/', '\\']) && !name.chars().any(|c| c.is_control() ||
            matches!(c, '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}'))
}

fn valid_directory(path: &str) -> bool {
    path.starts_with('/') && path.len() <= 4096 && path[1..].split('/').all(sane)
}

fn valid_target(name: &str) -> bool {
    sane(name) && !name.starts_with('.') && !name.starts_with("onagents-previous-")
}

pub(super) fn single_file_path(root: &str, name: &str) -> Result<String, String> {
    if !valid_directory(root) || !valid_target(name) {
        return Err(DENIED.into());
    }
    Ok(format!("{root}/{name}"))
}

// A file-only sandbox grant does not permit opening its parent directory.
// Check every component without following links, including on revalidation.
#[cfg(target_os = "macos")]
fn single_file(root: &str, name: &str) -> Result<File, String> {
    openat(
        CWD,
        single_file_path(root, name)?,
        READ.difference(OFlags::NOFOLLOW) | OFlags::NOFOLLOW_ANY,
        Mode::empty(),
    )
    .map(File::from)
    .map_err(|_| DENIED.into())
}

#[cfg(not(target_os = "macos"))]
fn single_file(_: &str, _: &str) -> Result<File, String> {
    Err(DENIED.into())
}

fn directory(path: &str) -> Result<File, String> {
    if !valid_directory(path) {
        return Err(DENIED.into());
    }
    #[cfg(target_os = "macos")]
    {
        // Safari-style bookmarks may allow this directory but not its parents.
        openat(
            CWD,
            path,
            DIR.difference(OFlags::NOFOLLOW) | OFlags::NOFOLLOW_ANY,
            Mode::empty(),
        )
        .map(File::from)
        .map_err(|_| DENIED.into())
    }
    #[cfg(not(target_os = "macos"))]
    {
        let mut d = openat(CWD, "/", DIR, Mode::empty()).map_err(|_| DENIED)?;
        for item in path[1..].split('/') {
            d = openat(&d, item, DIR, Mode::empty()).map_err(|_| DENIED)?;
        }
        Ok(File::from(d))
    }
}

/// Fresh private subdirectories are 0700. Never chmod through a path.
pub fn workspace(root: &Path, scope: &str) -> Result<String, String> {
    if scope.len() != 64 || !scope.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(DENIED.into());
    }
    let mut path = root.to_path_buf();
    let mut parent = directory(path.to_str().ok_or(DENIED)?)?;
    let uid = parent.metadata().map_err(|_| DENIED)?.uid();
    for name in ["agent-files", scope] {
        match mkdirat(&parent, name, Mode::from_bits_truncate(0o700)) {
            Ok(()) | Err(Errno::EXIST) => {}
            Err(_) => return Err(DENIED.into()),
        }
        parent = File::from(openat(&parent, name, DIR, Mode::empty()).map_err(|_| DENIED)?);
        let meta = parent.metadata().map_err(|_| DENIED)?;
        if meta.uid() != uid || meta.mode() & 0o077 != 0 {
            return Err(DENIED.into());
        }
        path.push(name);
    }
    path.into_os_string()
        .into_string()
        .map_err(|_| DENIED.into())
}

#[derive(Debug)]
enum Pin {
    Directory(File),
    SingleFile(File),
}

#[derive(Debug)]
pub struct Selection {
    root: String,
    name: String,
    pin: Pin,
    mode: ModeOfUse,
    previous: Option<Version>,
    image: bool,
}

fn inspect(dir: &File, name: &str) -> Result<Option<(File, Version)>, String> {
    let f = match openat(dir, name, READ, Mode::empty()) {
        Ok(fd) => File::from(fd),
        Err(Errno::NOENT) => return Ok(None),
        Err(_) => return Err(DENIED.into()),
    };
    let v = Version::from(&f)?;
    Ok(Some((f, v)))
}

#[derive(Debug)]
pub(super) enum MutationError {
    Rejected(String),
    Interrupted(&'static str),
}

impl From<String> for MutationError {
    fn from(value: String) -> Self {
        Self::Rejected(value)
    }
}

impl From<&str> for MutationError {
    fn from(value: &str) -> Self {
        Self::Rejected(value.into())
    }
}

impl Selection {
    pub fn prepare(root: &str, name: &str, mode: ModeOfUse) -> Result<Self, String> {
        Self::prepare_inner(root, name, mode, false)
    }

    pub(super) fn prepare_single_file(
        root: &str,
        name: &str,
        mode: ModeOfUse,
    ) -> Result<Self, String> {
        if mode != ModeOfUse::Read {
            return Err(DENIED.into());
        }
        Self::prepare_inner(root, name, mode, true)
    }

    fn prepare_inner(
        root: &str,
        name: &str,
        mode: ModeOfUse,
        file_only: bool,
    ) -> Result<Self, String> {
        if !valid_target(name) {
            return Err(DENIED.into());
        }
        let ext = name.rsplit_once('.').ok_or(DENIED)?.1.to_ascii_lowercase();
        let image = matches!(ext.as_str(), "png" | "jpg" | "jpeg");
        if !(matches!(ext.as_str(), "txt" | "md" | "csv" | "json" | "log")
            || image && mode == ModeOfUse::Read)
        {
            return Err("请选择文本、Markdown、CSV、JSON、日志或只读 PNG、JPEG 图片。".into());
        }
        let (pin, previous) = if file_only {
            let file = single_file(root, name)?;
            let version = Version::from(&file)?;
            (Pin::SingleFile(file), Some(version))
        } else {
            let dir = directory(root)?;
            let version = inspect(&dir, name)?.map(|(_, v)| v);
            (Pin::Directory(dir), version)
        };
        if previous.is_none() && mode != ModeOfUse::Write {
            return Err("找不到待操作的文件。".into());
        }
        if !image
            && previous
                .as_ref()
                .is_some_and(|v| v.length > TEXT_MAX as u64)
        {
            return Err("文本超过 32 KiB，无法在本次授权中使用。".into());
        }
        Ok(Self {
            root: root.into(),
            name: name.into(),
            pin,
            mode,
            previous,
            image,
        })
    }

    pub fn bytes(&self) -> Option<u64> {
        self.previous.as_ref().map(|v| v.length)
    }
    pub fn image(&self) -> bool {
        self.image
    }

    pub fn check(&self) -> Result<(), String> {
        self.current().map(|_| ())
    }

    fn current(&self) -> Result<Option<File>, String> {
        let actual = match &self.pin {
            Pin::SingleFile(original) => {
                let file = single_file(&self.root, &self.name)?;
                if Some(Version::from(original)?) != self.previous {
                    return Err(CHANGED.into());
                }
                let version = Version::from(&file)?;
                Some((file, version))
            }
            Pin::Directory(dir) => {
                let old = dir.metadata().map_err(|_| CHANGED)?;
                let new = directory(&self.root)?.metadata().map_err(|_| CHANGED)?;
                if (old.dev(), old.ino()) != (new.dev(), new.ino()) {
                    return Err(CHANGED.into());
                }
                inspect(dir, &self.name)?
            }
        };
        match (actual, &self.previous) {
            (Some((file, version)), Some(v)) if &version == v => Ok(Some(file)),
            (None, None) => Ok(None),
            _ => Err(CHANGED.into()),
        }
    }

    pub fn read(&self) -> Result<Vec<u8>, String> {
        if self.mode != ModeOfUse::Read {
            return Err(DENIED.into());
        }
        let file = self.current()?.ok_or(CHANGED)?;
        let v = self.previous.as_ref().ok_or(CHANGED)?;
        let mut bytes = Vec::with_capacity(v.length as usize);
        (&file)
            .take(v.length + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| CHANGED)?;
        if bytes.len() as u64 != v.length || &Version::from(&file)? != v {
            return Err(CHANGED.into());
        }
        self.check()?;
        if !self.image && (std::str::from_utf8(&bytes).is_err() || bytes.contains(&0)) {
            return Err("只能预览 UTF-8 文本。".into());
        }
        Ok(bytes)
    }

    /// Atomic no-clobber renames pin the previous file under its recovery
    /// name. A concurrent replacement is never unlinked or overwritten.
    pub(super) fn apply(&self, receipt: &str, value: &str) -> Result<(), MutationError> {
        self.apply_with(
            receipt,
            value,
            |dir, from, to| {
                renameat_with(dir, from, dir, to, RenameFlags::NOREPLACE)
                    .map_err(|_| CONFLICT.to_owned())
            },
            File::sync_all,
        )
    }

    fn apply_with(
        &self,
        receipt: &str,
        value: &str,
        rename: impl Fn(&File, &str, &str) -> Result<(), String>,
        sync: impl Fn(&File) -> std::io::Result<()>,
    ) -> Result<(), MutationError> {
        if receipt.len() != 32
            || !receipt.bytes().all(|b| b.is_ascii_hexdigit())
            || self.mode == ModeOfUse::Read
            || (self.mode == ModeOfUse::Remove && !value.is_empty())
            || value.len() > TEXT_MAX
            || value.contains('\0')
        {
            return Err(DENIED.into());
        }
        self.check()?;
        let Pin::Directory(dir) = &self.pin else {
            return Err(DENIED.into());
        };
        let stage = format!(".onagents-write-{receipt}");
        let recovery = format!("onagents-previous-{receipt}.bak");
        let sync_changes = || {
            sync(dir).map_err(|_| {
                MutationError::Interrupted("目录写入未能确认。请核对目标和保留的副本。")
            })
        };
        let restore = || {
            rename(dir, &recovery, &self.name).map_err(|_| {
                MutationError::Interrupted("原件已移至保留副本，恢复原名失败。请核对目标和副本。")
            })?;
            sync_changes()
        };
        let staged = if self.mode == ModeOfUse::Write {
            let mut out = File::from(
                openat(
                    dir,
                    stage.as_str(),
                    OFlags::CREATE
                        | OFlags::EXCL
                        | OFlags::WRONLY
                        | OFlags::NOFOLLOW
                        | OFlags::CLOEXEC,
                    Mode::from_bits_truncate(0o600),
                )
                .map_err(|_| CONFLICT)?,
            );
            out.write_all(value.as_bytes())
                .and_then(|()| out.sync_all())
                .map_err(|_| "无法完整写入临时文件。")?;
            Some(Version::from(&out)?)
        } else {
            None
        };
        let pinned = self.current()?;
        if let Some(previous) = &self.previous {
            rename(dir, &self.name, &recovery)?;
            let matches = inspect(dir, &recovery)
                .ok()
                .flatten()
                .is_some_and(|(_, v)| {
                    v.node == previous.node
                        && v.modified == previous.modified
                        && v.length == previous.length
                });
            if !matches {
                restore()?;
                return Err(CHANGED.into());
            }
        }
        if let Some(version) = staged {
            let live = inspect(dir, &stage)
                .ok()
                .flatten()
                .is_some_and(|(_, v)| v == version);
            if !live || rename(dir, &stage, &self.name).is_err() {
                if pinned.is_some() {
                    restore()?;
                }
                return Err(CONFLICT.into());
            }
        }
        sync_changes()
    }
}

#[cfg(test)]
mod tests;

#[cfg(test)]
mod interruption_tests {
    use super::*;
    #[test]
    fn lost_directory_sync_after_create_overwrite_or_remove_requires_review() {
        let tmp = tempfile::tempdir().unwrap();
        let root = tmp.path().canonicalize().unwrap();
        for (i, mode) in [ModeOfUse::Write, ModeOfUse::Write, ModeOfUse::Remove]
            .into_iter()
            .enumerate()
        {
            let name = format!("note{i}.txt");
            let path = root.join(&name);
            if i > 0 {
                std::fs::write(&path, "old").unwrap();
            }
            let id = format!("{i:032x}");
            let op = Selection::prepare(root.to_str().unwrap(), &name, mode).unwrap();
            let text = if mode == ModeOfUse::Write { "new" } else { "" };
            let result = op.apply_with(
                &id,
                text,
                |dir, from, to| {
                    renameat_with(dir, from, dir, to, RenameFlags::NOREPLACE)
                        .map_err(|e| e.to_string())
                },
                |_| Err(std::io::Error::other("test sync error")),
            );
            assert!(matches!(result, Err(MutationError::Interrupted(_))));
            if mode == ModeOfUse::Write {
                assert_eq!(std::fs::read_to_string(path).unwrap(), "new");
            } else {
                assert!(!path.exists());
            }
            if i > 0 {
                assert_eq!(
                    std::fs::read_to_string(root.join(format!("onagents-previous-{id}.bak")))
                        .unwrap(),
                    "old"
                );
            }
        }
    }

    #[test]
    fn rollback_only_counts_as_rejected_when_restored_and_synced() {
        for (fail_restore, fail_sync) in [(false, false), (false, true), (true, false)] {
            let tmp = tempfile::tempdir().unwrap();
            let root = tmp.path().canonicalize().unwrap();
            let target = root.join("note.txt");
            std::fs::write(&target, "old").unwrap();
            let op =
                Selection::prepare(root.to_str().unwrap(), "note.txt", ModeOfUse::Write).unwrap();
            let id = "a".repeat(32);
            let result = op.apply_with(
                &id,
                "new",
                |dir, from, to| {
                    if from.starts_with(".onagents-write-")
                        || fail_restore && from.starts_with("onagents-previous-")
                    {
                        return Err("test rename error".into());
                    }
                    renameat_with(dir, from, dir, to, RenameFlags::NOREPLACE)
                        .map_err(|e| e.to_string())
                },
                |dir| {
                    if fail_sync {
                        Err(std::io::Error::other("test sync error"))
                    } else {
                        dir.sync_all()
                    }
                },
            );
            if fail_sync || fail_restore {
                assert!(matches!(result, Err(MutationError::Interrupted(_))));
            } else {
                assert!(matches!(result, Err(MutationError::Rejected(_))));
            }
            if fail_restore {
                assert!(!target.exists());
                assert_eq!(
                    std::fs::read_to_string(root.join(format!("onagents-previous-{id}.bak")))
                        .unwrap(),
                    "old"
                );
            } else {
                assert_eq!(std::fs::read_to_string(target).unwrap(), "old");
            }
        }
    }
}
