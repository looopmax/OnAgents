//! Planned ordering-Host changes. The current owner first asks all active
//! participants to confirm their committed prefix and software support. A
//! missing vote merely expires. The old writer is demoted in the *same*
//! transaction that makes release irrevocable. Durable retry, never time or
//! a missed heartbeat, is what activates the new writer.
use super::*;

const TIMEOUT: u32 = 90;
const RETRY: u32 = 12;
const WAIT: &str = "正在交接群调度，请保留草稿，完成后再提交。";
const SYNC: &str = "请先等群内设备在线并收齐消息，再转交调度。";

#[derive(Clone, Message)]
pub(super) struct Signal {
    #[prost(string, tag = "1")]
    token: String,
    #[prost(string, tag = "2")]
    source: String,
    #[prost(string, tag = "3")]
    target: String,
    #[prost(uint32, tag = "4")]
    revision: u32,
    #[prost(enumeration = "Phase", tag = "5")]
    phase: i32,
    // Probes name the last acknowledged slot on this particular peer.
    #[prost(uint64, tag = "6")]
    through: u64,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, prost::Enumeration)]
enum Phase {
    Probe = 1,
    Ready = 2,
    Release = 3,
    Receipt = 4,
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS group_handoff(
            owner TEXT NOT NULL, thread TEXT NOT NULL, token TEXT NOT NULL,
            source TEXT NOT NULL, target TEXT NOT NULL, revision INTEGER NOT NULL,
            expires INTEGER NOT NULL, committed INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(owner,thread));
         CREATE TABLE IF NOT EXISTS group_handoff_peers(
            owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,through INTEGER NOT NULL,
            confirmed INTEGER NOT NULL DEFAULT 0,retry INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(owner,thread,peer));
         CREATE TABLE IF NOT EXISTS group_transferred(
            owner TEXT NOT NULL,thread TEXT NOT NULL,revision INTEGER NOT NULL,
            token TEXT NOT NULL,source TEXT NOT NULL,target TEXT NOT NULL,
            PRIMARY KEY(owner,thread,revision));
         CREATE TABLE IF NOT EXISTS group_cursors(
            owner TEXT NOT NULL,thread TEXT NOT NULL,home TEXT NOT NULL,seen INTEGER NOT NULL,
            PRIMARY KEY(owner,thread,home));",
    )
    .map_err(db)
}

pub(in crate::conversations) fn status(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<Option<GroupTransfer>, String> {
    conn.query_row(
        "SELECT h.target,h.expires,h.committed,count(*),sum(p.confirmed),h.revision
         FROM group_handoff h JOIN group_handoff_peers p USING(owner,thread)
         WHERE h.owner=? AND h.thread=? GROUP BY h.owner,h.thread",
        params![owner, thread],
        |row| {
            let expires: u32 = row.get(1)?;
            let committed: bool = row.get(2)?;
            Ok(GroupTransfer {
                device_id: row.get(0)?,
                expires,
                committed,
                expired: !committed && now() >= expires,
                devices: row.get(3)?,
                confirmed: row.get(4)?,
                revision: row.get(5)?,
            })
        },
    )
    .optional()
    .map_err(db)
}

pub(super) fn preparing(conn: &Connection, owner: &str, thread: &str) -> Result<bool, String> {
    conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM group_handoff
            WHERE owner=? AND thread=? AND committed=0 AND expires>?)",
        params![owner, thread, now()],
        |r| r.get(0),
    )
    .map_err(db)
}

pub(in crate::conversations) fn writable(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<(), String> {
    if preparing(conn, owner, thread)? {
        Err(WAIT.into())
    } else {
        Ok(())
    }
}

pub(in crate::conversations) fn logout(conn: &Connection, owner: &str) -> Result<(), String> {
    // Logout can veto a prepare. It can never undo a committed release.
    conn.execute(
        "UPDATE group_handoff SET expires=0 WHERE owner=? AND committed=0",
        [owner],
    )
    .map_err(db)?;
    Ok(())
}

fn clear(conn: &Connection, owner: &str, thread: &str) -> Result<(), String> {
    conn.execute(
        "DELETE FROM group_handoff_peers WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    conn.execute(
        "DELETE FROM group_handoff WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    Ok(())
}

fn settled(conn: &Connection, owner: &str, thread: &str, group: &ChatGroup) -> Result<(), String> {
    if busy(conn, owner, thread)? || goals::active(conn, owner, thread)? {
        return Err(PENDING.into());
    }
    if goals::get(conn, owner, thread)?.is_some_and(|g| {
        g.group_revision == group.revision
            && g.state() == GoalState::GoalSucceeded
            && !g.accepted
            && !g.editions.is_empty()
    }) {
        return Err("请先验收当前目标，再转交群调度。".into());
    }
    let unsettled:bool=conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM group_command WHERE owner=?1 AND thread=?2 AND accepted IS NULL)
        OR EXISTS(SELECT 1 FROM chat_messages WHERE owner=?1 AND thread=?2 AND state=5)",
        params![owner,thread],|r|r.get(0)
    ).map_err(db)?;
    if unsettled {
        return Err(SYNC.into());
    }
    Ok(())
}

