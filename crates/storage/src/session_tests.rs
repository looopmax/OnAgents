use super::support::{open, Store};
use super::*;
use onagents_models::Completion;
use onagents_scheduler::agent_loop;
use onagents_scheduler::{Conditions, Effect};
use sha2::{Digest, Sha256};
use std::time::Duration;
use std::{fs, path::Path};

fn available() -> Conditions {
    Conditions {
        busy: 0,
        activity_id: String::new(),
        discovery_id: String::new(),
        can_discover: Ok(()),
        installing: false,
        can_run: Ok(()),
        can_install: Ok(()),
    }
}

fn command(op: Operation, id: &str, task: u32, revision: u32) -> Command {
    Command {
        version: 3,
        operation: op as i32,
        command_id: id.into(),
        task_id: task,
        revision,
        ..Default::default()
    }
}

fn apply(store: &mut Store, cmd: &Command) -> Result<(u32, Effect), String> {
    store.apply(cmd, &Sha256::digest(cmd.encode_to_vec()), available())
}

fn configured(path: &Path) -> Store {
    let mut store = open(path).unwrap();
    let mut save = command(Operation::SaveMember, "member", 0, 0);
    save.member = Some(Member {
        name: "成员甲".into(),
        instructions: "简洁作答".into(),
        avatar: 1,
    });
    apply(&mut store, &save).unwrap();
    store
}

fn accept_turn(store: &mut Store, n: u32, prior: Option<(u32, u32)>) -> (u32, u32) {
    let mut start = command(Operation::Start, &format!("start-{n}"), 0, 0);
    start.text = format!("目标-{n}");
    if let Some((task, revision)) = prior {
        start.continue_from = task;
        start.revision = revision;
    }
    let (id, effect) = apply(store, &start).unwrap();
    let Effect::Run(work) = effect else {
        panic!("expected run")
    };
    let revision = work.row().revision;
    store
        .complete(
            id,
            revision,
            Duration::from_secs(1),
            Ok(Completion {
                text: format!("答复-{n}"),
                turns: vec![],
                input_tokens: 20,
                output_tokens: 10,
            }),
        )
        .unwrap();
    let mut accept = command(Operation::Accept, &format!("accept-{n}"), id, revision + 1);
    accept.draft_version = 1;
    apply(store, &accept).unwrap();
    (id, revision + 2)
}

#[test]
fn accepted_turns_continue_compact_and_restore_context() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state");
    let mut store = configured(&path);
    let mut last = accept_turn(&mut store, 1, None);
    let first = last;
    for n in 2..=6 {
        last = accept_turn(&mut store, n, Some(last));
    }
    let selected = store.snapshot(last.0, 0).unwrap();
    let view = selected.session.unwrap();
    assert_eq!(view.id, 1);
    assert_eq!(view.latest_task, last.0);
    assert_eq!(view.accepted_turns, 6);
    assert_eq!(view.compacted_turns, 3);
    assert!(view
        .recent_events
        .windows(2)
        .all(|pair| pair[0].sequence < pair[1].sequence));
    assert!(view
        .recent_events
        .iter()
        .any(|event| event.kind() == SessionEventKind::Compacted));
    assert!(view
        .recent_events
        .iter()
        .any(|event| event.kind() == SessionEventKind::Finished));

    let mut stale = command(Operation::Start, "stale", 0, 0);
    stale.text = "旧任务续接".into();
    stale.continue_from = first.0;
    stale.revision = first.1;
    assert!(apply(&mut store, &stale).is_err());

    let mut followup = command(Operation::Start, "after-restart", 0, 0);
    followup.text = "重启后继续".into();
    followup.continue_from = last.0;
    followup.revision = last.1;
    drop(store);
    let mut store = open(&path).unwrap();
    let (_, effect) = apply(&mut store, &followup).unwrap();
    let Effect::Run(work) = effect else {
        panic!("expected run")
    };
    assert_eq!(work.context.count(), 6);
    assert!(work.context.excerpts.iter().any(|pair| {
        pair.task == first.0 && pair.user == "目标-1" && pair.assistant == "答复-1"
    }));

    let mut independent = command(Operation::Start, "independent", 0, 0);
    independent.text = "独立任务".into();
    let (_, effect) = apply(&mut store, &independent).unwrap();
    let Effect::Run(work) = effect else {
        panic!("expected run")
    };
    assert_eq!(work.context.count(), 0);
    assert!(work.context.recent.is_empty());
}

