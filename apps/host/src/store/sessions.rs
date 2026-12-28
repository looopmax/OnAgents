//! The event stream indexes immutable facts. Record snapshots, receipts,
//! cursor updates and the context projection share the Host writer's transaction.
use super::*;
use crate::context::{Exchange, Memory};

pub(super) fn migrate(conn: &Connection) -> Result<(), String> {
    let tx = conn.unchecked_transaction().map_err(db)?;
    tx.execute_batch(
        "CREATE TABLE sessions(
           id INTEGER PRIMARY KEY, latest_task INTEGER NOT NULL,
           sequence INTEGER NOT NULL DEFAULT 0, accepted INTEGER NOT NULL DEFAULT 0,
           compacted INTEGER NOT NULL DEFAULT 0, memory BLOB);
         CREATE TABLE session_events(
           session_id INTEGER NOT NULL, seq INTEGER NOT NULL,
           task_id INTEGER NOT NULL, revision INTEGER NOT NULL, kind INTEGER NOT NULL,
           step INTEGER NOT NULL, created INTEGER NOT NULL, attempt INTEGER NOT NULL,
           draft INTEGER NOT NULL, PRIMARY KEY(session_id,seq)) WITHOUT ROWID;
         INSERT INTO sessions(id,latest_task,sequence,accepted)
           SELECT id,id,1,CASE WHEN stage=3 THEN 1 ELSE 0 END FROM tasks;
         PRAGMA user_version=3;",
    )
    .map_err(db)?;
    // One independent session for each pre-v3 task. Keep the old binary data
    // intact and record an import, rather than synthesizing a false history.
    tx.execute(
        "INSERT INTO session_events SELECT id,1,id,0,?,0,?,0,0 FROM tasks",
        params![SessionEventKind::Imported as i32, now()],
    )
    .map_err(db)?;
    tx.commit().map_err(db)
}

pub(super) fn eligible(task: &Task) -> bool {
    task.team.is_none() && task.sources.is_empty()
}

// Session IDs are the first task's ID. Only a session with an accepted turn
// can have follow-ups. A cancelled follow-up remains the concurrency guard,
// but its text must never enter the next prompt.
fn continuable(row: &TaskRow) -> bool {
    row.stage() == Stage::Accepted || (row.stage() == Stage::Cancelled && row.id != row.session_id)
}

fn exchange(task: &Task) -> Result<Exchange, String> {
    let draft = task.drafts.last().ok_or(DB)?;
    let mut user = crate::agent_loop::goal(task)?;
    if !draft.instruction.is_empty() {
        user.push_str("\n最终修改要求：");
        user.push_str(&draft.instruction);
    }
    Ok(Exchange {
        task: task.row.as_ref().ok_or(DB)?.id,
        user,
        assistant: draft.text.clone(),
    })
}

fn save_memory(conn: &Connection, session: u32, memory: &Memory) -> Result<(), String> {
    let data = serde_json::to_vec(memory).map_err(|_| DB)?;
    conn.execute(
        "UPDATE sessions SET memory=?,compacted=? WHERE id=?",
        params![data, memory.compacted, session],
    )
    .map_err(db)?;
    Ok(())
}

fn accepted_exchange(conn: &Connection, session: u32, task: u32) -> Result<Exchange, String> {
    let saved = record(conn, task)?;
    if saved.row().session_id != session
        || saved.row().stage() != Stage::Accepted
        || !eligible(&saved.task)
    {
        return Err(DB.into());
    }
    exchange(&saved.task)
}

// At most seven indexed reads, including the first excerpt. Check content as
// well as IDs so a corrupt cache cannot splice in part of another session.
fn matches_sources(conn: &Connection, session: u32, memory: &Memory) -> bool {
    memory
        .excerpts
        .iter()
        .all(|e| accepted_exchange(conn, session, e.task).is_ok_and(|s| s.abbreviated() == *e))
        && memory
            .recent
            .iter()
            .all(|e| accepted_exchange(conn, session, e.task).is_ok_and(|s| s == *e))
}

