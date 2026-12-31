//! The only outbound requests in the local Host are an explicit model
//! download. Neither the URL nor any header is derived from a task.
use super::engine;
use onagents_core::wire::{InstallStage, Model};
use reqwest::header::{CONTENT_RANGE, RANGE};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::Read,
    os::unix::fs::OpenOptionsExt,
    path::Path,
    time::Duration,
};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

pub const SIZE: u32 = 1_107_409_472;
pub const SHA256: &str = "b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897";
pub const ACTIVE: &str = "Qwen3-1.7B-Q4_K_M.gguf";
pub const PART: &str = "download.partial";
pub const IMPORT: &str = "import.partial";
const INVALID: &str = "模型大小、格式或 SHA-256 不匹配。请选择支持的 Qwen3-1.7B-Q4_K_M.gguf。";
const IO: &str = "无法写入模型，请检查磁盘空间和目录权限。";
const NETWORK: &str = "下载中断。请检查网络后继续下载，或导入本地 GGUF。";
const MIB: u64 = 1024 * 1024;
const MEMORY: u32 = 3584;

pub fn verified_file(path: &Path) -> Result<File, String> {
    let mut file = open_regular(path)?;
    let mut magic = [0u8; 4];
    file.read_exact(&mut magic).map_err(|_| INVALID)?;
    if &magic != b"GGUF" {
        return Err(INVALID.into());
    }
    let mut hash = Sha256::new();
    hash.update(magic);
    std::io::copy(&mut file.by_ref().take(SIZE as u64), &mut hash).map_err(|_| INVALID)?;
    if format!("{:x}", hash.finalize()) != SHA256 {
        return Err(INVALID.into());
    }
    Ok(file)
}

fn open_regular(path: &Path) -> Result<File, String> {
    open_with_flags(path, libc::O_NOFOLLOW)
}

pub(super) fn open_import(path: &Path, granted: bool) -> Result<File, String> {
    if !path.is_absolute() || path.extension().is_none_or(|s| s != "gguf") {
        return Err("请选择本地 .gguf 文件。".into());
    }
    if granted {
        #[cfg(target_os = "macos")]
        return open_with_flags(path, libc::O_NOFOLLOW_ANY);
        #[cfg(not(target_os = "macos"))]
        return Err("请重新选择模型文件。".into());
    }
    open_regular(path)
}

fn open_with_flags(path: &Path, flags: i32) -> Result<File, String> {
    let file = File::options()
        .read(true)
        .custom_flags(flags | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| "无法打开模型，请重新选择普通文件。")?;
    let meta = file.metadata().map_err(|_| INVALID)?;
    if !meta.is_file() || meta.len() != SIZE as u64 {
        return Err(INVALID.into());
    }
    Ok(file)
}

pub fn partial_size(dir: &Path) -> u32 {
    dir.join(PART)
        .symlink_metadata()
        .ok()
        .filter(|m| m.is_file() && m.len() <= SIZE as u64)
        .map_or(0, |m| m.len() as u32)
}

// Rust itself is built for the generic target. The bundled x86_64 ggml CPU
// backend has these additional requirements, checked before any download.
#[cfg(target_arch = "x86_64")]
fn compatible() -> bool {
    std::is_x86_feature_detected!("avx2")
        && std::is_x86_feature_detected!("fma")
        && std::is_x86_feature_detected!("f16c")
        && std::is_x86_feature_detected!("sse4.2")
}
#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
fn compatible() -> bool {
    true
}

#[cfg(not(any(
    target_arch = "x86_64",
    all(target_os = "macos", target_arch = "aarch64")
)))]
fn compatible() -> bool {
    false
}

pub fn status(dir: &Path) -> Model {
    let _ = fs::remove_file(dir.join(IMPORT));
    inspect(dir)
}

// An ACP process may co-exist with the Host that owns an in-flight import.
pub(super) fn inspect(dir: &Path) -> Model {
    let mut info = Model {
        name: "Qwen3-1.7B · Q4_K_M".into(),
        sha256: SHA256.into(),
        size: SIZE,
        file_name: ACTIVE.to_owned(),
        engine: cfg!(feature = "inference") && compatible(),
        received: partial_size(dir),
        required_memory_mib: MEMORY,
        ..Default::default()
    };
    if !compatible() {
        info.error = "此体验包需要支持 AVX2、F16C、FMA 和 SSE4.2 的 x86-64 处理器。".into();
    } else if !info.engine {
        info.error = "此开发构建没有包含推理组件。".into();
    } else if dir.join(ACTIVE).exists() {
        match verified_file(&dir.join(ACTIVE)) {
            Ok(_) => {
                info.set_stage(InstallStage::Ready);
                info.received = SIZE;
            }
            Err(e) => info.error = e,
        }
    }
    resources(dir, &mut info);
    info
}

