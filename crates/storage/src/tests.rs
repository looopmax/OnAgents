use super::support::{open, Store};
use super::*;
use onagents_models::Completion;
use onagents_scheduler::{Conditions, Effect, LIMIT_MS, MAX_CALLS};
use onagents_tools::linux as files;
use sha2::{Digest, Sha256};
use std::fs;
use std::time::Duration;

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
fn apply(store: &mut Store, command: &Command) -> Result<(u32, Effect), String> {
    store.apply(
        command,
        &Sha256::digest(command.encode_to_vec()),
        available(),
    )
}
fn configured(path: &Path) -> Store {
    let mut store = open(path).unwrap();
    let mut save = command(Operation::SaveMember, "settings", 0, 0);
    save.member = Some(Member {
        name: "阿澈".into(),
        instructions: "根据资料写作".into(),
        avatar: 1,
    });
    apply(&mut store, &save).unwrap();
    store
}
fn start() -> Command {
    Command {
        text: "整理周报".into(),
        ..command(Operation::Start, "start", 0, 0)
    }
}
fn selected(s: &Store) -> Task {
    s.snapshot(1, 0).unwrap().selected.unwrap()
}
fn finish(s: &Store, revision: u32) {
    s.complete(
        1,
        revision,
        Duration::from_secs(2),
        Ok(Completion {
            text: format!("完成 {revision}"),
            turns: vec![],
            input_tokens: 123,
            output_tokens: 8,
        }),
    )
    .unwrap();
}

#[test]
fn stale_confirmation_cannot_stop_another_job() {
    let mut s = configured(Path::new(":memory:"));
    apply(&mut s, &start()).unwrap();
    let running = || Conditions {
        busy: 1,
        activity_id: "start".into(),
        ..available()
    };
    let mut stop = command(Operation::StopHost, "stop", 0, 0);
    assert!(s.apply(&stop, b"when-idle", running()).is_err());
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Running);
    stop.expected_activity = "start".into();
    assert!(matches!(
        s.apply(&stop, b"confirmed", running()),
        Ok((_, Effect::Stop))
    ));
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Interrupted);
    let mut cancel = command(Operation::CancelInstall, "cancel", 0, 0);
    cancel.expected_activity = "download-1".into();
    let installing = Conditions {
        installing: true,
        activity_id: "download-2".into(),
        ..available()
    };
    assert!(s.apply(&cancel, b"older", installing).is_err());
}

#[test]
fn missing_model_preserves_member_and_does_not_queue_work() {
    let mut s = configured(Path::new(":memory:"));
    let env = Conditions {
        can_run: Err("缺少模型".into()),
        ..available()
    };
    assert!(s.apply(&start(), b"start", env).is_err());
    let view = s.snapshot(0, 0).unwrap();
    assert_eq!(view.member.unwrap().name, "阿澈");
    assert_eq!(view.total, 0);
    assert!(matches!(apply(&mut s, &start()), Ok((1, Effect::Run(_)))));
}

#[test]
fn rejection_does_not_read_or_persist_documents_and_retry_needs_approval() {
    let tmp = tempfile::tempdir().unwrap();
    let source = tmp.path().join("note.md");
    let marker = "超出模型权限范围的原文";
    fs::write(&source, marker).unwrap();
    fs::File::options()
        .write(true)
        .open(&source)
        .unwrap()
        .set_times(fs::FileTimes::new().set_accessed(UNIX_EPOCH))
        .unwrap();
    let mut s = configured(&tmp.path().join("data"));
    let mut c = start();
    c.paths.push(source.to_str().unwrap().into());
    assert!(matches!(apply(&mut s, &c), Ok((1, Effect::None))));
    let decline = command(Operation::Decline, "decline", 1, 1);
    apply(&mut s, &decline).unwrap();
    assert!(apply(&mut s, &command(Operation::Approve, "old", 1, 1)).is_err());
    assert_eq!(selected(&s).attempts, 0);
    assert_eq!(
        fs::metadata(&source).unwrap().accessed().unwrap(),
        UNIX_EPOCH
    );
    assert!(
        !serde_json::to_string(&record(&s.storage().conn, 1).unwrap())
            .unwrap()
            .contains(marker)
    );
    assert!(matches!(
        apply(&mut s, &command(Operation::Retry, "retry", 1, 2)),
        Ok((1, Effect::None))
    ));
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Waiting);
    let c = command(Operation::Approve, "grant", 1, 3);
    let (_, Effect::Run(rec)) = apply(&mut s, &c).unwrap() else {
        panic!()
    };
    assert_eq!(files::read_approved(&rec.files).unwrap(), [marker]);
    assert!(matches!(apply(&mut s, &c), Ok((1, Effect::None))));
    assert_eq!(selected(&s).attempts, 1);
    let changed = command(Operation::Decline, "grant", 1, 3);
    assert!(apply(&mut s, &changed).is_err());
}

#[test]
fn cancel_fences_late_result_and_duplicate_commands() {
    let mut s = configured(Path::new(":memory:"));
    apply(&mut s, &start()).unwrap();
    let cancelled = command(Operation::Cancel, "cancel", 1, 1);
    assert!(matches!(apply(&mut s, &cancelled), Ok((_, Effect::Cancel))));
    finish(&s, 1);
    finish(&s, 2);
    assert!(matches!(apply(&mut s, &start()), Ok((1, Effect::None))));
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Cancelled);
    assert!(selected(&s).drafts.is_empty());
    assert!(apply(&mut s, &command(Operation::Retry, "retry", 1, 2)).is_err());
}

