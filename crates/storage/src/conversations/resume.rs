//! Resume metadata uses the existing authenticated account relay. Drafts are
//! a separate bilateral opt-in. None of these frames enter a transcript.
use super::*;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
#[cfg(test)]
mod tests;
mod transport;
pub const RESUME_KIND: &str = "chat-resume-v1";
const STALE: &str = "接续状态已变化，请重新查看。";
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Target {
    group: bool,
    id: String,
    device: String,
}
#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Version {
    kind: String,
    target: Target,
    writer: String,
    clock: BTreeMap<String, u64>,
    value: String,
}
impl Version {
    fn id(&self) -> String {
        format!(
            "{}:{}",
            self.writer,
            self.clock.get(&self.writer).unwrap_or(&0)
        )
    }
}
#[derive(Clone)]
struct Head {
    v: Version,
    thread: String,
    chosen: bool,
}
pub(super) fn initialize(c: &Connection) -> Result<(), String> {
    c.execute_batch("CREATE TABLE IF NOT EXISTS chat_resume_settings(owner TEXT PRIMARY KEY,device TEXT NOT NULL,drafts INTEGER NOT NULL DEFAULT 0,n INTEGER NOT NULL DEFAULT 0);
 CREATE TABLE IF NOT EXISTS chat_resume_epoch(owner TEXT PRIMARY KEY, revision INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS chat_resume_targets(owner TEXT,thread TEXT,body TEXT,PRIMARY KEY(owner,thread));
 CREATE TABLE IF NOT EXISTS chat_resume_versions(owner TEXT,kind TEXT,slot TEXT,id TEXT,thread TEXT,body TEXT,live INTEGER,chosen INTEGER,PRIMARY KEY(owner,kind,slot,id));
 CREATE TABLE IF NOT EXISTS chat_resume_peers(owner TEXT,peer TEXT,hello INTEGER DEFAULT 0,ready INTEGER DEFAULT 0,drafts INTEGER DEFAULT 0,PRIMARY KEY(owner,peer));
 CREATE TABLE IF NOT EXISTS chat_resume_sent(owner TEXT,peer TEXT,id TEXT,at INTEGER,PRIMARY KEY(owner,peer,id));
 CREATE TRIGGER IF NOT EXISTS chat_resume_added AFTER INSERT ON chat_resume_versions BEGIN
   INSERT INTO chat_resume_epoch VALUES(NEW.owner,1) ON CONFLICT(owner) DO UPDATE SET revision=revision+1;
 END;
 CREATE TRIGGER IF NOT EXISTS chat_resume_consent AFTER UPDATE OF drafts ON chat_resume_settings WHEN OLD.drafts!=NEW.drafts BEGIN
   INSERT INTO chat_resume_epoch VALUES(NEW.owner,1) ON CONFLICT(owner) DO UPDATE SET revision=revision+1;
 END;").map_err(db)
}
fn policy(c: &Connection, owner: &str) -> Result<(String, bool), String> {
    Ok(c.query_row(
        "SELECT device,drafts FROM chat_resume_settings WHERE owner=?",
        [owner],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )
    .optional()
    .map_err(db)?
    .unwrap_or_default())
}
fn bind(c: &Connection, owner: &str, dir: &GroupDirectory) -> Result<bool, String> {
    if !key(&dir.local) {
        return Ok(false);
    }
    c.execute(
        "INSERT OR IGNORE INTO chat_resume_settings(owner,device) VALUES(?,?)",
        params![owner, dir.local],
    )
    .map_err(db)?;
    Ok(policy(c, owner)?.0 == dir.local)
}
fn heads(c: &Connection, owner: &str, kind: &str, slot: &str) -> Result<Vec<Head>, String> {
    let mut stmt=c.prepare("SELECT body,thread,chosen FROM chat_resume_versions WHERE owner=? AND kind=? AND slot=? AND live=1 ORDER BY chosen DESC,id").map_err(db)?;
    let mut list = vec![];
    for row in stmt
        .query_map(params![owner, kind, slot], |r| {
            Ok((r.get::<_, String>(0)?, r.get(1)?, r.get(2)?))
        })
        .map_err(db)?
    {
        let (raw, thread, chosen) = row.map_err(db)?;
        list.push(Head {
            v: serde_json::from_str(&raw).map_err(|_| DB)?,
            thread,
            chosen,
        });
    }
    Ok(list)
}
fn stamp(h: &[Head]) -> String {
    h.iter().map(|x| x.v.id()).collect::<Vec<_>>().join(",")
}
fn dominates(a: &BTreeMap<String, u64>, b: &BTreeMap<String, u64>) -> bool {
    b.iter()
        .all(|(k, n)| a.get(k).copied().unwrap_or_default() >= *n)
}
fn slot<'a>(kind: &str, thread: &'a str) -> &'a str {
    if kind == "selection" {
        ""
    } else {
        thread
    }
}
fn conflict(h: &[Head]) -> bool {
    h.first().is_some_and(|a| {
        h.iter()
            .any(|b| a.v.target != b.v.target || a.v.value != b.v.value)
    })
}
fn peer_in_group(g: &ChatGroup, id: &str) -> bool {
    g.home_device_id == id
        || g.controllers.iter().any(|d| d == id)
        || g.participants.iter().any(|p| p.device_id == id)
}
fn target(
    c: &Connection,
    owner: &str,
    dir: &GroupDirectory,
    thread: &str,
    peer: Option<&str>,
) -> Option<Target> {
    if !key(&dir.local) {
        return None;
    }
    if let Some(id) = thread.strip_prefix("group/") {
        let g = record::<ChatGroup>(c, owner, thread).ok()?;
        if g.archived
            || g.id != id
            || g.home_device_id.is_empty()
            || !peer_in_group(&g, &dir.local)
            || peer.is_some_and(|d| !peer_in_group(&g, d))
        {
            return None;
        }
        return Some(Target {
            group: true,
            id: id.into(),
            device: g.home_device_id,
        });
    }
    let key = thread.strip_prefix("agent/").unwrap_or(thread);
    let a = dir.members.get(key)?;
    if thread.starts_with("remote/")
        && record::<AccountAgent>(c, owner, thread).ok()?.device_id != a.device_id
    {
        return None;
    }

    if (thread.starts_with("agent/") && a.device_id != dir.local)
        || (thread.starts_with("remote/")
            && (a.device_id == dir.local || thread != format!("remote/{}", a.id)))
    {
        return None;
    }
    Some(Target {
        group: false,
        id: a.id.clone(),
        device: a.device_id.clone(),
    })
}
fn mapped(
    c: &Connection,
    owner: &str,
    dir: &GroupDirectory,
    t: &Target,
    peer: &str,
) -> Result<Option<String>, String> {
    if !key(&t.id) || !key(&t.device) {
        return Ok(None);
    }
    let thread = if t.group {
        format!("group/{}", t.id)
    } else if t.device == dir.local {
        let mut names = dir
            .members
            .iter()
            .filter(|(k, a)| !k.contains('/') && a.id == t.id && a.device_id == t.device);
        let Some((alias, _)) = names.next() else {
            return Ok(None);
        };
        if names.next().is_some() {
            return Ok(None);
        }
        format!("agent/{alias}")
    } else {
        format!("remote/{}", t.id)
    };
    if target(c, owner, dir, &thread, Some(peer)).as_ref() != Some(t) {
        return Ok(None);
    }
    let exists = c
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM chat_threads WHERE owner=? AND thread=?)",
            params![owner, thread],
            |r| r.get::<_, bool>(0),
        )
        .map_err(db)?;
    Ok(exists.then_some(thread))
}
fn save_head(c: &Connection, owner: &str, thread: &str, v: &Version) -> Result<bool, String> {
    let slot = slot(&v.kind, thread);
    let h = heads(c, owner, &v.kind, slot)?;
    if h.iter().any(|p| dominates(&p.v.clock, &v.clock)) {
        return Ok(false);
    }
    let mut preserve = false;
    for p in &h {
        if dominates(&v.clock, &p.v.clock) {
            c.execute("UPDATE chat_resume_versions SET live=0,chosen=0 WHERE owner=? AND kind=? AND slot=? AND id=?",params![owner,v.kind,slot,p.v.id()]).map_err(db)?;
        } else {
            preserve |= p.chosen;
        }
    }
    if h.len() >= 32 && preserve {
        return Err("并发版本过多，请先选择保留版本。".into());
    }
    c.execute(
        "INSERT INTO chat_resume_versions VALUES(?,?,?,?,?,?,1,?)",
        params![
            owner,
            v.kind,
            slot,
            v.id(),
            thread,
            serde_json::to_string(v).map_err(|_| DB)?,
            !preserve
        ],
    )
    .map_err(db)?;
    c.execute("DELETE FROM chat_resume_versions WHERE owner=?1 AND kind=?2 AND slot=?3 AND live=0 AND rowid NOT IN (SELECT rowid FROM chat_resume_versions WHERE owner=?1 AND kind=?2 AND slot=?3 AND live=0 ORDER BY rowid DESC LIMIT 32)",params![owner,v.kind,slot]).map_err(db)?;
    if !preserve {
        if v.kind == "draft" {
            c.execute(
                "UPDATE chat_threads SET draft=? WHERE owner=? AND thread=?",
                params![v.value, owner, thread],
            )
            .map_err(db)?;
        }
        if v.kind == "selection" {
            c.execute("INSERT INTO chat_selection VALUES(?,?) ON CONFLICT(owner) DO UPDATE SET thread=excluded.thread",params![owner,thread]).map_err(db)?;
        }
    }
    Ok(true)
}
enum Edit<'a> {
    From(Option<&'a str>),
    Resolve,
}

