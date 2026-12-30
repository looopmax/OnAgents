use super::*;
use onagents_memory::Memory;
use std::collections::BTreeSet;

fn opt_in(db: &Sqlite, scope: &str) -> TaskSyncPolicy {
    db.set_sync_scope(scope).unwrap();
    let mut policy = db.task_sync_policy().unwrap().unwrap();
    assert!(!policy.enabled);
    policy.enabled = true;
    db.set_task_sync(&policy, "enable", &[1; 32]).unwrap()
}

fn record(id: u32, session_id: u32, goal: &str) -> Record {
    Record {
        task: Task {
            member: Some(Member {
                name: "测试成员".into(),
                instructions: "仅用于工作区测试".into(),
                ..Default::default()
            }),
            row: Some(TaskRow {
                id,
                session_id,
                goal: goal.into(),
                stage: Stage::Running as i32,
                revision: 1,
                ..Default::default()
            }),
            ..Default::default()
        },
        files: Vec::new(),
        spent_ms: 0,
        context: Memory::default(),
    }
}

fn append_turn(db: &Sqlite, id: u32, session_id: u32, goal: &str) {
    let previous = (id != session_id).then_some((session_id, id - 1));
    let rec = record(id, session_id, goal);
    db.transaction(|j| {
        j.start_session(id, previous)?;
        j.save(&rec)?;
        j.append(&rec, SessionEventKind::Started, Step::Collect)?;
        Ok(())
    })
    .unwrap();
}

fn keys(value: &serde_json::Value) -> BTreeSet<String> {
    value.as_object().unwrap().keys().cloned().collect()
}

fn assert_uid_shape(uid: &str) {
    assert!(uid.starts_with("s_"), "unexpected uid: {uid}");
    assert!((1..=128).contains(&uid.len()));
    assert!(uid
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-'));
}

// A pre-v4 fixture must not carry current sync tables or pending uploads.
pub(super) fn restore_v3_schema(conn: &Connection) {
    conn.execute_batch(
        "DROP TABLE peer_progress; DROP TABLE peer_followups;
         DROP VIEW sync_allowed;
         DROP TABLE sync_policy_receipts;
         DROP TABLE sync_policy;
         DROP TABLE sync_session_owners;
         DROP TABLE sync_session_uids;
         DROP TABLE sync_dirty;
         DROP TABLE sync_clock;
         DROP TABLE sync_remote_sessions;
         DROP TABLE sync_remote_events;
         DROP TABLE sync_pull_state;
         PRAGMA user_version=3;",
    )
    .unwrap();
}

#[test]
fn account_switch_keeps_queues_mirrors_and_cursors_separate() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    opt_in(&db, "project-a");
    append_turn(&db, 1, 1, "只属于 A");
    let first = db.pending_session_push("a", 10).unwrap();
    let write = |scope: &str, cursor| {
        let session = PulledSession {
            session_uid: "collision".into(),
            origin_device_id: scope.into(),
            latest_task: 1,
            accepted: 1,
            compacted: 0,
            sequence: 1,
            memory: Some(scope.into()),
            updated_at: 10,
        };
        let event = PulledSessionEvent {
            id: cursor,
            session_uid: session.session_uid.clone(),
            origin_device_id: scope.into(),
            seq: 1,
            task_id: 1,
            revision: 1,
            kind: 0,
            step: 0,
            created: 1,
            attempt: 1,
            draft: 1,
            task_data: serde_json::json!({"owner":scope}),
        };
        db.apply_session_pull(&[session], &[event], cursor).unwrap();
    };
    write("a", 31);
    opt_in(&db, "project-b");
    assert!(db.list_remote_sessions(10).unwrap().is_empty());
    assert!(db
        .list_remote_session_events("collision", 10)
        .unwrap()
        .is_empty());
    assert_eq!(db.session_pull_cursor().unwrap(), 0);
    assert_eq!(db.ack_session_push(&first).unwrap(), 0);
    assert!(db
        .pending_session_push("b", 10)
        .unwrap()
        .sessions
        .is_empty());
    assert!(db
        .transaction(|j| j.start_session(2, Some((1, 1))))
        .is_err());
    append_turn(&db, 2, 2, "只属于 B");
    write("b", 7);
    assert_eq!(db.session_pull_cursor().unwrap(), 7);
    assert_eq!(
        db.list_remote_sessions(10).unwrap()[0].origin_device_id,
        "b"
    );
    drop(db);
    let db = Sqlite::open(&path).unwrap();
    assert!(db.list_remote_sessions(10).unwrap().is_empty());
    assert!(db
        .pending_session_push("anonymous", 10)
        .unwrap()
        .sessions
        .is_empty());
    db.set_sync_scope("project-a").unwrap();
    assert_eq!(db.session_pull_cursor().unwrap(), 31);
    assert_eq!(
        db.list_remote_sessions(10).unwrap()[0].origin_device_id,
        "a"
    );
    assert_eq!(
        db.list_remote_session_events("collision", 10).unwrap()[0].task_data["owner"],
        "a"
    );
    let pending = db.pending_session_push("a", 10).unwrap();
    // Reopening the synthetic running task records an interruption in its
    // original scope. Even A's own pre-crash acknowledgement is now stale.
    assert_eq!(pending.events.len(), 2);
    assert!(pending.events.iter().all(|event| event.task_id == 1));
    assert_eq!(
        pending.sessions[0].session_uid,
        first.sessions[0].session_uid
    );
    assert_eq!(db.ack_session_push(&first).unwrap(), 0);
    assert_eq!(db.ack_session_push(&pending).unwrap(), 1);
    db.set_sync_scope("project-b").unwrap();
    assert_eq!(
        db.pending_session_push("b", 10).unwrap().events[0].task_id,
        2
    );
}

