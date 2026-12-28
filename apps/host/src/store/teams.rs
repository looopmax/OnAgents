use super::*;

const TEAM_LIMIT: i64 = 16;

pub(super) fn migrate(conn: &Connection) -> Result<(), String> {
    let version: i32 = conn
        .query_row("PRAGMA user_version", [], |row| row.get(0))
        .map_err(db)?;
    if version != 1 {
        return Err("只能将本机数据从版本 1 升级到版本 2。".into());
    }
    conn.execute_batch("BEGIN IMMEDIATE;").map_err(db)?;
    let result = conn
        .execute_batch(
            "CREATE TABLE teams(
                 id INTEGER PRIMARY KEY,
                 revision INTEGER NOT NULL,
                 name TEXT NOT NULL UNIQUE,
                 data BLOB NOT NULL
             );
             ALTER TABLE tasks ADD COLUMN team_id INTEGER NOT NULL DEFAULT 0;
             CREATE UNIQUE INDEX one_open_task_per_team ON tasks(team_id)
               WHERE team_id > 0 AND stage NOT IN (3,5);
             PRAGMA user_version=2;",
        )
        .and_then(|()| conn.execute_batch("COMMIT;"));
    if let Err(error) = result {
        let _ = conn.execute_batch("ROLLBACK;");
        return Err(db(error));
    }
    Ok(())
}

pub(super) fn list(conn: &Connection) -> Result<Vec<Team>, String> {
    let mut query = conn
        .prepare("SELECT data FROM teams ORDER BY id")
        .map_err(db)?;
    let rows = query
        .query_map([], |row| row.get::<_, Vec<u8>>(0))
        .map_err(db)?;
    rows.map(|bytes| Team::decode(bytes.map_err(db)?.as_slice()).map_err(|_| DB.to_owned()))
        .collect()
}

// The persisted enum values 3 and 5 are ACCEPTED and CANCELLED. Keep this
// predicate identical to the partial unique index in the v2 migration.
pub(super) fn pending(conn: &Connection) -> Result<std::collections::HashMap<u32, u32>, String> {
    let mut query = conn
        .prepare("SELECT team_id,id FROM tasks WHERE team_id > 0 AND stage NOT IN (3,5)")
        .map_err(db)?;
    let rows = query
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))
        .map_err(db)?;
    rows.collect::<Result<_, _>>().map_err(db)
}

pub(super) fn require_idle(conn: &Connection, team: u32) -> Result<(), String> {
    if pending(conn)?.contains_key(&team) {
        return Err("小组仍有未完成的任务，请先验收或取消。".into());
    }
    Ok(())
}

pub(super) fn save_team(conn: &Connection, team: &Team) -> Result<(), String> {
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
    if team.id == 0 {
        if team.revision != 0 {
            return Err("新小组的版本号必须为 0。".into());
        }
        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM teams", [], |row| row.get(0))
            .map_err(db)?;
        if count >= TEAM_LIMIT {
            return Err("最多只能保存 16 个小组。".into());
        }
        stored.revision = 1;
        let next_id: i64 = conn
            .query_row("SELECT COALESCE(MAX(id),0)+1 FROM teams", [], |row| {
                row.get(0)
            })
            .map_err(db)?;
        stored.id = u32::try_from(next_id).map_err(|_| DB.to_owned())?;
        let data = stored.encode_to_vec();
        conn.execute(
            "INSERT INTO teams(id,revision,name,data) VALUES (?,?,?,?)",
            params![stored.id, stored.revision, stored.name, data],
        )
        .map_err(|error| {
            if matches!(error, rusqlite::Error::SqliteFailure(ref e, _) if e.code == rusqlite::ErrorCode::ConstraintViolation) {
                "这个小组名已被使用。".to_owned()
            } else {
                db(error)
            }
        })?;
        return Ok(());
    }

    let current_revision: Option<u32> = conn
        .query_row("SELECT revision FROM teams WHERE id=?", [team.id], |row| {
            row.get(0)
        })
        .optional()
        .map_err(db)?;
    let current_revision = current_revision
        .ok_or("找不到这个小组。")
        .map_err(str::to_owned)?;
    if team.revision != current_revision {
        return Err("小组已更新，请查看最新资料再修改。".into());
    }
    require_idle(conn, team.id)?;
    stored.revision = current_revision
        .checked_add(1)
        .ok_or_else(|| "小组版本号已达上限。".to_owned())?;
    let data = stored.encode_to_vec();
    conn.execute(
        "UPDATE teams SET revision=?,name=?,data=? WHERE id=?",
        params![stored.revision, stored.name, data, stored.id],
    )
    .map_err(|error| {
        if matches!(error, rusqlite::Error::SqliteFailure(ref e, _) if e.code == rusqlite::ErrorCode::ConstraintViolation) {
            "这个小组名已被使用。".to_owned()
        } else {
            db(error)
        }
    })?;
    Ok(())
}