fn destination(g: &ChatGroup, target: &str) -> Result<ChatGroup, String> {
    if !key(target)
        || !key(&g.home_device_id)
        || g.home_device_id == target
        || g.archived
        || !invited(g, target)
    {
        return Err("只能转交给已加入此群的另一台同账号设备。".into());
    }
    let mut next = g.clone();
    next.home_device_id = target.into();
    next.revision = g.revision.checked_add(1).ok_or(INVALID)?;
    next.controllers.retain(|d| d != target);
    if !invited(&next, &g.home_device_id) {
        next.controllers.push(g.home_device_id.clone());
    }
    if !valid_controllers(&next) {
        return Err("转交后额外接入设备会超过八台，请先调整群成员。".into());
    }
    Ok(next)
}

pub(in crate::conversations) fn begin(
    conn: &Connection,
    cmd: &ConversationCommand,
    ctx: &GroupDirectory,
) -> Result<(), String> {
    let (owner, thread) = (&cmd.owner, &cmd.thread);
    if !thread.starts_with("group/") || !key(&ctx.local) {
        return Err(INVALID.into());
    }
    let g = record::<ChatGroup>(conn, owner, thread)?;
    if g.home_device_id != ctx.local || g.revision != cmd.group_revision {
        return Err("调度设备或群成员已变更，请重新查看。".into());
    }
    destination(&g, &cmd.target)?;
    if status(conn, owner, thread)?.is_some_and(|s| !s.expired) {
        return Err(WAIT.into());
    }
    settled(conn, owner, thread, &g)?;
    if !super::group_memo::handoff_ready(conn, owner, thread)? {
        return Err(SYNC.into());
    }
    let members = peers(&g);
    if !members.is_subset(&ctx.online) {
        return Err(SYNC.into());
    }
    clear(conn, owner, thread)?;
    conn.execute(
        "INSERT INTO group_handoff(owner,thread,token,source,target,revision,expires)
         VALUES(?,?,lower(hex(randomblob(16))),?,?,?,?)",
        params![
            owner,
            thread,
            ctx.local,
            cmd.target,
            g.revision,
            now().saturating_add(TIMEOUT)
        ],
    )
    .map_err(db)?;
    for peer in members {
        let count = conn
            .execute(
                "INSERT INTO group_handoff_peers(owner,thread,peer,through)
             SELECT owner,thread,peer,sent FROM group_stream
             WHERE owner=?1 AND thread=?2 AND peer=?3 AND NOT EXISTS(
                SELECT 1 FROM group_delivery WHERE owner=?1 AND thread=?2 AND peer=?3)",
                params![owner, thread, peer],
            )
            .map_err(db)?;
        if count != 1 {
            return Err(SYNC.into());
        }
    }
    Ok(())
}