#[test]
fn upgrading_v4_never_attributes_unknown_rows_to_the_first_login() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    {
        let db = Sqlite::open(&path).unwrap();
        append_turn(&db, 1, 1, "旧账号不能推断");
        restore_v3_schema(&db.conn);
        super::sync::migrate(&db.conn).unwrap();
        db.conn
            .execute_batch(
                "INSERT INTO sync_dirty VALUES(1,1);
             UPDATE sync_pull_state SET cursor=29;
             INSERT INTO sync_remote_sessions VALUES('old','peer',1,0,0,1,NULL,1);
             INSERT INTO sync_remote_events VALUES('old',1,'peer',1,1,1,1,1,1,1,'{}',29);",
            )
            .unwrap();
    }
    let db = Sqlite::open(&path).unwrap();
    assert_eq!(db.session_pull_cursor().unwrap(), 29);
    assert_eq!(db.list_remote_session_events("old", 10).unwrap().len(), 1);
    db.set_sync_scope("new-account").unwrap();
    assert_eq!(db.session_pull_cursor().unwrap(), 0);
    assert!(db
        .pending_session_push("new", 10)
        .unwrap()
        .sessions
        .is_empty());
    assert!(db.list_remote_sessions(10).unwrap().is_empty());
    assert!(db.list_remote_session_events("old", 10).unwrap().is_empty());
    assert!(std::fs::read_dir(dir.path()).unwrap().any(|e| e
        .unwrap()
        .file_name()
        .to_string_lossy()
        .starts_with("workspace.v4-")));
}

#[test]
fn v3_database_migrates_to_v8_and_backfills_session_uids() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    {
        let db = Sqlite::open(&path).unwrap();
        db.transaction(|j| {
            j.start_session(10, None)?;
            j.start_session(20, None)?;
            Ok(())
        })
        .unwrap();
        restore_v3_schema(&db.conn);
    }
    let db = Sqlite::open(&path).unwrap();
    let version: i32 = db
        .conn
        .query_row("PRAGMA user_version", [], |r| r.get(0))
        .unwrap();
    assert_eq!(version, 8);
    let backfilled: i64 = db
        .conn
        .query_row("SELECT COUNT(*) FROM sync_session_uids", [], |r| r.get(0))
        .unwrap();
    assert_eq!(backfilled, 2);
    let uid10 = db.session_uid(10).unwrap();
    let uid20 = db.session_uid(20).unwrap();
    assert_uid_shape(&uid10);
    assert_uid_shape(&uid20);
    assert_ne!(uid10, uid20);
    assert_eq!(uid10, db.session_uid(10).unwrap());
    drop(db);
    let db = Sqlite::open(&path).unwrap();
    assert_eq!(uid10, db.session_uid(10).unwrap());
    let backups = std::fs::read_dir(dir.path())
        .unwrap()
        .map(|entry| entry.unwrap().path())
        .filter(|path| {
            path.file_name()
                .unwrap()
                .to_string_lossy()
                .starts_with("workspace.v3-")
        })
        .collect::<Vec<_>>();
    assert_eq!(backups.len(), 1);
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            std::fs::metadata(&backups[0]).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }
    let backup =
        Connection::open_with_flags(&backups[0], rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
            .unwrap();
    assert_eq!(
        backup
            .query_row("PRAGMA user_version", [], |r| r.get::<_, i32>(0))
            .unwrap(),
        3
    );
    assert_eq!(
        backup
            .query_row("SELECT COUNT(*) FROM sessions", [], |r| r.get::<_, i64>(0))
            .unwrap(),
        2
    );
}

