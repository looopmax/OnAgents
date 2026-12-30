//! Safe, metadata-bound access to a small set of user-approved text files.
//!
//! `inspect` never reads file contents. `read_approved` reopens each file
//! without following symlinks and verifies the metadata captured by `inspect`
//! before and after reading.

use super::{Binding, FileAccess, Source, MAX_FILES, MAX_TOTAL_BYTES};
use rustix::fs::{openat, Mode, OFlags, CWD};
use std::collections::HashSet;
use std::fs::File;
use std::io::Read;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::MetadataExt;
use std::path::Path;

const MAX_PATH_BYTES: usize = 4096;
const MAX_COMPONENT_BYTES: usize = 255;

pub struct LinuxFiles;
impl FileAccess for LinuxFiles {
    fn inspect(&self, paths: &[String]) -> Result<Vec<Source>, String> {
        inspect(paths)
    }
    fn read_approved(&self, sources: &[Source]) -> Result<Vec<String>, String> {
        read_approved(sources)
    }
}

/// Validate a list of absolute `.md` / `.txt` paths and capture metadata only.
pub fn inspect(paths: &[String]) -> Result<Vec<Source>, String> {
    validate_count(paths.len())?;
    let mut seen = HashSet::new();
    let mut total = 0;
    paths
        .iter()
        .map(|path| {
            validate_path(path)?;
            let snap = snapshot(path, &pin(path)?)?;
            let Binding::Unix { dev, ino, .. } = snap.binding else {
                return Err("文件标识无效。".into());
            };
            if !seen.insert((dev, ino)) {
                return Err("文件列表中存在重复文件".into());
            }
            total += snap.size;
            if total > MAX_TOTAL_BYTES {
                return Err("文件总大小不能超过 12 KiB".into());
            }
            Ok(snap)
        })
        .collect()
}

/// Revalidate the entire list before opening any contents, then pin each
/// approved inode again while reading it. Never follow a path from the model.
pub fn read_approved(sources: &[Source]) -> Result<Vec<String>, String> {
    const CHANGED: &str = "资料已经变化，请重新检查并批准。";
    let paths: Vec<_> = sources.iter().map(|s| s.path.clone()).collect();
    if inspect(&paths)? != sources {
        return Err(CHANGED.into());
    }
    sources
        .iter()
        .map(|source| {
            let fd = pin(&source.path)?;
            if &snapshot(&source.path, &fd)? != source {
                return Err(CHANGED.into());
            }
            let mut bytes = Vec::with_capacity(source.size as usize);
            (&fd)
                .take(source.size + 1)
                .read_to_end(&mut bytes)
                .map_err(|_| "无法读取已授权的资料。")?;
            if bytes.len() as u64 != source.size || &snapshot(&source.path, &fd)? != source {
                return Err(CHANGED.into());
            }
            let text = String::from_utf8(bytes).map_err(|_| "资料必须是 UTF-8 文本。")?;
            if text.trim().is_empty() || text.contains('\0') {
                return Err("资料为空或包含空字符。".into());
            }
            Ok(text)
        })
        .collect()
}

fn validate_count(n: usize) -> Result<(), String> {
    if (1..=MAX_FILES).contains(&n) {
        Ok(())
    } else {
        Err("文件数量必须为 1 至 3 个".to_owned())
    }
}

fn validate_path(path: &str) -> Result<(), String> {
    if path.is_empty() || path.chars().any(char::is_control) {
        return Err("文件路径不能为空或包含无效字符".to_owned());
    }
    if path.len() > MAX_PATH_BYTES {
        return Err("文件路径过长".to_owned());
    }
    if !path.starts_with('/') {
        return Err("只允许绝对路径".to_owned());
    }
    let p = Path::new(path);
    let name = p.file_name().ok_or_else(|| "文件路径无效".to_owned())?;
    let name_bytes = name.as_bytes();
    if name_bytes.len() > MAX_COMPONENT_BYTES {
        return Err("文件路径过长".to_owned());
    }
    if !(name_bytes.ends_with(b".md") || name_bytes.ends_with(b".txt")) {
        return Err("只允许 .md 或 .txt 文件".to_owned());
    }
    // Reject dot components, empty components, and non-canonical spellings.
    let parts: Vec<&str> = path.split('/').collect();
    if parts.first() != Some(&"")
        || parts.iter().skip(1).any(|part| {
            part.is_empty() || *part == "." || *part == ".." || part.len() > MAX_COMPONENT_BYTES
        })
    {
        return Err("文件路径包含非法路径段".to_owned());
    }
    Ok(())
}

/// App Sandbox may allow a file but deny opening one of its parent
/// directories. Have Darwin reject symlinks anywhere in the absolute path
/// in the same open call. Keep the returned descriptor through inspection.
#[cfg(target_os = "macos")]
fn pin(path: &str) -> Result<File, String> {
    let flags = OFlags::RDONLY | OFlags::NONBLOCK | OFlags::CLOEXEC | OFlags::NOFOLLOW_ANY;
    openat(CWD, path, flags, Mode::empty())
        .map(File::from)
        .map_err(|_| "不能打开所选路径。请检查权限或符号链接。".to_owned())
}

