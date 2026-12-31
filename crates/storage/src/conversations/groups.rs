//! Shared groups have one ordering authority, the Host where the group was
//! created. Each participating Host projects public IDs onto its own catalog.
//! An existing private transcript predating a share is never published.
use super::*;
use std::collections::{BTreeMap, BTreeSet};
pub(super) mod delivery;
pub(super) mod handoff;
mod posts;
pub(super) mod reading;
use delivery::{announce, publish, Event, Frame, Post};

pub const GROUP_KIND: &str = "agent-group-v1";
const OFFLINE: &str = "设备暂时离线，请等待重新连接。";
const PENDING: &str = "群里还有回复正在生成，请稍后再试。";
const GONE: &str = "这台设备已退出群组，之前的记录仍可查看。";

#[derive(Default)]
pub struct GroupDirectory {
    pub local: String,
    pub free_local_agents: BTreeSet<String>,
    pub memory_waiting: BTreeSet<String>,
    pub model_bindings: BTreeMap<String, String>,
    pub members: BTreeMap<String, AccountAgent>,
    pub online: BTreeSet<String>,
    pub devices: BTreeSet<String>,
}

impl GroupDirectory {
    /// Project authenticated public IDs first. An executing Host may add
    /// local profile aliases afterwards. A controller has no local agents.
    pub fn from_roster(roster: &AccountDirectory) -> Self {
        if !roster.ready {
            return Self::default();
        }
        let mut directory = Self {
            local: roster.local_device_id.clone(),
            ..Self::default()
        };
        for d in &roster.devices {
            directory.devices.insert(d.id.clone());
            if d.online {
                directory.online.insert(d.id.clone());
            }
            for p in &d.agents {
                if p.device_id == d.id {
                    directory
                        .members
                        .insert(format!("remote/{}", p.id), p.clone());
                }
            }
        }
        directory
    }

    pub(super) fn accepts(&self, agent: &str) -> bool {
        self.members
            .values()
            .any(|p| p.device_id == self.local && p.id == agent)
    }

    fn id_for(&self, public: &AccountAgent) -> String {
        if public.device_id == self.local {
            if let Some((id, _)) = self
                .members
                .iter()
                .find(|(_, p)| p.id == public.id && p.device_id == self.local)
            {
                return id.clone();
            }
        }
        format!("remote/{}", public.id)
    }
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS group_home(
            owner TEXT NOT NULL,thread TEXT NOT NULL,shared_since INTEGER NOT NULL,published INTEGER NOT NULL,
            PRIMARY KEY(owner,thread));
        CREATE TABLE IF NOT EXISTS group_search_scope(
            owner TEXT NOT NULL,thread TEXT NOT NULL,shared_since INTEGER NOT NULL,
            PRIMARY KEY(owner,thread));
        INSERT OR IGNORE INTO group_search_scope SELECT owner,thread,shared_since FROM group_home;
        CREATE TABLE IF NOT EXISTS group_stream(
            owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,sent INTEGER NOT NULL,
            PRIMARY KEY(owner,thread,peer));
        CREATE TABLE IF NOT EXISTS group_delivery(
            owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,position INTEGER NOT NULL,
            payload BLOB NOT NULL,retry INTEGER NOT NULL,
            PRIMARY KEY(owner,thread,peer,position));
        CREATE INDEX IF NOT EXISTS group_pending ON group_delivery(owner,retry);
        CREATE TABLE IF NOT EXISTS group_received(
            owner TEXT NOT NULL,thread TEXT NOT NULL,home TEXT NOT NULL,seen INTEGER NOT NULL,
            PRIMARY KEY(owner,thread));
        CREATE TABLE IF NOT EXISTS group_declined(
            owner TEXT NOT NULL,thread TEXT NOT NULL,revision INTEGER NOT NULL,
            PRIMARY KEY(owner,thread));
        CREATE TABLE IF NOT EXISTS group_buffer(
            owner TEXT NOT NULL,thread TEXT NOT NULL,home TEXT NOT NULL,position INTEGER NOT NULL,payload BLOB NOT NULL,
            PRIMARY KEY(owner,thread,home,position));
        CREATE TABLE IF NOT EXISTS group_post(
            owner TEXT NOT NULL,thread TEXT NOT NULL,home TEXT NOT NULL,request TEXT NOT NULL,seq INTEGER NOT NULL,
            expires INTEGER NOT NULL,PRIMARY KEY(owner,request));
        CREATE TABLE IF NOT EXISTS group_command(
            owner TEXT NOT NULL,thread TEXT NOT NULL,peer TEXT NOT NULL,request TEXT NOT NULL,body BLOB NOT NULL,
            expires INTEGER NOT NULL,accepted INTEGER,PRIMARY KEY(owner,peer,request));
        CREATE INDEX IF NOT EXISTS group_request ON group_command(owner,accepted);"
    ).map_err(db)?;
    reading::initialize(conn)?;
    handoff::initialize(conn)?;
    // A prior process may have exited between reserving a local reply and
    // completing it. The local recovery code has now made it terminal.
    let pending = conn
        .prepare(
            "SELECT owner,thread FROM group_home WHERE EXISTS(
        SELECT 1 FROM chat_messages m WHERE m.owner=group_home.owner
        AND m.thread=group_home.thread AND m.seq>published)",
        )
        .map_err(db)?
        .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
        .map_err(db)?
        .collect::<rusqlite::Result<Vec<_>>>()
        .map_err(db)?;
    let tx = conn.unchecked_transaction().map_err(db)?;
    for (owner, thread) in pending {
        publish(&tx, &owner, &thread)?;
    }
    tx.commit().map_err(db)
}