#[cfg(target_os = "macos")]
#[test]
fn upgrade_backup_canonicalizes_a_var_parent_alias() {
    let root = Path::new("/var/tmp");
    let dir = tempfile::Builder::new()
        .prefix("onagents-var-alias-")
        .tempdir_in(root)
        .unwrap();
    assert!(dir.path().starts_with(root));
    assert_ne!(dir.path(), dir.path().canonicalize().unwrap());
    let path = dir.path().join("workspace.sqlite3");
    {
        let db = Sqlite::open(&path).unwrap();
        append_turn(&db, 1, 1, "保留旧版数据");
        restore_v3_schema(&db.conn);
    }

    let db = Sqlite::open(&path).unwrap();
    let version: i32 = db
        .conn
        .query_row("PRAGMA user_version", [], |row| row.get(0))
        .unwrap();
    assert_eq!(version, 8);
    let backups = std::fs::read_dir(dir.path())
        .unwrap()
        .map(|entry| entry.unwrap().path())
        .filter(|backup| {
            backup
                .file_name()
                .unwrap()
                .to_string_lossy()
                .starts_with("workspace.v3-")
        })
        .collect::<Vec<_>>();
    assert_eq!(backups.len(), 1);
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            std::fs::metadata(&backups[0]).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }
}

#[test]
fn local_writes_mark_dirty_and_push_batch_matches_wire_contract() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    opt_in(&db, "account");
    append_turn(&db, 1, 1, "第一问");
    append_turn(&db, 2, 1, "第二问");
    db.transaction(|j| j.accept(1, Some(&Memory::default())))
        .unwrap();

    let uid = db.session_uid(1).unwrap();
    assert_uid_shape(&uid);
    assert_eq!(uid.len(), 34);

    let batch = db.pending_session_push("device-xyz", 10).unwrap();
    assert_eq!(batch.sessions.len(), 1);
    assert_eq!(batch.events.len(), 2);
    assert_eq!(batch.sessions[0].session_uid, uid);
    assert_eq!(batch.sessions[0].origin_device_id, "device-xyz");
    assert_eq!(batch.sessions[0].latest_task, 2);
    assert_eq!(batch.sessions[0].accepted, 1);
    assert_eq!(batch.sessions[0].sequence, 2);
    assert_eq!(batch.sessions[0].memory, None);

    let summary_json = serde_json::to_value(&batch.sessions[0]).unwrap();
    let expected_summary: BTreeSet<String> = [
        "session_uid",
        "origin_device_id",
        "latest_task",
        "accepted",
        "compacted",
        "sequence",
        "memory",
        "updated_at",
    ]
    .into_iter()
    .map(str::to_owned)
    .collect();
    assert_eq!(keys(&summary_json), expected_summary);

    let event_json = serde_json::to_value(&batch.events[0]).unwrap();
    let expected_event: BTreeSet<String> = [
        "session_uid",
        "seq",
        "task_id",
        "revision",
        "kind",
        "step",
        "created",
        "attempt",
        "draft",
        "task_data",
    ]
    .into_iter()
    .map(str::to_owned)
    .collect();
    assert_eq!(keys(&event_json), expected_event);

    assert_eq!(batch.events[0].seq, 1);
    assert_eq!(batch.events[1].seq, 2);
    assert_eq!(batch.events[0].task_id, 1);
    assert_eq!(batch.events[1].task_id, 2);
    assert_eq!(
        batch.events[0].task_data,
        serde_json::json!({"task":{"row":{"goal":"第一问"},"drafts":[]}})
    );
    assert_eq!(
        batch.events[1].task_data["task"]["row"]["goal"],
        serde_json::json!("第二问")
    );
}

