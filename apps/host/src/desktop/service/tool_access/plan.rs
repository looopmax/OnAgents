use super::scoped::{ModeOfUse, MutationError, Selection, IMAGE_MAX, TEXT_MAX};
use super::{
    command, now, web, AccessKind, AccessPhase, AccessReceipt, Scope, ToolAccessCommand, INVALID,
};
use image::{ImageFormat, ImageReader, Limits};
use std::{io::Cursor, os::unix::fs::MetadataExt, path::Path};
use AccessKind::*;

pub(super) struct Output {
    pub(super) media_type: &'static str,
    pub(super) bytes: Vec<u8>,
    pub(super) thumbnail: Option<Vec<u8>>,
}

impl Output {
    pub(super) fn text(bytes: Vec<u8>) -> Result<Self, String> {
        if bytes.len() > TEXT_MAX || bytes.contains(&0) || std::str::from_utf8(&bytes).is_err() {
            return Err("仅展示 32 KiB 以内的 UTF-8 文本。".into());
        }
        Ok(Self {
            media_type: "text/plain",
            bytes,
            thumbnail: None,
        })
    }

    // Send only decoded, bounded, single-frame pixels to the renderer. Never
    // forward embedded metadata, extra animation frames or trailing payloads.
    fn image(bytes: Vec<u8>) -> Result<Self, String> {
        let error = "图片无效或过大。请选择 2048 × 2048 以内的 PNG 或 JPEG。";
        let mut input = ImageReader::new(Cursor::new(bytes))
            .with_guessed_format()
            .map_err(|_| error)?;
        let (format, media_type) = match input.format() {
            Some(ImageFormat::Png) => (ImageFormat::Png, "image/png"),
            Some(ImageFormat::Jpeg) => (ImageFormat::Jpeg, "image/jpeg"),
            _ => return Err(error.into()),
        };
        let mut limits = Limits::default();
        limits.max_image_width = Some(2048);
        limits.max_image_height = Some(2048);
        limits.max_alloc = Some(32 * 1024 * 1024);
        input.limits(limits);
        let pixels = input.decode().map_err(|_| error)?;
        let mut clean = Cursor::new(Vec::new());
        pixels.write_to(&mut clean, format).map_err(|_| error)?;
        if clean.get_ref().len() > IMAGE_MAX {
            return Err("图片预览大于 512 KiB，请缩小后再试。".into());
        }
        let thumbnail = if clean.get_ref().len() > 64 * 1024 {
            // Generate the derivative here on the bounded image worker, not
            // while the single writer is serving a peer.
            let small = pixels.thumbnail(112, 112).into_rgba8();
            let mut png = Cursor::new(Vec::new());
            small
                .write_to(&mut png, ImageFormat::Png)
                .map_err(|_| error)?;
            Some(png.into_inner())
        } else {
            None
        };
        Ok(Self {
            media_type,
            thumbnail,
            bytes: clean.into_inner(),
        })
    }
}

pub(super) enum Plan {
    Fetch(reqwest::Url),
    File(AccessKind, Selection, String),
}

fn location<'a>(scope: &'a Scope, dir: &'a str) -> Result<&'a str, String> {
    if dir.is_empty() || dir == scope.workspace {
        return Ok(&scope.workspace);
    }
    let selected = Path::new(dir);
    let denied = "不能选择服务的内部目录、隐藏目录或其他成员的资料。";
    let root = scope.root.metadata().map_err(|_| denied)?;
    if !selected.is_absolute()
        || dir.len() > 4096
        || dir.split('/').any(|part| part.starts_with('.'))
    {
        return Err(denied.into());
    }
    // Check inode identity too. On case-insensitive volumes two spellings
    // can resolve to the same host data directory.
    for parent in selected.ancestors() {
        if let Ok(m) = parent.metadata() {
            if (root.dev(), root.ino()) == (m.dev(), m.ino()) {
                return Err(denied.into());
            }
        }
    }
    Ok(dir)
}

pub(super) fn same_file_target(dir: &str, name: &str, prior_dir: &str, prior_name: &str) -> bool {
    if dir != prior_dir {
        let (Ok(a), Ok(b)) = (std::fs::metadata(dir), std::fs::metadata(prior_dir)) else {
            return false;
        };
        if (a.dev(), a.ino()) != (b.dev(), b.ino()) {
            return false;
        }
    }
    if name == prior_name {
        return true;
    }
    #[cfg(target_os = "macos")]
    {
        use core_foundation::{
            base::{CFComparisonResult, TCFType},
            string::*,
        };
        let Ok(path) = std::ffi::CString::new(dir) else {
            return false;
        };
        // SAFETY: path is terminated and both owned CFStrings outlive the comparison.
        // Use the selected volume's actual case policy, including for a now-absent target.
        let sensitive = unsafe { libc::pathconf(path.as_ptr(), libc::_PC_CASE_SENSITIVE) };
        let flags = if sensitive == 1 {
            kCFCompareNonliteral
        } else {
            kCFCompareNonliteral | kCFCompareCaseInsensitive
        };
        let (a, b) = (CFString::new(name), CFString::new(prior_name));
        unsafe {
            CFStringCompare(a.as_concrete_TypeRef(), b.as_concrete_TypeRef(), flags)
                == CFComparisonResult::EqualTo
        }
    }
    #[cfg(not(target_os = "macos"))]
    false
}

