//! Desktop-local file operations. The account service grants access to a
//! wrapped data key following explicit recovery-code proof; it gets no history.
use super::*;
use onagents_network::account::SupabaseClient;
use prost::Message;
use serde_json::{json, Value};
use std::{
    io::{Read, Write},
    os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    path::Path,
};
use zeroize::Zeroizing;
mod envelope;
use envelope::{checksum, Envelope, Keys};
const NO_ACCESS: &str = "设备或账号授权已变化，请重新核验。";
const BAD: &str = "请选择有效的 .onabackup 备份文件和恢复码。";

fn file_path(raw: &str) -> Result<&Path, String> {
    let path = Path::new(raw);
    if !path.is_absolute() || path.extension().and_then(|v| v.to_str()) != Some("onabackup") {
        return Err(BAD.into());
    }
    Ok(path)
}
fn read(path: &Path) -> Result<Envelope, String> {
    let f = fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| BAD)?;
    let m = f.metadata().map_err(|_| BAD)?;
    if !m.is_file() || m.len() > envelope::MAX as u64 {
        return Err(BAD.into());
    }
    let mut bytes = vec![];
    f.take(envelope::MAX as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| BAD)?;
    Envelope::parse(bytes)
}
fn staged(path: &Path, bytes: &[u8]) -> Result<tempfile::NamedTempFile, String> {
    let mut tmp = tempfile::NamedTempFile::new_in(path.parent().ok_or(BAD)?)
        .map_err(|_| "无法在目标目录创建备份。")?;
    tmp.write_all(bytes)
        .and_then(|_| tmp.as_file().sync_all())
        .map_err(|_| "无法写入完整备份文件。")?;
    Ok(tmp)
}
fn install(tmp: tempfile::NamedTempFile, path: &Path) -> Result<(), String> {
    tmp.persist_noclobber(path)
        .map_err(|_| "目标文件已存在或无法写入，请选择新文件名。")?;
    fs::File::open(path.parent().ok_or(BAD)?)
        .and_then(|d| d.sync_all())
        .map_err(|_| "备份目录尚未确认写入。".into())
}
fn internal(dir: &Path, owner: &str) -> Result<PathBuf, String> {
    let root = dir
        .join("restored-archives")
        .join(checksum(owner.as_bytes()));
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&root)
        .map_err(|_| "无法打开账户归档目录。")?;
    Ok(root)
}
fn archived(root: &Path, id: &str) -> Result<PathBuf, String> {
    envelope::unhex(id, 16)?;
    Ok(root.join(format!("{id}.onabackup")))
}
struct Grant<'a> {
    client: SupabaseClient,
    session: SessionFile,
    path: &'a Path,
    device: String,
}
impl Grant<'_> {
    async fn call(
        &mut self,
        kind: &str,
        e: &Envelope,
        keys: &Keys,
        wrap: &str,
        new_proof: &str,
        retire: bool,
    ) -> Result<Value, String> {
        self.client.backup_grant(&mut self.session,self.path,json!({"p_device":self.device,"p_archive":e.id,
            "p_action":kind,"p_checksum":checksum(&e.bytes),"p_proof":keys.proof.as_str(),"p_wrapped":wrap,
            "p_new_proof":new_proof,"p_retire":retire})).await
    }
    fn check(&self, owner: &str) -> Result<(), String> {
        let current = SessionFile::load(self.path).map_err(|_| NO_ACCESS)?;
        if current.user_id != owner
            || session_key(&current) != session_key(&self.session)
            || current.refresh_token != self.session.refresh_token
        {
            return Err(NO_ACCESS.into());
        }
        Ok(())
    }
}
impl Host {
    pub(super) async fn account_backup(&mut self, op: &ArchiveControl) -> Result<Reply, String> {
        if self.stopping() {
            return Err(NO_ACCESS.into());
        }
        let session = SessionFile::load(&self.account_path).map_err(|_| NO_ACCESS)?;
        if session.user_id != op.owner
            || self.account_user_key.as_ref() != Some(&session_key(&session))
        {
            return Err(NO_ACCESS.into());
        }
        let root = internal(&self.dir, &op.owner)?;
        let action = ArchiveAction::try_from(op.action).map_err(|_| BAD)?;
        let mut result = ArchiveResult::default();
        if action == ArchiveAction::ArchiveList {
            for item in fs::read_dir(root).map_err(|_| BAD)?.flatten() {
                let path = item.path();
                let Some(id) = path.file_stem().and_then(|v| v.to_str()) else {
                    continue;
                };
                if path.extension().and_then(|v| v.to_str()) == Some("onabackup")
                    && envelope::unhex(id, 16).is_ok()
                {
                    result.restored_ids.push(id.into());
                }
            }
            result.restored_ids.sort();
        } else {
            let dir = self.supabase.as_ref().ok_or(NO_ACCESS)?.directory();
            if !dir.ready || dir.local_device_id.is_empty() {
                return Err(NO_ACCESS.into());
            }
            let mut grant = Grant {
                client: SupabaseClient::new(&session.supabase_url, &session.anon_key)?,
                session,
                path: &self.account_path,
                device: dir.local_device_id,
            };
            if action == ArchiveAction::ArchiveCreate {
                let path = file_path(&op.path)?;
                if path.symlink_metadata().is_ok() {
                    return Err("请选择尚不存在的备份文件。".into());
                }
                let content = self
                    .chats
                    .as_ref()
                    .map_err(Clone::clone)?
                    .archive_contents(&op.owner)?;
                let (e, key) =
                    Envelope::create(&op.owner, &Zeroizing::new(content.encode_to_vec()))?;
                let keys = Keys::new(&op.recovery_code, &e.id)?;
                let tmp = staged(path, &e.bytes)?;
                let wrap = keys.wrap(&key, &e.aad(&op.owner))?;
                grant.call("create", &e, &keys, &wrap, "", false).await?;
                grant.check(&op.owner)?;
                install(tmp, path)?;
                result.archive_id = e.id;
                result.total = content.entries.len() as u32;
            } else {
                let path = if action == ArchiveAction::ArchiveRestore {
                    file_path(&op.path)?.to_owned()
                } else {
                    archived(&root, &op.archive_id)?
                };
                let e = read(&path)?;
                if action != ArchiveAction::ArchiveRestore && e.id != op.archive_id {
                    return Err(BAD.into());
                }
                let keys = Keys::new(&op.recovery_code, &e.id)?;
                let response = grant.call("read", &e, &keys, "", "", false).await?;
                result.origin_device = response["origin"].as_str().unwrap_or_default().to_string();
                result.can_retire_origin = response["can_retire"].as_bool().unwrap_or(false);
                let kek = response
                    .get("wrapped")
                    .and_then(|x| x.as_str())
                    .ok_or(NO_ACCESS)?;
                let key = keys.unwrap(kek, &e.aad(&op.owner))?;
                let plain = e.decrypt(&op.owner, &key)?;
                let contents = ArchiveContents::decode(plain.as_slice()).map_err(|_| BAD)?;
                grant.check(&op.owner)?;
                if action == ArchiveAction::ArchiveRotate {
                    if op.new_code.eq_ignore_ascii_case(&op.recovery_code) {
                        return Err("请选择新的恢复码。".into());
                    }
                    let next = Keys::new(&op.new_code, &e.id)?;
                    let wrap = next.wrap(&key, &e.aad(&op.owner))?;
                    grant
                        .call(
                            "rotate",
                            &e,
                            &keys,
                            &wrap,
                            next.proof.as_str(),
                            op.retire_origin,
                        )
                        .await?;
                    grant.check(&op.owner)?;
                } else {
                    if action == ArchiveAction::ArchiveRestore {
                        let dst = archived(&root, &e.id)?;
                        if dst.exists() {
                            if read(&dst)?.bytes != e.bytes {
                                return Err(BAD.into());
                            }
                        } else {
                            install(staged(&dst, &e.bytes)?, &dst)?;
                        }
                    }
                    result.total = contents.entries.len() as u32;
                    result.entries = contents
                        .entries
                        .into_iter()
                        .skip(op.offset as usize)
                        .take(12)
                        .collect();
                }
                result.archive_id = e.id;
            }
        }
        Ok(Reply {
            version: PROTOCOL_VERSION,
            archive: Some(result),
            ..Default::default()
        })
    }
}
