use super::*;
use onagents_tools::Source as Bound;

const ID: &str = "document:opaque-handle";
const DATA: &str = "波次甲";

/// A revisioned document provider with no POSIX paths.
#[derive(Default, Clone)]
struct Documents {
    reads: Rc<Cell<u32>>,
    version: Rc<Cell<u32>>,
}

impl FileAccess for Documents {
    fn inspect(&self, paths: &[String]) -> Result<Vec<Bound>, String> {
        if paths != [ID] {
            return Err("unavailable".into());
        }
        Ok(vec![Bound::bound(
            ID.into(),
            DATA.len() as u64,
            "provider".into(),
            self.version.get().to_string(),
        )?])
    }

    fn read_approved(&self, sources: &[Bound]) -> Result<Vec<String>, String> {
        if self.inspect(&[ID.into()])? != sources {
            return Err("revision changed".into());
        }
        self.reads.set(self.reads.get() + 1);
        Ok(vec![DATA.into()])
    }
}

fn with_file() -> Command {
    let mut cmd = start("document");
    cmd.paths.push(ID.into());
    cmd
}

#[test]
fn a_form_answer_cannot_grant_access_and_a_rolled_back_grant_never_reads() {
    let files = Documents::default();
    let fail = Rc::new(Cell::new(false));
    let mut h = configured(
        FailingCommit {
            sql: database(),
            fail: fail.clone(),
        },
        files.clone(),
    );
    let mut cmd = with_file();
    cmd.request_input = true;
    let designer = infer(submit(&mut h, &cmd).unwrap());
    assert_eq!(designer.call.mode, Mode::Surface);
    assert!(!designer.call.prompt.contains(DATA));
    let task = h
        .snapshot(1, 0, Some((designer.ticket, "private JSON")))
        .unwrap()
        .selected
        .unwrap();
    assert!(task.partial.is_empty());
    let surface = r#"{"title":"出发时间","fields":[{"kind":"single","label":"几点","options":["早上","下午"],"required":true}],"actions":["提交"]}"#;
    assert!(h
        .advance(designer.ticket, answer(surface))
        .unwrap()
        .is_none());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.row.unwrap().stage(), Stage::NeedsInput);
    let mut event = command(Operation::SubmitInput, "answer", 1, 2);
    event.ui_event = Some(UiEvent {
        version: 1,
        action: 1,
        surface_id: task.interaction.unwrap().surface.unwrap().id,
        answers: vec![UiAnswer {
            field_id: 1,
            value: Some(ui_answer::Value::Selection(UiSelection {
                indices: vec![2],
            })),
        }],
    });
    assert!(matches!(submit(&mut h, &event), Ok(Action::None)));
    assert_eq!(
        h.snapshot(1, 0, None).unwrap().history[0].stage(),
        Stage::Waiting
    );
    let grant = command(Operation::Approve, "grant", 1, 3);
    fail.set(true);
    assert!(submit(&mut h, &grant).is_err());
    assert_eq!(files.reads.get(), 0);
    let job = infer(submit(&mut h, &grant).unwrap());
    assert!(job.call.prompt.contains(DATA));
    assert!(job.call.prompt.contains("下午"));
    assert!(!job.call.prompt.contains(ID));
    assert!(matches!(submit(&mut h, &grant), Ok(Action::None)));
    assert_eq!(files.reads.get(), 1);
}

#[test]
fn changed_document_never_reaches_a_worker() {
    let files = Documents::default();
    let mut h = configured(database(), files.clone());
    assert!(matches!(submit(&mut h, &with_file()), Ok(Action::None)));
    files.version.set(1);
    assert!(matches!(
        submit(&mut h, &command(Operation::Approve, "grant", 1, 1)),
        Ok(Action::None)
    ));
    let view = h.snapshot(1, 0, None).unwrap();
    assert_eq!(view.busy_task, 0);
    assert_eq!(view.history[0].stage(), Stage::Interrupted);
    assert_eq!(files.reads.get(), 0);
}

