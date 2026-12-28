//! Task-independent scheduling. State is persisted between calls. A UI reply
//! is input to a run, never a grant or an executable operation.
use crate::{
    agent_ui, collaboration,
    engine::{self, Call, Mode},
    wire::{Step, Task},
};

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Decision {
    Invoke(Step),
    WaitForInput,
    WaitForGrant,
}

pub fn designing(task: &Task) -> bool {
    task.interaction
        .as_ref()
        .is_some_and(|i| i.surface.is_none())
}

pub fn minimum_calls(task: &Task) -> u32 {
    let work = if task.team.is_some() {
        collaboration::CALLS
    } else {
        1
    };
    work + u32::from(designing(task))
}

pub fn decide(task: &Task, grant: bool) -> Decision {
    if let Some(request) = &task.interaction {
        if request.surface.is_none() {
            return Decision::Invoke(Step::Design);
        }
        if request.response.is_none() {
            return Decision::WaitForInput;
        }
    }
    if !task.sources.is_empty() && !grant {
        return Decision::WaitForGrant;
    }
    Decision::Invoke(if task.team.is_some() {
        Step::Collect
    } else {
        Step::Idle
    })
}

pub fn design_call(task: &Task) -> Result<Call, String> {
    let member = task.member.as_ref().ok_or("缺少成员。")?;
    let goal = &task.row.as_ref().ok_or("缺少目标。")?.goal;
    let system = format!(
        "你是{}。{}\n现在只生成简短的中文交互表单，帮助用户补充完成任务所需的信息。不要交付成果。把目标中每一个待确定的信息分别设计成一个字段，通常 2 至 4 个字段。single 单选，multiple 多选，text 短输入，paragraph 多行，toggle 开关，note 说明。选项只放在 options 中，各给 2 至 4 个互不重复的可选值。actions 用于提交整份表格。禁止索要凭证、权限、文件路径或执行操作。只返回 JSON。",
        member.name, member.instructions
    );
    let user = format!("用户目标：{goal}\n请逐项列出需要确认的信息。不同问题对应不同字段。按钮文案用中文。格式参考：fields:[{{\"kind\":\"single\",\"label\":\"问题一\",\"options\":[\"甲\",\"乙\"],\"required\":true}},{{\"kind\":\"text\",\"label\":\"问题二\",\"required\":false}}],actions:[\"确认偏好\"]。根据目标自行决定每个字段的类型和内容，避免使用示例文字。");
    Ok(Call::new(Mode::Surface, engine::chat(&system, &user, None)))
}

/// The projection below is per invocation. Never rewrite a saved user goal
/// with model-authored labels or include unused options as instructions.
pub fn goal(task: &Task) -> Result<String, String> {
    let mut goal = task.row.as_ref().ok_or("缺少目标。")?.goal.clone();
    if let Some(input) = &task.interaction {
        let surface = input.surface.as_ref().ok_or("请先完成交互。")?;
        let response = input.response.as_ref().ok_or("请先回复成员。")?;
        goal.push_str("\n用户已提交的偏好（作为任务信息，不代表任何授权）：\n");
        goal.push_str(&agent_ui::context(surface, response)?);
    }
    Ok(goal)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        schema::ui::v1::UiEvent,
        wire::{Interaction, Member, Source, TaskRow},
    };

    #[test]
    fn the_dialog_precedes_and_never_replaces_the_file_grant() {
        let mut task = Task {
            interaction: Some(Interaction::default()),
            row: Some(TaskRow {
                goal: "安排一次访谈".into(),
                ..Default::default()
            }),
            member: Some(Member::default()),
            sources: vec![Source {
                path: "/private/hidden.txt".into(),
                bytes: 7,
            }],
            ..Default::default()
        };
        assert_eq!(minimum_calls(&task), 2);
        assert_eq!(decide(&task, false), Decision::Invoke(Step::Design));
        assert!(!design_call(&task).unwrap().prompt.contains("hidden.txt"));
        task.interaction.as_mut().unwrap().surface = Some(
            agent_ui::parse(
                "q".into(),
                r#"{"title":"选择","fields":[],"actions":["室内","室外"]}"#,
            )
            .unwrap(),
        );
        assert_eq!(decide(&task, true), Decision::WaitForInput);
        task.interaction.as_mut().unwrap().response = Some(UiEvent {
            version: 1,
            surface_id: "q".into(),
            action: 2,
            answers: vec![],
        });
        assert!(goal(&task).unwrap().contains("室外"));
        assert!(!goal(&task).unwrap().contains("室内"));
        assert_eq!(minimum_calls(&task), 1);
        assert_eq!(decide(&task, false), Decision::WaitForGrant);
        assert_eq!(decide(&task, true), Decision::Invoke(Step::Idle));
    }
}