#[cfg(target_os = "linux")]
fn linux_kib(file: &str, name: &str) -> Option<u64> {
    fs::read_to_string(file).ok()?.lines().find_map(|s| {
        let mut fields = s.split_ascii_whitespace();
        if fields.next()? == name {
            fields.next()?.parse().ok()
        } else {
            None
        }
    })
}
#[cfg(target_os = "macos")]
#[allow(deprecated)]
fn available_macos_memory() -> u64 {
    // mach_host_self returns a send right. Retain one for the Host lifetime.
    static HOST: std::sync::OnceLock<libc::mach_port_t> = std::sync::OnceLock::new();
    unsafe {
        let host = *HOST.get_or_init(|| libc::mach_host_self());
        let mut stats = std::mem::MaybeUninit::<libc::vm_statistics64>::zeroed();
        let mut count = libc::HOST_VM_INFO64_COUNT;
        let page = libc::sysconf(libc::_SC_PAGESIZE);
        if page <= 0
            || libc::host_statistics64(
                host,
                libc::HOST_VM_INFO64,
                stats.as_mut_ptr().cast(),
                &mut count,
            ) != libc::KERN_SUCCESS
            // Older kernels return an earlier revision. The original reply
            // already includes both counters. Never read a truncated reply.
            || (count as usize) * std::mem::size_of::<libc::integer_t>()
                < std::mem::offset_of!(libc::vm_statistics64, decompressions)
        {
            return 0;
        }
        let stats = stats.assume_init();
        (u64::from(stats.free_count) + u64::from(stats.inactive_count)) * page as u64
    }
}
pub fn resources(dir: &Path, info: &mut Model) {
    info.disk_mib = (fs2::available_space(dir).unwrap_or(0) / MIB).min(u32::MAX.into()) as u32;
    #[cfg(target_os = "linux")]
    let mut available = linux_kib("/proc/meminfo", "MemAvailable:").unwrap_or(0) * 1024;
    #[cfg(target_os = "macos")]
    let available = available_macos_memory();
    #[cfg(target_os = "linux")]
    let cgroup = |name: &str| -> Option<u64> {
        fs::read_to_string(format!("/sys/fs/cgroup/memory.{name}"))
            .ok()?
            .trim()
            .parse()
            .ok()
    };
    #[cfg(target_os = "linux")]
    if let (Some(limit), Some(current)) = (cgroup("max"), cgroup("current")) {
        let inactive = linux_kib("/sys/fs/cgroup/memory.stat", "inactive_file").unwrap_or(0);
        available = available.min(limit.saturating_sub(current.saturating_sub(inactive)));
    }
    info.memory_mib = (available / MIB).min(u32::MAX.into()) as u32;
}

pub fn preflight(info: &Model, bytes: u32) -> Result<(), String> {
    if !info.engine {
        return Err(if info.error.is_empty() {
            "此构建未包含本地推理组件。请安装完整桌面包。".into()
        } else {
            info.error.clone()
        });
    }
    let need = (bytes as u64).div_ceil(MIB) as u32 + 16;
    if info.disk_mib < need {
        return Err(format!(
            "磁盘空间不足，请至少再释放 {} MiB。",
            need - info.disk_mib
        ));
    }
    if info.memory_mib < MEMORY {
        return Err(format!(
            "可用内存不足，请至少再释放 {} MiB 后重试。",
            MEMORY - info.memory_mib
        ));
    }
    Ok(())
}

#[derive(Deserialize)]
struct Ticket {
    token: String,
}

fn range_matches(header: Option<&str>, start: u32) -> bool {
    header == Some(&format!("bytes {start}-{}/{}", SIZE - 1, SIZE))
}

async fn download(start: u32) -> Result<(reqwest::Response, u32), String> {
    let client = reqwest::Client::builder()
        .https_only(true)
        .connect_timeout(Duration::from_secs(20))
        .read_timeout(Duration::from_secs(60))
        .build()
        .map_err(|_| NETWORK)?;
    let ticket = client.get("https://auth.docker.io/token?service=registry.docker.io&scope=repository:ai/qwen3:pull")
        .send().await.and_then(reqwest::Response::error_for_status).map_err(|_| NETWORK)?
        .json::<Ticket>().await.map_err(|_| NETWORK)?;
    let mut request = client
        .get(format!(
            "https://registry-1.docker.io/v2/ai/qwen3/blobs/sha256:{SHA256}"
        ))
        .bearer_auth(ticket.token);
    if start > 0 {
        request = request.header(RANGE, format!("bytes={start}-"));
    }
    let response = request.send().await.map_err(|_| NETWORK)?;
    let offset = match response.status().as_u16() {
        200 => 0, // Origin ignored Range. Never append a full body to a partial.
        206 if range_matches(
            response
                .headers()
                .get(CONTENT_RANGE)
                .and_then(|s| s.to_str().ok()),
            start,
        ) =>
        {
            start
        }
        429 => return Err("模型源请求过多，请稍后继续下载或离线导入。".into()),
        _ => return Err(NETWORK.into()),
    };
    if response
        .content_length()
        .is_some_and(|v| v != u64::from(SIZE - offset))
    {
        return Err(NETWORK.into());
    }
    Ok((response, offset))
}