fn valid_members(g: &ChatGroup) -> bool {
    key(&g.id)
        && valid_name(&g.name)
        && (1..=16).contains(&g.agent_ids.len())
        && g.agent_ids.contains(&g.lead)
        && g.agent_ids.iter().collect::<HashSet<_>>().len() == g.agent_ids.len()
}

fn valid_controllers(g: &ChatGroup) -> bool {
    g.controllers.len() <= 8
        && g.controllers.iter().collect::<HashSet<_>>().len() == g.controllers.len()
        && g.controllers.iter().all(|id| {
            key(id) && id != &g.home_device_id && !g.participants.iter().any(|p| &p.device_id == id)
        })
}

fn invited(g: &ChatGroup, id: &str) -> bool {
    g.participants.iter().any(|p| p.device_id == id) || g.controllers.iter().any(|d| d == id)
}

fn peers(g: &ChatGroup) -> BTreeSet<String> {
    g.participants
        .iter()
        .filter(|a| a.device_id != g.home_device_id)
        .map(|a| a.device_id.clone())
        .chain(g.controllers.iter().cloned())
        .collect()
}

pub(super) fn public_id<'a>(g: &'a ChatGroup, id: &str) -> Result<&'a str, String> {
    if id.is_empty() {
        return Ok("");
    }
    g.agent_ids
        .iter()
        .zip(&g.participants)
        .find(|(member, _)| member.as_str() == id)
        .map(|(_, a)| a.id.as_str())
        .ok_or_else(|| "选择的智能体不在这个群里。".into())
}

fn member_id<'a>(g: &'a ChatGroup, id: &str) -> Result<&'a str, String> {
    if id.is_empty() {
        return Ok("");
    }
    g.agent_ids
        .iter()
        .zip(&g.participants)
        .find(|(_, a)| a.id == id)
        .map(|(member, _)| member.as_str())
        .ok_or_else(|| INVALID.into())
}

pub(super) fn busy(conn: &Connection, owner: &str, thread: &str) -> Result<bool, String> {
    conn.query_row(
        "SELECT EXISTS(SELECT 1 FROM chat_messages WHERE owner=? AND thread=? AND state IN (1,4))",
        params![owner, thread],
        |r| r.get(0),
    )
    .map_err(db)
}

