//! Read cursors are independent of ciphertext delivery and stream ACKs.
//! The same message has a different stream position on each home/peer link.
//! Only the home can translate positions, using its local committed sequence.
//! Drop the map for the read prefix and keep just a high-water mark per peer.
use super::*;

#[derive(Clone, Message)]
pub(super) struct Receipt {
    #[prost(uint32, tag = "1")]
    revision: u32,
    #[prost(uint64, tag = "2")]
    pub(super) through: u64,
    #[prost(bool, tag = "3")]
    confirm: bool,
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS group_read_rows(
          owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,
          position INTEGER NOT NULL,seq INTEGER NOT NULL,badged INTEGER NOT NULL,
          PRIMARY KEY(owner,thread,peer,position));
         CREATE INDEX IF NOT EXISTS group_unread_seq ON group_read_rows(owner,thread,seq);
         CREATE TABLE IF NOT EXISTS group_read_peers(
          owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,
          seen INTEGER NOT NULL DEFAULT 0, acknowledged INTEGER NOT NULL DEFAULT 0,
          eligible INTEGER NOT NULL DEFAULT 0, retry INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(owner,thread,peer));
         CREATE INDEX IF NOT EXISTS group_read_due ON group_read_peers(owner,retry)
          WHERE seen>acknowledged AND seen<=eligible;",
    )
    .map_err(db)
}

// Index messages, never invitations, removals, or goal/status snapshots.
// A row exists on a replica only after all its predecessors have committed.
pub(super) fn track(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    position: u64,
    seq: u32,
    badged: bool,
) -> Result<(), String> {
    conn.execute(
        "INSERT INTO group_read_rows VALUES(?,?,?,?,?,?)",
        params![owner, thread, peer, position, seq, badged],
    )
    .map_err(db)?;
    Ok(())
}

// The local reader may be offline. Do not put receipts in the short-lived
// relay outbox until the other end is known to understand them and be online.
pub(in crate::conversations) fn mark(
    conn: &Connection,
    cmd: &ConversationCommand,
) -> Result<bool, String> {
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    if !thread.starts_with("group/") {
        return Ok(true);
    }
    let Some(through) = cmd.visible_through else {
        // Older views read a thread while polling. Preserve their local
        // behavior without asserting that a user actually saw its contents.
        conn.execute(
            "UPDATE group_read_rows SET badged=0 WHERE owner=? AND thread=? AND badged=1",
            params![owner, thread],
        )
        .map_err(db)?;
        return Ok(true);
    };
    if through == 0 {
        return Ok(false);
    }
    let tail = conn
        .query_row(
            "SELECT seq,state FROM chat_messages
         WHERE owner=? AND thread=? ORDER BY seq DESC LIMIT 1",
            params![owner, thread],
            |row| Ok((row.get::<_, u32>(0)?, row.get::<_, i32>(1)?)),
        )
        .optional()
        .map_err(db)?;
    let Some((last, state)) = tail else {
        return Ok(false);
    };
    if through != last
        || !matches!(
            ChatState::try_from(state),
            Ok(ChatState::Posted | ChatState::ReplyFailed | ChatState::ReplyStopped)
        )
    {
        return Ok(false);
    }
    advance(conn, owner, thread, through)?;
    Ok(true)
}

fn advance(conn: &Connection, owner: &str, thread: &str, seq: u32) -> Result<(), String> {
    let changed = conn
        .execute(
            "INSERT INTO group_read_peers(owner,thread,peer,seen)
        SELECT owner,thread,peer,max(position) FROM group_read_rows
        WHERE owner=?1 AND thread=?2 AND seq<=?3 GROUP BY peer
        ON CONFLICT(owner,thread,peer) DO UPDATE SET seen=excluded.seen,retry=0
        WHERE excluded.seen>group_read_peers.seen",
            params![owner, thread, seq],
        )
        .map_err(db)?;
    if changed == 0 {
        return Ok(());
    }
    // One message contributes at most one badge, even in a 16-device group.
    // Unpublished posts, private history and unrelated local errors are not
    // represented in this map and must not be cleared by a remote read.
    conn.execute(
        "UPDATE chat_threads SET unread=max(0,unread-(
          SELECT count(DISTINCT seq) FROM group_read_rows
          WHERE owner=?1 AND thread=?2 AND seq<=?3 AND badged=1))
        WHERE owner=?1 AND thread=?2 AND unread>0",
        params![owner, thread, seq],
    )
    .map_err(db)?;
    conn.execute(
        "DELETE FROM group_read_rows WHERE owner=? AND thread=? AND seq<=?",
        params![owner, thread, seq],
    )
    .map_err(db)?;
    Ok(())
}

// A v1-only peer continues to receive the original transcript, unchanged.
// A capable peer tells us how far the *ordered* stream has committed, so a
// missing page cannot be pre-cleared by an early, unordered read receipt.
pub(super) fn eligible(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    position: u64,
) -> Result<(), String> {
    conn.execute(
        "INSERT INTO group_read_peers(owner,thread,peer,eligible) VALUES(?,?,?,?)
        ON CONFLICT(owner,thread,peer) DO UPDATE SET eligible=excluded.eligible
        WHERE excluded.eligible>group_read_peers.eligible",
        params![owner, thread, peer, position],
    )
    .map_err(db)?;
    Ok(())
}