async fn staging(path: &Path, start: u32) -> Result<tokio::fs::File, String> {
    let file = tokio::fs::OpenOptions::new()
        .create(true)
        .write(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .append(start > 0)
        .truncate(start == 0)
        .open(path)
        .await
        .map_err(|_| IO)?;
    let meta = file.metadata().await.map_err(|_| IO)?;
    if !meta.is_file() || meta.len() != u64::from(start) {
        return Err(IO.into());
    }
    Ok(file)
}

pub async fn install(
    dir: &Path,
    source: Option<File>,
    progress: impl Fn(InstallStage, u32),
) -> Result<(), String> {
    let path = dir.join(if source.is_some() { IMPORT } else { PART });
    if let Some(input) = source {
        let mut input = tokio::fs::File::from_std(input);
        let mut out = staging(&path, 0).await?;
        let mut bytes = vec![0u8; 256 * 1024];
        let mut received = 0;
        while received < SIZE {
            let read = input.read(&mut bytes).await.map_err(|_| INVALID)?;
            if read == 0 || read > (SIZE - received) as usize {
                return Err(INVALID.into());
            }
            out.write_all(&bytes[..read]).await.map_err(|_| IO)?;
            received += read as u32;
            progress(InstallStage::Copying, received);
        }
        out.flush().await.map_err(|_| IO)?;
        out.sync_all().await.map_err(|_| IO)?;
    } else if partial_size(dir) < SIZE {
        let (mut response, mut received) = download(partial_size(dir)).await?;
        let mut out = staging(&path, received).await?;
        while let Some(chunk) = response.chunk().await.map_err(|_| NETWORK)? {
            if chunk.len() > (SIZE - received) as usize {
                return Err(INVALID.into());
            }
            out.write_all(&chunk).await.map_err(|_| IO)?;
            received += chunk.len() as u32;
            progress(InstallStage::Downloading, received);
        }
        out.flush().await.map_err(|_| IO)?;
        out.sync_all().await.map_err(|_| IO)?;
        if received != SIZE {
            return Err(NETWORK.into());
        }
    }
    progress(InstallStage::Verifying, SIZE);
    let check = path.clone();
    if tokio::task::spawn_blocking(move || verified_file(&check))
        .await
        .map_err(|_| INVALID)?
        .is_err()
    {
        let _ = tokio::fs::remove_file(&path).await;
        return Err(INVALID.into());
    }
    progress(InstallStage::Testing, SIZE);
    tokio::time::timeout(Duration::from_secs(120), engine::test_model(&path))
        .await
        .map_err(|_| "本地问答检查超时，请释放资源后重试。")??;
    // Activation happens after success in the scheduler so cancellation always
    // wins if it is committed before the install completion is processed.
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(target_os = "macos")]
    #[test]
    fn macos_vm_reply_contains_usable_page_counts() {
        assert!(available_macos_memory() > 0);
    }
    #[test]
    fn insufficient_space_and_memory_are_distinct() {
        let mut info = Model {
            engine: true,
            disk_mib: 20,
            memory_mib: MEMORY,
            ..Default::default()
        };
        assert!(preflight(&info, SIZE).unwrap_err().contains("磁盘"));
        assert!(preflight(&info, 0).is_ok());
        info.memory_mib -= 1;
        assert!(preflight(&info, 0).unwrap_err().contains("内存"));
        info.engine = false;
        assert!(preflight(&info, 0).unwrap_err().contains("推理组件"));
    }

    #[test]
    fn resume_requires_matching_content_range() {
        let range = format!("bytes 42-{}/{}", SIZE - 1, SIZE);
        assert!(range_matches(Some(&range), 42));
        assert!(!range_matches(Some(&range), 40));
        assert!(!range_matches(None, 0));
        assert!(!range_matches(Some("bytes 42-100/1000"), 42));
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn granted_model_rejects_links_in_every_component() {
        use std::os::unix::fs::symlink;
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().canonicalize().unwrap();
        let model = root.join("model.gguf");
        File::create(&model).unwrap().set_len(SIZE.into()).unwrap();
        assert!(open_import(&model, true).is_ok());
        symlink(&root, root.join("indirect")).unwrap();
        symlink(&model, root.join("leaf.gguf")).unwrap();
        for rel in ["indirect/model.gguf", "leaf.gguf"] {
            assert!(open_import(&root.join(rel), true).is_err());
        }
        assert!(open_import(Path::new("relative.gguf"), true).is_err());
        assert!(open_import(&root.join("not.txt"), true).is_err());
    }

    #[tokio::test]
    async fn malformed_import_cannot_replace_active_model() {
        let dir = tempfile::tempdir().unwrap();
        let old = dir.path().join(ACTIVE);
        fs::write(&old, b"original").unwrap();
        let input = dir.path().join("other.gguf");
        fs::write(&input, b"GGUF").unwrap();
        assert!(open_import(&input, false).is_err());
        assert!(
            install(dir.path(), Some(File::open(input).unwrap()), |_, _| {})
                .await
                .is_err()
        );
        assert_eq!(fs::read(old).unwrap(), b"original");
    }
}