#[test]
fn concurrent_write_during_push_keeps_session_dirty() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    opt_in(&db, "account");
    append_turn(&db, 1, 1, "第一轮");

    let first = db.pending_session_push("device-a", 10).unwrap();
    assert_eq!(first.sessions.len(), 1);
    assert_eq!(first.events.len(), 1);

    append_turn(&db, 2, 1, "推送期间的新写入");

    assert_eq!(db.ack_session_push(&first).unwrap(), 0);
    let second = db.pending_session_push("device-a", 10).unwrap();
    assert_eq!(second.sessions.len(), 1);
    assert_eq!(second.events.len(), 2);
    assert_eq!(second.events[1].task_id, 2);

    assert_eq!(db.ack_session_push(&second).unwrap(), 1);
    let third = db.pending_session_push("device-a", 10).unwrap();
    assert!(third.sessions.is_empty());
    assert!(third.events.is_empty());
}

#[test]
fn pull_writes_only_mirror_tables_and_survives_reopen() {
    let dir = tempfile::tempdir().unwrap();
    let source_path = dir.path().join("source.sqlite3");
    let target_path = dir.path().join("target.sqlite3");

    let batch = {
        let source = Sqlite::open(&source_path).unwrap();
        opt_in(&source, "account");
        append_turn(&source, 1, 1, "源会话第一问");
        append_turn(&source, 2, 1, "源会话第二问");
        let batch = source.pending_session_push("origin-device", 10).unwrap();
        assert_eq!(source.ack_session_push(&batch).unwrap(), 1);
        batch
    };

    let pulled_session = PulledSession {
        session_uid: batch.sessions[0].session_uid.clone(),
        origin_device_id: batch.sessions[0].origin_device_id.clone(),
        latest_task: batch.sessions[0].latest_task,
        accepted: batch.sessions[0].accepted,
        compacted: batch.sessions[0].compacted,
        sequence: batch.sessions[0].sequence,
        memory: batch.sessions[0].memory.clone(),
        updated_at: batch.sessions[0].updated_at,
    };
    let pulled_events: Vec<PulledSessionEvent> = batch
        .events
        .iter()
        .map(|e| PulledSessionEvent {
            id: 1000 + e.seq,
            session_uid: e.session_uid.clone(),
            origin_device_id: "origin-device".into(),
            seq: e.seq,
            task_id: e.task_id,
            revision: e.revision,
            kind: e.kind as i64,
            step: e.step as i64,
            created: e.created,
            attempt: e.attempt,
            draft: e.draft,
            task_data: e.task_data.clone(),
        })
        .collect();

    {
        let target = Sqlite::open(&target_path).unwrap();
        assert_eq!(target.session_pull_cursor().unwrap(), 0);
        assert_eq!(
            target
                .apply_session_pull(std::slice::from_ref(&pulled_session), &pulled_events, 50)
                .unwrap(),
            2
        );
        assert_eq!(
            target
                .apply_session_pull(std::slice::from_ref(&pulled_session), &pulled_events, 20)
                .unwrap(),
            0
        );
        assert_eq!(target.session_pull_cursor().unwrap(), 50);

        let mut newer = pulled_session.clone();
        newer.latest_task = 3;
        newer.updated_at += 100;
        assert_eq!(
            target
                .apply_session_pull(std::slice::from_ref(&newer), &[], 80)
                .unwrap(),
            0
        );
        assert_eq!(target.session_pull_cursor().unwrap(), 80);

        let remote_sessions = target.list_remote_sessions(10).unwrap();
        assert_eq!(remote_sessions, vec![newer]);
        let remote_events = target
            .list_remote_session_events(&pulled_session.session_uid, 10)
            .unwrap();
        assert_eq!(remote_events, pulled_events);

        let local_tasks: i64 = target
            .conn
            .query_row("SELECT COUNT(*) FROM tasks", [], |r| r.get(0))
            .unwrap();
        let local_sessions: i64 = target
            .conn
            .query_row("SELECT COUNT(*) FROM sessions", [], |r| r.get(0))
            .unwrap();
        let dirty: i64 = target
            .conn
            .query_row("SELECT COUNT(*) FROM sync_dirty", [], |r| r.get(0))
            .unwrap();
        assert_eq!((local_tasks, local_sessions, dirty), (0, 0, 0));
        assert!(target
            .pending_session_push("target", 10)
            .unwrap()
            .sessions
            .is_empty());
    }

    let reopened = Sqlite::open(&target_path).unwrap();
    assert_eq!(reopened.session_pull_cursor().unwrap(), 80);
    let mut expected = pulled_session.clone();
    expected.latest_task = 3;
    expected.updated_at += 100;
    assert_eq!(reopened.list_remote_sessions(10).unwrap(), vec![expected]);
    assert_eq!(
        reopened
            .list_remote_session_events(&pulled_session.session_uid, 10)
            .unwrap(),
        pulled_events
    );
}

