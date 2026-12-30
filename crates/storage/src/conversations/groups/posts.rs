//! A participant submits a post to its group's home. The signed origin,
//! membership revision and target are checked again at execution time.
use super::*;
const REJECTED: &str = "调度设备未能接收这条消息，请检查群成员与设备状态。";

impl Post {
    pub(super) fn is_decision(&self) -> bool {
        matches!(
            ConversationAction::try_from(self.decision),
            Ok(ConversationAction::AcceptGoal | ConversationAction::ReviseGoal)
        ) && !self.goal
            && key(&self.goal_id)
            && self.version > 0
            && self.target.is_empty()
    }
}

pub(super) fn forward(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    ctx: &GroupDirectory,
    group: &ChatGroup,
) -> Result<Option<ChatJob>, String> {
    let text = cmd.text.trim();
    let decision = matches!(
        cmd.action(),
        ConversationAction::AcceptGoal | ConversationAction::ReviseGoal
    );
    if !key(id) || (!decision && text.is_empty()) || !valid_text(text, 1500) {
        return Err(INVALID.into());
    }
    if cmd.action() == ConversationAction::StartGoal
        && (!cmd.target.is_empty()
            || !valid_text(text, onagents_scheduler::goals::MAX_OBJECTIVE)
            || group.agent_ids.len() < 2)
    {
        return Err(INVALID.into());
    }
    if !ctx.devices.contains(&group.home_device_id) {
        return Err(OFFLINE.into());
    }
    let post = Post {
        request: id.to_owned(),
        text: text.to_owned(),
        target: public_id(group, &cmd.target)?.to_owned(),
        revision: group.revision,
        goal: cmd.action() == ConversationAction::StartGoal,
        decision: if decision { cmd.action } else { 0 },
        goal_id: cmd.goal_id.clone(),
        version: cmd.goal_version,
        allow_consult: cmd.allow_consult,
    };
    if !post.target.is_empty() {
        let p = group
            .participants
            .iter()
            .find(|p| p.id == post.target)
            .ok_or(INVALID)?;
        if p.device_id != ctx.local && !ctx.devices.contains(&p.device_id) {
            return Err(OFFLINE.into());
        }
    }
    conn.execute(
        "INSERT INTO chat_messages(owner,thread,created,body,target,state) VALUES(?,?,?,?,?,?)",
        params![
            cmd.owner,
            cmd.thread,
            now(),
            goals::editions::describe(cmd),
            cmd.target,
            ChatState::Publishing as i32
        ],
    )
    .map_err(db)?;
    let seq = conn.last_insert_rowid();
    conn.execute(
        "INSERT INTO group_post VALUES(?,?,?,?,?,?)",
        params![
            cmd.owner,
            cmd.thread,
            group.home_device_id,
            id,
            seq,
            now().saturating_add(300)
        ],
    )
    .map_err(db)?;
    if !post.goal && !decision {
        conn.execute(
            "UPDATE chat_threads SET draft='' WHERE owner=? AND thread=?",
            params![cmd.owner, cmd.thread],
        )
        .map_err(db)?;
    }
    delivery::send(
        conn,
        &cmd.owner,
        &cmd.thread,
        &group.home_device_id,
        0,
        if decision {
            Event::Decision(post)
        } else {
            Event::Post(post)
        },
    )?;
    Ok(None)
}

fn allowed(g: &ChatGroup, ctx: &GroupDirectory, peer: &str, post: &Post) -> bool {
    g.home_device_id == ctx.local
        && !g.archived
        && g.revision == post.revision
        && ((ctx.devices.contains(peer) && g.controllers.iter().any(|id| id == peer))
            || g.participants.iter().any(|p| {
                p.device_id == peer
                    && ctx
                        .members
                        .get(&format!("remote/{}", p.id))
                        .is_some_and(|a| a.device_id == peer)
            }))
        && member_id(g, &post.target).is_ok()
}

pub(super) fn receive(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    ctx: &GroupDirectory,
    post: Post,
) -> Result<(), String> {
    if !key(&post.request)
        || (!post.is_decision() && post.text.trim().is_empty())
        || !valid_text(&post.text, 1500)
    {
        return Err(INVALID.into());
    }
    let g = record::<ChatGroup>(conn, owner, thread)?;
    if !allowed(&g, ctx, peer, &post) || handoff::preparing(conn, owner, thread)? {
        return delivery::send(conn, owner, thread, peer, 0, Event::Rejected(post.request));
    }
    conn.execute(
        "INSERT OR IGNORE INTO group_command VALUES(?,?,?,?,?,?,NULL)",
        params![
            owner,
            thread,
            peer,
            post.request,
            post.encode_to_vec(),
            now().saturating_add(300)
        ],
    )
    .map_err(db)?;
    Ok(())
}

