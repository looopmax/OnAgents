use super::support::{open, Store};
use super::*;
use onagents_models::Completion;
use onagents_scheduler::{Conditions, Effect, MAX_CALLS};
use onagents_tools::linux as files;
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

fn command(operation: Operation, id: &str, task_id: u32, revision: u32) -> Command {
    Command {
        version: 3,
        operation: operation as i32,
        command_id: id.into(),
        task_id,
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

fn selected(store: &Store) -> Task {
    store.snapshot(1, 0).unwrap().selected.unwrap()
}

fn member(name: &str, instructions: &str, avatar: u32) -> Member {
    Member {
        name: name.into(),
        instructions: instructions.into(),
        avatar,
    }
}

fn team(name: &str) -> Team {
    Team {
        name: name.into(),
        editor: Some(member("编辑甲", "整理并撰写", 1)),
        researcher: Some(member("研究乙", "查找资料", 2)),
        reviewer: Some(member("审核丙", "核对证据", 3)),
        ..Default::default()
    }
}

fn configure_member(store: &mut Store) {
    let mut cmd = command(Operation::SaveMember, "member", 0, 0);
    cmd.member = Some(member("本机成员", "本机职责", 0));
    apply(store, &cmd).unwrap();
}

fn save_team(store: &mut Store, id: &str, team: Team) {
    let mut cmd = command(Operation::SaveTeam, id, 0, 0);
    cmd.team = Some(team);
    apply(store, &cmd).unwrap();
}

fn source() -> (tempfile::TempDir, String) {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("资料.txt");
    fs::write(&path, "供小组核对的资料").unwrap();
    (dir, path.to_str().unwrap().to_owned())
}

fn starts(team: Team, path: &str, id: &str) -> Command {
    let mut cmd = command(Operation::Start, id, 0, 0);
    cmd.text = "整理资料".into();
    cmd.paths.push(path.into());
    cmd.team = Some(team);
    cmd
}

fn backup_files(path: &Path) -> Vec<std::path::PathBuf> {
    let stem = path.file_stem().unwrap().to_string_lossy();
    fs::read_dir(path.parent().unwrap())
        .unwrap()
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|p| {
            p.file_name()
                .unwrap()
                .to_string_lossy()
                .starts_with(&format!("{stem}.v1-"))
        })
        .collect()
}

#[test]
fn v1_upgrade_backs_up_once_and_keeps_accepted_old_json() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state.sqlite3");
    let row = TaskRow {
        id: 1,
        goal: "旧版已验收任务".into(),
        stage: Stage::Accepted as i32,
        revision: 9,
        member_name: "旧成员".into(),
        ..Default::default()
    };
    let task = Task {
        row: Some(row.clone()),
        member: Some(member("旧成员", "旧职责", 1)),
        drafts: vec![Draft {
            version: 1,
            text: "旧版已验收正文".into(),
            instruction: String::new(),
            ..Default::default()
        }],
        ..Default::default()
    };
    let record = Record {
        task,
        files: vec![],
        spent_ms: 500,
        context: Default::default(),
    };
    let mut old_json = serde_json::to_value(record).unwrap();
    let old_task = old_json["task"].as_object_mut().unwrap();
    old_task.remove("team");
    old_task.remove("interaction");
    old_task.remove("execution_device");
    old_task["row"]
        .as_object_mut()
        .unwrap()
        .remove("session_id");
    old_task.remove("step");
    old_task.remove("turns");
    old_task.remove("budget_exhausted");
    old_task["row"].as_object_mut().unwrap().remove("team_name");
    old_task["row"].as_object_mut().unwrap().remove("team_id");
    old_task["drafts"][0]
        .as_object_mut()
        .unwrap()
        .remove("turns");

    let conn = Connection::open(&path).unwrap();
    conn.execute_batch(
        "CREATE TABLE tasks(id INTEGER PRIMARY KEY,stage INTEGER NOT NULL,summary BLOB NOT NULL,data BLOB NOT NULL);
         CREATE TABLE settings(id INTEGER PRIMARY KEY CHECK(id=1),member BLOB NOT NULL);
         CREATE TABLE receipts(id TEXT PRIMARY KEY,digest BLOB NOT NULL,selected INTEGER NOT NULL);
         PRAGMA user_version=1;",
    )
    .unwrap();
    conn.execute(
        "INSERT INTO tasks(id,stage,summary,data) VALUES (1,?,?,?)",
        params![
            row.stage,
            row.encode_to_vec(),
            serde_json::to_vec(&old_json).unwrap()
        ],
    )
    .unwrap();
    conn.execute(
        "INSERT INTO settings(id,member) VALUES (1,?)",
        [member("旧成员", "旧职责", 1).encode_to_vec()],
    )
    .unwrap();
    drop(conn);

    let store = open(&path).unwrap();
    assert_eq!(
        store
            .snapshot(1, 0)
            .unwrap()
            .selected
            .unwrap()
            .row
            .unwrap()
            .stage(),
        Stage::Accepted
    );
    let upgraded = super::record(&store.storage().conn, 1).unwrap().task;
    assert_eq!(upgraded.row.unwrap().team_id, 0);
    assert!(upgraded.team.is_none());
    assert!(upgraded.drafts[0].turns.is_empty());
    assert_eq!(backup_files(&path).len(), 1);
    drop(store);

    let store = open(&path).unwrap();
    assert_eq!(
        store.snapshot(1, 0).unwrap().selected.unwrap().drafts[0].text,
        "旧版已验收正文"
    );
    assert_eq!(backup_files(&path).len(), 1);
}