#[test]
fn local_session_continuation_requires_eligible_latest_turn() {
    let dir = tempfile::tempdir().unwrap();
    let db = Sqlite::open(&dir.path().join("ws.sqlite3")).unwrap();
    opt_in(&db, "account");
    let mut rec = record(1, 1, "第一轮问题");
    rec.task.member = Some(Member::default());
    db.transaction(|j| {
        j.start_session(1, None)?;
        j.save(&rec)?;
        j.append(&rec, SessionEventKind::Started, Step::Collect)?;
        Ok(())
    })
    .unwrap();
    let uid = db.session_uid(1).unwrap();
    assert!(
        db.local_session_continuation(&uid).unwrap().is_none(),
        "running task is not continuable"
    );
    rec.task.row.as_mut().unwrap().stage = Stage::Accepted as i32;
    db.transaction(|j| {
        j.save(&rec)?;
        Ok(())
    })
    .unwrap();
    assert_eq!(db.local_session_continuation(&uid).unwrap(), Some((1, 1)));
    assert!(db
        .local_session_continuation("s_nonexistent")
        .unwrap()
        .is_none());
}

#[test]
fn changing_consent_only_shares_new_sessions_and_is_project_local() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    assert!(db.task_sync_policy().unwrap().is_none());
    append_turn(&db, 1, 1, "本机资料");
    db.set_sync_scope("a").unwrap();
    let disabled = db.task_sync_policy().unwrap().unwrap();
    append_turn(&db, 2, 2, "未授权");
    // Only a terminal turn may be followed by another run in a session.
    let mut private = super::record(&db.conn, 2).unwrap();
    private
        .task
        .row
        .as_mut()
        .unwrap()
        .set_stage(Stage::Accepted);
    db.transaction(|j| j.save(&private)).unwrap();
    assert!(db.pending_session_push("A", 5).unwrap().sessions.is_empty());
    let on = opt_in(&db, "a");
    append_turn(&db, 3, 2, "延续私有任务");
    append_turn(&db, 4, 4, "分享这个");
    let pending = db.pending_session_push("A", 5).unwrap();
    assert_eq!(pending.events.len(), 1);
    assert_eq!(pending.events[0].task_id, 4);
    let stop = TaskSyncPolicy {
        enabled: false,
        ..on.clone()
    };
    db.set_sync_scope("b").unwrap();
    assert!(!db.task_sync_policy().unwrap().unwrap().enabled);
    assert!(db.set_task_sync(&stop, "stop", &[2; 32]).is_err());
    assert!(db.pending_session_push("B", 5).unwrap().sessions.is_empty());
    drop(db);
    let db = Sqlite::open(&path).unwrap();
    assert!(db.task_sync_policy().unwrap().is_none());
    db.set_sync_scope("a").unwrap();
    assert_eq!(db.task_sync_policy().unwrap().unwrap(), on);
    let after = db.set_task_sync(&stop, "stop", &[2; 32]).unwrap();
    assert!(!after.enabled);
    assert_eq!(db.ack_session_push(&pending).unwrap(), 0);
    let original = TaskSyncPolicy {
        enabled: true,
        ..disabled
    };
    assert!(db.set_task_sync(&original, "stale", &[3; 32]).is_err());
    assert!(db.set_task_sync(&original, "enable", &[9; 32]).is_err());
    assert_eq!(
        db.set_task_sync(&original, "enable", &[1; 32]).unwrap(),
        after
    );
    append_turn(&db, 5, 4, "关闭期间不上传");
    let new = db
        .set_task_sync(
            &TaskSyncPolicy {
                enabled: true,
                ..after
            },
            "enable2",
            &[4; 32],
        )
        .unwrap();
    assert!(new.enabled);
    append_turn(&db, 6, 4, "重新授权仍不回填");
    append_turn(&db, 7, 7, "新会话");
    let batch = db.pending_session_push("A", 20).unwrap();
    assert_eq!(batch.events.len(), 1);
    assert_eq!(batch.events[0].task_id, 7);
    assert_eq!(
        super::record(&db.conn, 5).unwrap().row().goal,
        "关闭期间不上传"
    );
}

