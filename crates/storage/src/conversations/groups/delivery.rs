//! One monotonically ordered stream per (group, participating device). A
//! relay HTTP receipt acknowledges ciphertext only. Keep the ordered entry
//! until the receiving Host commits it and sends its own signed watermark.
use super::*;
use crate::conversations::group_memo::MemoEnvelope;

#[derive(Clone, Message)]
pub(super) struct Frame {
    #[prost(string, tag = "1")]
    pub group: String,
    #[prost(uint64, tag = "2")]
    pub position: u64,
    #[prost(oneof = "Event", tags = "3,4,5,6,7,8,9,10,12,13")]
    pub event: Option<Event>,
    #[prost(bool, tag = "11")]
    pub supports_reads: bool,
    #[prost(message, optional, tag = "14")]
    pub memo: Option<MemoEnvelope>,
}

#[derive(Clone, prost::Oneof)]
pub(super) enum Event {
    #[prost(message, tag = "3")]
    Welcome(ChatGroup),
    #[prost(message, tag = "4")]
    Message(Row),
    #[prost(bool, tag = "5")]
    Removed(bool),
    #[prost(bool, tag = "6")]
    Ack(bool),
    #[prost(message, tag = "7")]
    Post(Post),
    #[prost(string, tag = "8")]
    Rejected(String),
    #[prost(message, tag = "9")]
    Progress(ChatGoal),
    // Control frames never occupy slots in a v1 transcript.
    #[prost(message, tag = "10")]
    Read(reading::Receipt),
    // A v1 receiver must never interpret a new control as a chat or goal.
    #[prost(message, tag = "12")]
    Decision(Post),
    #[prost(message, tag = "13")]
    Handoff(handoff::Signal),
}

#[derive(Clone, Message)]
pub(super) struct Row {
    #[prost(message, optional, tag = "1")]
    pub item: Option<ChatMessage>,
    #[prost(string, tag = "2")]
    pub request: String,
}

#[derive(Clone, Message)]
pub(super) struct Post {
    #[prost(string, tag = "1")]
    pub request: String,
    #[prost(string, tag = "2")]
    pub text: String,
    #[prost(string, tag = "3")]
    pub target: String,
    #[prost(uint32, tag = "4")]
    pub revision: u32,
    #[prost(bool, tag = "5")]
    pub goal: bool,
    #[prost(int32, tag = "6")]
    pub decision: i32,
    #[prost(string, tag = "7")]
    pub goal_id: String,
    #[prost(uint32, tag = "8")]
    pub version: u32,
    #[prost(bool, tag = "9")]
    pub allow_consult: bool,
}

pub(super) fn encode(thread: &str, position: u64, event: Event) -> Result<Vec<u8>, String> {
    encode_stream(thread, position, event, true)
}

fn encode_stream(
    thread: &str,
    position: u64,
    event: Event,
    supports_reads: bool,
) -> Result<Vec<u8>, String> {
    Ok(Frame {
        group: thread.strip_prefix("group/").ok_or(INVALID)?.into(),
        position,
        event: Some(event),
        supports_reads,
        memo: None,
    }
    .encode_to_vec())
}

pub(super) fn send(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    position: u64,
    event: Event,
) -> Result<(), String> {
    let body = encode(thread, position, event)?;
    remote::enqueue(conn, owner, peer, thread, GROUP_KIND, &body)
}

pub(in crate::conversations) fn send_memo_envelope(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    memo: MemoEnvelope,
) -> Result<(), String> {
    let frame = Frame {
        group: thread.strip_prefix("group/").ok_or(INVALID)?.into(),
        position: 0,
        event: None,
        supports_reads: true,
        memo: Some(memo),
    };
    let bytes = frame.encode_to_vec();
    if bytes.len() > 96 * 1024 {
        return Err(INVALID.into());
    }
    remote::enqueue(conn, owner, peer, thread, GROUP_KIND, &bytes)
}

pub(super) fn announce(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    event: Event,
) -> Result<u64, String> {
    let position: u64 = conn
        .query_row(
            "INSERT INTO group_stream VALUES(?,?,?,1)
        ON CONFLICT(owner,thread,peer) DO UPDATE SET sent=sent+1 RETURNING sent",
            params![owner, thread, peer],
            |r| r.get(0),
        )
        .map_err(db)?;
    let payload = encode(thread, position, event)?;
    conn.execute(
        "INSERT INTO group_delivery VALUES(?,?,?,?,?,0)",
        params![owner, thread, peer, position, payload],
    )
    .map_err(db)?;
    Ok(position)
}

