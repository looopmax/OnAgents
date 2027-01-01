//! A deterministic budget and participant set contain a model-directed
//! division of work. The model can only describe assignments as text.
use onagents_core::wire::{
    ChatGoal, GoalConsultation, GoalRole, GoalState, GoalStep, GoalStepContract,
};
use std::collections::HashSet;

pub const MAX_OBJECTIVE: usize = 600;
pub const LIMIT_SECONDS: u32 = 1200;
pub const MAX_COMPLETION: usize = 96;

pub fn valid_contract(contract: &GoalStepContract) -> bool {
    !contract.completion.trim().is_empty()
        && !contract.completion.contains(['\0', '\r', '\n'])
        && contract.completion.chars().count() <= MAX_COMPLETION
}

fn contract(role: GoalRole) -> GoalStepContract {
    GoalStepContract {
        dependencies_only: false,
        completion: match role {
            GoalRole::GoalPlan => "每位执行成员都有一项分工，依赖只指向更早的步骤。",
            GoalRole::GoalContribute => "提交这项分工的具体成果，供下一步直接核对和使用。",
            GoalRole::GoalSynthesize => "整合各成员的交付物，按团队目标规定的格式给出完整成品。",
        }
        .into(),
    }
}
const INVALID: &str = "请填写目标，并选择有效且不重复的群成员。";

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
        || !(1..=16).contains(&team.len())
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
        contract: Some(contract(role)),
        assignment,
        result_seq: 0,
        ..Default::default()
    };
    let mut steps = Vec::with_capacity(team.len() + 1);
    if team.len() == 1 {
        // Use the same terminal step as a team, including revisions and acceptance.
        let mut delivery = step(
            leader,
            GoalRole::GoalSynthesize,
            "独立完成目标并交付".into(),
        );
        delivery.contract = Some(GoalStepContract {
            dependencies_only: false,
            completion: "按用户指定的语言和格式交付完整成果。".into(),
        });
        steps.push(delivery);
    } else {
        steps.push(step(
            leader,
            GoalRole::GoalPlan,
            "拆解目标，安排成员分工".into(),
        ));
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
    }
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

/// Empty dependencies are the v18 serial policy. The only new edges a
/// model can specify point backwards to existing members. No cycles.
pub fn ready(goal: &ChatGoal, index: usize) -> bool {
    let Some(step) = goal.steps.get(index) else {
        return false;
    };
    if goal.state() != GoalState::GoalActive
        || goal.paused
        || step.result_seq != 0
        || step.pending_seq != 0
    {
        return false;
    }
    if index == 0 {
        return true;
    }
    if step.role() == GoalRole::GoalSynthesize || step.requires.is_empty() {
        return goal.steps[..index].iter().all(|s| s.result_seq != 0);
    }
    goal.steps[0].result_seq != 0
        && step
            .requires
            .iter()
            .all(|&n| (n as usize) < index && goal.steps[n as usize].result_seq != 0)
}

pub fn actor(goal: &ChatGoal, index: usize) -> Option<&str> {
    let step = goal.steps.get(index)?;
    if let Some(help) = goal
        .consultation
        .as_ref()
        .filter(|h| h.asker as usize == index && h.answer_seq == 0)
    {
        return Some(&help.helper_id);
    }
    Some(&step.member_id)
}

pub fn prompt(goal: &ChatGoal) -> Result<String, String> {
    prompt_for(goal, goal.current as usize)
}