#[test]
fn team_commands_freeze_roles_and_gate_call_reservations() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state.sqlite3");
    let mut store = open(&path).unwrap();
    configure_member(&mut store);

    let mut blocked = starts(team("小组甲"), "/not/used", "blocked");
    blocked.paths.clear();
    let denied = Conditions {
        can_run: Err("模型尚未就绪".into()),
        ..available()
    };
    assert!(store
        .apply(&blocked, b"blocked", denied)
        .err()
        .unwrap()
        .contains("模型尚未就绪"));
    assert_eq!(store.snapshot(0, 0).unwrap().total, 0);

    save_team(&mut store, "create-team", team("小组甲"));
    let saved = store.snapshot(0, 0).unwrap().teams.remove(0);
    assert_eq!(saved.revision, 1);

    let mut changed = saved.clone();
    changed.name = "小组甲改名".into();
    changed.researcher = Some(member("研究新", "重查资料", 4));
    save_team(&mut store, "edit-team", changed);
    let saved = store.snapshot(0, 0).unwrap().teams.remove(0);
    assert_eq!(saved.revision, 2);

    let (_source_dir, source_path) = source();
    let start = starts(
        Team {
            id: saved.id,
            revision: saved.revision,
            name: "命令伪造字段".into(),
            ..Default::default()
        },
        &source_path,
        "start-team",
    );
    assert!(matches!(apply(&mut store, &start), Ok((1, Effect::None))));
    assert_eq!(
        store.snapshot(0, 0).unwrap().history[0].team_name,
        "小组甲改名"
    );
    assert!(!selected(&store).budget_exhausted);
    assert_eq!(
        store
            .snapshot(0, 100)
            .unwrap()
            .pending_by_team
            .get(&saved.id),
        Some(&1)
    );
    let mut duplicate = start.clone();
    duplicate.command_id = "another-task-same-team".into();
    assert!(apply(&mut store, &duplicate).is_err());
    assert_eq!(store.snapshot(0, 0).unwrap().total, 1);
    assert_eq!(selected(&store).attempts, 0);
    assert_eq!(selected(&store).row.unwrap().stage(), Stage::Waiting);

    let approve = command(Operation::Approve, "approve-team", 1, 1);
    let (_, Effect::Run(work)) = apply(&mut store, &approve).unwrap() else {
        panic!("批准后应启动小组任务")
    };
    assert_eq!(work.task.team.as_ref().unwrap(), &saved);
    assert_eq!(work.task.member.as_ref().unwrap().name, "编辑甲");
    assert_eq!(
        work.task
            .team
            .as_ref()
            .unwrap()
            .researcher
            .as_ref()
            .unwrap()
            .name,
        "研究新"
    );
    assert_eq!(work.task.attempts, 1);

    store
        .reserve_next(1, 2, Duration::from_secs(3), Step::Question)
        .unwrap();
    assert_eq!(selected(&store).attempts, 2);
    let cancel = command(Operation::Cancel, "cancel-team", 1, 2);
    assert!(matches!(
        apply(&mut store, &cancel),
        Ok((_, Effect::Cancel))
    ));
    assert!(store
        .reserve_next(1, 2, Duration::from_secs(4), Step::Question)
        .is_err());
    assert_eq!(selected(&store).attempts, 2);
}

