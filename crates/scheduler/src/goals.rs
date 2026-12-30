//! A deterministic budget and participant set contain a model-directed
//! division of work. The model can only describe assignments as text.
use onagents_core::wire::{ChatGoal, GoalRole, GoalState, GoalStep};
use std::collections::HashSet;

pub const MAX_OBJECTIVE: usize = 600;
pub const LIMIT_SECONDS: u32 = 1200;
const INVALID: &str = "请填写目标，并选择至少两位不同的群成员。";

pub fn start(
    id: &str,
    objective: &str,
    lead: &str,
    team: &[(String, String)],
    now: u32,
) -> Result<ChatGoal, String> {
    let objective = objective.trim();
    let leader = team
        .iter()
        .find(|(member, _)| member == lead)
        .ok_or(INVALID)?;
    if id.is_empty()
        || objective.is_empty()
        || objective.chars().count() > MAX_OBJECTIVE
        || objective.contains('\0')
        || !(2..=16).contains(&team.len())
        || team
            .iter()
            .any(|(member, name)| member.is_empty() || !onagents_core::device::valid_name(name))
        || team
            .iter()
            .map(|(member, _)| member)
            .collect::<HashSet<_>>()
            .len()
            != team.len()
    {
        return Err(INVALID.into());
    }
    let step = |(member, name): &(String, String), role: GoalRole, assignment: String| GoalStep {
        member_id: member.clone(),
        name: name.clone(),
        role: role as i32,
        assignment,
        result_seq: 0,
    };
    let mut steps = vec![step(
        leader,
        GoalRole::GoalPlan,
        "拆解目标，安排成员分工".into(),
    )];
    for (index, person) in team.iter().filter(|(m, _)| m != lead).enumerate() {
        steps.push(step(
            person,
            GoalRole::GoalContribute,
            format!(
                "按负责人给出的第 {} 项分工，用自己的专长完成一份可直接使用的成果。",
                index + 1
            ),
        ));
    }
    steps.push(step(
        leader,
        GoalRole::GoalSynthesize,
        "整合成员产出，核对目标并交付".into(),
    ));
    Ok(ChatGoal {
        id: id.into(),
        objective: objective.into(),
        steps,
        state: GoalState::GoalActive as i32,
        current: 0,
        error: String::new(),
        started: now,
        deadline: now.saturating_add(LIMIT_SECONDS),
        ..Default::default()
    })
}

pub fn prompt(goal: &ChatGoal) -> Result<String, String> {
    if goal.state() != GoalState::GoalActive {
        return Err(INVALID.into());
    }
    let index = goal.current as usize;
    let step = goal.steps.get(index).ok_or(INVALID)?;
    let instruction = match step.role() {
        GoalRole::GoalPlan => {
            let team = goal.steps.iter()
                .skip(1)
                .take(goal.steps.len().saturating_sub(2))
                .enumerate()
                .map(|(i, s)| format!("{} {}", i + 1, s.name))
                .collect::<Vec<_>>()
                .join("、");
            let count = goal.steps.len() - 2;
            format!(
                "你负责群内分工。共 {count} 位执行成员，依次是{team}。按名单给每人一项具体、互补的工作，后面的成员可以利用前面的成果。每行格式为「序号 | 任务内容」，任务各限 80 字。只输出 {count} 行，到第 {count} 行结束。最后由你汇总。"
            )
        }
        GoalRole::GoalContribute => format!(
            "你是第 {index} 位执行成员{}。你的分工是{}。请独立完成你的部分，写出新的成果，不要照抄群中原文。若负责检查，明确指出哪一句准确、哪里需要修改和修改理由。",
            step.name, step.assignment
        ),
        GoalRole::GoalSynthesize if !goal.revision_request.is_empty() => format!(
            "请按用户的修订要求修改上一版成果，直接交付修改后的完整版本，保留未要求改变的内容。只使用群里已交付的文字，不要声称重新读取文件。\n修订要求\n{}",
            goal.revision_request
        ),
        GoalRole::GoalSynthesize => String::from(
            "你负责最终交付。结合群内各人的成果，重新组织语言，核对遗漏和篇幅，严格按用户要求的视角与格式给出成品。不要照抄任一成员的发言，不要声称做过未执行的外部操作。",
        ),
    };
    let text = format!("团队目标\n{}\n\n本轮职责\n{instruction}", goal.objective);
    if text.chars().count() > 1500 {
        return Err(INVALID.into());
    }
    Ok(text)
}