#[test]
fn v5_pending_data_is_kept_local_even_if_account_later_enables_uploads() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    {
        let db = Sqlite::open(&path).unwrap();
        opt_in(&db, "legacy");
        append_turn(&db, 1, 1, "升级前未上传的任务");
        db.conn
            .execute_batch(
                "DROP TABLE peer_progress; DROP TABLE peer_followups;
         DROP VIEW sync_allowed;
             DROP TABLE sync_policy_receipts;
             DROP TABLE sync_policy;
             ALTER TABLE sync_session_owners DROP COLUMN consent_revision;
             PRAGMA user_version=5;",
            )
            .unwrap();
    }
    let db = Sqlite::open(&path).unwrap();
    opt_in(&db, "legacy");
    append_turn(&db, 2, 1, "升级后续写");
    assert!(db
        .pending_session_push("A", 10)
        .unwrap()
        .sessions
        .is_empty());
    assert_eq!(
        super::record(&db.conn, 1).unwrap().row().goal,
        "升级前未上传的任务"
    );
    let backups = std::fs::read_dir(dir.path())
        .unwrap()
        .filter_map(|e| {
            let file = e.unwrap();
            file.file_name()
                .to_string_lossy()
                .starts_with("workspace.v5-")
                .then(|| file.path())
        })
        .collect::<Vec<_>>();
    assert_eq!(backups.len(), 1);
    let backup =
        Connection::open_with_flags(&backups[0], rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
            .unwrap();
    assert_eq!(
        backup
            .query_row("SELECT COUNT(*) FROM sync_dirty", [], |r| r
                .get::<_, i64>(0))
            .unwrap(),
        1
    );
}

#[test]
fn only_goal_and_accepted_text_cross_the_task_boundary() {
    let db = Sqlite::open(Path::new(":memory:")).unwrap();
    opt_in(&db, "a");
    let mut rec = record(1, 1, "指定目标");
    rec.task.instruction = "private-instruction".into();
    rec.task.sources.push(Source {
        path: "/private/input".into(),
        bytes: 2,
    });
    rec.task.member.as_mut().unwrap().instructions = "private-system".into();
    rec.task.drafts.push(Draft {
        text: "private-draft".into(),
        ..Default::default()
    });
    rec.task.drafts.push(Draft {
        text: "最终文本".into(),
        instruction: "private-edit".into(),
        ..Default::default()
    });
    rec.task.row.as_mut().unwrap().set_stage(Stage::Review);
    db.transaction(|j| {
        j.start_session(1, None)?;
        j.save(&rec)?;
        j.append(&rec, SessionEventKind::Started, Step::Collect)
    })
    .unwrap();
    let before = db.pending_session_push("A", 5).unwrap();
    assert_eq!(
        before.events[0].task_data,
        serde_json::json!({"task":{"row":{"goal":"指定目标"},"drafts":[]}})
    );
    rec.task.row.as_mut().unwrap().set_stage(Stage::Accepted);
    db.transaction(|j| j.save(&rec)).unwrap();
    let after = db.pending_session_push("A", 5).unwrap();
    assert_eq!(
        after.events[0].task_data,
        serde_json::json!({"task":{"row":{"goal":"指定目标"},"drafts":[{"text":"最终文本"}]}})
    );
    assert!(!serde_json::to_string(&after).unwrap().contains("private"));
    assert!(after.sessions[0].memory.is_none());
}