pub(super) fn retry(conn: &Connection, owner: &str, ctx: &GroupDirectory) -> Result<(), String> {
    let current = now();
    let mut remaining = 16;
    for peer in &ctx.online {
        if remaining == 0 {
            break;
        }
        let list = conn
            .prepare(
                "SELECT rowid,thread,payload FROM group_delivery
            WHERE owner=? AND peer=? AND retry<=? ORDER BY rowid LIMIT ?",
            )
            .map_err(db)?
            .query_map(params![owner, peer, current, remaining], |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, Vec<u8>>(2)?,
                ))
            })
            .map_err(db)?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(db)?;
        for (row, thread, payload) in list {
            remote::enqueue(conn, owner, peer, &thread, GROUP_KIND, &payload)?;
            conn.execute(
                "UPDATE group_delivery SET retry=? WHERE rowid=?",
                params![current.saturating_add(45), row],
            )
            .map_err(db)?;
            remaining -= 1;
        }
    }
    Ok(())
}

pub(super) fn confirm(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    position: u64,
    supports_reads: bool,
) -> Result<(), String> {
    let removed = conn
        .execute(
            "DELETE FROM group_delivery WHERE owner=?1 AND thread=?2 AND peer=?3 AND position<=?4
        AND ?4<=(SELECT sent FROM group_stream WHERE owner=?1 AND thread=?2 AND peer=?3)",
            params![owner, thread, peer, position],
        )
        .map_err(db)?;
    if removed > 0 {
        if supports_reads {
            reading::eligible(conn, owner, thread, peer, position)?;
        } else {
            reading::unsupported(conn, owner, thread, peer, position)?;
        }
    }
    Ok(())
}

pub(super) fn publish(conn: &Connection, owner: &str, thread: &str) -> Result<(), String> {
    let Some(last) = conn
        .query_row(
            "SELECT published FROM group_home WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get::<_, u32>(0),
        )
        .optional()
        .map_err(db)?
    else {
        return Ok(());
    };
    let group = record::<ChatGroup>(conn, owner, thread)?;
    let recipients = peers(&group);
    let mut statement = conn
        .prepare(
            "SELECT seq,created,author,name,avatar,body,state,target FROM chat_messages
        WHERE owner=? AND thread=? AND seq>? ORDER BY seq",
        )
        .map_err(db)?;
    let mut latest = last;
    for item in statement
        .query_map(params![owner, thread, last], message_row)
        .map_err(db)?
    {
        let mut item = item.map_err(db)?;
        if matches!(
            item.state(),
            ChatState::Generating | ChatState::RemotePending
        ) {
            break;
        }
        item.author = public_id(&group, &item.author)?.into();
        item.target = public_id(&group, &item.target)?.into();
        let origin = conn
            .query_row(
                "SELECT peer,request FROM group_command WHERE owner=? AND thread=? AND accepted=?",
                params![owner, thread, item.sequence],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)),
            )
            .optional()
            .map_err(db)?;
        latest = item.sequence;
        for peer in &recipients {
            let request = origin
                .as_ref()
                .filter(|(p, _)| p == peer)
                .map(|(_, v)| v.clone())
                .unwrap_or_default();
            let position = announce(
                conn,
                owner,
                thread,
                peer,
                Event::Message(Row {
                    item: Some(item.clone()),
                    request,
                }),
            )?;
            let badged = origin.is_some()
                || (!item.author.is_empty() && item.state() != ChatState::ReplyStopped);
            reading::track(conn, owner, thread, peer, position, item.sequence, badged)?;
        }
    }
    if latest > last {
        conn.execute(
            "UPDATE group_home SET published=? WHERE owner=? AND thread=?",
            params![latest, owner, thread],
        )
        .map_err(db)?;
    }
    Ok(())
}

