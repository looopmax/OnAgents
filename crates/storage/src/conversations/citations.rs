//! Explicit, one-message snapshots. Keep provenance out of peer frames, prompts
//! and group handoffs. The local marker needs neither the title nor a body copy.
use super::*;
use sha2::{Digest, Sha256};

const STALE: &str = "原文或接收范围已变化，请重新搜索并核对。";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS chat_citations(
            seq INTEGER PRIMARY KEY, owner TEXT NOT NULL, source INTEGER NOT NULL,
            state INTEGER NOT NULL DEFAULT 1);
         CREATE INDEX IF NOT EXISTS citation_sources ON chat_citations(owner,source);
         CREATE TRIGGER IF NOT EXISTS changed_citation
         AFTER UPDATE OF body,author,name,state,target ON chat_messages
         WHEN OLD.body<>NEW.body OR OLD.author<>NEW.author OR OLD.name<>NEW.name
              OR OLD.state<>NEW.state OR OLD.target<>NEW.target
         BEGIN
           UPDATE chat_citations SET state=2 WHERE owner=OLD.owner AND source=OLD.seq;
         END;
         CREATE TRIGGER IF NOT EXISTS removed_citation AFTER DELETE ON chat_messages
         BEGIN
           UPDATE chat_citations SET state=3 WHERE owner=OLD.owner AND source=OLD.seq;
           DELETE FROM chat_citations WHERE seq=OLD.seq;
         END;",
    )
    .map_err(db)
}

pub(super) fn mark(
    conn: &Connection,
    owner: &str,
    messages: &mut [ChatMessage],
) -> Result<(), String> {
    let mut lookup = conn
        .prepare_cached("SELECT state FROM chat_citations WHERE seq=? AND owner=?")
        .map_err(db)?;
    // The view is a single page. Never scan the journal or fetch the original.
    for m in messages.iter_mut().filter(|m| m.author.is_empty()) {
        m.citation_state = lookup
            .query_row(params![m.sequence, owner], |r| r.get(0))
            .optional()
            .map_err(db)?
            .unwrap_or_default();
    }
    Ok(())
}

pub(super) fn preview(
    owner: &str,
    thread: &str,
    title: &str,
    message: &ChatMessage,
) -> (Vec<u8>, String) {
    let mut body = message.text.trim().chars().filter(|c| {
        (!c.is_control() || *c == '\n')
            && !matches!(c, '\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
    });
    let mut visible: String = body.by_ref().take(600).collect();
    if visible.trim().is_empty() {
        return Default::default();
    }
    if body.next().is_some() {
        visible.push('…');
    }
    let text = format!("「引用 · 发送时摘录」\n{}", visible.trim());
    let mut stamp = Sha256::new();
    for part in [owner, thread, title, &text] {
        stamp.update((part.len() as u64).to_be_bytes());
        stamp.update(part);
    }
    stamp.update(message.encode_to_vec());
    (stamp.finalize().to_vec(), text)
}

pub(super) fn send(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    inference: bool,
    dir: &GroupDirectory,
) -> Result<Option<ChatJob>, String> {
    let selected = cmd.citation.as_ref().ok_or(STALE)?;
    let source = selected.source.as_ref().ok_or(STALE)?;
    if source.source == 0
        || source.thread == cmd.thread
        || selected.stamp.len() != 32
        || !cmd.text.is_empty()
        || !cmd.target.is_empty()
    {
        return Err(INVALID.into());
    }
    let lookup = ConversationCommand {
        action: ConversationAction::SearchChat as i32,
        owner: cmd.owner.clone(),
        search: Some(source.clone()),
        ..Default::default()
    };
    let hit = search::search(conn, &lookup, dir)?
        .search_results
        .and_then(|mut r| r.hits.pop())
        .filter(|hit| hit.citation_stamp == selected.stamp)
        .ok_or(STALE)?;
    // Only construct a plain send after the account, current visibility, full
    // source content and the exact destination have been revalidated.
    let send = ConversationCommand {
        action: ConversationAction::SendChat as i32,
        owner: cmd.owner.clone(),
        thread: cmd.thread.clone(),
        text: hit.citation_text,
        ..Default::default()
    };
    let args = params![cmd.owner, cmd.thread];
    let draft: String = conn
        .query_row(
            "SELECT draft FROM chat_threads WHERE owner=? AND thread=?",
            args,
            |r| r.get(0),
        )
        .map_err(db)?;
    let job = if cmd.thread.starts_with("agent/") {
        let a: ChatAgent = record(conn, &cmd.owner, &cmd.thread)?;
        if selected.revision != a.revision
            || selected.recipient.len() != 64
            || selected.remote.is_some()
        {
            return Err(STALE.into());
        }
        queue(conn, &send, inference)?
    } else if cmd.thread.starts_with("group/") {
        let g: ChatGroup = record(conn, &cmd.owner, &cmd.thread)?;
        if selected.revision != g.revision
            || !selected.recipient.is_empty()
            || selected.remote.is_some()
            || (!g.home_device_id.is_empty()
                && (g.home_device_id != dir.local
                    || g.participants.len() != g.agent_ids.len()
                    || g.participants.iter().zip(&g.agent_ids).any(|(p, id)| {
                        dir.members
                            .get(id)
                            .is_none_or(|a| a.device_id != p.device_id || a.id != p.id)
                    })
                    || g.controllers.iter().any(|d| !dir.devices.contains(d))))
        {
            return Err(STALE.into());
        }
        groups::local_submit(conn, &send, id, inference, dir)?
    } else if cmd.thread.starts_with("remote/") {
        let peer = dir.members.get(&cmd.thread).ok_or(STALE)?;
        if dir.local.is_empty()
            || peer.device_id == dir.local
            || selected.remote.as_ref() != Some(peer)
            || selected.revision != 0
            || !selected.recipient.is_empty()
            || record::<AccountAgent>(conn, &cmd.owner, &cmd.thread)? != *peer
        {
            return Err(STALE.into());
        }
        remote::send_turn(conn, &send, id, peer)?;
        None
    } else {
        return Err(INVALID.into());
    };
    let seq:u32=conn.query_row(
        "SELECT seq FROM chat_messages WHERE owner=? AND thread=? AND author='' ORDER BY seq DESC LIMIT 1",
        args, |r|r.get(0)).map_err(db)?;
    conn.execute(
        "INSERT INTO chat_citations(seq,owner,source) VALUES(?,?,?)",
        params![seq, cmd.owner, source.source],
    )
    .map_err(db)?;
    if !draft.is_empty() {
        conn.execute(
            "UPDATE chat_threads SET draft=? WHERE owner=? AND thread=?",
            params![draft, cmd.owner, cmd.thread],
        )
        .map_err(db)?;
    }
    Ok(job)
}

#[cfg(test)]
mod tests;
