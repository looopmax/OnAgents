//! The ordering device holds the note. A group update, handoff or revocation
//! invalidates an outstanding selection, even if identical text is saved again.
use super::*;

const CHANGED: &str = "群成员或共享记忆已变化，请重新核对。";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS group_notes(
            owner TEXT NOT NULL, thread TEXT NOT NULL, group_rev INTEGER NOT NULL,
            home TEXT NOT NULL, revision INTEGER NOT NULL, body TEXT NOT NULL,
            PRIMARY KEY(owner,thread));
         CREATE TRIGGER IF NOT EXISTS retire_group_note
            AFTER UPDATE OF revision ON chat_threads
            WHEN NEW.revision <> OLD.revision
            BEGIN
                UPDATE group_notes SET body='' WHERE owner=NEW.owner AND thread=NEW.thread;
            END;",
    )
    .map_err(db)
}

pub(super) fn current(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<Option<GroupMemory>, String> {
    if !thread.starts_with("group/") {
        return Err(INVALID.into());
    }
    let group: ChatGroup = record(conn, owner, thread)?;
    if group.archived {
        return Ok(None);
    }
    let (revision, text) = conn
        .query_row(
            "SELECT revision, CASE WHEN group_rev=?3 AND home=?4 THEN body ELSE '' END
         FROM group_notes WHERE owner=?1 AND thread=?2",
            params![owner, thread, group.revision, group.home_device_id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()
        .map_err(db)?
        .unwrap_or_default();
    Ok(Some(GroupMemory {
        group_revision: group.revision,
        revision,
        text,
    }))
}

pub(super) fn select(
    conn: &Connection,
    owner: &str,
    thread: &str,
    revision: u32,
) -> Result<Option<GroupMemory>, String> {
    if revision == 0 {
        return Ok(None);
    }
    let note = current(conn, owner, thread)?.ok_or(CHANGED)?;
    if note.revision != revision || note.text.is_empty() {
        return Err(CHANGED.into());
    }
    Ok(Some(note))
}

pub(super) fn replace(
    conn: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<(), String> {
    let note = cmd.group_memory.as_ref().ok_or(INVALID)?;
    if !valid_text(&note.text, 360)
        || note.text.trim() != note.text
        || note.text.chars().any(|c| {
            (c.is_control() && c != '\n')
                || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
    {
        return Err("群记忆最多 360 个字符，请移除不可见的控制符。".into());
    }
    let old = current(conn, &cmd.owner, &cmd.thread)?.ok_or(CHANGED)?;
    let group: ChatGroup = record(conn, &cmd.owner, &cmd.thread)?;
    if (!group.home_device_id.is_empty() && group.home_device_id != dir.local)
        || old.revision != note.revision
        || old.group_revision != note.group_revision
        || (old.text.is_empty() && note.text.is_empty())
    {
        return Err(CHANGED.into());
    }
    // A confirmed execution owns a single-use copy until terminal cleanup.
    // Do not claim to revoke material still being processed.
    if goals::active(conn, &cmd.owner, &cmd.thread)? {
        return Err("请先停止正在使用资料的群目标，再修改群记忆。".into());
    }
    let next = old.revision.checked_add(1).ok_or(DB)?;
    conn.execute(
        "INSERT INTO group_notes(owner,thread,group_rev,home,revision,body)
         VALUES(?,?,?,?,?,?) ON CONFLICT(owner,thread) DO UPDATE SET
         group_rev=excluded.group_rev,home=excluded.home,revision=excluded.revision,body=excluded.body",
        params![cmd.owner,cmd.thread,group.revision,group.home_device_id,next,note.text]
    ).map_err(db)?;
    Ok(())
}