pub fn complete_step(goal: &mut ChatGoal, seq: u32, reply: &str) -> Result<(), String> {
    if goal.state() != GoalState::GoalActive || reply.trim().is_empty() || seq == 0 {
        return Err(INVALID.into());
    }
    let current = goal.current as usize;
    let step = goal.steps.get_mut(current).ok_or(INVALID)?;
    if step.result_seq != 0 {
        return Err(INVALID.into());
    }
    step.result_seq = seq;
    if current == 0 {
        let mut assigned = HashSet::new();
        for line in reply.lines().take(40) {
            let Some((num, task)) = line.trim().split_once(['|', '｜']) else {
                continue;
            };
            let Ok(n) = num.trim().trim_end_matches(['.', '、']).parse::<usize>() else {
                continue;
            };
            let task = task.trim();
            if n == 0
                || n >= goal.steps.len() - 1
                || task.is_empty()
                || task.contains('\0')
                || !assigned.insert(n)
            {
                continue;
            }
            goal.steps[n].assignment = task.chars().take(160).collect();
        }
    }
    goal.current += 1;
    if goal.current as usize == goal.steps.len() {
        goal.set_state(GoalState::GoalSucceeded);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn roster() -> Vec<(String, String)> {
        [
            ("local", "编辑"),
            ("remote/one", "校对"),
            ("remote/two", "编辑"),
        ]
        .into_iter()
        .map(|(id, name)| (id.into(), name.into()))
        .collect()
    }
    #[test]
    fn model_can_assign_only_existing_slots_and_never_increase_budget() {
        let mut goal = start("g", "做一份资料", "remote/one", &roster(), 1).unwrap();
        assert_eq!(goal.deadline, 1 + LIMIT_SECONDS);
        assert_eq!(goal.steps.len(), 4);
        assert_eq!(goal.steps[0].member_id, "remote/one");
        let text = prompt(&goal).unwrap();
        assert!(text.contains("1 编辑") && text.contains("2 编辑"));
        complete_step(
            &mut goal,
            1,
            "1 | 整理材料\n2｜检查表述\n3|不应覆盖最终交付\n1|重复\n0|新增角色",
        )
        .unwrap();
        assert_eq!(goal.steps[1].member_id, "local");
        assert_eq!(goal.steps[2].member_id, "remote/two");
        assert!(prompt(&goal).unwrap().contains("整理材料"));
        complete_step(&mut goal, 2, "第一份材料").unwrap();
        assert!(prompt(&goal).unwrap().contains("检查表述"));
        complete_step(&mut goal, 3, "审阅").unwrap();
        assert_eq!(goal.steps[3].role(), GoalRole::GoalSynthesize);
        assert!(!prompt(&goal).unwrap().contains("不应覆盖最终交付"));
        complete_step(&mut goal, 4, "交付").unwrap();
        assert_eq!(goal.state(), GoalState::GoalSucceeded);
        assert!(prompt(&goal).is_err());
        assert!(complete_step(&mut goal, 5, "重复").is_err());
    }
    #[test]
    fn bounded_team_and_prompts_have_a_deterministic_fallback() {
        let roster = roster();
        assert!(start("g", "t", "local", &roster[..1], 12).is_err());
        assert!(start("g", "t", "unknown", &roster, 12).is_err());
        assert!(start(
            "g",
            "t",
            "local",
            &[roster[0].clone(), roster[0].clone()],
            12
        )
        .is_err());
        assert!(start("g", &"字".repeat(601), "local", &roster, 12).is_err());
        let members: Vec<_> = (0..16).map(|i| (i.to_string(), "甲".repeat(24))).collect();
        let mut run = start("g", &"字".repeat(600), "1", &members, 12).unwrap();
        assert!(prompt(&run).unwrap().chars().count() <= 1500);
        complete_step(&mut run, 1, "请依次按照各自专长执行").unwrap();
        assert!(prompt(&run).unwrap().contains("第 1 项分工"));
        assert_eq!(run.steps.len(), 17);
    }
}