#[test]
fn same_named_members_do_not_inherit_another_teams_evidence_after_restart() {
    use onagents_scheduler::collaboration::{Flow, Next};
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state.sqlite3");
    let mut store = open(&path).unwrap();
    configure_member(&mut store);
    save_team(&mut store, "create-a", team("甲组"));
    save_team(&mut store, "create-b", team("乙组"));
    let teams = store.snapshot(0, 0).unwrap().teams;
    let completion = |text: &str| Completion {
        text: text.into(),
        input_tokens: 10,
        output_tokens: 8,
        turns: vec![],
    };
    let first = dir.path().join("first.md");
    fs::write(&first, "ONLY_FOR_A").unwrap();
    let start = starts(teams[0].clone(), first.to_str().unwrap(), "start-a");
    apply(&mut store, &start).unwrap();
    let grant = command(Operation::Approve, "approve-a", 1, 1);
    let (_, Effect::Run(work)) = apply(&mut store, &grant).unwrap() else {
        panic!("no first task")
    };
    let docs = files::read_approved(&work.files).unwrap();
    let (mut flow, call) = Flow::begin(work.task, docs).unwrap();
    assert!(call.prompt.contains("ONLY_FOR_A"));
    for out in [r#"{"1":2}"#, "ONLY_FOR_A？", "ONLY_FOR_A。"] {
        assert!(matches!(flow.advance(completion(out)), Ok(Next::Run(_))));
        store
            .reserve_next(1, 2, Duration::ZERO, Step::Question)
            .unwrap();
    }
    let Next::Finish(done) = flow.advance(completion("SUMMARY_FOR_A")).unwrap() else {
        panic!("no first draft")
    };
    store.complete(1, 2, Duration::ZERO, Ok(done)).unwrap();
    let mut accept = command(Operation::Accept, "accept-a", 1, 3);
    accept.draft_version = 1;
    apply(&mut store, &accept).unwrap();
    drop(store);
    fs::remove_file(first).unwrap();

    let mut store = open(&path).unwrap();
    let second = dir.path().join("second.md");
    fs::write(&second, "ONLY_FOR_B").unwrap();
    let start = starts(teams[1].clone(), second.to_str().unwrap(), "start-b");
    apply(&mut store, &start).unwrap();
    // An identical receipt is read-only. Retargeting it is also rejected.
    assert!(matches!(apply(&mut store, &grant), Ok((1, Effect::None))));
    let mut forged = grant.clone();
    forged.task_id = 2;
    assert!(apply(&mut store, &forged).is_err());
    let other = store.snapshot(2, 0).unwrap().selected.unwrap();
    assert_eq!(other.row.as_ref().unwrap().stage(), Stage::Waiting);
    assert!(other.drafts.is_empty() && other.turns.is_empty() && other.attempts == 0);
    let grant = command(Operation::Approve, "approve-b", 2, 1);
    let (_, Effect::Run(work)) = apply(&mut store, &grant).unwrap() else {
        panic!("no second task")
    };
    let docs = files::read_approved(&work.files).unwrap();
    let (mut flow, mut call) = Flow::begin(work.task, docs).unwrap();
    for out in [r#"{"1":2}"#, "核实内容？", "ONLY_FOR_B。", "乙组结果"] {
        assert!(call.prompt.contains("ONLY_FOR_B"));
        assert!(!call.prompt.contains("ONLY_FOR_A"));
        assert!(!call.prompt.contains("SUMMARY_FOR_A"));
        match flow.advance(completion(out)).unwrap() {
            Next::Run(next) => call = next,
            Next::Tool { .. } => panic!("team handoff cannot invoke a personal task tool"),
            Next::Finish(done) => {
                assert!(!serde_json::to_string(&done.turns)
                    .unwrap()
                    .contains("FOR_A"));
                return;
            }
        }
    }
    panic!("missing second draft")
}

