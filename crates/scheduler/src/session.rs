//! Continuation, acceptance and history rules shared by every repository.
use super::{Journal, Record, CONFLICT, DB};
use onagents_core::wire::*;
use onagents_memory::Exchange;

pub fn eligible(task: &Task) -> bool {
    task.team.is_none() && task.sources.is_empty()
}

// Session IDs are the first task's ID. Only a session with an accepted turn
// can have follow-ups. A cancelled follow-up remains the concurrency guard,
// but its text must never enter the next prompt.
pub fn continuable(row: &TaskRow) -> bool {
    row.stage() == Stage::Accepted || (row.stage() == Stage::Cancelled && row.id != row.session_id)
}

pub fn exchange(task: &Task) -> Result<Exchange, String> {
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

pub(super) fn start(
    tx: &dyn Journal,
    cmd: &Command,
    id: u32,
) -> Result<(u32, Option<Member>), String> {
    if cmd.continue_from == 0 {
        tx.start_session(id, None)?;
        return Ok((id, None));
    }
    let prior = tx.record(cmd.continue_from)?;
    if prior.row().revision != cmd.revision || !continuable(prior.row()) {
        return Err(CONFLICT.into());
    }
    if !eligible(&prior.task) || !cmd.paths.is_empty() || cmd.team.is_some() {
        return Err("仅支持继续无附件的个人对话。处理资料或小组任务请新建任务。".into());
    }
    let session = prior.row().session_id;
    tx.start_session(id, Some((session, cmd.continue_from)))?;
    Ok((session, prior.task.member))
}

fn accept(tx: &dyn Journal, rec: &Record) -> Result<bool, String> {
    let session = rec.row().session_id;
    if !eligible(&rec.task) {
        tx.accept(session, None)?;
        return Ok(false);
    }
    let mut memory = tx.memory(session)?;
    let compacted = memory.compacted;
    memory.append(exchange(&rec.task)?);
    tx.accept(session, Some(&memory))?;
    Ok(memory.compacted > compacted)
}

pub(super) fn applied(tx: &dyn Journal, rec: &Record, op: Operation) -> Result<(), String> {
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
    tx.append(rec, kind, Step::Idle)?;
    match rec.row().stage() {
        Stage::Waiting => tx.append(rec, K::GrantRequested, Step::Idle)?,
        Stage::Running => {
            let crate::agent_loop::Decision::Invoke(step) =
                crate::agent_loop::decide(&rec.task, op == Operation::Approve)
            else {
                return Err(CONFLICT.into());
            };
            tx.append(rec, K::Invoked, step)?;
        }

        Stage::Accepted if accept(tx, rec)? => tx.append(rec, K::Compacted, Step::Idle)?,
        _ => {}
    }
    Ok(())
}