pub(super) fn resolve(conn: &Connection, team: &Team) -> Result<Team, String> {
    if team.id == 0 || team.revision == 0 {
        return Err("请先选择一个已保存的小组。".into());
    }
    let data: Option<Vec<u8>> = conn
        .query_row(
            "SELECT data FROM teams WHERE id=? AND revision=?",
            params![team.id, team.revision],
            |row| row.get(0),
        )
        .optional()
        .map_err(db)?;
    data.map(|bytes| Team::decode(bytes.as_slice()).map_err(|_| DB.to_owned()))
        .transpose()?
        .ok_or_else(|| "小组已更新或已删除，请重新选择。".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::Path;

    fn sample(name: &str) -> Team {
        let make = |name: &str| {
            Some(Member {
                name: name.into(),
                instructions: "负责资料整理".into(),
                avatar: 0,
            })
        };
        Team {
            name: name.into(),
            editor: make("编辑"),
            researcher: make("研究"),
            reviewer: make("审核"),
            ..Default::default()
        }
    }

    fn store() -> Store {
        Store::open(Path::new(":memory:")).unwrap()
    }

    #[test]
    fn capacity_and_unique_names() {
        let store = store();
        save_team(&store.0, &sample("小组0")).unwrap();
        assert!(save_team(&store.0, &sample(" 小组0 "))
            .unwrap_err()
            .contains("使用"));
        for i in 1..16 {
            save_team(&store.0, &sample(&format!("小组{i}"))).unwrap();
        }
        assert!(save_team(&store.0, &sample("额外小组"))
            .unwrap_err()
            .contains("16"));
        assert_eq!(list(&store.0).unwrap().len(), 16);
    }

    #[test]
    fn migration_is_version_gated_and_atomic() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE tasks(id INTEGER PRIMARY KEY,stage INTEGER); PRAGMA user_version=1;",
        )
        .unwrap();
        conn.execute_batch("CREATE TABLE teams(id INTEGER);")
            .unwrap();
        assert!(migrate(&conn).is_err());
        let version: i32 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, 1);
        assert!(conn
            .query_row("SELECT COUNT(*) FROM teams", [], |r| r.get::<_, i64>(0))
            .is_ok());

        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(
            "CREATE TABLE tasks(id INTEGER PRIMARY KEY,stage INTEGER); PRAGMA user_version=1;",
        )
        .unwrap();
        migrate(&conn).unwrap();
        let version: i32 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, 2);
        assert!(conn.execute("INSERT INTO tasks(id) VALUES (1)", []).is_ok());
    }

    #[test]
    fn edits_pause_while_team_has_open_task_and_resolve_uses_revision() {
        let store = store();
        let mut draft = sample("小组甲");
        save_team(&store.0, &draft).unwrap();
        draft = list(&store.0).unwrap().remove(0);
        let command = Team {
            id: draft.id,
            revision: draft.revision,
            name: "伪造名称".into(),
            ..Default::default()
        };
        assert_eq!(resolve(&store.0, &command).unwrap(), draft);
        store
            .0
            .execute(
                "INSERT INTO tasks(id,stage,summary,data,team_id) VALUES (1,?,?,?,?)",
                params![
                    Stage::Review as i32,
                    TaskRow {
                        team_id: draft.id,
                        ..Default::default()
                    }
                    .encode_to_vec(),
                    Vec::<u8>::new(),
                    draft.id
                ],
            )
            .unwrap();
        draft.name = "小组乙".into();
        assert!(save_team(&store.0, &draft).unwrap_err().contains("未完成"));
        store
            .0
            .execute(
                "UPDATE tasks SET stage=? WHERE id=1",
                [Stage::Accepted as i32],
            )
            .unwrap();
        save_team(&store.0, &draft).unwrap();
        assert!(resolve(&store.0, &command).unwrap_err().contains("更新"));
        assert_eq!(list(&store.0).unwrap()[0].revision, 2);
    }
}