#[test]
fn replay_is_idempotent_and_command_receipt_cannot_cross_sessions() {
    let mut store = configured(Path::new(":memory:"));
    let mut start = command(Operation::Start, "same-id", 0, 0);
    start.text = "首个会话".into();
    let (_, effect) = apply(&mut store, &start).unwrap();
    assert!(matches!(effect, Effect::Run(_)));
    let sequence = store.snapshot(1, 0).unwrap().session.unwrap().sequence;
    assert!(matches!(apply(&mut store, &start), Ok((1, Effect::None))));
    assert_eq!(
        store.snapshot(1, 0).unwrap().session.unwrap().sequence,
        sequence
    );

    let accepted = accept_turn(&mut store, 2, None);
    let mut cross = command(Operation::Start, "same-id", 0, 0);
    cross.text = "另一个会话".into();
    cross.continue_from = accepted.0;
    cross.revision = accepted.1;
    assert!(apply(&mut store, &cross).is_err());
}

#[test]
fn files_and_teams_cannot_be_continued_or_added_to_a_session() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("source.txt");
    fs::write(&file, "资料").unwrap();
    let mut store = configured(&dir.path().join("state"));
    let mut plain = command(Operation::Start, "plain", 0, 0);
    plain.text = "无附件对话".into();
    let (plain_id, effect) = apply(&mut store, &plain).unwrap();
    let Effect::Run(work) = effect else {
        panic!("expected run")
    };
    store
        .complete(
            plain_id,
            work.row().revision,
            Duration::ZERO,
            Ok(Completion {
                text: "完成".into(),
                turns: vec![],
                input_tokens: 1,
                output_tokens: 1,
            }),
        )
        .unwrap();
    let mut accept = command(Operation::Accept, "plain-accept", plain_id, 2);
    accept.draft_version = 1;
    apply(&mut store, &accept).unwrap();
    let plain_revision = 3;
    let mut with_file = command(Operation::Start, "with-file", 0, 0);
    with_file.text = "帶入附件".into();
    with_file.continue_from = plain_id;
    with_file.revision = plain_revision;
    with_file.paths.push(file.to_string_lossy().into_owned());
    assert!(apply(&mut store, &with_file).is_err());

    let make_source_task = |store: &mut Store, id: &str, team: Option<Team>| {
        let mut start = command(Operation::Start, id, 0, 0);
        start.text = "处理资料".into();
        start.paths.push(file.to_string_lossy().into_owned());
        start.team = team;
        let (task, effect) = apply(store, &start).unwrap();
        assert!(matches!(effect, Effect::None));
        let approve = command(Operation::Approve, &format!("{id}-approve"), task, 1);
        let (_, effect) = apply(store, &approve).unwrap();
        let Effect::Run(work) = effect else {
            panic!("expected run")
        };
        let revision = work.row().revision;
        store
            .complete(
                task,
                revision,
                Duration::ZERO,
                Ok(Completion {
                    text: format!("{id}完成"),
                    turns: vec![],
                    input_tokens: 1,
                    output_tokens: 1,
                }),
            )
            .unwrap();
        let mut accept = command(
            Operation::Accept,
            &format!("{id}-accept"),
            task,
            revision + 1,
        );
        accept.draft_version = 1;
        apply(store, &accept).unwrap();
        (task, revision + 2)
    };
    let file_task = make_source_task(&mut store, "file-task", None);
    let mut continue_file = command(Operation::Start, "continue-file", 0, 0);
    continue_file.text = "继续附件".into();
    continue_file.continue_from = file_task.0;
    continue_file.revision = file_task.1;
    assert!(apply(&mut store, &continue_file).is_err());

    let mut save_team = command(Operation::SaveTeam, "save-team", 0, 0);
    save_team.team = Some(Team {
        name: "小组甲".into(),
        editor: Some(Member {
            name: "编辑".into(),
            instructions: "写作".into(),
            avatar: 1,
        }),
        researcher: Some(Member {
            name: "研究".into(),
            instructions: "查找".into(),
            avatar: 2,
        }),
        reviewer: Some(Member {
            name: "审核".into(),
            instructions: "核对".into(),
            avatar: 3,
        }),
        ..Default::default()
    });
    apply(&mut store, &save_team).unwrap();
    let saved_team = store.snapshot(0, 0).unwrap().teams.remove(0);
    let team_task = make_source_task(&mut store, "team-task", Some(saved_team));
    let mut continue_team = command(Operation::Start, "continue-team", 0, 0);
    continue_team.text = "继续小组".into();
    continue_team.continue_from = team_task.0;
    continue_team.revision = team_task.1;
    assert!(apply(&mut store, &continue_team).is_err());
}