#[test]
fn revision_uses_frozen_member_and_only_latest_can_be_accepted() {
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("state");
    let mut s = configured(&path);
    apply(&mut s, &start()).unwrap();
    finish(&s, 1);
    let mut save = command(Operation::SaveMember, "edit", 0, 0);
    save.member = Some(Member {
        name: "柚子".into(),
        instructions: "核对".into(),
        avatar: 1,
    });
    apply(&mut s, &save).unwrap();
    let mut revise = command(Operation::Revise, "request", 1, 2);
    revise.draft_version = 1;
    revise.text = "风险优先".into();
    let (_, Effect::Run(work)) = apply(&mut s, &revise).unwrap() else {
        panic!()
    };
    assert_eq!(work.task.member.unwrap().name, "阿澈");
    finish(&s, 3);
    let mut accept = command(Operation::Accept, "accept", 1, 4);
    accept.draft_version = 1;
    assert!(apply(&mut s, &accept).is_err());
    accept.draft_version = 2;
    apply(&mut s, &accept).unwrap();
    drop(s);
    let mut s = open(&path).unwrap();
    assert!(matches!(apply(&mut s, &accept), Ok((1, Effect::None))));
    let t = selected(&s);
    assert_eq!(t.row.unwrap().stage(), Stage::Accepted);
    assert_eq!(t.drafts.len(), 2);
    assert_eq!(t.drafts[1].instruction, "风险优先");
}

#[test]
fn crash_requires_explicit_retry_and_preserves_active_time() {
    let tmp = tempfile::tempdir().unwrap();
    let path = tmp.path().join("state");
    let mut s = configured(&path);
    apply(&mut s, &start()).unwrap();
    s.checkpoint(1, 1, Duration::from_secs(10)).unwrap();
    drop(s);
    let mut s = open(&path).unwrap();
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Interrupted);
    assert!(matches!(apply(&mut s, &start()), Ok((1, Effect::None))));
    let (_, Effect::Run(rec)) = apply(&mut s, &command(Operation::Retry, "retry", 1, 2)).unwrap()
    else {
        panic!()
    };
    assert_eq!(rec.task.attempts, 2);
    assert_eq!(rec.spent_ms, 10_000);
    s.complete(1, 3, Duration::from_millis(LIMIT_MS), Err("超时".into()))
        .unwrap();
    assert!(apply(&mut s, &command(Operation::Retry, "again", 1, 4)).is_err());
}

#[test]
fn concurrent_start_rolls_back_and_attempt_budget_is_finite() {
    let mut s = configured(Path::new(":memory:"));
    let blocked = Conditions {
        busy: 2,
        ..available()
    };
    assert!(s.apply(&start(), b"blocked", blocked).is_err());
    assert_eq!(s.snapshot(0, 0).unwrap().total, 0);
    apply(&mut s, &start()).unwrap();
    for attempt in 1..=MAX_CALLS {
        s.complete(
            1,
            attempt * 2 - 1,
            Duration::from_secs(1),
            Err("中断".into()),
        )
        .unwrap();
        let retry = command(
            Operation::Retry,
            &format!("retry-{attempt}"),
            1,
            attempt * 2,
        );
        assert_eq!(apply(&mut s, &retry).is_ok(), attempt < MAX_CALLS);
    }
    assert_eq!(selected(&s).attempts, MAX_CALLS);
}

#[test]
fn unchanged_text_is_not_a_new_version() {
    let mut s = configured(Path::new(":memory:"));
    apply(&mut s, &start()).unwrap();
    finish(&s, 1);
    let mut change = command(Operation::Revise, "revise", 1, 2);
    change.draft_version = 1;
    change.text = "换个角度".into();
    apply(&mut s, &change).unwrap();
    s.complete(
        1,
        3,
        Duration::from_secs(4),
        Ok(Completion {
            text: "完成  1  ".into(),
            turns: vec![],
            input_tokens: 200,
            output_tokens: 8,
        }),
    )
    .unwrap();
    let t = selected(&s);
    assert_eq!(t.drafts.len(), 1);
    assert_eq!(t.row.unwrap().stage(), Stage::Review);
    assert!(!t.error.is_empty());
    assert_eq!(t.attempts, 2);
}

#[test]
fn changed_source_after_decline_needs_a_new_selection() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("notes.md");
    fs::write(&file, b"first").unwrap();
    let mut s = configured(Path::new(":memory:"));
    let mut begin = start();
    begin.paths.push(file.to_string_lossy().into_owned());
    apply(&mut s, &begin).unwrap();
    apply(&mut s, &command(Operation::Decline, "deny", 1, 1)).unwrap();
    fs::remove_file(&file).unwrap();
    fs::write(&file, b"other").unwrap();
    assert!(apply(&mut s, &command(Operation::Retry, "retry", 1, 2)).is_err());
    assert_eq!(selected(&s).row.unwrap().stage(), Stage::Declined);
}

#[test]
fn a_mismatched_private_binding_cannot_produce_a_grant() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("a.txt");
    fs::write(&file, "original").unwrap();
    let mut store = configured(Path::new(":memory:"));
    let mut begin = start();
    begin.paths.push(file.to_string_lossy().into_owned());
    apply(&mut store, &begin).unwrap();
    let mut rec = record(&store.storage().conn, 1).unwrap();
    rec.task.sources[0].path = "another.txt".into();
    save(&store.storage().conn, &rec).unwrap();
    assert!(apply(&mut store, &command(Operation::Approve, "approve", 1, 1)).is_err());
    assert!(store.snapshot(1, 0).is_err());
}
