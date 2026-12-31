//! File capabilities presented by a trusted adapter. Inspecting candidates
//! must never read content; reading requires a committed grant for these bindings.
#![forbid(unsafe_code)]
use serde::{Deserialize, Serialize};

pub mod registry;

#[cfg(all(feature = "linux-files", any(target_os = "linux", target_os = "macos")))]
pub mod linux;

#[cfg(all(feature = "linux-files", any(target_os = "linux", target_os = "macos")))]
pub mod scoped;

pub const MAX_FILES: usize = 3;
pub const MAX_TOTAL_BYTES: u64 = 12 * 1024;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub struct Source {
    pub path: String,
    pub size: u64,
    // Keep the flat v1/v2/v3 JSON shape used by existing Linux installations.
    #[serde(flatten)]
    binding: Binding,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(untagged)]
enum Binding {
    Unix {
        dev: u64,
        ino: u64,
        mtime_sec: i64,
        mtime_nsec: i64,
        ctime_sec: i64,
        ctime_nsec: i64,
    },
    Opaque {
        provider: String,
        identity: String,
    },
}

impl Source {
    /// A native document provider can pin the exact approved revision. Unix
    /// sources have no opaque provider ID and cannot be used as one.
    pub fn document_binding(&self) -> Option<(&str, &str)> {
        match &self.binding {
            Binding::Opaque { provider, identity } => Some((provider, identity)),
            Binding::Unix { .. } => None,
        }
    }

    /// An adapter may identify an immutable revision in a document provider.
    /// Never accept a binding from the model or from a client command.
    pub fn bound(
        path: String,
        size: u64,
        provider: String,
        identity: String,
    ) -> Result<Self, String> {
        if path.is_empty()
            || provider.is_empty()
            || identity.is_empty()
            || !(1..=MAX_TOTAL_BYTES).contains(&size)
        {
            return Err("资料标识或大小无效。".into());
        }
        Ok(Self {
            path,
            size,
            binding: Binding::Opaque { provider, identity },
        })
    }
}

pub trait FileAccess {
    /// Validate the selection and capture the exact identity and version.
    fn inspect(&self, paths: &[String]) -> Result<Vec<Source>, String>;
    /// Revalidate the complete set and pin each version while reading it.
    fn read_approved(&self, sources: &[Source]) -> Result<Vec<String>, String>;
}

/// Apply the same count and byte limits to every platform. Preserve order so
/// the items shown in the grant are exactly those returned by the adapter.
pub fn inspect_selection(files: &dyn FileAccess, paths: &[String]) -> Result<Vec<Source>, String> {
    if !(1..=MAX_FILES).contains(&paths.len()) {
        return Err("文件数量必须为 1 至 3 个".into());
    }
    let sources = files.inspect(paths)?;
    if sources.len() != paths.len()
        || sources.iter().zip(paths).enumerate().any(|(i, (s, p))| {
            p.is_empty()
                || p.contains('\0')
                || p.len() > 4096
                || s.path != *p
                || paths[..i].contains(p)
                || !(1..=MAX_TOTAL_BYTES).contains(&s.size)
        })
        || sources.iter().map(|s| s.size).sum::<u64>() > MAX_TOTAL_BYTES
    {
        return Err("资料列表或大小无效。".into());
    }
    Ok(sources)
}

/// Check returned content against the frozen grant. Pinning and identity
/// validation during the read are also required inside the native adapter.
pub fn read_granted(files: &dyn FileAccess, sources: &[Source]) -> Result<Vec<String>, String> {
    let documents = files.read_approved(sources)?;
    if documents.len() != sources.len()
        || documents.iter().zip(sources).any(|(text, source)| {
            text.len() as u64 != source.size || text.trim().is_empty() || text.contains('\0')
        })
    {
        return Err("资料内容与授权不符。".into());
    }
    Ok(documents)
}

/// Safe default for embedded clients without a native document provider.
pub struct NoFiles;
impl FileAccess for NoFiles {
    fn inspect(&self, _: &[String]) -> Result<Vec<Source>, String> {
        Err("此设备尚未接入文件访问。".into())
    }
    fn read_approved(&self, _: &[Source]) -> Result<Vec<String>, String> {
        Err("此设备尚未接入文件访问。".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn original_file_identity_round_trips_without_a_schema_upgrade() {
        let old = serde_json::json!({"path":"/tmp/a.md","size":123,"dev":1,"ino":12345,
            "mtime_sec":8,"mtime_nsec":12,"ctime_sec":42,"ctime_nsec":9});
        let source: Source = serde_json::from_value(old.clone()).unwrap();
        assert_eq!(serde_json::to_value(source).unwrap(), old);
    }

    #[test]
    fn bindings_are_versioned_and_no_files_denies_access() {
        let make =
            |id: &str| Source::bound("document".into(), 4, "provider".into(), id.into()).unwrap();
        assert_ne!(make("v1"), make("v2"));
        assert_eq!(make("v1").document_binding(), Some(("provider", "v1")));
        assert!(NoFiles.inspect(&["document".to_string()]).is_err());
        assert!(NoFiles.read_approved(&[make("v1")]).is_err());
    }
}
