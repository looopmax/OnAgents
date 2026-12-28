//! Agent-authored UI is data. This module has no access to files, commands,
//! models or the task store. Only a checked surface can reach a renderer.
use crate::schema::ui::v1::{ui_answer::Value, UiAnswer, UiEvent, UiField, UiKind, UiSurface};
use serde::Deserialize;
use std::collections::HashSet;

#[cfg(test)]
mod tests;

const INVALID: &str = "成员给出的交互内容不完整或超出范围。请重试，或直接发起任务。";
const STALE: &str = "这份交互已经失效，请查看最新任务。";
const BAD_ANSWER: &str = "提交的内容与当前交互不匹配，请检查选项或输入。";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Definition {
    title: String,
    #[serde(default)]
    description: String,
    fields: Vec<Field>,
    actions: Vec<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Field {
    kind: String,
    label: String,
    #[serde(default)]
    required: bool,
    #[serde(default)]
    options: Option<Vec<String>>,
}

fn unsafe_char(c: char) -> bool {
    c.is_control() || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
}

fn label(raw: &str, limit: usize) -> Result<String, String> {
    let s = raw.trim();
    if s.is_empty()
        || s.chars().count() > limit
        || s.chars().any(unsafe_char)
        || s.contains(['[', ']', '{', '}'])
        || s.contains("','")
    {
        Err(INVALID.into())
    } else {
        Ok(s.to_owned())
    }
}

fn labels(values: Vec<String>, limit: usize) -> Result<Vec<String>, String> {
    let mut seen = HashSet::new();
    values
        .into_iter()
        .map(|v| {
            let text = label(&v, limit)?;
            if !seen.insert(text.clone()) {
                return Err(INVALID.into());
            }
            Ok(text)
        })
        .collect()
}

pub fn parse(id: String, raw: &str) -> Result<UiSurface, String> {
    if raw.len() > 8192 || id.is_empty() {
        return Err(INVALID.into());
    }
    let spec: Definition = serde_json::from_str(raw).map_err(|_| INVALID)?;
    if spec.fields.len() > 6 || !(1..=3).contains(&spec.actions.len()) {
        return Err(INVALID.into());
    }
    let mut fields = Vec::new();
    let mut names = HashSet::new();
    for field in spec.fields {
        let kind = match field.kind.as_str() {
            "text" => UiKind::Text,
            "paragraph" => UiKind::Paragraph,
            "single" => UiKind::Single,
            "multiple" => UiKind::Multiple,
            "toggle" => UiKind::Toggle,
            "note" if !field.required => UiKind::Note,
            _ => return Err(INVALID.into()),
        };
        let options = match (kind, field.options) {
            (UiKind::Single | UiKind::Multiple, Some(o)) if (2..=6).contains(&o.len()) => {
                labels(o, 48)?
            }
            (UiKind::Single | UiKind::Multiple, _) | (_, Some(_)) => return Err(INVALID.into()),
            _ => vec![],
        };
        let text = label(&field.label, if kind == UiKind::Note { 240 } else { 80 })?;
        if !names.insert(text.clone()) {
            return Err(INVALID.into());
        }
        fields.push(UiField {
            id: fields.len() as u32 + 1,
            kind: kind as i32,
            label: text,
            required: field.required,
            options,
        });
    }
    if fields.is_empty() && spec.actions.len() < 2 {
        return Err(INVALID.into());
    }
    Ok(UiSurface {
        version: 1,
        id,
        title: label(&spec.title, 64)?,
        description: if spec.description.trim().is_empty() {
            String::new()
        } else {
            label(&spec.description, 240)?
        },
        fields,
        actions: labels(spec.actions, 32)?,
    })
}

// Keep canonical ordering and reject the entire event on unknown or duplicate
// identifiers. A stale or malformed answer cannot partially change a task.
pub fn validate(surface: &UiSurface, event: &UiEvent) -> Result<UiEvent, String> {
    if surface.version != 1
        || event.version != 1
        || surface.id != event.surface_id
        || surface.id.is_empty()
    {
        return Err(STALE.into());
    }
    if event.action == 0
        || event.action as usize > surface.actions.len()
        || event.answers.len() > surface.fields.len()
    {
        return Err(BAD_ANSWER.into());
    }
    let mut seen = HashSet::new();
    let mut answers = Vec::new();
    let mut total = 0;
    for answer in &event.answers {
        let field = surface
            .fields
            .iter()
            .find(|f| f.id == answer.field_id)
            .ok_or(BAD_ANSWER)?;
        if !seen.insert(field.id) {
            return Err(BAD_ANSWER.into());
        }
        let value = match (field.kind(), answer.value.as_ref()) {
            (UiKind::Text | UiKind::Paragraph, Some(Value::Text(raw))) => {
                let text = raw.trim();
                let limit = if field.kind() == UiKind::Text {
                    160
                } else {
                    800
                };
                let len = text.chars().count();
                total += len;
                if len > limit
                    || total > 1200
                    || text.chars().any(|c| {
                        unsafe_char(c) && !(field.kind() == UiKind::Paragraph && c == '\n')
                    })
                {
                    return Err(BAD_ANSWER.into());
                }
                if text.is_empty() {
                    if field.required {
                        return Err(BAD_ANSWER.into());
                    }
                    continue;
                }
                Value::Text(text.into())
            }
            (UiKind::Single | UiKind::Multiple, Some(Value::Selection(v))) => {
                let mut value = v.clone();
                let indices = &mut value.indices;
                indices.sort_unstable();
                if indices.is_empty()
                    || (field.kind() == UiKind::Single && indices.len() != 1)
                    || indices
                        .iter()
                        .any(|&i| i == 0 || i as usize > field.options.len())
                    || indices.windows(2).any(|pair| pair[0] == pair[1])
                {
                    return Err(BAD_ANSWER.into());
                }
                Value::Selection(value)
            }
            (UiKind::Toggle, Some(Value::Checked(value))) => Value::Checked(*value),
            _ => return Err(BAD_ANSWER.into()),
        };
        answers.push(UiAnswer {
            field_id: field.id,
            value: Some(value),
        });
    }
    if surface
        .fields
        .iter()
        .any(|f| f.required && !seen.contains(&f.id))
    {
        return Err("还有必填内容未完成。".into());
    }
    answers.sort_by_key(|a| a.field_id);
    Ok(UiEvent {
        version: 1,
        surface_id: surface.id.clone(),
        action: event.action,
        answers,
    })
}

// Hand the next call the user's actual choices, never the raw layout, unused
// options or an executable instruction derived from the action label.
pub fn context(surface: &UiSurface, event: &UiEvent) -> Result<String, String> {
    let valid = validate(surface, event)?;
    let mut pairs = vec![];
    for answer in valid.answers {
        let field = surface
            .fields
            .iter()
            .find(|f| f.id == answer.field_id)
            .ok_or(BAD_ANSWER)?;
        let text = match answer.value.ok_or(BAD_ANSWER)? {
            Value::Text(s) => s,
            Value::Selection(v) => v
                .indices
                .iter()
                .map(|i| field.options[*i as usize - 1].as_str())
                .collect::<Vec<_>>()
                .join("、"),
            Value::Checked(b) => if b { "是" } else { "否" }.to_owned(),
        };
        pairs.push(serde_json::json!([field.label, text]));
    }
    Ok(serde_json::json!({
        "用户选择": surface.actions[valid.action as usize - 1],
        "回答": pairs
    })
    .to_string())
}