#[test]
fn erasure_waits_for_a_verified_generation_across_login_and_crash() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    let mut policy = opt_in(&db, "user-a");
    append_turn(&db, 1, 1, "原始记录");
    let first = db.session_uid(1).unwrap();
    assert!(db.begin_task_copy_erasure(&policy).is_err());
    policy.enabled = false;
    let shown = db.set_task_sync(&policy, "disable", &[2; 32]).unwrap();
    let handle = db.reconcile_task_copies(&shown, "initial").unwrap();
    assert_ne!(db.reconcile_task_copies(&shown, "initial").unwrap(), handle);
    db.begin_task_copy_erasure(&shown).unwrap();
    assert!(db.begin_task_copy_erasure(&shown).is_err());
    drop(db);

    let db = Sqlite::open(&path).unwrap();
    opt_in(&db, "user-b");
    assert!(!db.task_copy_unconfirmed().unwrap());
    assert!(db.reconcile_task_copies(&shown, "initial").is_err());
    db.set_sync_scope("user-a").unwrap();
    assert!(db.task_copy_unconfirmed().unwrap());
    let mut enable = shown.clone();
    enable.enabled = true;
    assert!(db.set_task_sync(&enable, "again", &[3; 32]).is_err());
    for invalid in ["", "Initial", "not-a-generation", &"A".repeat(32)] {
        assert!(db.reconcile_task_copies(&shown, invalid).is_err());
    }
    assert!(db.task_copy_unconfirmed().unwrap());
    let active = "a".repeat(32);
    db.reconcile_task_copies(&shown, &active).unwrap();
    assert!(!db.task_copy_unconfirmed().unwrap());
    assert!(db.begin_task_copy_erasure(&shown).is_err());
    assert!(db.set_task_sync(&enable, "again", &[3; 32]).is_err());
    enable.revision += 1;
    db.set_task_sync(&enable, "again", &[3; 32]).unwrap();
    append_turn(&db, 2, 1, "旧记录接续");
    append_turn(&db, 3, 3, "清理后的新会话");
    append_turn(&db, 4, 3, "清理后的新一轮");
    let uid = db.session_uid(3).unwrap();
    assert_eq!(uid.len(), 67);
    assert!(uid.starts_with(&format!("s_{active}_")));
    assert_eq!(db.session_uid(1).unwrap(), first);
    assert_eq!(super::record(&db.conn, 1).unwrap().row().goal, "原始记录");
    let batch = db.pending_session_push("origin", 10).unwrap();
    assert_eq!(batch.sessions.len(), 1);
    assert_eq!(batch.sessions[0].session_uid, uid);
    assert_eq!(batch.events.len(), 2);
    assert!(batch.events.iter().all(|row| row.session_uid == uid));
}

#[test]
fn v6_upgrade_keeps_id_but_never_moves_server_consent_or_queued_work_to_peers() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    let enabled = opt_in(&db, "account");
    append_turn(&db, 1, 1, "升级前已选择同步的任务");
    let uid = db.session_uid(1).unwrap();
    db.conn
        .execute_batch(
            "DROP TABLE peer_progress; DROP TABLE peer_followups;
         ALTER TABLE sync_policy DROP COLUMN copy_unconfirmed;
         ALTER TABLE sync_policy DROP COLUMN copy_generation;
         PRAGMA user_version=6;",
        )
        .unwrap();
    drop(db);
    let db = Sqlite::open(&path).unwrap();
    db.set_sync_scope("account").unwrap();
    assert!(!db.task_copy_unconfirmed().unwrap());
    let current = db.task_sync_policy().unwrap().unwrap();
    assert_ne!(current.binding, enabled.binding);
    assert!(!current.enabled);
    assert!(db.set_task_sync(&enabled, "old", &[5; 32]).is_err());
    assert_eq!(db.session_uid(1).unwrap(), uid);
    opt_in(&db, "account");
    assert!(db
        .pending_session_push("A", 10)
        .unwrap()
        .sessions
        .is_empty());
    assert!(std::fs::read_dir(dir.path()).unwrap().any(|item| item
        .unwrap()
        .file_name()
        .to_string_lossy()
        .starts_with("workspace.v6-")));
}