/// Pin every component on systems without Darwin's O_NOFOLLOW_ANY.
#[cfg(not(target_os = "macos"))]
fn pin(path: &str) -> Result<File, String> {
    let flags = OFlags::RDONLY | OFlags::NONBLOCK | OFlags::CLOEXEC | OFlags::NOFOLLOW;
    let mut dir = openat(CWD, "/", flags | OFlags::DIRECTORY, Mode::empty())
        .map_err(|_| "无法打开根目录。")?;
    let mut parts = path.split('/').skip(1).peekable();
    while let Some(component) = parts.next() {
        let flags = if parts.peek().is_some() {
            flags | OFlags::DIRECTORY
        } else {
            flags
        };
        dir = openat(&dir, component, flags, Mode::empty())
            .map_err(|_| "不能打开所选路径。请检查权限或符号链接。")?;
    }
    Ok(dir.into())
}

fn snapshot(path: &str, handle: &File) -> Result<Source, String> {
    let meta = handle.metadata().map_err(|_| "无法检查文件信息。")?;
    if !meta.is_file() {
        return Err("只允许普通文件，请勿选择链接。".into());
    }
    if !(1..=MAX_TOTAL_BYTES).contains(&meta.len()) {
        return Err("文件不能为空或超过 12 KiB。".into());
    }
    Ok(Source {
        path: path.to_owned(),
        size: meta.len(),
        binding: Binding::Unix {
            dev: meta.dev(),
            ino: meta.ino(),
            mtime_sec: meta.mtime(),
            mtime_nsec: meta.mtime_nsec(),
            ctime_sec: meta.ctime(),
            ctime_nsec: meta.ctime_nsec(),
        },
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn reads_approved_utf8_in_order_and_rejects_changed_files() {
        let dir_holder = tempfile::tempdir().unwrap();
        let dir = fs::canonicalize(dir_holder.path()).unwrap();
        let a = dir.join("a.md");
        let b = dir.join("b.txt");
        fs::write(&a, "你好").unwrap();
        fs::write(&b, "second").unwrap();
        let approved = inspect(&[
            a.to_string_lossy().into_owned(),
            b.to_string_lossy().into_owned(),
        ])
        .unwrap();
        assert_eq!(read_approved(&approved).unwrap(), vec!["你好", "second"]);
        fs::write(&a, "改了").unwrap();
        assert!(read_approved(&approved).is_err());
    }

    #[test]
    fn rejects_symlinks_duplicates_and_invalid_utf8() {
        let dir_holder = tempfile::tempdir().unwrap();
        let dir = fs::canonicalize(dir_holder.path()).unwrap();
        let target = dir.join("target.txt");
        let link = dir.join("link.txt");
        fs::write(&target, [0xff, 0xfe]).unwrap();
        std::os::unix::fs::symlink(&target, &link).unwrap();
        assert!(inspect(&[link.to_string_lossy().into_owned()]).is_err());
        assert!(inspect(&[
            target.to_string_lossy().into_owned(),
            target.to_string_lossy().into_owned()
        ])
        .is_err());
        let source = inspect(&[target.to_string_lossy().into_owned()]).unwrap();
        assert!(read_approved(&source).unwrap_err().contains("UTF-8"));
    }

    #[test]
    fn rejects_path_traversal_and_non_absolute_paths() {
        assert!(inspect(&["relative.txt".into()]).is_err());
        assert!(inspect(&["/tmp/../x.txt".into()]).is_err());
        assert!(inspect(&["/tmp/x\0.txt".into()]).is_err());
    }

    #[test]
    fn rejects_empty_binary_oversize_and_parent_links() {
        let dir_holder = tempfile::tempdir().unwrap();
        let dir = fs::canonicalize(dir_holder.path()).unwrap();
        let a = dir.join("a.md");
        let paths = [a.to_string_lossy().into_owned()];
        fs::write(&a, []).unwrap();
        assert!(inspect(&paths).is_err());
        fs::write(&a, b"bin\0ary").unwrap();
        assert!(read_approved(&inspect(&paths).unwrap()).is_err());
        fs::write(&a, vec![b' '; MAX_TOTAL_BYTES as usize + 1]).unwrap();
        assert!(inspect(&paths).is_err());
        fs::write(&a, b"hello").unwrap();
        let b = dir.join("b.md");
        fs::hard_link(&a, &b).unwrap();
        assert!(inspect(&[paths[0].clone(), b.to_string_lossy().into_owned()]).is_err());
        let link = dir.join("sub");
        std::os::unix::fs::symlink(dir.as_path(), &link).unwrap();
        assert!(inspect(&[link.join("a.md").to_string_lossy().into_owned()]).is_err());
    }
}