#[test]
fn every_role_needs_its_own_reservation_and_private_output_is_never_streamed() {
    let files = Documents::default();
    let mut h = configured(database(), files.clone());
    let mut save = command(Operation::SaveTeam, "team", 0, 0);
    save.team = Some(Team {
        name: "小组".into(),
        editor: Some(member("编辑")),
        researcher: Some(member("研究")),
        reviewer: Some(member("校对")),
        ..Default::default()
    });
    assert!(matches!(submit(&mut h, &save), Ok(Action::None)));
    let mut cmd = with_file();
    cmd.team = h.snapshot(0, 0, None).unwrap().teams.pop();
    assert!(matches!(submit(&mut h, &cmd), Ok(Action::None)));
    let mut job = infer(submit(&mut h, &command(Operation::Approve, "grant", 1, 1)).unwrap());
    for (mode, text) in [
        (Mode::Select(1), r#"{"1":2}"#),
        (Mode::Question, "已确认？"),
        (Mode::Answer, "已确认。"),
    ] {
        assert_eq!(job.call.mode, mode);
        let view = h.snapshot(1, 0, Some((job.ticket, "not public"))).unwrap();
        assert!(view.selected.unwrap().partial.is_empty());
        let next = h.advance(job.ticket, answer(text)).unwrap().unwrap();
        assert_ne!(job.ticket, next.ticket);
        let before = h.snapshot(1, 0, None).unwrap();
        assert!(h.advance(job.ticket, answer("stale")).unwrap().is_none());
        assert_eq!(h.snapshot(1, 0, None).unwrap(), before);
        job = next;
    }
    assert_eq!(job.call.mode, Mode::Text);
    assert!(h.advance(job.ticket, answer("完成")).unwrap().is_none());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.attempts, 4);
    assert_eq!(task.drafts[0].turns.len(), 3);
    assert_eq!(files.reads.get(), 1);
}

/// The permission can disappear after a grant commits. If even the subsequent
/// interruption cannot commit, this writer must not accept another job.
#[test]
fn terminal_write_failure_after_approval_requires_reopening_without_rereading() {
    struct Revoked(Rc<Cell<bool>>);
    impl FileAccess for Revoked {
        fn inspect(&self, paths: &[String]) -> Result<Vec<Bound>, String> {
            Documents::default().inspect(paths)
        }

        fn read_approved(&self, _: &[Bound]) -> Result<Vec<String>, String> {
            self.0.set(true);
            Err("revoked".into())
        }
    }

    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let fail = Rc::new(Cell::new(false));
    let mut h = configured(
        FailingCommit {
            sql: Sqlite::open(&path).unwrap(),
            fail: fail.clone(),
        },
        Revoked(fail),
    );
    assert!(matches!(submit(&mut h, &with_file()), Ok(Action::None)));
    let grant = command(Operation::Approve, "grant", 1, 1);
    assert!(submit(&mut h, &grant).is_err());
    assert!(h.stopping());
    assert!(submit(&mut h, &start("blocked")).is_err());
    drop(h);

    let files = Documents::default();
    let mut reopened = Harness::new(Sqlite::open(&path).unwrap(), files.clone());
    assert!(matches!(submit(&mut reopened, &grant), Ok(Action::None)));
    let view = reopened.snapshot(1, 0, None).unwrap();
    assert_eq!(view.history[0].stage(), Stage::Interrupted);
    assert_eq!(view.selected.unwrap().attempts, 1);
    assert_eq!(files.reads.get(), 0);
}

const LOOKUP: &str = r#"OA_TOOL {"tool":"find","document":1,"query":"波次"}"#;
const FETCH: &str = r#"OA_TOOL {"tool":"lines","document":1,"start":1,"count":1}"#;
const CALCULATE: &str = r#"OA_TOOL {"tool":"calculate","op":"mul","a":6,"b":7}"#;

fn with_tools() -> Command {
    let mut cmd = with_file();
    cmd.tools = Some(TaskTools {
        calculation: true,
        documents: true,
    });
    cmd
}