fn has_new_guests(previous: &ChatGroup, group: &ChatGroup) -> bool {
    previous.archived
        || group
            .controllers
            .iter()
            .any(|id| !previous.controllers.contains(id))
        || group.participants.iter().any(|p| {
            !previous
                .participants
                .iter()
                .any(|old| old.id == p.id && old.device_id == p.device_id)
        })
}

// Read access follows membership, independently of the current writer.
// Handing off ordering must not expose pre-invite messages at the old home
// or hide the guest's entire history just because it took over ordering.
fn advance_search_scope(conn: &Connection, owner: &str, thread: &str) -> Result<(), String> {
    conn.execute(
        "INSERT INTO group_search_scope VALUES(?1,?2,coalesce(
        (SELECT max(seq) FROM chat_messages WHERE owner=?1 AND thread=?2),0))
        ON CONFLICT(owner,thread) DO UPDATE SET shared_since=max(shared_since,excluded.shared_since)",
        params![owner,thread],
    ).map_err(db)?;
    Ok(())
}

pub(super) fn save(
    conn: &Connection,
    cmd: &ConversationCommand,
    ctx: &GroupDirectory,
) -> Result<(), String> {
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    let mut group = cmd.group.clone().ok_or(INVALID)?;
    if !valid_members(&group) || *thread != format!("group/{}", group.id) {
        return Err("请输入群名并选择成员和负责人。".into());
    }
    let before = group.revision;
    let previous = if before > 0 {
        record::<ChatGroup>(conn, owner, thread)?
    } else {
        ChatGroup::default()
    };
    if previous.archived
        || (!previous.home_device_id.is_empty() && previous.home_device_id != ctx.local)
    {
        return Err("只能在调度设备上修改群组。".into());
    }
    if busy(conn, owner, thread)? || goals::active(conn, owner, thread)? {
        return Err(PENDING.into());
    }
    let shared = !previous.home_device_id.is_empty()
        || !group.controllers.is_empty()
        || group.agent_ids.iter().any(|id| id.starts_with("remote/"));
    // Never trust participant metadata supplied over IPC.
    group.archived = false;
    group.home_device_id.clear();
    group.participants.clear();
    if shared {
        if !key(&ctx.local) {
            return Err("请等待同账号设备同步完成。".into());
        }
        group.home_device_id = ctx.local.clone();
    }
    for id in &group.agent_ids {
        if !id.starts_with("remote/") {
            if !key(id) {
                return Err(INVALID.into());
            }
            let agent: ChatAgent = record(conn, owner, &format!("agent/{id}"))?;
            if shared && !agent.account_visible() {
                return Err("请移除未向同账号设备开放的智能体，或先在智能体设置中开启。".into());
            }
        }
        if shared {
            let profile = ctx
                .members
                .get(id)
                .ok_or("有成员尚未完成设备登记，请刷新后重试。")?;
            if !key(&profile.id)
                || !key(&profile.device_id)
                || !valid_name(&profile.name)
                || profile.avatar > 4
                || ctx.id_for(profile) != *id
            {
                return Err(INVALID.into());
            }
            group.participants.push(profile.clone());
        }
    }
    if !valid_controllers(&group)
        || group.controllers.iter().any(|id| {
            !ctx.devices.contains(id)
                || (!previous.controllers.contains(id) && !ctx.online.contains(id))
        })
    {
        return Err("请选择已连接、未作为群成员加入的同账号设备，最多 8 台。".into());
    }
    group.revision = before.checked_add(1).ok_or(INVALID)?;
    put(conn, owner, thread, before, group.encode_to_vec())?;
    super::group_memo::ensure_row(conn, owner, thread, if shared { &ctx.local } else { "" })?;
    if shared {
        let cutoff: u32 = conn
            .query_row(
                "SELECT coalesce(max(seq),0) FROM chat_messages WHERE owner=? AND thread=?",
                params![owner, thread],
                |r| r.get(0),
            )
            .map_err(db)?;
        // Renaming a group leaves its context intact, but a new member
        // must never receive a pre-invite prompt.
        let newly_invited = has_new_guests(&previous, &group);
        if newly_invited {
            advance_search_scope(conn, owner, thread)?;
        }
        conn.execute(
            "INSERT INTO group_home VALUES(?1,?2,?3,?3)
            ON CONFLICT(owner,thread) DO UPDATE SET shared_since=excluded.shared_since WHERE ?4",
            params![owner, thread, cutoff, newly_invited],
        )
        .map_err(db)?;
        let recipients = peers(&group);
        for peer in peers(&previous).difference(&recipients) {
            reading::forget(conn, owner, thread, peer)?;
            announce(conn, owner, thread, peer, Event::Removed(true))?;
        }
        let mut public = group.clone();
        public.lead = public_id(&group, &group.lead)?.into();
        public.agent_ids = public.participants.iter().map(|p| p.id.clone()).collect();
        for peer in &recipients {
            announce(conn, owner, thread, peer, Event::Welcome(public.clone()))?;
        }
    }
    Ok(())
}