/// A projection is a cache, never the source of truth. v1/v2 imports,
/// unreadable projections or mismatched session identities are rebuilt
/// from accepted records, without replaying commands or model invocations.
pub(super) fn memory(conn: &Connection, session: u32) -> Result<Memory, String> {
    let (accepted, compacted, bytes): (u32, u32, Option<Vec<u8>>) = conn
        .query_row(
            "SELECT accepted,compacted,memory FROM sessions WHERE id=?",
            [session],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .map_err(db)?;
    if accepted == 0 {
        return Ok(Memory::default());
    }
    if let Some(value) = bytes
        .as_deref()
        .and_then(|b| serde_json::from_slice::<Memory>(b).ok())
        .filter(|m| m.consistent(session, accepted, compacted))
        .filter(|m| matches_sources(conn, session, m))
    {
        return Ok(value);
    }
    // An imported, unfinished task may later also have a Finished event.
    // Project each task only once. A pending acceptance hasn't incremented
    // the counter yet, so the new turn is appended exactly once by project().
    let mut stmt = conn
        .prepare(
            "SELECT e.task_id FROM session_events e JOIN tasks t ON t.id=e.task_id
         WHERE e.session_id=? AND e.kind IN (?,?) AND t.stage=?
         GROUP BY e.task_id ORDER BY MIN(e.seq) LIMIT ?",
        )
        .map_err(db)?;
    let ids = stmt
        .query_map(
            params![
                session,
                SessionEventKind::Imported as i32,
                SessionEventKind::Finished as i32,
                Stage::Accepted as i32,
                accepted
            ],
            |r| r.get::<_, u32>(0),
        )
        .map_err(db)?;
    let mut result = Memory::default();
    for id in ids {
        result.append(accepted_exchange(conn, session, id.map_err(db)?)?);
    }
    if !result.consistent(session, accepted, result.compacted) {
        return Err(DB.into());
    }
    save_memory(conn, session, &result)?;
    Ok(result)
}

fn project(conn: &Connection, session: u32, task: &Task) -> Result<bool, String> {
    let mut memory = memory(conn, session)?;
    let compacted = memory.compacted;
    memory.append(exchange(task)?);
    save_memory(conn, session, &memory)?;
    Ok(memory.compacted > compacted)
}

pub(super) fn start(
    conn: &Connection,
    cmd: &Command,
    id: u32,
) -> Result<(u32, Option<Member>), String> {
    if cmd.continue_from == 0 {
        conn.execute(
            "INSERT INTO sessions(id,latest_task) VALUES(?,?)",
            params![id, id],
        )
        .map_err(db)?;
        return Ok((id, None));
    }
    let prior = record(conn, cmd.continue_from)?;
    if prior.row().revision != cmd.revision || !continuable(prior.row()) {
        return Err(CONFLICT.into());
    }
    if !eligible(&prior.task) || !cmd.paths.is_empty() || cmd.team.is_some() {
        return Err("仅支持继续无附件的个人对话。处理资料或小组任务请新建任务。".into());
    }
    let session = prior.row().session_id;
    let changed = conn
        .execute(
            "UPDATE sessions SET latest_task=? WHERE id=? AND latest_task=?",
            params![id, session, cmd.continue_from],
        )
        .map_err(db)?;
    if changed != 1 {
        return Err("会话已有后续内容，请从最新任务继续。".into());
    }
    Ok((session, prior.task.member))
}

pub(super) fn append(
    conn: &Connection,
    rec: &Record,
    kind: SessionEventKind,
    step: Step,
) -> Result<(), String> {
    let row = rec.row();
    let seq: u32 = conn.query_row(
        "UPDATE sessions SET sequence=sequence+1 WHERE id=? AND latest_task=? RETURNING sequence",
        params![row.session_id,row.id], |r|r.get(0)).map_err(db)?;
    conn.execute(
        "INSERT INTO session_events(session_id,seq,task_id,revision,kind,step,created,attempt,draft)
         VALUES(?,?,?,?,?,?,?,?,?)",
        params![row.session_id,seq,row.id,row.revision,kind as i32,step as i32,now(),rec.task.attempts,rec.task.drafts.len()]
    ).map_err(db)?;
    Ok(())
}

pub(super) fn applied(conn: &Connection, rec: &Record, op: Operation) -> Result<(), String> {
    use SessionEventKind as K;
    let kind = match op {
        Operation::Start => K::Started,
        Operation::SubmitInput => K::Answered,
        Operation::Approve => K::GrantAllowed,
        Operation::Decline => K::GrantDenied,
        Operation::Retry => K::Resumed,
        Operation::Revise => K::RevisionRequested,
        Operation::Accept => K::Finished,
        Operation::Cancel => K::Stopped,
        _ => return Err(CONFLICT.into()),
    };
    append(conn, rec, kind, Step::Idle)?;
    match rec.row().stage() {
        Stage::Waiting => append(conn, rec, K::GrantRequested, Step::Idle)?,
        Stage::Running => {
            let crate::agent_loop::Decision::Invoke(step) =
                crate::agent_loop::decide(&rec.task, op == Operation::Approve)
            else {
                return Err(CONFLICT.into());
            };
            append(conn, rec, K::Invoked, step)?;
        }
        Stage::Accepted => {
            let session = rec.row().session_id;
            if eligible(&rec.task) && project(conn, session, &rec.task)? {
                append(conn, rec, K::Compacted, Step::Idle)?;
            }
            conn.execute(
                "UPDATE sessions SET accepted=accepted+1 WHERE id=?",
                [session],
            )
            .map_err(db)?;
        }
        _ => {}
    }
    Ok(())
}

pub(super) fn view(conn: &Connection, task: &Task) -> Result<SessionView, String> {
    let row = task.row.as_ref().ok_or(DB)?;
    let mut view = conn
        .query_row(
            "SELECT id,latest_task,accepted,compacted,sequence FROM sessions WHERE id=?",
            [row.session_id],
            |r| {
                Ok(SessionView {
                    id: r.get(0)?,
                    latest_task: r.get(1)?,
                    accepted_turns: r.get(2)?,
                    compacted_turns: r.get(3)?,
                    sequence: r.get(4)?,
                    ..Default::default()
                })
            },
        )
        .map_err(db)?;
    view.can_continue = eligible(task) && continuable(row) && row.id == view.latest_task;
    let mut query = conn
        .prepare(
            "SELECT seq,task_id,revision,kind,step,created,attempt,draft FROM session_events
         WHERE session_id=? ORDER BY seq DESC LIMIT 32",
        )
        .map_err(db)?;
    view.recent_events = query
        .query_map([row.session_id], |r| {
            Ok(SessionEvent {
                sequence: r.get(0)?,
                task_id: r.get(1)?,
                revision: r.get(2)?,
                kind: r.get(3)?,
                step: r.get(4)?,
                created: r.get(5)?,
                attempt: r.get(6)?,
                draft_version: r.get(7)?,
            })
        })
        .map_err(db)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(db)?;
    view.recent_events.reverse();
    Ok(view)
}