pub(super) fn reject(
    conn: &Connection,
    owner: &str,
    thread: &str,
    peer: &str,
    request: &str,
) -> Result<(), String> {
    let seq = conn
        .query_row(
            "SELECT seq FROM group_post WHERE owner=? AND thread=? AND home=? AND request=?",
            params![owner, thread, peer, request],
            |r| r.get::<_, u32>(0),
        )
        .optional()
        .map_err(db)?;
    if let Some(seq) = seq {
        let changed=conn.execute("UPDATE chat_messages SET state=?1, body=body || char(10) || ?2 WHERE owner=?3 AND seq=?4 AND state=?5",
            params![ChatState::ReplyFailed as i32,REJECTED,owner,seq,ChatState::Publishing as i32]).map_err(db)?;
        if changed == 1 {
            conn.execute(
                "UPDATE chat_threads SET unread=unread+1 WHERE owner=? AND thread=?",
                params![owner, thread],
            )
            .map_err(db)?;
        }
    }
    Ok(())
}

pub(super) fn poll(
    conn: &Connection,
    owner: &str,
    ctx: &GroupDirectory,
    can_infer: bool,
) -> Result<Option<ChatJob>, String> {
    let expired = conn
        .prepare(
            "SELECT thread,home,request FROM group_post WHERE owner=? AND expires>0 AND expires<=?",
        )
        .map_err(db)?
        .query_map(params![owner, now()], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
            ))
        })
        .map_err(db)?
        .collect::<rusqlite::Result<Vec<_>>>()
        .map_err(db)?;
    for (thread, peer, request) in expired {
        reject(conn, owner, &thread, &peer, &request)?;
        conn.execute(
            "UPDATE group_post SET expires=0 WHERE owner=? AND request=?",
            params![owner, request],
        )
        .map_err(db)?;
    }
    let Some((thread, peer, raw, expires)) = conn
        .query_row(
            "SELECT thread,peer,body,expires FROM group_command
        WHERE owner=? AND accepted IS NULL ORDER BY rowid LIMIT 1",
            [owner],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, Vec<u8>>(2)?,
                    r.get::<_, u32>(3)?,
                ))
            },
        )
        .optional()
        .map_err(db)?
    else {
        return Ok(None);
    };
    let post = Post::decode(&raw[..]).map_err(|_| DB)?;
    let g = record::<ChatGroup>(conn, owner, &thread)?;
    let target = member_id(&g, &post.target).unwrap_or_default();
    let still_allowed = expires > now() && allowed(&g, ctx, &peer, &post);
    if still_allowed
        && !target.is_empty()
        && (busy(conn, owner, &thread)? || (!target.starts_with("remote/") && !can_infer))
    {
        return Ok(None);
    }
    let cmd = ConversationCommand {
        action: if post.is_decision() {
            ConversationAction::try_from(post.decision).map_err(|_| INVALID)?
        } else if post.goal {
            ConversationAction::StartGoal
        } else {
            ConversationAction::SendChat
        } as i32,
        owner: owner.into(),
        thread: thread.clone(),
        text: post.text,
        goal_id: post.goal_id,
        goal_version: post.version,
        allow_consult: post.allow_consult,
        target: target.to_string(),
        ..Default::default()
    };
    // The UI on the home Host may have an unsent draft. An inbound post
    // must not clear it or change the selected conversation.
    let draft: String = conn
        .query_row(
            "SELECT draft FROM chat_threads WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get(0),
        )
        .map_err(db)?;
    let id: String = conn
        .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
        .map_err(db)?;
    let result = if still_allowed {
        submit_at_home(conn, &cmd, &id, can_infer, ctx, &g)
    } else {
        Err(INVALID.into())
    };
    let (accepted, job) = match result {
        Ok(job) => {
            let seq = conn
                .query_row(
                    "SELECT max(seq) FROM chat_messages WHERE owner=? AND thread=? AND author=''",
                    params![owner, thread],
                    |r| r.get::<_, u32>(0),
                )
                .map_err(db)?;
            conn.execute(
                "UPDATE chat_threads SET draft=?,unread=unread+1 WHERE owner=? AND thread=?",
                params![draft, owner, thread],
            )
            .map_err(db)?;
            (seq, job)
        }
        Err(reason) if reason == DB => return Err(reason),
        Err(_) => {
            delivery::send(
                conn,
                owner,
                &thread,
                &peer,
                0,
                Event::Rejected(post.request.clone()),
            )?;
            (0, None)
        }
    };
    conn.execute(
        "UPDATE group_command SET accepted=?, body=X'' WHERE owner=? AND peer=? AND request=?",
        params![accepted, owner, peer, post.request],
    )
    .map_err(db)?;
    publish(conn, owner, &thread)?;
    Ok(job)
}