pub fn prompt_for(goal: &ChatGoal, index: usize) -> Result<String, String> {
    if !ready(goal, index) {
        return Err(INVALID.into());
    }
    let step = &goal.steps[index];
    let mut instruction=match step.role() {
        GoalRole::GoalPlan => {
            let team = goal.steps.iter().skip(1)
                .take(goal.steps.len().saturating_sub(2)).enumerate()
                .map(|(i,s)|format!("{} {}",i+1,s.name)).collect::<Vec<_>>().join("、");
            let count=goal.steps.len()-2;
            format!("你负责群内分工。共 {count} 位执行成员，依次是{team}。按名单给每人一项具体、互补的工作，每行写「序号 | 依赖序号 | 任务内容 | 输入范围 | 完成条件」。独立任务的依赖写 0，其他依赖用较小序号并以逗号分隔。输入范围填「前置产物」或「群内上下文」。完成条件写可核对的交付物。任务和条件各限 40 字。只输出 {count} 行。最后由你汇总。")
        }
        GoalRole::GoalContribute => format!("你是第 {index} 位执行成员{}。你的分工是{}。请独立完成你的部分，写出新的成果，不要照抄群中原文。若负责检查，明确指出哪一句准确、哪里需要修改和修改理由。",step.name,step.assignment),
        GoalRole::GoalSynthesize if !goal.revision_request.is_empty()=>format!(
            "请按用户的修订要求修改上一版成果，直接交付修改后的完整版本，保留未要求改变的内容。只使用群里已交付的文字，不要声称重新读取文件。\n修订要求\n{}",goal.revision_request),
        GoalRole::GoalSynthesize if goal.steps.len() == 1 => String::from("你负责最终交付。请独立完成用户目标，直接给出成果。没有依据的内容请明确说明，不要声称做过未执行的外部操作。"),
        GoalRole::GoalSynthesize=>String::from("你负责最终交付。结合群内各人的成果，重新组织语言，核对遗漏和篇幅，严格按用户要求的视角与格式给出成品。不要照抄任一成员的发言，不要声称做过未执行的外部操作。"),
    };
    if let Some(contract) = &step.contract {
        instruction.push_str(&format!("\n本步完成条件：{}", contract.completion));
    }
    if let Some(help) = goal
        .consultation
        .as_ref()
        .filter(|h| h.asker as usize == index)
    {
        if help.answer_seq == 0 {
            instruction = format!(
                "{}在群内向你求助。请只答复这个问题，给出依据。不要继续转发或委派。\n{}",
                step.name, help.question
            );
        } else {
            instruction.push_str(&format!(
                "\n你提出的问题是「{}」。请结合群中同伴答复完成原分工，直接交付，不再转问。",
                help.question
            ));
        }
    } else if goal.allow_consult
        && goal.consultation.is_none()
        && step.role() == GoalRole::GoalContribute
    {
        let others = goal
            .steps
            .iter()
            .take(goal.steps.len() - 1)
            .enumerate()
            .filter(|(_, s)| s.member_id != step.member_id)
            // Names are hints. The stable roster number is the address.
            // Keep space for the full objective and the user's assignment.
            .map(|(i, s)| format!("{i} {}", s.name.chars().take(12).collect::<String>()))
            .collect::<Vec<_>>()
            .join("、");
        instruction.push_str(&format!("\n如确需同伴帮助，可改为只回复一行「求助 | 同伴序号 | 具体问题」。仅一次，问题不超过 160 字。可选同伴为{others}。"));
    }
    let text = format!("团队目标\n{}\n\n本轮职责\n{instruction}", goal.objective);
    if text.chars().count() > 1500 {
        return Err(INVALID.into());
    }
    Ok(text)
}

fn assign(goal: &mut ChatGoal, reply: &str) {
    let mut assigned = HashSet::new();
    for line in reply.lines().take(40) {
        let Some((num, body)) = line.trim().split_once(['|', '｜']) else {
            continue;
        };
        let Ok(n) = num.trim().trim_end_matches(['.', '、']).parse::<usize>() else {
            continue;
        };
        if n == 0 || n >= goal.steps.len() - 1 || assigned.contains(&n) {
            continue;
        }
        let mut dependencies = vec![];
        let mut task = body.trim();
        if let Some((numbers, rest)) = task.split_once(['|', '｜']) {
            let parsed = numbers
                .split([',', '，', '、'])
                .map(|s| s.trim().parse::<usize>())
                .collect::<Result<Vec<_>, _>>();
            if let Ok(items) = parsed {
                if items.len() > n || items.iter().any(|&v| v >= n) {
                    continue;
                }
                dependencies = items.into_iter().map(|i| i as u32).collect();
                dependencies.sort_unstable();
                dependencies.dedup();
                task = rest.trim();
            }
        }
        if task.is_empty() || task.contains('\0') {
            continue;
        }
        // Parse the optional right-hand columns first so pipes in an older
        // free-form assignment still belong to that assignment.
        let mut fields = task.rsplitn(3, ['|', '｜']).map(str::trim);
        let completion = fields.next().unwrap_or_default();
        let contract = match (fields.next(), fields.next()) {
            (Some(scope @ ("前置产物" | "群内上下文")), Some(assignment)) => {
                let contract = GoalStepContract {
                    dependencies_only: scope == "前置产物",
                    completion: completion.into(),
                };
                if assignment.is_empty() || !valid_contract(&contract) {
                    continue;
                }
                task = assignment;
                contract
            }
            _ => {
                let subject: String = task.chars().take(64).collect();
                GoalStepContract {
                    dependencies_only: false,
                    completion: format!("提交「{subject}」的具体成果，供下一步核对。"),
                }
            }
        };
        goal.steps[n].contract = Some(contract);
        assigned.insert(n);
        goal.steps[n].assignment = task.chars().take(160).collect();
        goal.steps[n].requires = dependencies;
    }
}