/// A handoff reads the pinned results, never the tail of an unrelated DM
/// or a concurrently running sibling. Local and remote workers see the same
/// projection. Only the pre-goal part of the transcript is paged by time.
pub(super) fn history(
    conn: &Connection,
    cmd: &ConversationCommand,
) -> Result<Vec<ChatMessage>, String> {
    use onagents_scheduler::goals as plan;
    if cmd.action() != ConversationAction::StartGoal {
        let (mut lines, _) = read_messages(conn, &cmd.owner, &cmd.thread, 0)?;
        restrict_history(conn, &cmd.owner, &cmd.thread, &mut lines)?;
        return Ok(lines);
    }
    let goal = goals::get(conn, &cmd.owner, &cmd.thread)?.ok_or(INVALID)?;
    if !goal.revision_request.is_empty() {
        return goals::editions::previous(conn, cmd, &goal);
    }
    let index = (0..goal.steps.len())
        .find(|&i| plan::ready(&goal, i) && plan::actor(&goal, i) == Some(&cmd.target))
        .ok_or(DB)?;
    let step = &goal.steps[index];
    let mut handoff = Vec::new();
    let mut row = conn
        .prepare(
            "SELECT seq,created,author,name,avatar,body,state,target FROM chat_messages
        WHERE owner=? AND thread=? AND seq=? AND state=0 AND author<>''",
        )
        .map_err(db)?;
    let mut load = |seq| {
        row.query_row(params![cmd.owner, cmd.thread, seq], message_row)
            .map_err(db)
    };
    if let Some(help) = goal
        .consultation
        .as_ref()
        .filter(|h| h.asker as usize == index)
    {
        if help.answer_seq == 0 {
            // The helper only needs the public objective and the question.
            return Ok(vec![]);
        }
        handoff.push(load(help.answer_seq)?);
    }
    for (n, prior) in goal.steps[..index].iter().enumerate() {
        if prior.result_seq != 0
            && (n == 0 || step.requires.is_empty() || step.requires.contains(&(n as u32)))
        {
            handoff.push(load(prior.result_seq)?);
        }
    }
    let dependencies_only = step.contract.as_ref().is_some_and(|c| c.dependencies_only);
    let material = if dependencies_only {
        None
    } else {
        briefs::material(conn, &cmd.owner, &cmd.thread, &goal.id)?
    };
    let used = material.as_deref().map_or(0, |s| s.chars().count());
    let limit = 2380usize.saturating_sub(used) / handoff.len().max(1);
    for line in &mut handoff {
        line.text = onagents_memory::bounded_excerpt(&line.text, limit);
    }
    if let Some(body) = material {
        handoff.push(ChatMessage {
            author: "goal-context".into(),
            name: "目标资料".into(),
            text: body,
            ..Default::default()
        });
    }
    while handoff.len() > 16 {
        let first = handoff.remove(0);
        let end = handoff.last_mut().ok_or(DB)?;
        end.text
            .push_str(&format!("\n{}　{}", first.name, first.text));
    }
    let keep = 15usize.saturating_sub(handoff.len());
    let mut lines = Vec::new();
    if !dependencies_only && goal.objective_seq > 0 && keep > 0 {
        lines = read_messages(conn, &cmd.owner, &cmd.thread, goal.objective_seq)?.0;
        restrict_history(conn, &cmd.owner, &cmd.thread, &mut lines)?;
        lines.retain(|m| m.state() == ChatState::Posted);
        lines.drain(..lines.len().saturating_sub(keep));
    }
    lines.extend(handoff);
    Ok(lines)
}