#[test]
fn a_crash_between_roles_needs_a_fresh_grant_and_discards_partial_turns() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("state.sqlite3");
    let mut store = open(&path).unwrap();
    configure_member(&mut store);
    save_team(&mut store, "create", team("中断测试"));
    let saved = store.snapshot(0, 0).unwrap().teams.remove(0);
    let (_source_dir, file) = source();
    apply(&mut store, &starts(saved, &file, "start")).unwrap();
    let approve = command(Operation::Approve, "grant", 1, 1);
    apply(&mut store, &approve).unwrap();
    store
        .reserve_next(1, 2, Duration::from_secs(20), Step::Question)
        .unwrap();
    drop(store);
    let mut store = open(&path).unwrap();
    let after = selected(&store);
    assert_eq!(after.row.as_ref().unwrap().stage(), Stage::Interrupted);
    assert_eq!(after.attempts, 2);
    assert!(after.drafts.is_empty() && after.turns.is_empty() && after.partial.is_empty());
    assert_eq!(after.step(), Step::Idle);
    assert_eq!(record(&store.storage().conn, 1).unwrap().spent_ms, 20000);
    assert!(matches!(apply(&mut store, &approve), Ok((1, Effect::None))));
    let retry = command(Operation::Retry, "retry", 1, 3);
    assert!(matches!(apply(&mut store, &retry), Ok((1, Effect::None))));
    assert_eq!(selected(&store).row.unwrap().stage(), Stage::Waiting);
    assert!(matches!(apply(&mut store, &approve), Ok((1, Effect::None))));
    assert_eq!(selected(&store).attempts, 2);
    let fresh = command(Operation::Approve, "new-grant", 1, 4);
    assert!(matches!(apply(&mut store, &fresh), Ok((1, Effect::Run(_)))));
    assert_eq!(selected(&store).attempts, 3);
}

#[test]
fn exhausted_team_task_cannot_be_revised() {
    let mut store = open(Path::new(":memory:")).unwrap();
    configure_member(&mut store);
    save_team(&mut store, "quota-team", team("小组额度"));
    let saved = store.snapshot(0, 0).unwrap().teams.remove(0);
    let (_source_dir, source_path) = source();
    let start = starts(saved, &source_path, "quota-start");
    apply(&mut store, &start).unwrap();
    let approve = command(Operation::Approve, "quota-approve", 1, 1);
    let (_, Effect::Run(_)) = apply(&mut store, &approve).unwrap() else {
        panic!()
    };
    for _ in 0..(MAX_CALLS - 1) {
        store
            .reserve_next(1, 2, Duration::ZERO, Step::Question)
            .unwrap();
    }
    assert_eq!(selected(&store).attempts, MAX_CALLS);
    store
        .complete(
            1,
            2,
            Duration::ZERO,
            Ok(Completion {
                text: "第一版正文".into(),
                turns: vec![],
                input_tokens: 8,
                output_tokens: 4,
            }),
        )
        .unwrap();
    let mut revise = command(Operation::Revise, "quota-revise", 1, 3);
    revise.draft_version = 1;
    revise.text = "请重点核实结论".into();
    assert!(apply(&mut store, &revise).err().unwrap().contains("用完"));
    let after = selected(&store);
    assert!(after.budget_exhausted);
    assert_eq!(after.row.unwrap().stage(), Stage::Review);
    assert_eq!(after.attempts, MAX_CALLS);
    assert_eq!(after.drafts.len(), 1);
    let mut accept = command(Operation::Accept, "quota-accept", 1, 3);
    accept.draft_version = 1;
    apply(&mut store, &accept).unwrap();
    let mut renamed = store.snapshot(0, 0).unwrap().teams.remove(0);
    renamed.name = "另一个名字".into();
    save_team(&mut store, "renamed-team", renamed);
    assert_eq!(
        store.snapshot(0, 0).unwrap().history[0].team_name,
        "小组额度"
    );
}