// Preserve each direction's watermark across A → B → A. Old messages,
// acknowledgements and invitations are forever below the next slot on
// that same signed link. No stream is rewound to position one.
fn switch(
    conn: &Connection,
    owner: &str,
    thread: &str,
    ctx: &GroupDirectory,
    g: &ChatGroup,
    sig: &Signal,
) -> Result<(), String> {
    if g.revision != sig.revision || g.home_device_id != sig.source || g.archived {
        return Err(INVALID.into());
    }
    let next = destination(g, &sig.target)?;
    let args = params![owner, thread];
    let cutoff: u32 = conn
        .query_row(
            "SELECT coalesce(max(seq),0) FROM chat_messages WHERE owner=? AND thread=?",
            args,
            |r| r.get(0),
        )
        .map_err(db)?;
    // Unconfirmed participant posts are marked failed. Sending the user's
    // content to a different device requires another explicit action.
    conn.execute(
        "UPDATE chat_messages SET state=?3,body=body||char(10)||'调度已转交，请核对后重新发送。'
         WHERE owner=?1 AND thread=?2 AND state=?4",
        params![
            owner,
            thread,
            ChatState::ReplyFailed as i32,
            ChatState::Publishing as i32
        ],
    )
    .map_err(db)?;
    conn.execute(
        "INSERT INTO group_cursors SELECT * FROM group_received WHERE owner=? AND thread=?
         ON CONFLICT(owner,thread,home) DO UPDATE SET seen=max(seen,excluded.seen)",
        args,
    )
    .map_err(db)?;
    for table in [
        "group_home",
        "group_received",
        "group_buffer",
        "group_post",
        "group_read_peers",
        "group_read_rows",
        "group_message_index",
    ] {
        conn.execute(
            &format!("DELETE FROM {table} WHERE owner=? AND thread=?"),
            args,
        )
        .map_err(db)?;
    }
    // Keep the old per-device message and result links. A previous receipt
    // or message cannot be remapped onto the new writer's local sequence.
    conn.execute(
        "UPDATE chat_goals SET authority=0 WHERE owner=? AND thread=?",
        args,
    )
    .map_err(db)?;
    conn.execute(
        "INSERT INTO group_received VALUES(?1,?2,?3,coalesce(
            (SELECT seen FROM group_cursors WHERE owner=?1 AND thread=?2 AND home=?3),0))",
        params![owner, thread, sig.target],
    )
    .map_err(db)?;
    if ctx.local == sig.target {
        // A new ordering Host may hand the group back immediately. Its
        // first outbound stream can be empty until then. Preserve any
        // watermark from an earlier term on the same signed link.
        for peer in peers(&next) {
            conn.execute(
                "INSERT OR IGNORE INTO group_stream VALUES(?,?,?,0)",
                params![owner, thread, peer],
            )
            .map_err(db)?;
        }
        // Never republish the new ordering Host's pre-transfer transcript
        // or reinterpret a former private conversation as newly shared data.
        conn.execute(
            "INSERT INTO group_home VALUES(?1,?2,?3,?3)",
            params![owner, thread, cutoff],
        )
        .map_err(db)?;
    }
    put(conn, owner, thread, g.revision, next.encode_to_vec())?;
    conn.execute(
        "INSERT INTO group_transferred VALUES(?,?,?,?,?,?)",
        params![
            owner,
            thread,
            sig.revision,
            sig.token,
            sig.source,
            sig.target
        ],
    )
    .map_err(db)?;
    super::group_memo::handoff_switch(conn, owner, thread, &sig.target)?;
    Ok(())
}

fn acknowledge(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    ctx: &GroupDirectory,
    sig: &Signal,
) -> Result<(), String> {
    let committed = sig.phase() == Phase::Receipt;
    if ctx.local != sig.source {
        return Err(INVALID.into());
    }
    // A vote is scoped to this exact transfer and this signed peer's
    // prefix. It cannot confirm a previous/future request, even if that
    // request uses the same group revision.
    let updated = conn
        .execute(
            "UPDATE group_handoff_peers SET confirmed=1
         WHERE owner=?1 AND thread=?2 AND peer=?3 AND through=?4 AND EXISTS(
          SELECT 1 FROM group_handoff WHERE owner=?1 AND thread=?2 AND token=?5
           AND source=?6 AND target=?7 AND revision=?8 AND committed=?9
           AND (committed=1 OR expires>?10))",
            params![
                owner,
                thread,
                peer,
                sig.through,
                sig.token,
                sig.source,
                sig.target,
                sig.revision,
                committed,
                now()
            ],
        )
        .map_err(db)?;
    if updated == 0 {
        return Err(INVALID.into());
    }
    let pending:bool=conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM group_handoff_peers WHERE owner=? AND thread=? AND confirmed=0)",
        params![owner,thread],|r|r.get(0)
    ).map_err(db)?;
    if pending {
        return Ok(());
    }
    if committed {
        return clear(conn, owner, thread);
    }
    let g = record::<ChatGroup>(conn, owner, thread)?;
    settled(conn, owner, thread, &g)?;
    if !super::group_memo::handoff_ready(conn, owner, thread)? {
        return Err(SYNC.into());
    }
    // Recheck the actual streams as well as the signed votes. In
    // particular, a wall-clock correction must not revive an expired vote
    // after another message was already ordered under this same revision.
    let current: bool = conn
        .query_row(
            "SELECT NOT EXISTS(SELECT 1 FROM group_handoff_peers p
         LEFT JOIN group_stream s USING(owner,thread,peer)
         WHERE p.owner=?1 AND p.thread=?2 AND (s.sent IS NULL OR s.sent<>p.through))",
            params![owner, thread],
            |r| r.get(0),
        )
        .map_err(db)?;
    if !current || !peers(&g).is_subset(&ctx.online) {
        return Err(SYNC.into());
    }
    switch(conn, owner, thread, ctx, &g, sig)?;
    conn.execute(
        "UPDATE group_handoff SET committed=1 WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    conn.execute(
        "UPDATE group_handoff_peers SET confirmed=0,retry=0 WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    Ok(())
}