fn restrict_history(
    conn: &Connection,
    owner: &str,
    thread: &str,
    history: &mut Vec<ChatMessage>,
) -> Result<(), String> {
    if thread.starts_with("group/") {
        if let Some(since) = conn
            .query_row(
                "SELECT shared_since FROM group_home WHERE owner=? AND thread=?",
                params![owner, thread],
                |r| r.get::<_, u32>(0),
            )
            .optional()
            .map_err(db)?
        {
            history.retain(|m| m.sequence > since && m.state() == ChatState::Posted);
        }
    }
    Ok(())
}

pub(super) fn share_goal(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &ChatGoal,
) -> Result<(), String> {
    let group = record::<ChatGroup>(conn, owner, thread)?;
    if group.home_device_id.is_empty() {
        return Ok(());
    }
    let mut progress = goal.clone();
    progress.objective_seq = 0;
    progress.execution_limits = None;
    progress.preparation_calls = None;
    if let Some(help) = &mut progress.consultation {
        help.helper_id = public_id(&group, &help.helper_id)?.into();
    }
    for step in &mut progress.steps {
        step.member_id = public_id(&group, &step.member_id)?.into();
        for item in &mut step.dispatches {
            item.member_id = public_id(&group, &item.member_id)?.into();
        }
    }
    for peer in peers(&group) {
        announce(
            conn,
            owner,
            thread,
            &peer,
            Event::Progress(progress.clone()),
        )?;
    }
    Ok(())
}