fn welcome(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    ctx: &GroupDirectory,
    mut g: ChatGroup,
) -> Result<bool, String> {
    if g.home_device_id != peer
        || g.archived
        || !valid_members(&g)
        || g.revision == 0
        || format!("group/{}", g.id) != thread
        || g.participants.len() != g.agent_ids.len()
        || !valid_controllers(&g)
        || !invited(&g, &ctx.local)
    {
        return Err(INVALID.into());
    }
    let mut lead = None;
    let mut declined = false;
    for (id, p) in g.agent_ids.iter_mut().zip(&g.participants) {
        if *id != p.id || !key(&p.id) || !key(&p.device_id) || !valid_name(&p.name) || p.avatar > 4
        {
            return Err(INVALID.into());
        }
        // A stale invitation must never reinterpret a withdrawn local agent
        // as a remote member, even if the inviter still has the public ID.
        if p.device_id == ctx.local && !ctx.accepts(&p.id) {
            declined = true;
        }
        let local = ctx.id_for(p);
        if *id == g.lead {
            lead = Some(local.clone());
        }
        *id = local;
    }
    g.lead = lead.ok_or(INVALID)?;
    if !valid_members(&g) {
        return Err(INVALID.into());
    }
    let prior = conn
        .query_row(
            "SELECT profile FROM chat_threads WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get::<_, Vec<u8>>(0),
        )
        .optional()
        .map_err(db)?;
    if let Some(before) = prior {
        let old = ChatGroup::decode(&before[..]).map_err(|_| DB)?;
        if old.home_device_id != peer || old.revision >= g.revision {
            return Err(INVALID.into());
        }
        if declined {
            remove(conn, owner, thread, peer)?;
            return Ok(false);
        }
        if has_new_guests(&old, &g) {
            advance_search_scope(conn, owner, thread)?;
        }
    } else if declined {
        return Ok(false);
    } else {
        advance_search_scope(conn, owner, thread)?;
        let count: usize = conn
            .query_row(
                "SELECT count(*) FROM chat_threads WHERE owner=? AND thread LIKE 'group/%'",
                [owner],
                |r| r.get(0),
            )
            .map_err(db)?;
        if count >= 64 {
            return Err(INVALID.into());
        }
    }
    conn.execute("INSERT INTO chat_threads(owner,thread,profile,revision) VALUES(?,?,?,?)
        ON CONFLICT(owner,thread) DO UPDATE SET profile=excluded.profile,revision=excluded.revision",
        params![owner,thread,g.encode_to_vec(),g.revision]).map_err(db)?;
    Ok(true)
}

