//! A single v3 form submission from Dart, validated with the real codecs.
//! Test fixtures live outside the production Host and SDK.
use onagents_bridge::{encode_reply, Request, MAX_COMMAND};
use onagents_core::{agent_ui, wire::*, PROTOCOL_VERSION};
use std::io::{self, Read, Write};

pub fn check() -> Result<(), String> {
    let mut bytes = Vec::new();
    io::stdin()
        .take((MAX_COMMAND + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(|e| e.to_string())?;
    let request = Request::decode(&bytes)?;
    let cmd = request.command();
    if cmd.operation() != Operation::SubmitInput
        || cmd.command_id != "answer-7"
        || cmd.task_id != 7
        || cmd.revision != 2
    {
        return Err("unexpected v3 request".into());
    }
    let surface = agent_ui::parse(
        "7-7-1".into(),
        r#"{"title":"偏好","fields":[{"kind":"single","label":"时段","options":["上午","下午"],"required":true},{"kind":"text","label":"补充"}],"actions":["继续"]}"#,
    )?;
    let event = agent_ui::validate(&surface, cmd.ui_event.as_ref().ok_or("missing UI event")?)?;
    let context = agent_ui::context(&surface, &event)?;
    if !context.contains("下午") || !context.contains("书房") || context.contains("上午") {
        return Err("unexpected UI answer".into());
    }
    let task = Task {
        row: Some(TaskRow {
            id: 7,
            revision: 3,
            session_id: 7,
            stage: Stage::Running.into(),
            ..Default::default()
        }),
        interaction: Some(Interaction {
            surface: Some(surface),
            response: Some(event),
            ..Default::default()
        }),
        ..Default::default()
    };
    let response = Reply {
        version: PROTOCOL_VERSION,
        snapshot: Some(Snapshot {
            selected: Some(task),
            total: 1,
            busy_task: 7,
            activity_id: cmd.command_id.clone(),
            ..Default::default()
        }),
        ..Default::default()
    };
    io::stdout()
        .write_all(&encode_reply(&response))
        .map_err(|e| e.to_string())
}