fn consultation(goal: &ChatGoal, index: usize, seq: u32, reply: &str) -> Option<GoalConsultation> {
    if !goal.allow_consult
        || goal.consultation.is_some()
        || goal.steps[index].role() != GoalRole::GoalContribute
    {
        return None;
    }
    let raw = reply.trim();
    if raw.contains(['\r', '\n', '\0']) {
        return None;
    }
    let mut parts = raw.splitn(3, ['|', '｜']).map(str::trim);
    if parts.next()? != "求助" {
        return None;
    }
    let helper = parts.next()?.parse::<usize>().ok()?;
    let question = parts.next()?;
    let target = goal.steps.get(helper)?;
    if helper >= goal.steps.len() - 1
        || target.member_id == goal.steps[index].member_id
        || question.is_empty()
        || question.chars().count() > 160
    {
        return None;
    }
    Some(GoalConsultation {
        asker: index as u32,
        helper_id: target.member_id.clone(),
        question: question.into(),
        question_seq: seq,
        answer_seq: 0,
    })
}

pub fn complete_at(goal: &mut ChatGoal, index: usize, seq: u32, reply: &str) -> Result<(), String> {
    let step = goal.steps.get(index).ok_or(INVALID)?;
    if goal.state() != GoalState::GoalActive
        || goal.paused
        || reply.trim().is_empty()
        || seq == 0
        || step.result_seq != 0
        || (step.pending_seq != 0 && step.pending_seq != seq)
        || (step.pending_seq == 0 && !ready(goal, index))
    {
        return Err(INVALID.into());
    }
    goal.steps[index].pending_seq = 0;
    if let Some(help) = goal
        .consultation
        .as_mut()
        .filter(|h| h.asker as usize == index && h.answer_seq == 0)
    {
        help.answer_seq = seq;
        return Ok(());
    }
    if let Some(help) = consultation(goal, index, seq, reply) {
        goal.consultation = Some(help);
        return Ok(());
    }
    goal.steps[index].result_seq = seq;
    if goal.steps[index].role() == GoalRole::GoalPlan {
        assign(goal, reply);
    }
    goal.current = goal.steps.iter().take_while(|s| s.result_seq != 0).count() as u32;
    if goal.current as usize == goal.steps.len() {
        goal.set_state(GoalState::GoalSucceeded);
    }
    Ok(())
}

