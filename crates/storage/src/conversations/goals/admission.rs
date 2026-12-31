use super::*;

pub(super) const BUDGET_PAUSE: &str = "预算暂停 · ";
const MAX_GOALS: i64 = 16;

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("CREATE TABLE IF NOT EXISTS goal_bound_model(owner TEXT NOT NULL,thread TEXT NOT NULL,member TEXT NOT NULL,binding TEXT NOT NULL,PRIMARY KEY(owner,thread,member));
        CREATE TABLE IF NOT EXISTS goal_turn(owner TEXT NOT NULL,thread TEXT NOT NULL,
       turn INTEGER NOT NULL,PRIMARY KEY(owner,thread));
       CREATE TABLE IF NOT EXISTS goal_fairness(owner TEXT PRIMARY KEY,urgent_streak INTEGER NOT NULL);").map_err(db)
}
pub(in crate::conversations) fn validate(l: &InferenceRunLimits) -> Result<(), String> {
    if !(1..=48).contains(&l.calls) || !(1..=plan::LIMIT_SECONDS).contains(&l.seconds) {
        return Err("执行预算需要 1～48 次调用、1～1200 秒时限。".into());
    }
    Ok(())
}
fn turn(conn: &Connection, owner: &str, thread: &str) -> Result<(), String> {
    conn.execute("INSERT INTO goal_turn(owner,thread,turn) VALUES(?1,?2,(SELECT coalesce(max(turn),0)+1 FROM goal_turn WHERE owner=?1))
       ON CONFLICT(owner,thread) DO UPDATE SET turn=excluded.turn",params![owner,thread]).map_err(db)?;
    Ok(())
}
pub(super) fn admit(conn: &Connection, owner: &str, thread: &str) -> Result<(), String> {
    let count: i64 = conn
        .query_row(
            "SELECT count(*) FROM chat_goals WHERE owner=? AND authority=1 AND active=1",
            [owner],
            |r| r.get(0),
        )
        .map_err(db)?;
    if count >= MAX_GOALS {
        return Err("群任务队列已满，请先完成或停止一项任务。".into());
    }
    turn(conn, owner, thread)
}
pub(super) fn served(
    conn: &Connection,
    owner: &str,
    thread: &str,
    urgent: bool,
) -> Result<(), String> {
    turn(conn, owner, thread)?;
    conn.execute(
        "INSERT INTO goal_fairness VALUES(?,?) ON CONFLICT(owner) DO UPDATE SET urgent_streak=CASE
        WHEN excluded.urgent_streak=0 THEN 0 ELSE min(2,urgent_streak+1) END",
        params![owner, urgent],
    )
    .map_err(db)?;
    Ok(())
}
pub(super) fn ordered(conn: &Connection, owner: &str) -> Result<Vec<(String, ChatGoal)>, String> {
    let streak: u32 = conn
        .query_row(
            "SELECT urgent_streak FROM goal_fairness WHERE owner=?",
            [owner],
            |r| r.get(0),
        )
        .optional()
        .map_err(db)?
        .unwrap_or(0);
    let mut stmt=conn.prepare("SELECT g.thread,g.goal FROM chat_goals g LEFT JOIN goal_turn t ON t.owner=g.owner AND t.thread=g.thread
        WHERE g.owner=? AND g.authority=1 AND g.active=1 ORDER BY coalesce(t.turn,0),g.rowid").map_err(db)?;
    let raw = stmt
        .query_map([owner], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, Vec<u8>>(1)?))
        })
        .map_err(db)?;
    let mut all = Vec::new();
    for row in raw {
        let (thread, bytes) = row.map_err(db)?;
        all.push((thread, ChatGoal::decode(bytes.as_slice()).map_err(|_| DB)?));
    }
    all.sort_by_key(|(_, g)| {
        (
            g.paused,
            g.execution_limits.as_ref().is_some_and(|l| l.urgent) == (streak >= 2),
        )
    });
    Ok(all)
}
pub(super) fn pause(
    conn: &Connection,
    owner: &str,
    thread: &str,
    goal: &mut ChatGoal,
    reason: &str,
) -> Result<(), String> {
    let message = format!("{BUDGET_PAUSE}{reason}");
    cancel_pending(conn, owner, thread, goal, &message)?;
    conn.execute(
        "DELETE FROM goal_material WHERE owner=? AND thread=? AND goal_id=?",
        params![owner, thread, goal.id],
    )
    .map_err(db)?;
    goal.paused = true;
    goal.error = message;
    goal.generation = goal.generation.checked_add(1).ok_or(DB)?;
    persist(conn, owner, thread, goal, true, 0)
}

pub(super) fn calls(g: &ChatGoal) -> u32 {
    g.preparation_calls.unwrap_or_default() + g.steps.iter().map(|s| s.attempts).sum::<u32>()
}

pub(super) fn bind(
    conn: &Connection,
    owner: &str,
    thread: &str,
    group: &ChatGroup,
    dir: &GroupDirectory,
) -> Result<(), String> {
    conn.execute(
        "DELETE FROM goal_bound_model WHERE owner=? AND thread=?",
        params![owner, thread],
    )
    .map_err(db)?;
    for id in &group.agent_ids {
        if let Some(binding) = dir.model_bindings.get(id) {
            conn.execute(
                "INSERT INTO goal_bound_model VALUES(?,?,?,?)",
                params![owner, thread, id, binding],
            )
            .map_err(db)?;
        }
    }
    Ok(())
}
pub(super) fn still_bound(
    conn: &Connection,
    owner: &str,
    thread: &str,
    member: &str,
    dir: &GroupDirectory,
) -> Result<bool, String> {
    let prior: Option<String> = conn
        .query_row(
            "SELECT binding FROM goal_bound_model WHERE owner=? AND thread=? AND member=?",
            params![owner, thread, member],
            |r| r.get(0),
        )
        .optional()
        .map_err(db)?;
    Ok(prior
        .as_ref()
        .is_none_or(|before| dir.model_bindings.get(member) == Some(before)))
}