fn local(
    c: &Connection,
    owner: &str,
    thread: &str,
    kind: &str,
    value: &str,
    to: Target,
    edit: Edit<'_>,
) -> Result<(), String> {
    let (base, merge) = match edit {
        Edit::From(base) => (base, false),
        Edit::Resolve => (None, true),
    };
    let (device, enabled) = policy(c, owner)?;
    if device.is_empty() || kind == "draft" && !enabled {
        return Ok(());
    }
    let s = slot(kind, thread);
    let h = heads(c, owner, kind, s)?;
    if !merge
        && h.first()
            .is_some_and(|p| p.v.value == value && p.v.target == to)
    {
        return Ok(());
    }
    let mut clock = BTreeMap::new();
    if merge || !conflict(&h) && base.is_none_or(|b| h.iter().any(|p| p.v.id() == b)) {
        for p in &h {
            for (k, n) in &p.v.clock {
                let counter = clock.entry(k.clone()).or_insert(0);
                *counter = (*counter).max(*n)
            }
        }
    } else if let Some(b) = base.filter(|b| !b.is_empty()) {
        let old:Option<String>=c.query_row("SELECT body FROM chat_resume_versions WHERE owner=? AND kind=? AND slot=? AND id=?",params![owner,kind,s,b],|r|r.get(0)).optional().map_err(db)?;
        if let Some(body) = old {
            clock = serde_json::from_str::<Version>(&body)
                .map_err(|_| DB)?
                .clock;
        }
    } else if base.is_none() {
        if let Some(p) = h.first() {
            clock = p.v.clock.clone()
        }
    }
    let n = c
        .query_row(
            "UPDATE chat_resume_settings SET n=n+1 WHERE owner=? RETURNING n",
            [owner],
            |r| r.get::<_, u64>(0),
        )
        .map_err(db)?;
    clock.insert(device.clone(), n);
    let latest = Version {
        kind: kind.into(),
        target: to,
        writer: device,
        clock,
        value: value.into(),
    };
    if save_head(c, owner, thread, &latest)? {
        c.execute("UPDATE chat_resume_versions SET chosen=(id=?) WHERE owner=? AND kind=? AND slot=? AND live=1",params![latest.id(),owner,kind,s]).map_err(db)?;
    }
    Ok(())
}
fn known_target(
    c: &Connection,
    owner: &str,
    thread: &str,
    dir: &GroupDirectory,
    kind: &str,
) -> Result<Option<Target>, String> {
    if !dir.local.is_empty() {
        let verified = target(c, owner, dir, thread, None);
        if let Some(t) = &verified {
            c.execute("INSERT INTO chat_resume_targets VALUES(?,?,?) ON CONFLICT(owner,thread) DO UPDATE SET body=excluded.body",params![owner,thread,serde_json::to_string(t).map_err(|_|DB)?]).map_err(db)?;
        } else {
            c.execute(
                "DELETE FROM chat_resume_targets WHERE owner=? AND thread=?",
                params![owner, thread],
            )
            .map_err(db)?;
        }
        return Ok(verified);
    }
    if let Some(raw) = c
        .query_row(
            "SELECT body FROM chat_resume_targets WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get::<_, String>(0),
        )
        .optional()
        .map_err(db)?
    {
        return Ok(serde_json::from_str(&raw).ok());
    }
    // Before re-emitting an offline change, the sender must recheck this binding.
    Ok(heads(c, owner, kind, slot(kind, thread))?
        .into_iter()
        .find(|p| p.thread == thread)
        .map(|p| p.v.target))
}
pub(super) fn write_draft(
    c: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<(), String> {
    if !valid_text(&cmd.text, 1500) {
        return Err(INVALID.into());
    }
    if !policy(c, &cmd.owner)?.1 {
        return Ok(());
    }
    if let Some(to) = known_target(c, &cmd.owner, &cmd.thread, dir, "draft")? {
        local(
            c,
            &cmd.owner,
            &cmd.thread,
            "draft",
            &cmd.text,
            to,
            Edit::From(cmd.resume_draft_base.as_deref()),
        )?;
    }
    Ok(())
}
pub(super) fn clear_sent_draft(
    c: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<(), String> {
    let mut copy = cmd.clone();
    copy.text.clear();
    write_draft(c, &copy, dir)
}
fn anchor(c: &Connection, owner: &str, thread: &str, n: u32) -> Result<String, String> {
    if n == 0 {
        return Ok("end".into());
    }
    let (at,text):(u32,String)=c.query_row("SELECT created,body FROM chat_messages WHERE owner=? AND thread=? AND seq=? AND state=0",params![owner,thread,n],|r|Ok((r.get(0)?,r.get(1)?))).optional().map_err(db)?.ok_or(STALE)?;
    Ok(format!("{at}/{:x}", Sha256::digest(text.as_bytes())))
}
fn position(c: &Connection, owner: &str, thread: &str, value: &str) -> Result<Option<u32>, String> {
    if value == "end" {
        return Ok(Some(0));
    }
    let Some((at, hash)) = value.split_once('/') else {
        return Ok(None);
    };
    let Ok(at) = at.parse::<u32>() else {
        return Ok(None);
    };
    let mut q=c.prepare("SELECT seq,body FROM chat_messages WHERE owner=? AND thread=? AND created=? AND state=0 LIMIT 129").map_err(db)?;
    let mut found = None;
    for (index, row) in q
        .query_map(params![owner, thread, at], |r| {
            Ok((r.get::<_, u32>(0)?, r.get::<_, String>(1)?))
        })
        .map_err(db)?
        .enumerate()
    {
        if index >= 128 {
            return Ok(None);
        }
        let (n, text) = row.map_err(db)?;
        if format!("{:x}", Sha256::digest(text.as_bytes())) == hash {
            if found.is_some() {
                return Ok(None);
            }
            found = Some(n);
        }
    }
    Ok(found)
}
fn describe_position(c: &Connection, owner: &str, thread: &str, value: &str) -> String {
    if value == "end" {
        return "会话末尾".into();
    }
    let Some(n) = position(c, owner, thread, value).ok().flatten() else {
        return "这台设备没有对应消息".into();
    };
    let preview = c
        .query_row(
            "SELECT substr(body,1,48) FROM chat_messages WHERE owner=? AND thread=? AND seq=?",
            params![owner, thread, n],
            |r| r.get::<_, String>(0),
        )
        .unwrap_or_default();
    format!("消息 {n} · {preview}")
}
pub(super) fn edit(
    c: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<(), String> {
    let e = cmd.resume_edit.as_ref().ok_or(INVALID)?;
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    let verified = bind(c, owner, dir)?;
    match e.operation.as_str() {
        "drafts" if thread.is_empty() => {
            if !verified {
                return Err("请等待本机的账号设备身份核验完成。".into());
            }
            c.execute(
                "UPDATE chat_resume_settings SET drafts=? WHERE owner=?",
                params![e.allow_drafts, owner],
            )
            .map_err(db)?;
            c.execute(
                "UPDATE chat_resume_peers SET hello=0 WHERE owner=?",
                [owner],
            )
            .map_err(db)?;
            // Never replay a private pending frame after disabling or changing consent.
            c.execute(
                "DELETE FROM chat_outbox WHERE owner=? AND kind=?",
                params![owner, RESUME_KIND],
            )
            .map_err(db)?;
            if e.allow_drafts {
                let existing: Vec<(String, String)> = {
                    let mut q = c
                        .prepare(
                            "SELECT thread,draft FROM chat_threads WHERE owner=? AND draft!=''",
                        )
                        .map_err(db)?;
                    let values = q
                        .query_map([owner], |r| Ok((r.get(0)?, r.get(1)?)))
                        .map_err(db)?
                        .collect::<rusqlite::Result<_>>()
                        .map_err(db)?;
                    values
                };
                for (thread, draft) in existing {
                    if let Some(to) = known_target(c, owner, &thread, dir, "draft")? {
                        local(c, owner, &thread, "draft", &draft, to, Edit::From(None))?;
                    }
                }
            } else {
                c.execute(
                    "DELETE FROM chat_resume_versions WHERE owner=? AND kind='draft'",
                    [owner],
                )
                .map_err(db)?;
            }
        }
        "select" | "position" if !thread.is_empty() => {
            let kind = if e.operation == "select" {
                "selection"
            } else {
                "position"
            };
            if kind == "selection" {
                c.execute("INSERT INTO chat_selection(owner,thread) VALUES(?,?) ON CONFLICT(owner) DO UPDATE SET thread=excluded.thread",params![owner,thread]).map_err(db)?;
            }
            if let Some(to) = known_target(c, owner, thread, dir, kind)? {
                let value = if kind == "position" {
                    anchor(c, owner, thread, e.message)?
                } else {
                    String::new()
                };
                local(c, owner, thread, kind, &value, to, Edit::From(None))?;
            }
        }
        "resolve" if matches!(e.kind.as_str(), "draft" | "selection" | "position") => {
            let h = heads(c, owner, &e.kind, slot(&e.kind, thread))?;
            if !conflict(&h) || stamp(&h) != e.revision {
                return Err(STALE.into());
            }
            let keep = h.iter().find(|p| p.v.id() == e.keep).ok_or(STALE)?;
            if !verified
                || target(c, owner, dir, &keep.thread, None).as_ref() != Some(&keep.v.target)
            {
                return Err("当前无法核验目标会话，请稍后再选。".into());
            }
            local(
                c,
                owner,
                &keep.thread,
                &e.kind,
                &keep.v.value,
                keep.v.target.clone(),
                Edit::Resolve,
            )?;
        }
        _ => return Err(INVALID.into()),
    }
    Ok(())
}
pub(super) fn before_send(c: &Connection, cmd: &ConversationCommand) -> Result<(), String> {
    if matches!(
        cmd.action(),
        ConversationAction::SendChat | ConversationAction::SendCitation
    ) && conflict(&heads(c, &cmd.owner, "draft", &cmd.thread)?)
    {
        return Err("请先选择要保留的草稿，再发送消息。".into());
    }
    Ok(())
}
impl ConversationStore {
    pub fn resume_view(&self, owner: &str, thread: &str) -> Result<ChatResumeView, String> {
        let c = &self.conn;
        let mut view = ChatResumeView {
            drafts_enabled: policy(c, owner)?.1,
            ..Default::default()
        };

        for kind in ["selection", "draft", "position"] {
            if kind != "selection" && (thread.is_empty() || kind == "draft" && !view.drafts_enabled)
            {
                continue;
            }
            let h = heads(c, owner, kind, slot(kind, thread))?;
            let Some(p) = h.first() else { continue };
            if kind == "selection" {
                view.selection_version = p.v.id()
            }
            if kind == "draft" {
                view.draft_base = p.v.id()
            }
            if kind == "position" {
                view.anchor = position(c, owner, thread, &p.v.value)?
            }
            let revision = stamp(&h);

            if conflict(&h) {
                view.conflicts.push(ResumeConflict {
                    kind: kind.into(),
                    revision,
                    choices: h
                        .into_iter()
                        .map(|p| ResumeChoice {
                            version: p.v.id(),
                            device: p.v.writer,
                            value: match kind {
                                "selection" => p.thread,
                                "draft" => p.v.value,
                                _ => describe_position(c, owner, &p.thread, &p.v.value),
                            },
                        })
                        .collect(),
                });
            }
        }
        // Monotonic local change marker lets idle Flutter panes get updated drafts
        // without continually rereading a private transcript.
        let last: u64 = c
            .query_row(
                "SELECT coalesce((SELECT revision FROM chat_resume_epoch WHERE owner=?),0)",
                [owner],
                |r| r.get(0),
            )
            .map_err(db)?;
        view.state_version = format!("{last}:{}", view.drafts_enabled);
        Ok(view)
    }
    pub fn resume_before_send(&self, cmd: &ConversationCommand) -> Result<(), String> {
        before_send(&self.conn, cmd)
    }
}