// A v1 ACK from an old client or a declined invitation cannot identify
// the local rows in that prefix. Discard only the corresponding mappings,
// never future messages that have yet to arrive at this peer.
pub(super) fn unsupported(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    position: u64,
) -> Result<(), String> {
    conn.execute(
        "DELETE FROM group_read_rows WHERE owner=? AND thread=? AND peer=? AND position<=?",
        params![owner, thread, peer, position],
    )
    .map_err(db)?;
    if conn.execute(
        "UPDATE group_read_peers SET acknowledged=seen WHERE owner=? AND thread=? AND peer=? AND seen<=? AND acknowledged<seen",
        params![owner,thread,peer,position]).map_err(db)?>0 {
        remove_queued(conn,owner,thread,peer)?;
    }
    Ok(())
}

fn remove_queued(conn: &Connection, owner: &str, thread: &str, peer: &str) -> Result<(), String> {
    conn.execute(
        "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND request=? AND kind=?",
        params![owner, peer, format!("read/{thread}"), GROUP_KIND],
    )
    .map_err(db)?;
    Ok(())
}

pub(super) fn forget(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
) -> Result<(), String> {
    for sql in [
        "DELETE FROM group_read_rows WHERE owner=? AND thread=? AND peer=?",
        "DELETE FROM group_read_peers WHERE owner=? AND thread=? AND peer=?",
    ] {
        conn.execute(sql, params![owner, thread, peer])
            .map_err(db)?;
    }
    remove_queued(conn, owner, thread, peer)
}

fn active(group: &ChatGroup, local: &str, peer: &str) -> bool {
    !group.archived
        && local != peer
        && !local.is_empty()
        && if group.home_device_id == local {
            group.participants.iter().any(|m| m.device_id == peer)
        } else {
            group.home_device_id == peer && group.participants.iter().any(|m| m.device_id == local)
        }
}

pub(super) fn receive(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    local: &str,
    receipt: Receipt,
) -> Result<(), String> {
    let group = record::<ChatGroup>(conn, owner, thread)?;
    let through = receipt.through;
    if through == 0
        || through > i64::MAX as u64
        || group.revision != receipt.revision
        || !active(&group, local, peer)
    {
        return Err(INVALID.into());
    }
    let seen = conn
        .query_row(
            "SELECT seen FROM group_read_peers WHERE owner=? AND thread=? AND peer=?",
            params![owner, thread, peer],
            |row| row.get::<_, u64>(0),
        )
        .optional()
        .map_err(db)?
        .unwrap_or_default();
    if through > seen {
        if receipt.confirm {
            return Err(INVALID.into());
        }
        let seq = conn
            .query_row(
                "SELECT seq FROM group_read_rows
             WHERE owner=? AND thread=? AND peer=? AND position=?",
                params![owner, thread, peer, through],
                |row| row.get::<_, u32>(0),
            )
            .optional()
            .map_err(db)?
            .ok_or(INVALID)?;
        advance(conn, owner, thread, seq)?;
    }
    conn.execute(
        "UPDATE group_read_peers SET acknowledged=max(acknowledged,?1)
         WHERE owner=?2 AND thread=?3 AND peer=?4",
        params![through, owner, thread, peer],
    )
    .map_err(db)?;
    if through >= seen {
        remove_queued(conn, owner, thread, peer)?;
    }
    if !receipt.confirm {
        delivery::send(
            conn,
            owner,
            thread,
            peer,
            0,
            Event::Read(Receipt {
                confirm: true,
                ..receipt
            }),
        )?;
    }
    Ok(())
}

pub(super) fn retry(conn: &Connection, owner: &str, ctx: &GroupDirectory) -> Result<(), String> {
    let at = now();
    let mut rows = conn
        .prepare(
            "SELECT thread,peer,seen FROM group_read_peers
         WHERE owner=? AND seen>acknowledged AND seen<=eligible AND retry<=?
         ORDER BY retry,thread,peer",
        )
        .map_err(db)?;
    let pending = rows
        .query_map(params![owner, at], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, u64>(2)?,
            ))
        })
        .map_err(db)?
        .collect::<rusqlite::Result<Vec<_>>>()
        .map_err(db)?;
    for (thread, peer, through) in pending
        .into_iter()
        .filter(|(_, p, _)| ctx.online.contains(p))
        .take(8)
    {
        let group = record::<ChatGroup>(conn, owner, &thread)?;
        if !active(&group, &ctx.local, &peer) {
            continue;
        }
        remove_queued(conn, owner, &thread, &peer)?;
        let payload = delivery::encode(
            &thread,
            0,
            Event::Read(Receipt {
                through,
                revision: group.revision,
                confirm: false,
            }),
        )?;
        remote::enqueue(
            conn,
            owner,
            &peer,
            &format!("read/{thread}"),
            GROUP_KIND,
            &payload,
        )?;
        conn.execute(
            "UPDATE group_read_peers SET retry=? WHERE owner=? AND thread=? AND peer=?",
            params![at.saturating_add(45), owner, thread, peer],
        )
        .map_err(db)?;
    }
    Ok(())
}
