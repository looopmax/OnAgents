use super::*;
use crate::schema::ui::v1::{ui_answer::Value, UiSelection};

fn model() -> &'static str {
    r#"{"title":"偏好","description":"选择一项","fields":[{"kind":"single","label":"颜色","options":["红","蓝"],"required":true},{"kind":"multiple","label":"标签","options":["A","B"]},{"kind":"text","label":"补充"},{"kind":"paragraph","label":"说明"},{"kind":"toggle","label":"启用"},{"kind":"note","label":"提示"}],"actions":["继续","另一个倾向"]}"#
}

fn answer(field_id: u32, value: Value) -> UiAnswer {
    UiAnswer {
        field_id,
        value: Some(value),
    }
}

fn event(surface: &UiSurface, answers: Vec<UiAnswer>) -> UiEvent {
    UiEvent {
        version: 1,
        surface_id: surface.id.clone(),
        action: 1,
        answers,
    }
}

#[test]
fn parses_bounded_surface_and_assigns_host_ids() {
    let s = parse("surface-7".into(), model()).unwrap();
    assert_eq!((s.version, s.id.as_str()), (1, "surface-7"));
    assert_eq!(s.title, "偏好");
    assert_eq!(s.description, "选择一项");
    assert_eq!(
        s.fields.iter().map(|f| f.id).collect::<Vec<_>>(),
        vec![1, 2, 3, 4, 5, 6]
    );
    assert!(s.fields[0].required);
    assert!(!s.fields[1].required);
    assert_eq!(s.fields[0].options, ["红", "蓝"]);
    assert_eq!(s.actions, ["继续", "另一个倾向"]);
    let optional = parse(
        "x".into(),
        r#"{"title":"T","fields":[{"kind":"text","label":"L"}],"actions":["Go"]}"#,
    )
    .unwrap();
    assert!(optional.description.is_empty());
    assert!(!optional.fields[0].required);
}

#[test]
fn rejects_invalid_model_shapes_and_bounds() {
    for raw in [
        r#"{"title":"T","fields":[{"kind":"single","label":"L","options":["a","b]},{"]}],"actions":["Go"]}"#,
        r#"{"title":"T","extra":1,"fields":[{"kind":"text","label":"L"}],"actions":["Go"]}"#,
        r#"{"title":"T","fields":[{"kind":"text","label":"L","required":"yes"}],"actions":["Go"]}"#,
        r#"{"title":"T","fields":[{"kind":"single","label":"L","options":["one"]}],"actions":["Go"]}"#,
        r#"{"title":"T","fields":[{"kind":"text","label":"L"}],"actions":[]}"#,
        r#"{"title":"T","fields":[{"kind":"text","label":"L"}],"actions":[""]}"#,
        r#"{"title":"T","fields":[{"kind":"text","label":"L"}],"actions":["Go","Go"]}"#,
        r#"{"title":"T","fields":[{"kind":"single","label":"L","options":["same","same"]}],"actions":["Go"]}"#,
        r#"{"title":"T","fields":[{"kind":"single","label":"L","options":[" ","two"]}],"actions":["Go"]}"#,
    ] {
        assert!(parse("x".into(), raw).is_err(), "accepted {raw}");
    }
    let too_many_fields = format!(
        r#"{{"title":"T","fields":[{}],"actions":["Go"]}}"#,
        (0..7)
            .map(|_| r#"{"kind":"text","label":"L"}"#)
            .collect::<Vec<_>>()
            .join(",")
    );
    assert!(parse("x".into(), &too_many_fields).is_err());
    let too_many_actions = r#"{"title":"T","fields":[],"actions":["a","b","c","d"]}"#;
    assert!(parse("x".into(), too_many_actions).is_err());
    let too_many_options = r#"{"title":"T","fields":[{"kind":"single","label":"L","options":["a","b","c","d","e","f","g"]}],"actions":["Go"]}"#;
    assert!(parse("x".into(), too_many_options).is_err());
}

#[test]
fn validates_event_identity_action_types_and_required_answers() {
    let s = parse("surface-7".into(), model()).unwrap();
    let base = event(
        &s,
        vec![answer(
            1,
            Value::Selection(UiSelection { indices: vec![2] }),
        )],
    );
    let normalized = validate(&s, &base).unwrap();
    assert_eq!(
        normalized
            .answers
            .iter()
            .map(|a| a.field_id)
            .collect::<Vec<_>>(),
        vec![1]
    );
    let mut bad = base.clone();
    bad.version = 2;
    assert!(validate(&s, &bad).is_err());
    let mut bad = base.clone();
    bad.surface_id = "other".into();
    assert!(validate(&s, &bad).is_err());
    let mut bad = base.clone();
    bad.action = 3;
    assert!(validate(&s, &bad).is_err());
    assert!(validate(&s, &event(&s, vec![])).is_err());
    assert!(validate(&s, &event(&s, vec![answer(1, Value::Text("red".into()))])).is_err());
    assert!(validate(
        &s,
        &event(
            &s,
            vec![answer(
                1,
                Value::Selection(UiSelection { indices: vec![0] })
            )]
        )
    )
    .is_err());
    assert!(validate(
        &s,
        &event(
            &s,
            vec![answer(
                1,
                Value::Selection(UiSelection {
                    indices: vec![1, 1]
                })
            )]
        )
    )
    .is_err());
    assert!(validate(
        &s,
        &event(
            &s,
            vec![answer(
                1,
                Value::Selection(UiSelection { indices: vec![3] })
            )]
        )
    )
    .is_err());
}

#[test]
fn rejects_unknown_duplicate_wrong_type_and_empty_required_values() {
    let s = parse("surface-7".into(), model()).unwrap();
    let req = answer(1, Value::Selection(UiSelection { indices: vec![1] }));
    assert!(validate(&s, &event(&s, vec![req.clone(), req])).is_err());
    let mut unknown = event(
        &s,
        vec![answer(
            1,
            Value::Selection(UiSelection { indices: vec![1] }),
        )],
    );
    unknown.answers.push(answer(99, Value::Text("x".into())));
    assert!(validate(&s, &unknown).is_err());
    assert!(validate(
        &s,
        &event(
            &s,
            vec![answer(1, Value::Selection(UiSelection { indices: vec![] }))]
        )
    )
    .is_err());
    assert!(validate(&s, &event(&s, vec![answer(3, Value::Text("  ".into()))])).is_err());
    assert!(validate(&s, &event(&s, vec![answer(2, Value::Text("x".into()))])).is_err());
    assert!(validate(
        &s,
        &event(
            &s,
            vec![answer(
                5,
                Value::Selection(UiSelection { indices: vec![1] })
            )]
        )
    )
    .is_err());
}

#[test]
fn context_uses_selected_labels_and_user_text_only() {
    let s = parse("surface-7".into(), model()).unwrap();
    let submitted = event(
        &s,
        vec![
            answer(3, Value::Text("请简洁说明".into())),
            answer(2, Value::Selection(UiSelection { indices: vec![2] })),
            answer(1, Value::Selection(UiSelection { indices: vec![1] })),
        ],
    );
    let normalized = validate(&s, &submitted).unwrap();
    let text = context(&s, &normalized).unwrap();
    assert!(text.contains("红"));
    assert!(text.contains("B"));
    assert!(text.contains("请简洁说明"));
    assert!(!text.contains("蓝"));
    assert!(!text.contains("A"));
}
