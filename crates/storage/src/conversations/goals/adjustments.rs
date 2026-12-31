//! Manual intervention is pinned to a single observed run. Pausing retires
//! every remaining reservation. No model work starts during this transaction.
use super::*;

const MOVED: &str = "进度或群成员已变化，请核对最新分工。";
const PAUSED: &str = "协作已暂停，已交付的步骤保留。";
const LIMIT: &str = "本目标已恢复三次，请核对现有成果后提交新目标。";

pub(in crate::conversations) fn adjust(
    conn: &Connection,
    cmd: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<(), String> {
    let change = cmd.adjustment.as_ref().ok_or(INVALID)?;
    let owner = &cmd.owner;
    let thread = &cmd.thread;
    let group = record::<ChatGroup>(conn, owner, thread)?;
    let mut goal = load_run(conn, owner, thread)?;
    if !thread.starts_with("group/")
        || group.archived
        || goal.accepted
        || cmd.goal_id != goal.id
        || goal.group_revision != group.revision
        || goal.generation == 0
        || change.generation != goal.generation
        || (!group.home_device_id.is_empty() && group.home_device_id != dir.local)
    {
        return Err(MOVED.into());
    }
    let note = if change.resume {
        if (!goal.paused && goal.state() != GoalState::GoalFailed)
            || groups::busy(conn, owner, thread)?
        {
            return Err(MOVED.into());
        }
        if !change.confirm_cost {
            return Err("请先确认后续模型调用可能产生费用。".into());
        }
        if goal.resumes >= 3 {
            return Err(LIMIT.into());
        }
        if change.confirm_limits != change.execution_limits.is_some() {
            return Err("请明确确认调整后的执行预算。".into());
        }
        if let Some(limits) = &change.execution_limits {
            admission::validate(limits)?;
            if limits.calls <= admission::calls(&goal) {
                return Err("调用上限须大于已使用次数。".into());
            }
            goal.execution_limits = Some(limits.clone());
        } else if goal.execution_limits.is_some() && goal.error.starts_with(admission::BUDGET_PAUSE)
        {
            return Err("请核对并确认新的次数、时限及费用上限。".into());
        }
        let mut note = String::from("继续协作 · 保留已完成步骤");
        if change.step != 0 {
            let index = (change.step - 1) as usize;
            if goal.steps.first().is_none_or(|s| s.result_seq == 0) {
                return Err(MOVED.into());
            }
            let step = goal.steps.get_mut(index).ok_or(MOVED)?;
            if step.role() != GoalRole::GoalContribute
                || step.result_seq != 0
                || step.pending_seq != 0
                || (change.assignment.is_empty()
                    && change.target.is_empty()
                    && change.contract.is_none())
                || change
                    .contract
                    .as_ref()
                    .is_some_and(|c| !plan::valid_contract(c))
                || goal
                    .consultation
                    .as_ref()
                    .is_some_and(|h| h.asker as usize == index)
                || !valid_text(&change.assignment, 160)
            {
                return Err(MOVED.into());
            }
            let previous_member = step.member_id.clone();
            let previous_name = step.name.clone();
            if !change.target.is_empty() {
                if !group.agent_ids.contains(&change.target) {
                    return Err(MOVED.into());
                }
                let name = if change.target.starts_with("remote/") {
                    available(&group, dir, &change.target)
                        .ok_or(UNAVAILABLE)?
                        .name
                        .clone()
                } else {
                    let a = record::<ChatAgent>(conn, owner, &format!("agent/{}", change.target))?;
                    if !group.home_device_id.is_empty() && !a.account_visible() {
                        return Err(UNAVAILABLE.into());
                    }
                    member(&a)?.name.clone()
                };
                step.member_id = change.target.clone();
                step.name = name;
            }
            let assignment = change.assignment.trim();
            if !assignment.is_empty() {
                step.assignment = assignment.to_owned();
            }
            if let Some(contract) = &change.contract {
                step.contract = Some(contract.clone());
            }
            note = format!("调整第 {} 步 · {}", change.step, step.assignment);
            if previous_member != step.member_id {
                note.push_str(&format!("\n重新分派：{} → {}", previous_name, step.name));
            }
            if let Some(contract) = &step.contract {
                let inputs = if contract.dependencies_only {
                    "仅目标与前置产物"
                } else {
                    "含可用群聊与已批准资料"
                };
                note.push_str(&format!(
                    "\n输入范围：{inputs}\n完成条件：{}",
                    contract.completion
                ));
            }
        } else if !change.target.is_empty()
            || !change.assignment.is_empty()
            || change.contract.is_some()
        {
            return Err(INVALID.into());
        }
        if goal.error.contains("外部费用未知")
            && goal
                .execution_limits
                .as_ref()
                .is_some_and(|l| l.external_usd_cents.is_some())
            && goal
                .steps
                .iter()
                .enumerate()
                .find(|(_, s)| s.result_seq == 0)
                .and_then(|(i, _)| plan::actor(&goal, i))
                .is_some_and(|id| !dir.free_local_agents.contains(id))
        {
            return Err(
                "当前目标仍使用未知价格的执行端。请改用本机模型或明确改为允许未知价格。".into(),
            );
        }
        if goal.state() == GoalState::GoalFailed {
            admission::admit(conn, owner, thread)?;
        }
        admission::bind(conn, owner, thread, &group, dir)?;
        goal.set_state(GoalState::GoalActive);
        goal.resumes += 1;
        goal.paused = false;
        goal.error.clear();
        goal.deadline = now().saturating_add(
            goal.execution_limits
                .as_ref()
                .map_or(plan::LIMIT_SECONDS, |l| l.seconds),
        );
        note
    } else {
        if goal.paused
            || goal.state() != GoalState::GoalActive
            || goal.resumes >= 3
            || change.confirm_cost
            || change.confirm_limits
            || change.execution_limits.is_some()
            || change.step != 0
            || !change.target.is_empty()
            || !change.assignment.is_empty()
            || change.contract.is_some()
        {
            return Err(if goal.resumes >= 3 { LIMIT } else { MOVED }.into());
        }
        // The model may have finished after the UI snapshot, before the
        // scheduler's next tick. Do not turn that finished step into a retry.
        for s in goal.steps.iter().filter(|s| s.pending_seq != 0) {
            let pending:bool=conn.query_row(
                "SELECT EXISTS(SELECT 1 FROM chat_messages WHERE owner=? AND thread=? AND seq=? AND state IN (1,4))",
                params![owner,thread,s.pending_seq],|r|r.get(0)
            ).map_err(db)?;
            if !pending {
                return Err(MOVED.into());
            }
        }
        cancel_pending(conn, owner, thread, &mut goal, PAUSED)?;
        conn.execute(
            "DELETE FROM goal_material WHERE owner=? AND thread=? AND goal_id=?",
            params![owner, thread, goal.id],
        )
        .map_err(db)?;
        goal.paused = true;
        goal.error = PAUSED.into();
        String::from(PAUSED)
    };
    goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
    conn.execute(
        "INSERT INTO chat_messages(owner,thread,created,body) VALUES(?,?,?,?)",
        params![owner, thread, now(), note],
    )
    .map_err(db)?;
    groups::publish_if_shared(conn, owner, thread)?;
    persist(conn, owner, thread, &goal, true, 0)
}