#[test]
fn peer_event_outbox_retries_until_matching_receipt_and_never_rewinds() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let mut db = Sqlite::open(&path).unwrap();
    let remote = Sqlite::open(Path::new(":memory:")).unwrap();
    let grant = opt_in(&db, "account");
    opt_in(&remote, "account");
    append_turn(&db, 1, 1, "第一条记录");
    append_turn(&db, 2, 1, "第二条记录");
    // Seal both synthetic running records before restart. Only one task per
    // session may be running during crash recovery.
    db.transaction(|writer| {
        for task in [1, 2] {
            let mut record = writer.record(task)?;
            record.task.row.as_mut().unwrap().stage = Stage::Cancelled as i32;
            writer.save(&record)?;
        }
        Ok(())
    })
    .unwrap();
    let peers = ["B".to_owned()];
    let at = now();
    let first = db.task_deliveries(&peers, at).unwrap().pop().unwrap();
    assert!(db.task_deliveries(&peers, at).unwrap().is_empty());
    drop(db);
    db = Sqlite::open(&path).unwrap();
    db.set_sync_scope("account").unwrap();
    let retry = db.task_deliveries(&peers, at + 4).unwrap().pop().unwrap();
    assert_eq!(first.id, retry.id);
    assert_eq!(first.body, retry.body);
    assert!(remote.receive_task_event("A", &first.body).unwrap());
    assert!(!remote.receive_task_event("A", &retry.body).unwrap());
    assert!(remote.receive_task_event("C", &first.body).is_err());
    for (peer, kind) in [("B", TASK_FOLLOWUP), ("C", TASK_EVENT)] {
        assert!(!db.acknowledge_task(peer, &first.id, kind).unwrap());
    }
    db.set_sync_scope("other").unwrap();
    assert!(db.acknowledge_task("B", &first.id, TASK_EVENT).is_err());
    db.set_sync_scope("account").unwrap();
    assert!(db.acknowledge_task("B", &first.id, TASK_EVENT).unwrap());
    assert!(!db.acknowledge_task("B", &first.id, TASK_EVENT).unwrap());
    let second = db.task_deliveries(&peers, at + 4).unwrap().pop().unwrap();
    assert_ne!(first.id, second.id);
    assert!(remote.receive_task_event("A", &second.body).unwrap());
    assert!(!remote.receive_task_event("A", &retry.body).unwrap());
    let sessions = remote.list_remote_sessions(20).unwrap();
    assert_eq!(sessions.len(), 1);
    assert_eq!(sessions[0].sequence, 2);
    assert!(sessions[0].memory.is_none());
    let rows = remote
        .list_remote_session_events(&sessions[0].session_uid, 10)
        .unwrap();
    assert_eq!(rows.len(), 2);
    assert!(rows
        .iter()
        .all(|e| e.task_data["task"]["drafts"] == serde_json::json!([])));
    let mut cancel = grant;
    cancel.enabled = false;
    let mut old = cancel.clone();
    old.device_only = false;
    assert!(db.set_task_sync(&old, "old", &[3; 32]).is_err());
    let mut off = db.set_task_sync(&cancel, "cancel", &[4; 32]).unwrap();
    assert!(db.task_deliveries(&peers, at + 10).is_err());
    off.enabled = true;
    db.set_task_sync(&off, "reopen", &[5; 32]).unwrap();
    assert!(db.task_deliveries(&peers, at + 10).unwrap().is_empty());
}

#[test]
fn v7_upgrade_preserves_local_history_and_drops_cloud_permissions_and_unsent_tasks() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
    let old = opt_in(&db, "owner");
    append_turn(&db, 1, 1, "不能用旧有上传授权");
    let uid = db.session_uid(1).unwrap();
    db.conn
        .execute_batch(
            "DROP TABLE peer_progress; DROP TABLE peer_followups; PRAGMA user_version=7;",
        )
        .unwrap();
    drop(db);
    let db = Sqlite::open(&path).unwrap();
    db.set_sync_scope("owner").unwrap();
    let disabled = db.task_sync_policy().unwrap().unwrap();
    assert!(disabled.device_only && !disabled.enabled && old.binding != disabled.binding);
    assert_eq!(db.session_uid(1).unwrap(), uid);
    assert!(db.set_task_sync(&old, "old", &[3; 32]).is_err());
    opt_in(&db, "owner");
    append_turn(&db, 2, 1, "续写仍不传递");
    assert!(db.task_deliveries(&["B".into()], now()).unwrap().is_empty());
    assert!(std::fs::read_dir(dir.path()).unwrap().any(|p| p
        .unwrap()
        .file_name()
        .to_string_lossy()
        .starts_with("workspace.v7-")));
}