fn result(text: &str) -> Result<Completion, String> {
    Ok(Completion {
        text: text.into(),
        turns: vec![],
        input_tokens: 9,
        output_tokens: 8,
    })
}

fn ask(store: &mut Store, file: Option<&Path>) -> Command {
    use onagents_core::schema::ui::v1::{ui_answer::Value, UiAnswer, UiEvent, UiSelection};
    let mut start = command(Operation::Start, "ask", 0, 0);
    start.text = "定一个出发时间".into();
    start.request_input = true;
    if let Some(path) = file {
        start.paths.push(path.to_str().unwrap().into());
    }
    let (id, Effect::Run(work)) = apply(store, &start).unwrap() else {
        panic!()
    };
    assert!(agent_loop::designing(&work.task));
    store.complete(id, 1, Duration::from_millis(200),
        result(r#"{"title":"出发时间","fields":[{"kind":"single","label":"几点","options":["早上","下午"],"required":true}],"actions":["提交"]}"#)).unwrap();
    let snapshot = store.snapshot(id, 0).unwrap();
    let task = snapshot.selected.unwrap();
    assert_eq!(task.row.unwrap().stage(), Stage::NeedsInput);
    assert_eq!(task.attempts, 1);
    assert!(task.drafts.is_empty());
    let mut submit = command(Operation::SubmitInput, "submit", id, 2);
    submit.ui_event = Some(UiEvent {
        version: 1,
        action: 1,
        surface_id: task.interaction.unwrap().surface.unwrap().id,
        answers: vec![UiAnswer {
            field_id: 1,
            value: Some(Value::Selection(UiSelection { indices: vec![2] })),
        }],
    });
    submit
}

#[test]
fn interaction_restores_rejects_stale_replies_and_never_grants_file_access() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state");
    let file = dir.path().join("source.txt");
    fs::write(&file, "资料").unwrap();
    let mut store = configured(&path);
    let submit = ask(&mut store, Some(&file));
    let before = store.snapshot(1, 0).unwrap();
    drop(store);
    let mut store = open(&path).unwrap();
    assert_eq!(store.snapshot(1, 0).unwrap(), before);

    let mut forged = submit.clone();
    forged.ui_event.as_mut().unwrap().surface_id = "other".into();
    assert!(apply(&mut store, &forged).is_err());
    let mut forged = submit.clone();
    forged.ui_event.as_mut().unwrap().action = 9;
    assert!(apply(&mut store, &forged).is_err());
    assert!(apply(&mut store, &command(Operation::Approve, "early", 1, 2)).is_err());
    assert_eq!(store.snapshot(1, 0).unwrap(), before);
    assert!(matches!(apply(&mut store, &submit), Ok((1, Effect::None))));
    let waiting = store.snapshot(1, 0).unwrap();
    let task = waiting.selected.as_ref().unwrap();
    assert_eq!(task.attempts, 1);
    assert_eq!(task.row.as_ref().unwrap().stage(), Stage::Waiting);
    assert!(matches!(apply(&mut store, &submit), Ok((1, Effect::None))));
    let mut forged = submit.clone();
    forged.set_operation(Operation::Approve);
    forged.revision = 3;
    forged.command_id = "forged".into();
    assert!(apply(&mut store, &forged).is_err());
    assert_eq!(store.snapshot(1, 0).unwrap(), waiting);
    let (_, Effect::Run(work)) =
        apply(&mut store, &command(Operation::Approve, "allow", 1, 3)).unwrap()
    else {
        panic!()
    };
    assert_eq!(work.task.attempts, 2);
    let goal = agent_loop::goal(&work.task).unwrap();
    assert!(goal.contains("下午"));
    assert!(!goal.contains("早上"));
    let stream = store.snapshot(1, 0).unwrap().session.unwrap().recent_events;
    use SessionEventKind::*;
    assert_eq!(
        stream.iter().map(|e| e.kind()).collect::<Vec<_>>(),
        vec![
            Started,
            Invoked,
            Asked,
            Answered,
            GrantRequested,
            GrantAllowed,
            Invoked
        ]
    );
    assert_eq!(stream[1].step(), Step::Design);
}

#[test]
fn failed_or_repeated_submissions_never_charge_twice_or_replay_on_restart() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state");
    let mut store = configured(&path);
    let submit = ask(&mut store, None);
    let before = store.snapshot(1, 0).unwrap();
    let mut busy = available();
    busy.busy = 8;
    assert!(store
        .apply(&submit, &Sha256::digest(submit.encode_to_vec()), busy)
        .is_err());
    assert_eq!(before, store.snapshot(1, 0).unwrap());
    assert!(matches!(
        apply(&mut store, &submit),
        Ok((1, Effect::Run(_)))
    ));
    drop(store);
    let mut store = open(&path).unwrap();
    let recovered = store.snapshot(1, 0).unwrap();
    let task = recovered.selected.as_ref().unwrap();
    assert_eq!(task.interaction.as_ref().unwrap().response, submit.ui_event);
    assert_eq!(task.attempts, 2);
    assert_eq!(task.row.as_ref().unwrap().stage(), Stage::Interrupted);
    assert!(matches!(apply(&mut store, &submit), Ok((1, Effect::None))));
    assert_eq!(recovered, store.snapshot(1, 0).unwrap());
    let (_, Effect::Run(work)) =
        apply(&mut store, &command(Operation::Retry, "again", 1, 4)).unwrap()
    else {
        panic!()
    };
    assert!(!agent_loop::designing(&work.task));
    assert_eq!(work.task.attempts, 3);
}

