//! Durable task and grant transitions inside one command transaction.
use super::{checked, session, Conditions, Effect, Journal, Record, CONFLICT, DB};
use onagents_core::{agent_ui, wire::*};
use onagents_memory::Memory;
use onagents_tools::FileAccess;

fn start(tx: &dyn Journal, files: &dyn FileAccess, cmd: &Command) -> Result<Record, String> {
    let team = cmd.team.as_ref().map(|t| tx.idle_team(t)).transpose()?;
    if team.is_some() && cmd.paths.is_empty() {
        return Err("请为小组选择需要核对的资料。".into());
    }
    if let Some(policy) = &cmd.tools {
        if team.is_some()
            || (!policy.calculation && !policy.documents)
            || policy.documents == cmd.paths.is_empty()
        {
            return Err("请为个人任务选择有效的工具和资料范围。".into());
        }
    }
    let default_member = match &team {
        Some(t) => t.editor.clone().ok_or(DB)?,
        None => tx.member()?.ok_or("请先创建本机成员。")?,
    };
    let paths = if cmd.paths.is_empty() {
        vec![]
    } else {
        onagents_tools::inspect_selection(files, &cmd.paths)?
    };
    let selected = tx.next_id()?;
    let (session_id, previous) = session::start(tx, cmd, selected)?;
    let member = previous.unwrap_or(default_member);
    let task = Task {
        execution_device: Some(tx.device()?),
        tools: cmd.tools,
        interaction: cmd.request_input.then(Interaction::default),
        row: Some(TaskRow {
            id: selected,
            session_id,
            goal: checked(&cmd.text, 1500, "任务目标")?,
            created: tx.now(),
            member_name: member.name.clone(),
            team_id: team.as_ref().map_or(0, |t| t.id),
            team_name: team.as_ref().map(|t| t.name.clone()).unwrap_or_default(),
            ..Default::default()
        }),
        member: Some(member),
        team,
        sources: paths
            .iter()
            .map(|s| Source {
                path: s.path.clone(),
                bytes: s.size as u32,
            })
            .collect(),
        ..Default::default()
    };
    Ok(Record {
        task,
        files: paths,
        spent_ms: 0,
        context: Memory::default(),
    })
}

pub(super) fn apply(
    tx: &dyn Journal,
    files: &dyn FileAccess,
    cmd: &Command,
    op: Operation,
    env: Conditions,
) -> Result<(u32, Effect), String> {
    let mut rec = if op == Operation::Start {
        env.can_run.as_ref().map_err(Clone::clone)?;
        start(tx, files, cmd)?
    } else {
        let current = tx.record(cmd.task_id)?;
        if cmd.revision != current.row().revision {
            return Err(CONFLICT.into());
        }
        current
    };
    let mut effect = Effect::None;
    let stage = rec.row().stage();
    match op {
        Operation::Start => rec.schedule(false)?,
        Operation::SubmitInput if stage == Stage::NeedsInput => {
            let interaction = rec.task.interaction.as_mut().ok_or(DB)?;
            if interaction.response.is_some() {
                return Err(CONFLICT.into());
            }
            let surface = interaction.surface.as_ref().ok_or(DB)?;
            let event = cmd.ui_event.as_ref().ok_or(CONFLICT)?;
            interaction.response = Some(agent_ui::validate(surface, event)?);
            rec.verify_sources(files)?;
            rec.schedule(false)?;
        }
        Operation::Decline if stage == Stage::Waiting => rec.transition(Stage::Declined),
        Operation::Approve if stage == Stage::Waiting => rec.schedule(true)?,
        Operation::Retry if matches!(stage, Stage::Interrupted | Stage::Declined) => {
            rec.verify_sources(files)?;
            rec.schedule(false)?;
        }
        Operation::Revise | Operation::Accept if stage == Stage::Review => {
            if cmd.draft_version != rec.task.drafts.len() as u32 {
                return Err("只能修改或验收最新版本。".into());
            }
            if op == Operation::Accept {
                rec.task.error.clear();
                rec.transition(Stage::Accepted);
            } else {
                rec.verify_sources(files)?;
                rec.task.instruction = checked(&cmd.text, 800, "修改意见")?;
                rec.schedule(false)?;
            }
        }
        Operation::Cancel
            if matches!(
                stage,
                Stage::Waiting
                    | Stage::NeedsInput
                    | Stage::Running
                    | Stage::Review
                    | Stage::Interrupted
                    | Stage::Declined
            ) =>
        {
            rec.transition(Stage::Cancelled);
            if stage == Stage::Running {
                effect = Effect::Cancel;
            }
        }
        _ => return Err(CONFLICT.into()),
    }

    let selected = rec.row().id;
    tx.save(&rec)?;
    session::applied(tx, &rec, op)?;
    if rec.row().stage() == Stage::Running {
        env.can_run?;
        if env.busy != 0 || env.installing {
            return Err("本机正在工作，请稍后再试。".into());
        }
        rec.context = tx.memory(rec.row().session_id)?;
        effect = Effect::Run(Box::new(rec));
    }
    Ok((selected, effect))
}
