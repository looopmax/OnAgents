//! Validate device and group profiles before they reach any adapter.
use super::checked;
use onagents_core::wire::Team;

pub(super) fn device_name(text: &str) -> Result<String, String> {
    let name = checked(text, 32, "设备名称")?;
    if name.chars().any(|c| {
        c.is_control()
            || matches!(c,
        '\u{200b}'..='\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' | '\u{feff}')
    }) {
        return Err("设备名称包含无法显示的字符。".into());
    }
    Ok(name)
}

pub fn team(team: &Team) -> Result<Team, String> {
    let mut stored = team.clone();
    stored.name = checked(&stored.name, 24, "小组名")?;
    if stored.name.chars().any(char::is_control) {
        return Err("小组名不能包含控制字符。".into());
    }
    let mut names = std::collections::HashSet::new();
    for profile in [
        &mut stored.editor,
        &mut stored.researcher,
        &mut stored.reviewer,
    ] {
        let member = profile.as_mut().ok_or("请填写小组的三位成员。")?;
        member.name = checked(&member.name, 24, "成员名字")?;
        member.instructions = checked(&member.instructions, 400, "成员职责")?;
        if member.name.chars().any(char::is_control) || member.avatar > 4 {
            return Err("请检查成员名字和头像。".into());
        }
        if !names.insert(member.name.clone()) {
            return Err("同一小组内的成员名字不能重复。".into());
        }
    }
    if team.id == 0 && team.revision != 0 {
        return Err("新小组的版本号必须为 0。".into());
    }
    Ok(stored)
}