#[test]
fn malformed_model_payload_stays_private_and_late_delivery_is_ignored() {
    let mut store = configured(Path::new(":memory:"));
    let mut start = command(Operation::Start, "ask", 0, 0);
    start.text = "问我".into();
    start.request_input = true;
    apply(&mut store, &start).unwrap();
    store
        .complete(
            1,
            1,
            Duration::ZERO,
            result(
                r#"{"title":"private raw JSON","fields":[],"actions":["A","B"],"shell":"exec"}"#,
            ),
        )
        .unwrap();
    let task = store.snapshot(1, 0).unwrap().selected.unwrap();
    assert_eq!(task.row.as_ref().unwrap().stage(), Stage::Interrupted);
    assert!(task.interaction.unwrap().surface.is_none());
    assert!(task.drafts.is_empty() && !task.error.contains("private"));
    apply(&mut store, &command(Operation::Retry, "retry", 1, 2)).unwrap();
    apply(&mut store, &command(Operation::Cancel, "cancel", 1, 3)).unwrap();
    let stopped = store.snapshot(1, 0).unwrap();
    assert!(!stopped.session.as_ref().unwrap().can_continue);
    store
        .complete(1, 3, Duration::ZERO, result("late"))
        .unwrap();
    assert_eq!(store.snapshot(1, 0).unwrap(), stopped);
}

#[test]
fn cancellation_keeps_the_accepted_context_without_resurrecting_stale_commands() {
    let mut store = configured(Path::new(":memory:"));
    let (first, rev) = accept_turn(&mut store, 1, None);
    let mut next = command(Operation::Start, "b", 0, rev);
    next.text = "取消的内容".into();
    next.continue_from = first;
    apply(&mut store, &next).unwrap();
    apply(&mut store, &command(Operation::Cancel, "c", 2, 1)).unwrap();
    assert!(
        !store
            .snapshot(first, 0)
            .unwrap()
            .session
            .unwrap()
            .can_continue
    );
    assert!(store.snapshot(2, 0).unwrap().session.unwrap().can_continue);
    next.command_id = "d".into();
    assert!(apply(&mut store, &next).is_err());
    next.continue_from = 2;
    next.revision = 2;
    next.text = "继续".into();
    let (_, Effect::Run(work)) = apply(&mut store, &next).unwrap() else {
        panic!()
    };
    assert_eq!(work.context.count(), 1);
    assert_eq!(work.context.recent[0].user, "目标-1");
}