pub fn complete_step(goal: &mut ChatGoal, seq: u32, reply: &str) -> Result<(), String> {
    complete_at(goal, goal.current as usize, seq, reply)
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
    fn dependencies_cannot_inject_slots_cycles_or_extra_model_calls() {
        let mut goal = start("g", "目标", "local", &roster(), 1).unwrap();
        complete_at(&mut goal, 0, 10, "1 | 1 | 自己\n1 | 0 | 完成\n1 | 0 | 重复\n2 | 1,2 | 环\n3 | 0 | 覆盖汇总\n2 | 9 | 越界").unwrap();
        assert_eq!(goal.steps.len(), 4);
        assert_eq!(
            goal.steps
                .iter()
                .map(|s| s.member_id.as_str())
                .collect::<Vec<_>>(),
            ["local", "remote/one", "remote/two", "local"]
        );
        assert_eq!(goal.steps[1].assignment, "完成");
        assert!(goal.steps[2].requires.is_empty());
        assert!(!ready(&goal, 2));
        assert!(complete_at(&mut goal, 2, 12, "提前交付").is_err());
        complete_at(&mut goal, 1, 11, "求助 | 0 | 未授权").unwrap();
        assert!(goal.consultation.is_none());
        assert!(ready(&goal, 2));
        goal.allow_consult = true;
        for bad in [
            "求助 | 2 | 自己".into(),
            "求助 | 3 | 汇总".into(),
            "求助 | 999 | 群外".into(),
            "求助 | 0 | ".into(),
            "求助 | 1 | 正文\n求助 | 0 | 第二条".into(),
            format!("求助 | 0 | {}", "字".repeat(161)),
        ] {
            assert!(consultation(&goal, 2, 12, &bad).is_none());
        }
        complete_at(&mut goal, 2, 12, "求助｜1｜问题").unwrap();
        assert_eq!(actor(&goal, 2), Some("remote/one"));
        complete_at(&mut goal, 2, 13, "求助 | 0 | 嵌套").unwrap();
        assert_eq!(actor(&goal, 2), Some("remote/two"));
        complete_at(&mut goal, 2, 14, "求助 | 0 | 再次求助").unwrap();
        assert_eq!(goal.consultation.as_ref().unwrap().answer_seq, 13);
        assert!(ready(&goal, 3));
    }

    #[test]
    fn historical_plans_and_assignments_with_literal_pipes_remain_executable() {
        let mut goal = start("g", "目标", "local", &roster(), 1).unwrap();
        for s in &mut goal.steps {
            s.contract = None;
        }
        assert!(!prompt(&goal).unwrap().contains("本步完成条件："));
        complete_step(
            &mut goal,
            1,
            "1 | 0 | 核对 A | B 差异\n2 | 1 | 选 C ｜ D | 前置产物 | 给出两点理由",
        )
        .unwrap();
        assert_eq!(goal.steps[1].assignment, "核对 A | B 差异");
        assert_eq!(goal.steps[2].assignment, "选 C ｜ D");
        assert_eq!(
            goal.steps[2].contract.as_ref().unwrap().completion,
            "给出两点理由"
        );
        complete_step(&mut goal, 2, "差异已列明").unwrap();
        complete_step(&mut goal, 3, "两点理由").unwrap();
        complete_step(&mut goal, 4, "汇总").unwrap();
        assert_eq!(goal.state(), GoalState::GoalSucceeded);
    }

    #[test]
    fn full_length_assignment_with_consent_fits_the_transport() {
        let names: Vec<_> = (0..16).map(|i| (i.to_string(), "人".repeat(32))).collect();
        let mut g = start("g", &"字".repeat(600), "0", &names, 1).unwrap();
        g.allow_consult = true;
        assert!(prompt_for(&g, 0).unwrap().chars().count() <= 1500);
        let jobs = (1..16)
            .map(|i| {
                format!(
                    "{i} | 0 | {} | 前置产物 | {}",
                    "任".repeat(160),
                    "据".repeat(MAX_COMPLETION)
                )
            })
            .collect::<Vec<_>>()
            .join("\n");
        complete_at(&mut g, 0, 1, &jobs).unwrap();
        for i in 1..16 {
            let s = prompt_for(&g, i).unwrap();
            assert!(s.chars().count() <= 1500);
            assert!(s.contains("可选同伴"));
            assert!(s.contains(&"任".repeat(160)));
        }
    }

    #[test]
    fn solo_delivery_is_terminal_without_a_plan() {
        let mut g = start("g", "Return JSON", "local", &roster()[..1], 12).unwrap();
        assert_eq!(g.steps.len(), 1);
        assert_eq!(g.steps[0].role(), GoalRole::GoalSynthesize);
        assert_eq!(actor(&g, 0), Some("local"));
        let text = prompt(&g).unwrap();
        assert!(text.contains("Return JSON") && text.contains("独立完成"));
        assert!(!text.contains("分工") && !text.contains("汇总"));
        g.revision_request = "只返回数组".into();
        assert!(prompt(&g).unwrap().contains("只返回数组"));
        complete_step(&mut g, 3, "1 | 0 | result").unwrap();
        assert_eq!(g.state(), GoalState::GoalSucceeded);
        assert_eq!(g.steps[0].result_seq, 3);
        assert!(complete_step(&mut g, 4, "duplicate").is_err());
    }

    #[test]
    fn bounded_team_and_prompts_have_a_deterministic_fallback() {
        let roster = roster();
        assert!(start("g", "t", "local", &[], 12).is_err());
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
        assert_eq!(run.deadline, 12 + LIMIT_SECONDS);
        assert!(prompt(&run).unwrap().chars().count() <= 1500);
        complete_step(&mut run, 1, "请依次按照各自专长执行").unwrap();
        assert!(prompt(&run).unwrap().contains("第 1 项分工"));
        assert_eq!(run.steps.len(), 17);
        assert_eq!(
            run.steps
                .iter()
                .take(16)
                .map(|s| &s.member_id)
                .collect::<HashSet<_>>()
                .len(),
            16
        );
        assert_eq!(run.steps[16].role(), GoalRole::GoalSynthesize);
    }
}
