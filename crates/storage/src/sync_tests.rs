use super::*;
use onagents_memory::Memory;
use std::collections::BTreeSet;

fn record(id: u32, session_id: u32, goal: &str) -> Record {
    Record {
        task: Task {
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
        "DROP TABLE sync_session_uids;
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
fn v3_database_migrates_to_v4_and_backfills_session_uids() {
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
    assert_eq!(version, 4);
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

#[test]
fn local_writes_mark_dirty_and_push_batch_matches_wire_contract() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("workspace.sqlite3");
    let db = Sqlite::open(&path).unwrap();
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
    let memory = batch.sessions[0].memory.as_deref().unwrap();
    serde_json::from_str::<serde_json::Value>(memory).unwrap();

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
        serde_json::to_value(record(1, 1, "第一问")).unwrap()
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