#[test]
fn missing_corrupt_or_cross_session_projections_rebuild_without_replaying_work() {
    let mut store = configured(Path::new(":memory:"));
    let mut latest = accept_turn(&mut store, 1, None);
    for n in 2..=8 {
        latest = accept_turn(&mut store, n, Some(latest));
    }
    let expected = sessions::memory(&store.storage().conn, 1).unwrap();
    let before = store.snapshot(latest.0, 0).unwrap();
    let foreign = accept_turn(&mut store, 9, None);
    let mut swapped = expected.clone();
    swapped.excerpts[0].task = foreign.0;
    let mut mixed = expected.clone();
    *mixed.recent.last_mut().unwrap() = sessions::memory(&store.storage().conn, foreign.0)
        .unwrap()
        .recent[0]
        .clone();
    let mut overwritten = expected.clone();
    overwritten.excerpts[1].assistant = "无关内容".into();
    for bytes in [
        None,
        Some(b"broken".to_vec()),
        Some(serde_json::to_vec(&swapped).unwrap()),
        Some(serde_json::to_vec(&mixed).unwrap()),
        Some(serde_json::to_vec(&overwritten).unwrap()),
    ] {
        store
            .storage()
            .conn
            .execute("UPDATE sessions SET memory=? WHERE id=1", [bytes])
            .unwrap();
        assert_eq!(
            sessions::memory(&store.storage().conn, 1).unwrap(),
            expected
        );
        let repaired: Vec<u8> = store
            .storage()
            .conn
            .query_row("SELECT memory FROM sessions WHERE id=1", [], |r| r.get(0))
            .unwrap();
        assert_eq!(
            serde_json::from_slice::<Memory>(&repaired).unwrap(),
            expected
        );
        let after = store.snapshot(latest.0, 0).unwrap();
        assert_eq!(after.session, before.session);
        assert_eq!(after.selected, before.selected);
    }
}

#[test]
fn device_alias_is_local_versioned_and_does_not_relabel_historical_tasks() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state");
    let mut store = configured(&path);
    let before = store.snapshot(0, 0).unwrap().device.unwrap();
    assert!(!before.name.is_empty());
    let first = accept_turn(&mut store, 1, None);
    let mut rename = command(Operation::RenameDevice, "rename", first.0, before.revision);
    rename.text = "书房电脑".into();
    rename.device_id = "untrusted".into();
    assert!(apply(&mut store, &rename).is_err());
    rename.device_id = before.id.clone();
    rename.text = "设备\u{202e}伪装".into();
    assert!(apply(&mut store, &rename).is_err());
    rename.text = "书房电脑".into();
    apply(&mut store, &rename).unwrap();
    drop(store);
    let mut store = open(&path).unwrap();
    apply(&mut store, &rename).unwrap();
    rename.command_id = "stale".into();
    assert!(apply(&mut store, &rename).is_err());
    let old = store.snapshot(first.0, 0).unwrap();
    let after = old.device.unwrap();
    assert_eq!(after.id, before.id);
    assert_eq!(after.name, "书房电脑");
    assert_eq!(after.revision, before.revision + 1);
    assert_eq!(old.selected.unwrap().execution_device.unwrap(), before);
    let second = accept_turn(&mut store, 2, Some(first));
    assert_eq!(
        store
            .snapshot(second.0, 0)
            .unwrap()
            .selected
            .unwrap()
            .execution_device
            .unwrap(),
        after
    );
}

#[test]
fn discovery_requires_current_device_and_fences_renames_and_stale_ends() {
    let mut store = configured(Path::new(":memory:"));
    let profile = store.snapshot(0, 0).unwrap().device.unwrap();
    let apply_discovery = |store: &mut Store, cmd: &Command, discovery_id: &str| {
        store.apply(
            cmd,
            &Sha256::digest(cmd.encode_to_vec()),
            Conditions {
                discovery_id: discovery_id.into(),
                ..available()
            },
        )
    };

    let mut discover = command(
        Operation::DiscoverDevices,
        "discover-1",
        0,
        profile.revision,
    );
    discover.device_id = profile.id.clone();
    let mut old = discover.clone();
    old.command_id = "old-device-revision".into();
    old.revision -= 1;
    assert!(apply(&mut store, &old).is_err());
    let mut forged = discover.clone();
    forged.command_id = "forged-device".into();
    forged.device_id = "00000000000000000000000000000000".into();
    assert!(apply(&mut store, &forged).is_err());

    assert!(matches!(
        apply(&mut store, &discover),
        Ok((0, Effect::Discover(_)))
    ));
    assert!(matches!(
        apply_discovery(&mut store, &discover, &discover.command_id),
        Ok((0, Effect::None))
    ));
    let mut rename = command(
        Operation::RenameDevice,
        "rename-during-discovery",
        0,
        profile.revision,
    );
    rename.device_id = profile.id.clone();
    rename.text = "新名称".into();
    assert!(apply_discovery(&mut store, &rename, &discover.command_id).is_err());
    let mut overlapping = discover.clone();
    overlapping.command_id = "discover-overlap".into();
    assert!(apply_discovery(&mut store, &overlapping, &discover.command_id).is_err());

    let mut end_first = command(Operation::EndDiscovery, "end-one", 0, 0);
    end_first.expected_activity = discover.command_id.clone();
    assert!(matches!(
        apply_discovery(&mut store, &end_first, &discover.command_id),
        Ok((0, Effect::EndDiscovery))
    ));
    let mut second = discover.clone();
    second.command_id = "discover-two".into();
    assert!(matches!(
        apply(&mut store, &second),
        Ok((0, Effect::Discover(_)))
    ));

    // Replaying the original start must never claim the second window.
    assert!(apply_discovery(&mut store, &discover, &second.command_id).is_err());
    let mut stale_end = end_first.clone();
    stale_end.command_id = "stale-end-one".into();
    assert!(apply_discovery(&mut store, &stale_end, &second.command_id).is_err());
    assert!(matches!(
        apply_discovery(&mut store, &second, &second.command_id),
        Ok((0, Effect::None))
    ));
    let mut end_second = command(Operation::EndDiscovery, "end-two", 0, 0);
    end_second.expected_activity = second.command_id.clone();
    assert!(matches!(
        apply_discovery(&mut store, &end_second, &second.command_id),
        Ok((0, Effect::EndDiscovery))
    ));
}