pub(super) fn publish_if_shared(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<(), String> {
    if thread.starts_with("group/") {
        publish(conn, owner, thread)?;
    }
    Ok(())
}

pub(super) fn local_submit(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    inference: bool,
    ctx: &GroupDirectory,
) -> Result<Option<ChatJob>, String> {
    let group = record::<ChatGroup>(conn, &cmd.owner, &cmd.thread)?;
    if group.archived {
        return Err(GONE.into());
    }
    if goals::active(conn, &cmd.owner, &cmd.thread)? {
        return Err(goals::ACTIVE.into());
    }
    if matches!(
        cmd.action(),
        ConversationAction::AcceptGoal | ConversationAction::ReviseGoal
    ) {
        goals::editions::control(conn, cmd, &group)?;
    }
    if !group.home_device_id.is_empty() && group.home_device_id != ctx.local {
        return posts::forward(conn, cmd, id, ctx, &group);
    }
    let job = submit_at_home(conn, cmd, id, inference, ctx, &group)?;
    publish(conn, &cmd.owner, &cmd.thread)?;
    Ok(job)
}

fn submit_at_home(
    conn: &Connection,
    cmd: &ConversationCommand,
    id: &str,
    inference: bool,
    ctx: &GroupDirectory,
    group: &ChatGroup,
) -> Result<Option<ChatJob>, String> {
    if goals::active(conn, &cmd.owner, &cmd.thread)? {
        return Err(goals::ACTIVE.into());
    }
    if matches!(
        cmd.action(),
        ConversationAction::AcceptGoal | ConversationAction::ReviseGoal
    ) {
        goals::editions::decide(conn, cmd, group, ctx)?;
        return Ok(None);
    }
    if cmd.action() == ConversationAction::StartGoal {
        goals::begin(conn, cmd, id, ctx, group)?;
        return Ok(None);
    }
    if !cmd.target.is_empty() && !group.agent_ids.contains(&cmd.target) {
        return Err("选择的智能体不在这个群里。".into());
    }
    if !cmd.target.is_empty() && busy(conn, &cmd.owner, &cmd.thread)? {
        return Err(PENDING.into());
    }
    if cmd.target.starts_with("remote/") {
        let profile = ctx.members.get(&cmd.target).ok_or(OFFLINE)?;
        let pin = group
            .participants
            .iter()
            .find(|p| p.id == profile.id)
            .ok_or(INVALID)?;
        if pin.device_id != profile.device_id {
            return Err(OFFLINE.into());
        }
        remote::send_turn(conn, cmd, id, profile)?;
        return Ok(None);
    }
    if !cmd.target.is_empty()
        && !group.home_device_id.is_empty()
        && !record::<ChatAgent>(conn, &cmd.owner, &format!("agent/{}", cmd.target))?
            .account_visible()
    {
        return Err("这个智能体未向同账号设备开放。".into());
    }
    queue(conn, cmd, inference)
}

impl ConversationStore {
    pub fn receive_group(
        &mut self,
        owner: &str,
        ctx: &GroupDirectory,
        peer: &str,
        raw: &[u8],
    ) -> Result<bool, String> {
        if !key(owner)
            || !key(peer)
            || !key(&ctx.local)
            || ctx.local == peer
            || raw.len() > 128 * 1024
        {
            return Ok(false);
        }
        let Ok(frame) = Frame::decode(raw) else {
            return Ok(false);
        };
        if !key(&frame.group) || frame.position > i64::MAX as u64 {
            return Ok(false);
        }
        let thread = format!("group/{}", frame.group);
        let tx = self.conn.transaction().map_err(db)?;
        if frame.position == 0 {
            if let Some(env) = &frame.memo {
                super::group_memo::receive_envelope(&tx, owner, &thread, peer, env, ctx)?;
                if frame.event.is_none() {
                    tx.commit().map_err(db)?;
                    return Ok(true);
                }
            }
        }
        let result = match frame.event {
            Some(Event::Handoff(signal)) if frame.position == 0 => {
                handoff::receive(&tx, owner, &thread, peer, ctx, signal)
            }
            Some(Event::Post(post)) if frame.position == 0 && post.decision == 0 => {
                posts::receive(&tx, owner, &thread, peer, ctx, post)
            }
            Some(Event::Decision(post)) if frame.position == 0 && post.is_decision() => {
                posts::receive(&tx, owner, &thread, peer, ctx, post)
            }
            Some(Event::Rejected(request)) if frame.position == 0 => {
                posts::reject(&tx, owner, &thread, peer, &request)
            }
            Some(Event::Read(receipt)) if frame.position == 0 && frame.supports_reads => {
                reading::receive(&tx, owner, &thread, peer, &ctx.local, receipt)
            }
            Some(Event::Ack(true)) if frame.position > 0 => delivery::confirm(
                &tx,
                owner,
                &thread,
                peer,
                frame.position,
                frame.supports_reads,
            ),
            Some(
                Event::Welcome(_) | Event::Message(_) | Event::Removed(true) | Event::Progress(_),
            ) if frame.position > 0 => {
                delivery::receive(&tx, owner, &thread, peer, ctx, raw, frame.position)
            }
            _ => return Ok(false),
        };
        match result {
            Ok(()) => {
                tx.commit().map_err(db)?;
                Ok(true)
            }
            Err(reason) if reason == DB => Err(reason),
            Err(_) => Ok(false),
        }
    }

    pub fn poll_groups(
        &mut self,
        owner: &str,
        ctx: &GroupDirectory,
        can_infer: bool,
    ) -> Result<Option<ChatJob>, String> {
        let tx = self.conn.transaction().map_err(db)?;
        handoff::retry(&tx, owner, ctx)?;
        delivery::retry(&tx, owner, ctx)?;
        reading::retry(&tx, owner, ctx)?;
        super::group_memo::sync_tick(&tx, owner, ctx)?;
        let job = posts::poll(&tx, owner, ctx, can_infer)?;
        tx.commit().map_err(db)?;
        Ok(job)
    }
}

#[cfg(test)]
mod tests;