fn append(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    row: Row,
    position: u64,
    supports_reads: bool,
) -> Result<(), String> {
    let group = record::<ChatGroup>(conn, owner, thread)?;
    let mut item = row.item.ok_or(INVALID)?;
    if group.home_device_id != peer
        || group.archived
        || item.text.is_empty()
        || item.text.len() > 32768
        || item.text.contains('\0')
        || item.avatar > 4
        || !matches!(
            ChatState::try_from(item.state),
            Ok(ChatState::Posted | ChatState::ReplyFailed | ChatState::ReplyStopped)
        )
        || (!item.author.is_empty() && !valid_name(&item.name))
    {
        return Err(INVALID.into());
    }
    item.author = member_id(&group, &item.author)?.into();
    item.target = member_id(&group, &item.target)?.into();
    if !row.request.is_empty() && item.author.is_empty() {
        conn.execute(
            "DELETE FROM chat_messages WHERE owner=?1 AND thread=?2 AND seq IN
            (SELECT seq FROM group_post WHERE owner=?1 AND thread=?2 AND home=?3 AND request=?4)",
            params![owner, thread, peer, row.request],
        )
        .map_err(db)?;
        conn.execute(
            "DELETE FROM group_post WHERE owner=? AND thread=? AND home=? AND request=?",
            params![owner, thread, peer, row.request],
        )
        .map_err(db)?;
    }
    conn.execute("INSERT INTO chat_messages(owner,thread,created,author,name,avatar,body,state,target) VALUES(?,?,?,?,?,?,?,?,?)",
        params![owner,thread,item.created,item.author,item.name,item.avatar,item.text,item.state,item.target]).map_err(db)?;
    let seq = u32::try_from(conn.last_insert_rowid()).map_err(|_| DB)?;
    conn.execute(
        "INSERT OR IGNORE INTO group_message_index VALUES(?,?,?,?)",
        params![owner, thread, item.sequence, seq],
    )
    .map_err(db)?;
    if supports_reads {
        reading::track(conn, owner, thread, peer, position, seq, true)?;
        reading::eligible(conn, owner, thread, peer, position)?;
    }
    conn.execute(
        "UPDATE chat_threads SET unread=unread+1 WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    Ok(())
}

fn remove(conn: &Connection, owner: &str, thread: &str, peer: &str) -> Result<(), String> {
    let mut group = record::<ChatGroup>(conn, owner, thread)?;
    if group.home_device_id != peer {
        return Err(INVALID.into());
    }
    reading::forget(conn, owner, thread, peer)?;
    group.archived = true;
    conn.execute(
        "UPDATE chat_threads SET profile=? WHERE owner=? AND thread=?",
        params![group.encode_to_vec(), owner, thread],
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
    raw: &[u8],
    position: u64,
) -> Result<(), String> {
    let cursor = conn
        .query_row(
            "SELECT home,seen FROM group_received WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| Ok((r.get::<_, String>(0)?, r.get::<_, u64>(1)?)),
        )
        .optional()
        .map_err(db)?;
    if cursor.as_ref().is_some_and(|(home, _)| home != peer) {
        return Err(INVALID.into());
    }
    let mut seen = cursor.map(|(_, n)| n).unwrap_or_default();
    if position > seen + 128 {
        return Err(INVALID.into());
    }
    if position > seen {
        conn.execute(
            "INSERT OR IGNORE INTO group_buffer VALUES(?,?,?,?,?)",
            params![owner, thread, peer, position, raw],
        )
        .map_err(db)?;
    }
    // Keep ordering and acknowledgements for a declined invitation without
    // creating a transcript. Relisting alone cannot revive that invitation.
    let refused = conn
        .query_row(
            "SELECT revision FROM group_declined WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get::<_, u32>(0),
        )
        .optional()
        .map_err(db)?;
    let mut declined = refused;
    // Rows can arrive out of order. Advance only across contiguous commits.
    while let Some(body) = conn
        .query_row(
            "SELECT payload FROM group_buffer WHERE owner=? AND thread=? AND home=? AND position=?",
            params![owner, thread, peer, seen + 1],
            |r| r.get::<_, Vec<u8>>(0),
        )
        .optional()
        .map_err(db)?
    {
        let next = Frame::decode(&body[..]).map_err(|_| INVALID)?;
        match next.event.ok_or(INVALID)? {
            Event::Welcome(group) => {
                let revision = group.revision;
                if declined.is_none_or(|r| r < revision) {
                    let accepted = welcome(conn, owner, thread, peer, ctx, group)?;
                    declined = (!accepted).then_some(revision);
                }
            }
            Event::Message(_) | Event::Progress(_) | Event::Removed(true) if declined.is_some() => {
            }
            Event::Message(row) => {
                append(
                    conn,
                    owner,
                    thread,
                    peer,
                    row,
                    seen + 1,
                    next.supports_reads,
                )?;
            }
            Event::Removed(true) => remove(conn, owner, thread, peer)?,
            Event::Progress(mut goal) => {
                let group = record::<ChatGroup>(conn, owner, thread)?;
                if group.home_device_id != peer || group.archived {
                    return Err(INVALID.into());
                }
                if let Some(help) = &mut goal.consultation {
                    help.helper_id = member_id(&group, &help.helper_id)?.into();
                }
                for step in &mut goal.steps {
                    step.member_id = member_id(&group, &step.member_id)?.into();
                    for item in &mut step.dispatches {
                        item.member_id = member_id(&group, &item.member_id)?.into();
                    }
                }
                goals::replica(conn, owner, thread, &group, goal)?;
            }
            _ => return Err(INVALID.into()),
        }
        seen += 1;
        conn.execute(
            "DELETE FROM group_buffer WHERE owner=? AND thread=? AND home=? AND position=?",
            params![owner, thread, peer, seen],
        )
        .map_err(db)?;
    }
    if declined != refused {
        if let Some(revision) = declined {
            conn.execute(
                "INSERT OR REPLACE INTO group_declined VALUES(?,?,?)",
                params![owner, thread, revision],
            )
            .map_err(db)?;
        } else {
            conn.execute(
                "DELETE FROM group_declined WHERE owner=? AND thread=?",
                params![owner, thread],
            )
            .map_err(db)?;
        }
    }
    if seen > 0 {
        conn.execute("INSERT INTO group_received VALUES(?,?,?,?) ON CONFLICT(owner,thread) DO UPDATE SET seen=excluded.seen",
            params![owner,thread,peer,seen]).map_err(db)?;
        // Declined memberships acknowledge ordered delivery only. They must
        // not receive read receipts or turn on retries for a hidden group.
        let body = encode_stream(thread, seen, Event::Ack(true), declined.is_none())?;
        remote::enqueue(conn, owner, peer, thread, GROUP_KIND, &body)?;
    }
    Ok(())
}