#[test]
fn v2_imports_remain_independent_and_only_explicit_continuation_seeds_the_cache() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let mut store = configured(&path);
    let first = accept_turn(&mut store, 1, None);
    let second = accept_turn(&mut store, 2, None);
    // Present the pre-session schema and serialized v2 rows to the upgrader.
    let mut originals = vec![];
    for (id, _) in [first, second] {
        let rec = record(&store.storage().conn, id).unwrap();
        let mut row = rec.row().clone();
        row.session_id = 0;
        let mut old = serde_json::to_value(rec).unwrap();
        let t = old["task"].as_object_mut().unwrap();
        t.remove("interaction");
        t.remove("execution_device");
        t["row"].as_object_mut().unwrap().remove("session_id");
        let bytes = serde_json::to_vec(&old).unwrap();
        store
            .storage()
            .conn
            .execute(
                "UPDATE tasks SET data=?,summary=? WHERE id=?",
                params![bytes, row.encode_to_vec(), id],
            )
            .unwrap();
        originals.push(bytes);
    }
    super::sync_tests::restore_v3_schema(&store.storage().conn);
    store.storage().conn.execute_batch(
        "DROP TABLE session_events;DROP TABLE sessions;DROP TABLE local_device;PRAGMA user_version=2;"
    ).unwrap();
    drop(store);
    let mut store = open(&path).unwrap();
    let db = store.storage();
    assert_ne!(
        db.session_uid(first.0).unwrap(),
        db.session_uid(second.0).unwrap()
    );
    assert!(db
        .pending_session_push("device", 10)
        .unwrap()
        .sessions
        .is_empty());
    for (id, _) in [first, second] {
        let view = store.snapshot(id, 0).unwrap();
        let imported = view.session.unwrap();
        assert_eq!(imported.id, id);
        assert_eq!(imported.recent_events.len(), 1);
        assert_eq!(imported.recent_events[0].kind(), SessionEventKind::Imported);
        assert!(imported.can_continue && view.selected.unwrap().execution_device.is_none());
        let (data, cache): (Vec<u8>, Option<Vec<u8>>) = store
            .storage()
            .conn
            .query_row(
                "SELECT data,memory FROM tasks JOIN sessions USING(id) WHERE id=?",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(data, originals[id as usize - 1]);
        assert!(cache.is_none());
    }
    let mut next = command(Operation::Start, "continue-import", 0, second.1);
    next.text = "只接上第二轮".into();
    next.continue_from = second.0;
    let (_, Effect::Run(work)) = apply(&mut store, &next).unwrap() else {
        panic!()
    };
    assert_eq!(work.context.count(), 1);
    assert_eq!(work.context.recent[0].task, second.0);
    assert_eq!(work.context.recent[0].assistant, "答复-2");
    assert!(work.task.execution_device.is_some());
    assert_eq!(
        fs::read_dir(dir.path())
            .unwrap()
            .flatten()
            .filter(|entry| entry
                .file_name()
                .to_string_lossy()
                .starts_with("workspace.v2-"))
            .count(),
        1
    );
}