impl Plan {
    pub(super) fn prepare(
        scope: &Scope,
        cmd: &ToolAccessCommand,
        directory: &str,
        id: &str,
        check_mutation: impl FnOnce(&str, &str) -> Result<(), String>,
    ) -> Result<(AccessReceipt, Self), String> {
        let kind = cmd.kind();
        if kind == AccessUnspecified
            || !matches!(cmd.seconds, 0 | 300)
            || (kind != AccessRead && cmd.seconds != 0)
            || (kind != AccessWrite && !cmd.text.is_empty())
            || cmd.text.len() > TEXT_MAX
            || cmd.text.contains('\0')
        {
            return Err(INVALID.into());
        }
        let created = now();
        let mut receipt = AccessReceipt {
            id: id.into(),
            kind: kind.into(),
            phase: AccessPhase::AccessPending.into(),
            created,
            expires: created + 60,
            actor: scope.actor.clone(),
            target: cmd.target.clone(),
            revision: cmd.revision,
            seconds: cmd.seconds,
            timeout_seconds: 5,
            recipient: "仅本机预览，不发送给模型或其他设备".into(),
            ..Default::default()
        };
        if kind == AccessWeb {
            if !directory.is_empty() {
                return Err(INVALID.into());
            }
            let url = web::validate(&cmd.target)?;
            receipt.recipient = format!(
                "{} · 仅 GET，不携带登录信息",
                url.host_str().ok_or(INVALID)?
            );
            receipt.target = url.as_str().to_owned();
            receipt.location = "公开 HTTPS 页面".into();
            receipt.command = "GET".into();
            receipt.timeout_seconds = 8;
            receipt.impact = "目标站点会收到地址和来源 IP。仅取文字，不跳转、不运行脚本。".into();
            return Ok((receipt, Self::Fetch(url)));
        }
        let mode = match kind {
            AccessWrite => ModeOfUse::Write,
            AccessRemove => ModeOfUse::Remove,
            _ => ModeOfUse::Read,
        };
        let dir = location(scope, directory)?;
        if mode != ModeOfUse::Read {
            check_mutation(dir, &cmd.target)?;
        }
        let selection = if cmd.file_bookmark.is_empty() {
            Selection::prepare(dir, &cmd.target, mode)?
        } else {
            Selection::prepare_single_file(dir, &cmd.target, mode)?
        };
        let previous = selection.bytes();
        let size = previous.unwrap_or_default();
        receipt.location = dir.into();
        receipt.bytes = size as u32;
        if mode != ModeOfUse::Read {
            receipt.recipient = "仅写入所选本机目录".into();
            if previous.is_some() {
                receipt.recovery = format!("onagents-previous-{id}.bak");
            }
        }
        receipt.impact = match kind {
            AccessWrite => {
                receipt.bytes = cmd.text.len() as u32;
                match previous {
                    Some(old) => format!(
                        "覆盖原文件（{old} 字节），写入 {} 字节。原件保留在同目录。",
                        cmd.text.len()
                    ),
                    None => format!("在所选目录新建 {} 字节的文本文件。", cmd.text.len()),
                }
            }
            AccessRemove => format!("移除 {size} 字节的文件。在同目录保留可恢复的原件。"),
            AccessCount | AccessSort if !selection.image() => {
                let (title, impact) = command::describe(kind)?;
                receipt.command = title.into();
                impact.into()
            }
            AccessRead => "只读预览原件。不执行文件中的代码。".into(),
            _ => return Err(INVALID.into()),
        };
        Ok((receipt, Self::File(kind, selection, cmd.text.clone())))
    }

    pub(super) fn mutation(&self) -> bool {
        matches!(self, Self::File(AccessWrite | AccessRemove, ..))
    }

    pub(super) fn apply(&self, id: &str) -> Result<(), MutationError> {
        let Self::File(_, selection, text) = self else {
            return Err(INVALID.into());
        };
        selection.apply(id, text)
    }

    pub(super) async fn execute(self) -> Result<Output, String> {
        match self {
            Self::Fetch(url) => web::fetch(url).await,
            Self::File(kind, selection, _) => {
                let bytes = selection.read()?;
                let output = if kind != AccessRead {
                    command::run(kind, bytes).await?
                } else if selection.image() {
                    tokio::task::spawn_blocking(move || Output::image(bytes))
                        .await
                        .map_err(|_| "处理图片失败。")??
                } else {
                    Output::text(bytes)?
                };
                selection.check()?;
                Ok(output)
            }
        }
    }
}