#[test]
fn closed_tool_loop_reads_once_charges_before_inference_and_never_saves_private_arguments() {
    let docs = Documents::default();
    let mut h = configured(database(), docs.clone());
    assert!(matches!(submit(&mut h, &with_tools()), Ok(Action::None)));
    assert_eq!(docs.reads.get(), 0);
    let approve = command(Operation::Approve, "yes", 1, 1);
    let initial = infer(submit(&mut h, &approve).unwrap());
    assert!(!initial.call.prompt.contains(ID) && !initial.call.prompt.contains(DATA));
    assert_eq!(docs.reads.get(), 1);
    assert!(h
        .snapshot(1, 0, Some((initial.ticket, LOOKUP)))
        .unwrap()
        .selected
        .unwrap()
        .partial
        .is_empty());
    let lookup = h.advance(initial.ticket, answer(LOOKUP)).unwrap().unwrap();
    assert!(lookup.call.prompt.contains(r#""matches":[1]"#));
    assert!(!lookup.call.prompt.contains(DATA));
    assert_eq!(
        h.snapshot(1, 0, None).unwrap().selected.unwrap().attempts,
        2
    );
    assert!(h.advance(initial.ticket, answer(LOOKUP)).unwrap().is_none());
    let excerpt = h.advance(lookup.ticket, answer(FETCH)).unwrap().unwrap();
    assert!(excerpt.call.prompt.contains(DATA) && !excerpt.call.prompt.contains(ID));
    let calculation = h
        .advance(excerpt.ticket, answer(CALCULATE))
        .unwrap()
        .unwrap();
    assert!(calculation.call.prompt.contains(r#""value":42"#));
    assert!(calculation.call.prompt.contains(DATA));
    assert_eq!(docs.reads.get(), 1);
    assert!(matches!(submit(&mut h, &approve), Ok(Action::None)));
    assert!(h
        .advance(calculation.ticket, answer("已核验"))
        .unwrap()
        .is_none());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.row.as_ref().unwrap().stage(), Stage::Review);
    assert_eq!(task.attempts, 4);
    assert_eq!(task.tool_events.len(), 3);
    assert_eq!(
        task.tool_events
            .iter()
            .map(|e| e.kind())
            .collect::<Vec<_>>(),
        [
            ToolKind::FindInDocument,
            ToolKind::ReadLines,
            ToolKind::Calculate
        ]
    );
    assert_eq!(
        task.tool_events
            .iter()
            .map(|e| e.document)
            .collect::<Vec<_>>(),
        [1, 1, 0]
    );
    assert!(task
        .tool_events
        .iter()
        .enumerate()
        .all(|(i, e)| e.attempt == i as u32 + 1
            && e.revision == 2
            && e.created > 0
            && e.outcome() == ToolOutcome::ToolSucceeded));
    assert_eq!(task.drafts[0].input_tokens, 48);
    assert_eq!(task.drafts[0].output_tokens, 12);
    assert_eq!(task.drafts[0].text, "已核验");
    let debug = format!("{task:?}");
    assert!(!debug.contains("波次") && !debug.contains("OA_TOOL"));
}

#[test]
fn switched_off_or_denied_tool_never_gets_a_followup_and_audit_survives_crash() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let docs = Documents::default();
    let mut h = configured(Sqlite::open(&path).unwrap(), docs.clone());
    let mut cmd = with_tools();
    cmd.tools.as_mut().unwrap().calculation = false;
    assert!(matches!(submit(&mut h, &cmd), Ok(Action::None)));
    let first = infer(submit(&mut h, &command(Operation::Approve, "approve", 1, 1)).unwrap());
    assert!(!first.call.prompt.contains("calculate"));
    assert!(h
        .advance(first.ticket, answer(CALCULATE))
        .unwrap()
        .is_none());
    let current = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(current.tool_events[0].outcome(), ToolOutcome::ToolDenied);
    assert_eq!(current.row.unwrap().stage(), Stage::Interrupted);
    assert!(matches!(
        submit(&mut h, &command(Operation::Retry, "retry", 1, 3)),
        Ok(Action::None)
    ));
    assert_eq!(docs.reads.get(), 1);
    let fresh = infer(submit(&mut h, &command(Operation::Approve, "again", 1, 4)).unwrap());
    h.advance(fresh.ticket, answer(FETCH)).unwrap().unwrap();
    drop(h);
    let mut h = Harness::new(Sqlite::open(&path).unwrap(), docs.clone());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.row.unwrap().stage(), Stage::Interrupted);
    assert_eq!(task.tool_events.len(), 2);
    assert_eq!(task.attempts, 3);
    assert_eq!(docs.reads.get(), 2);
    assert!(matches!(
        submit(&mut h, &command(Operation::Approve, "again", 1, 4)),
        Ok(Action::None)
    ));
    assert_eq!(docs.reads.get(), 2);
}

#[test]
fn tool_limit_failures_are_redacted_and_do_not_escape_into_other_tasks() {
    let mut h = configured(database(), NoFiles);
    let mut cmd = start("limit");
    cmd.tools = Some(TaskTools {
        calculation: true,
        documents: false,
    });
    let mut active = infer(submit(&mut h, &cmd).unwrap());
    for i in 1..=4 {
        active = h
            .advance(active.ticket, answer(CALCULATE))
            .unwrap()
            .unwrap();
        assert_eq!(
            h.snapshot(1, 0, None).unwrap().selected.unwrap().attempts,
            i + 1
        );
    }
    assert!(h
        .advance(active.ticket, answer(CALCULATE))
        .unwrap()
        .is_none());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(
        task.tool_events.last().unwrap().outcome(),
        ToolOutcome::ToolBudget
    );
    assert!(task.drafts.is_empty());
    assert_eq!(task.attempts, 5);
    cmd.command_id = "invalid".into();
    let active = infer(submit(&mut h, &cmd).unwrap());
    let invalid = r#"OA_TOOL {"tool":"shell","command":"private value"}"#;
    assert!(h.advance(active.ticket, answer(invalid)).unwrap().is_none());
    let task = h.snapshot(2, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.tool_events[0].outcome(), ToolOutcome::ToolInvalid);
    assert_eq!(task.tool_events[0].kind(), ToolKind::UnknownTool);
    assert!(!format!("{task:?}").contains("private value"));
    let plain = infer(submit(&mut h, &start("plain")).unwrap());
    assert!(!plain.call.prompt.contains("OA_TOOL"));
    assert!(h
        .advance(plain.ticket, answer(CALCULATE))
        .unwrap()
        .is_none());
    let task = h.snapshot(3, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.drafts[0].text, CALCULATE);
    assert!(task.tool_events.is_empty());
}

#[test]
fn cancellation_rejects_late_tool_output_and_policy_cannot_be_injected_during_approval() {
    let docs = Documents::default();
    let mut h = configured(database(), docs.clone());
    assert!(matches!(submit(&mut h, &with_tools()), Ok(Action::None)));
    let mut approve = command(Operation::Approve, "bad", 1, 1);
    approve.tools = with_tools().tools;
    assert!(submit(&mut h, &approve).is_err());
    assert_eq!(docs.reads.get(), 0);
    let first = infer(submit(&mut h, &command(Operation::Approve, "ok", 1, 1)).unwrap());
    let second = h.advance(first.ticket, answer(FETCH)).unwrap().unwrap();
    assert!(matches!(
        submit(&mut h, &command(Operation::Cancel, "cancel", 1, 2)),
        Ok(Action::Cancel)
    ));
    assert!(h.advance(second.ticket, answer(LOOKUP)).unwrap().is_none());
    let task = h.snapshot(1, 0, None).unwrap().selected.unwrap();
    assert_eq!(task.tool_events.len(), 1);
    assert_eq!(task.row.unwrap().stage(), Stage::Cancelled);
    assert_eq!(task.attempts, 2);
}