pub(super) fn receive(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    ctx: &GroupDirectory,
    mut sig: Signal,
) -> Result<(), String> {
    let phase = Phase::try_from(sig.phase).map_err(|_| INVALID)?;
    if !key(&sig.token)
        || !key(&sig.source)
        || !key(&sig.target)
        || sig.source == sig.target
        || sig.revision == 0
        || sig.through > i64::MAX as u64
    {
        return Err(INVALID.into());
    }
    if matches!(phase, Phase::Ready | Phase::Receipt) {
        return acknowledge(conn, owner, thread, peer, ctx, &sig);
    }
    if peer != sig.source {
        return Err(INVALID.into());
    }
    let applied: bool = conn
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM group_transferred
         WHERE owner=? AND thread=? AND revision=? AND token=? AND source=? AND target=?)",
            params![owner, thread, sig.revision, sig.token, peer, sig.target],
            |r| r.get(0),
        )
        .map_err(db)?;
    if !applied {
        let g = record::<ChatGroup>(conn, owner, thread)?;
        if g.home_device_id != peer
            || !invited(&g, &ctx.local)
            || sig.revision != g.revision
            || g.archived
            || goals::active(conn, owner, thread)?
        {
            return Err(INVALID.into());
        }
        let matching:bool=conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM group_received WHERE owner=? AND thread=? AND home=? AND seen=?)",
            params![owner,thread,peer,sig.through],|r|r.get(0)
        ).map_err(db)?;
        if !matching {
            return Err(SYNC.into());
        }
        if phase == Phase::Probe {
            if status(conn, owner, thread)?.is_some_and(|s| !s.expired) {
                return Err(WAIT.into());
            }
            destination(&g, &sig.target)?;
            settled(conn, owner, thread, &g)?;
            if !super::group_memo::handoff_ready(conn, owner, thread)? {
                return Err(SYNC.into());
            }
            if ctx.local != sig.target && !ctx.online.contains(&sig.target) {
                return Err(SYNC.into());
            }
            sig.set_phase(Phase::Ready);
        } else {
            switch(conn, owner, thread, ctx, &g, &sig)?;
            sig.set_phase(Phase::Receipt);
        }
    } else if phase == Phase::Release {
        sig.set_phase(Phase::Receipt);
    } else {
        return Err(INVALID.into());
    }
    delivery::send(conn, owner, thread, peer, 0, Event::Handoff(sig))
}

// A relay acknowledgement alone does not complete delivery. Even after
// process death or a long outage, keep sending the same signed release
// until each recipient independently acknowledges its committed switch.
pub(super) fn retry(conn: &Connection, owner: &str, ctx: &GroupDirectory) -> Result<(), String> {
    let at = now();
    let mut query = conn
        .prepare(
            "SELECT h.thread,p.peer,h.token,h.source,h.target,h.revision,p.through,h.committed
         FROM group_handoff h JOIN group_handoff_peers p USING(owner,thread)
         WHERE h.owner=?1 AND h.source=?2 AND (h.committed=1 OR h.expires>?3)
         AND p.confirmed=0 AND p.retry<=?3 ORDER BY h.committed DESC,p.retry",
        )
        .map_err(db)?;
    let due = query
        .query_map(params![owner, ctx.local, at], |r| {
            let commit: bool = r.get(7)?;
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                Signal {
                    token: r.get(2)?,
                    source: r.get(3)?,
                    target: r.get(4)?,
                    revision: r.get(5)?,
                    through: r.get(6)?,
                    phase: if commit { Phase::Release } else { Phase::Probe } as i32,
                },
            ))
        })
        .map_err(db)?
        .collect::<rusqlite::Result<Vec<_>>>()
        .map_err(db)?;
    for (thread, peer, signal) in due
        .into_iter()
        .filter(|(_, peer, _)| ctx.online.contains(peer))
        .take(16)
    {
        delivery::send(conn, owner, &thread, &peer, 0, Event::Handoff(signal))?;
        conn.execute(
            "UPDATE group_handoff_peers SET retry=? WHERE owner=? AND thread=? AND peer=?",
            params![at.saturating_add(RETRY), owner, thread, peer],
        )
        .map_err(db)?;
    }
    Ok(())
}
