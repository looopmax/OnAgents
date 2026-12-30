//! Private facts never become profile data. Resolve sources and selected
//! identifiers inside the same owner/thread transaction as the action.
//! Transcript rows are immutable. A cursor bounds their future use by models.
use super::*;
use onagents_memory::facts::{self as policy, Category};

const CHANGED: &str = "记忆或来源已经变化，请重新核对。";
const PRIVATE: &str = "请在本机智能体的私聊中管理记忆。";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS chat_fact_scopes(
            owner TEXT NOT NULL, thread TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 1,
            excluded_through INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(owner,thread));
         CREATE TABLE IF NOT EXISTS chat_facts(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            owner TEXT NOT NULL, thread TEXT NOT NULL, source INTEGER NOT NULL,
            kind INTEGER NOT NULL, title TEXT NOT NULL, lookup TEXT NOT NULL,
            body TEXT NOT NULL, updated INTEGER NOT NULL,
            UNIQUE(owner,thread,lookup), UNIQUE(owner,thread,source));",
    )
    .map_err(db)
}

fn scope(conn: &Connection, owner: &str, thread: &str) -> Result<(u32, u32), String> {
    if !thread.strip_prefix("agent/").is_some_and(key) {
        return Err(PRIVATE.into());
    }
    Ok(conn
        .query_row(
            "SELECT revision,excluded_through FROM chat_fact_scopes WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )
        .optional()
        .map_err(db)?
        .unwrap_or((1, 0)))
}

fn source(conn: &Connection, owner: &str, thread: &str, seq: u32) -> Result<ChatMessage, String> {
    let message = conn
        .query_row(
            "SELECT seq,created,author,name,avatar,body,state,target FROM chat_messages
         WHERE owner=? AND thread=? AND seq=? AND state=0",
            params![owner, thread, seq],
            message_row,
        )
        .optional()
        .map_err(db)?
        .ok_or(CHANGED)?;
    // A direct thread can contain only the user and this exact agent.
    if message.text.trim().is_empty()
        || (!message.author.is_empty() && thread.strip_prefix("agent/") != Some(&message.author))
    {
        return Err(CHANGED.into());
    }
    Ok(message)
}

fn entries(conn: &Connection, owner: &str, thread: &str) -> Result<Vec<SavedFact>, String> {
    let mut query = conn
        .prepare(
            "SELECT f.id, f.source, m.created, f.updated, f.kind, f.title, f.body
         FROM chat_facts f JOIN chat_messages m
          ON m.owner=f.owner AND m.thread=f.thread AND m.seq=f.source AND m.state=0
         WHERE f.owner=? AND f.thread=? ORDER BY f.updated DESC,f.id DESC LIMIT ?",
        )
        .map_err(db)?;
    let list = query
        .query_map(params![owner, thread, policy::MAX_FACTS + 1], |r| {
            Ok(SavedFact {
                id: r.get(0)?,
                source: r.get(1)?,
                source_created: r.get(2)?,
                updated: r.get(3)?,
                kind: r.get(4)?,
                title: r.get(5)?,
                text: r.get(6)?,
            })
        })
        .map_err(db)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(db)?;
    if list.len() > policy::MAX_FACTS || list.iter().any(|f| !valid(f.kind, &f.title, &f.text)) {
        return Err(DB.into());
    }
    Ok(list)
}

fn valid(kind: i32, title: &str, text: &str) -> bool {
    FactKind::try_from(kind).is_ok()
        && policy::valid_text(title, policy::MAX_LABEL)
        && policy::valid_text(text, policy::MAX_TEXT)
}

pub(super) fn book(
    conn: &Connection,
    owner: &str,
    thread: &str,
    messages: &[ChatMessage],
) -> Result<FactBook, String> {
    let (revision, excluded_through) = scope(conn, owner, thread)?;
    let entries = entries(conn, owner, thread)?;
    let suggestions = messages
        .iter()
        .rev()
        .filter(|m| {
            m.state == ChatState::Posted as i32
                && m.author.is_empty()
                && m.sequence > excluded_through
                && !entries.iter().any(|f| f.source == m.sequence)
        })
        .filter_map(|m| {
            let hint = policy::suggest(&m.text)?;
            let kind = match hint.category {
                Category::Preference => FactKind::FactPreference,
                Category::Decision => FactKind::FactDecision,
                Category::Todo => FactKind::FactTodo,
            };
            if !valid(kind.into(), hint.label, &hint.text) {
                return None;
            }
            Some(SavedFact {
                source: m.sequence,
                source_created: m.created,
                kind: kind.into(),
                title: hint.label.into(),
                text: hint.text,
                ..Default::default()
            })
        })
        .take(3)
        .collect();
    Ok(FactBook {
        revision,
        entries,
        suggestions,
        excluded_through,
        ..Default::default()
    })
}

pub(super) fn preview(
    conn: &Connection,
    cmd: &ConversationCommand,
    view: &mut ConversationView,
) -> Result<(), String> {
    let edit = cmd.fact.as_ref().ok_or(CHANGED)?;
    let book = view.facts.as_mut().ok_or(PRIVATE)?;
    if edit.revision != book.revision || edit.source == 0 {
        return Err(CHANGED.into());
    }
    book.original = Some(source(conn, &cmd.owner, &cmd.thread, edit.source)?);
    Ok(())
}

pub(super) fn change(conn: &Connection, cmd: &ConversationCommand) -> Result<(), String> {
    let (owner, thread) = (&cmd.owner, &cmd.thread);
    let (revision, _) = scope(conn, owner, thread)?;
    let edit = cmd.fact.as_ref().ok_or(CHANGED)?;
    if edit.revision != revision {
        return Err(CHANGED.into());
    }
    if conn
        .query_row(
            "SELECT EXISTS(SELECT 1 FROM chat_messages WHERE owner=? AND thread=? AND state=1)",
            params![owner, thread],
            |r| r.get::<_, bool>(0),
        )
        .map_err(db)?
    {
        return Err("请等这条回复结束或停止后，再修改记忆。".into());
    }
    if cmd.action() == ConversationAction::RemoveFact {
        if edit.id == 0
            || conn
                .execute(
                    "DELETE FROM chat_facts WHERE owner=? AND thread=? AND id=?",
                    params![owner, thread, edit.id],
                )
                .map_err(db)?
                != 1
        {
            return Err(CHANGED.into());
        }
    } else {
        if !valid(edit.kind, &edit.title, &edit.text) {
            return Err("请填写 1–32 字的标题和 1–240 字的单行内容。".into());
        }
        source(conn, owner, thread, edit.source)?;
        let lookup = policy::normalized_label(&edit.title);
        let list = entries(conn, owner, thread)?;
        if list.iter().any(|f| {
            f.id != edit.id
                && (policy::normalized_label(&f.title) == lookup || f.source == edit.source)
        }) {
            return Err("同名记忆或这条消息的记忆已存在，请先核对原内容，再明确选择修正。".into());
        }
        if edit.id == 0 {
            if list.len() >= policy::MAX_FACTS {
                return Err("这个智能体已有 24 条记忆，请先整理。".into());
            }
            conn.execute(
                "INSERT INTO chat_facts(owner,thread,source,kind,title,lookup,body,updated) VALUES(?,?,?,?,?,?,?,?)",
                params![owner,thread,edit.source,edit.kind,edit.title,lookup,edit.text,now()]
            ).map_err(db)?;
        } else if conn.execute(
            "UPDATE chat_facts SET source=?,kind=?,title=?,lookup=?,body=?,updated=? WHERE owner=? AND thread=? AND id=?",
            params![edit.source,edit.kind,edit.title,lookup,edit.text,now(),owner,thread,edit.id]
        ).map_err(db)? != 1 {
            return Err(CHANGED.into());
        }
    }
    // Editing/deleting cannot retract already delivered answers, but they
    // must not silently restore the previous value on the next inference.
    let through: u32 = if edit.id != 0 {
        conn.query_row(
            "SELECT coalesce(max(seq),0) FROM chat_messages WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| r.get(0),
        )
        .map_err(db)?
    } else {
        0
    };
    conn.execute(
        "INSERT INTO chat_fact_scopes(owner,thread,revision,excluded_through) VALUES(?,?,?,?)
         ON CONFLICT(owner,thread) DO UPDATE SET revision=excluded.revision,
         excluded_through=max(excluded_through,excluded.excluded_through)",
        params![
            owner,
            thread,
            revision.checked_add(1).ok_or(CHANGED)?,
            through
        ],
    )
    .map_err(db)?;
    Ok(())
}

/// Resolve only an explicit per-send selection. No private context for a
/// group, a queued remote request or an unselected suggestion.
pub(super) fn resolve(
    conn: &Connection,
    cmd: &ConversationCommand,
    agent: Option<&ChatAgent>,
    history: &mut Vec<ChatMessage>,
) -> Result<Vec<SavedFact>, String> {
    if !cmd.thread.starts_with("agent/") {
        return if cmd.fact_selection.is_none() {
            Ok(vec![])
        } else {
            Err(PRIVATE.into())
        };
    }
    let (revision, cursor) = scope(conn, &cmd.owner, &cmd.thread)?;
    history.retain(|m| m.sequence > cursor);
    let Some(selection) = &cmd.fact_selection else {
        return Ok(vec![]);
    };
    let agent = agent.ok_or(PRIVATE)?;
    if cmd.action() != ConversationAction::SendChat
        || selection.revision != revision
        || agent.revision != selection.agent_revision
        || cmd.thread != format!("agent/{}", agent.id)
        || selection.recipient.is_empty()
        || !(1..=policy::MAX_SELECTED).contains(&selection.ids.len())
    {
        return Err(CHANGED.into());
    }
    let mut available = entries(conn, &cmd.owner, &cmd.thread)?;
    selection
        .ids
        .iter()
        .map(|id| {
            let index = available.iter().position(|f| f.id == *id).ok_or(CHANGED)?;
            Ok(available.swap_remove(index))
        })
        .collect()
}

pub(super) fn separate_reply(
    conn: &Connection,
    cmd: &ConversationCommand,
    pending: u32,
) -> Result<(), String> {
    if conn.execute(
        "UPDATE chat_fact_scopes SET excluded_through=max(excluded_through,?) WHERE owner=? AND thread=?",
        params![pending,cmd.owner,cmd.thread],
    ).map_err(db)? != 1 {return Err(CHANGED.into());}
    Ok(())
}

impl ConversationStore {
    pub fn private_agent(&self, owner: &str, thread: &str) -> Result<ChatAgent, String> {
        let id = thread
            .strip_prefix("agent/")
            .filter(|id| key(id))
            .ok_or(PRIVATE)?;
        let agent: ChatAgent = record(&self.conn, owner, thread)?;
        if agent.id != id {
            return Err(CHANGED.into());
        }
        Ok(agent)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::conversations::tests::{agent, send};
    const THREAD: &str = "agent/one";
    const OWNER: &str = "user-a";

    fn view(store: &ConversationStore) -> FactBook {
        store.view(OWNER, THREAD, 0).unwrap().facts.unwrap()
    }
    fn confirm(revision: u32, source: u32) -> ConversationCommand {
        ConversationCommand {
            owner: OWNER.into(),
            thread: THREAD.into(),
            action: ConversationAction::SaveFact.into(),
            fact: Some(FactEdit {
                revision,
                source,
                kind: FactKind::FactPreference.into(),
                title: "回复语言".into(),
                text: "以后请使用中文".into(),
                ..Default::default()
            }),
            ..Default::default()
        }
    }
    fn use_fact(revision: u32, ids: Vec<u32>) -> ConversationCommand {
        ConversationCommand {
            fact_selection: Some(FactSelection {
                revision,
                ids,
                recipient: "a".repeat(64),
                agent_revision: 1,
            }),
            ..send(THREAD, "按我选中的偏好回复。")
        }
    }
    fn seed(store: &mut ConversationStore) -> u32 {
        store.apply(&agent("one"), "init", &[1; 32], true).unwrap();
        let job = store
            .apply(&send(THREAD, "以后请使用中文。"), "src", &[2; 32], true)
            .unwrap()
            .unwrap();
        assert!(job.facts.is_empty());
        store.finish(&job, Ok("我喜欢英语。".into())).unwrap();
        let first = view(store);
        assert!(first.entries.is_empty());
        assert_eq!(first.suggestions.len(), 1);
        assert_eq!(first.suggestions[0].text, "以后请使用中文");
        let source = first.suggestions[0].source;
        assert_eq!(first.suggestions[0].id, 0);
        let save = confirm(first.revision, source);
        store.apply(&save, "save", &[3; 32], false).unwrap();
        assert!(store
            .apply(&save, "save", &[3; 32], false)
            .unwrap()
            .is_none());
        assert!(store.apply(&save, "stale", &[3; 32], false).is_err());
        assert!(store.apply(&save, "save", &[4; 32], false).is_err());
        let book = view(store);
        assert_eq!(book.revision, 2);
        assert_eq!(book.entries.len(), 1);
        assert!(book.suggestions.is_empty());
        source
    }

    #[test]
    fn explicit_private_selection_survives_reopen_but_not_account_or_agent_changes() {
        let home = tempfile::tempdir().unwrap();
        let file = home.path().join("chat.sqlite3");
        let mut store = ConversationStore::open(&file).unwrap();
        let source = seed(&mut store);
        let id = view(&store).entries[0].id;
        let mut other = agent("one");
        other.owner = "user-b".into();
        store.apply(&other, "b", &[4; 32], true).unwrap();
        store.apply(&agent("two"), "two", &[5; 32], true).unwrap();
        for (owner, thread) in [("user-b", THREAD), (OWNER, "agent/two")] {
            let other = store.view(owner, thread, 0).unwrap().facts.unwrap();
            assert!(other.entries.is_empty());
            let mut save = confirm(other.revision, source);
            save.owner = owner.into();
            save.thread = thread.into();
            assert!(store.apply(&save, "cross", &[6; 32], false).is_err());
            save.set_action(ConversationAction::SourceFact);
            assert!(store.view_for(&save).is_err());
            let mut spoof = use_fact(other.revision, vec![id]);
            spoof.owner = owner.into();
            spoof.thread = thread.into();
            assert!(store.apply(&spoof, "leak", &[7; 32], true).is_err());
        }
        for i in 0..10 {
            let job = store
                .apply(
                    &send(THREAD, "普通对话"),
                    &format!("post{i}"),
                    &[8; 32],
                    true,
                )
                .unwrap()
                .unwrap();
            assert!(job.facts.is_empty());
            store.finish(&job, Ok("答案".into())).unwrap();
        }
        drop(store);
        let mut store = ConversationStore::open(&file).unwrap();
        let mut preview = confirm(2, source);
        preview.set_action(ConversationAction::SourceFact);
        let restored = store.view_for(&preview).unwrap();
        assert!(restored.messages.iter().all(|m| m.sequence != source));
        let original = restored.facts.unwrap().original.unwrap();
        assert_eq!(original.text, "以后请使用中文。");
        assert_eq!(original.sequence, source);
        assert!(store.view(OWNER, "", 0).unwrap().facts.is_none());
        let mut wrong = use_fact(2, vec![id]);
        wrong.fact_selection.as_mut().unwrap().agent_revision += 1;
        assert!(store.apply(&wrong, "wrong", &[9; 32], true).is_err());
        for ids in [vec![], vec![id, id], vec![id + 100], vec![id; 4]] {
            assert!(store
                .apply(&use_fact(2, ids), "invalid", &[9; 32], true)
                .is_err());
        }
        let job = store
            .apply(&use_fact(2, vec![id]), "explicit", &[10; 32], true)
            .unwrap()
            .unwrap();
        assert_eq!(job.facts.len(), 1);
        assert_eq!(job.facts[0].source, source);
        let mut corrected = confirm(2, source);
        corrected.fact.as_mut().unwrap().id = id;
        assert!(store.apply(&corrected, "during", &[11; 32], false).is_err());
        store.finish(&job, Ok("受记忆影响的回复".into())).unwrap();
        let next = store
            .apply(&send(THREAD, "下一次"), "next", &[12; 32], true)
            .unwrap()
            .unwrap();
        assert!(next.facts.is_empty() && next.history.is_empty());
    }

    #[test]
    fn collisions_require_explicit_correction_and_deletion_advances_the_prompt_boundary() {
        let mut store = ConversationStore::open(Path::new(":memory:")).unwrap();
        let original = seed(&mut store);
        let first = view(&store).entries.remove(0);
        let second = store
            .apply(&send(THREAD, "以后请使用英文。"), "new", &[4; 32], true)
            .unwrap()
            .unwrap();
        store.finish(&second, Ok("确认新偏好".into())).unwrap();
        let source = view(&store).suggestions[0].source;
        let mut save = confirm(2, source);
        let edit = save.fact.as_mut().unwrap();
        edit.title = "回复 语言".into();
        edit.text = "以后请使用英文".into();
        assert!(store.apply(&save, "duplicate", &[5; 32], false).is_err());
        assert_eq!(view(&store).entries[0], first);
        save.fact.as_mut().unwrap().id = first.id;
        store.apply(&save, "correct", &[6; 32], false).unwrap();
        let book = view(&store);
        assert_eq!(book.revision, 3);
        assert_eq!(book.entries[0].text, "以后请使用英文");
        assert_eq!(book.entries[0].source, source);
        assert!(book.excluded_through > original && book.suggestions.is_empty());
        assert!(store
            .apply(&use_fact(2, vec![first.id]), "stale-recall", &[7; 32], true)
            .is_err());
        let third = store
            .apply(&send(THREAD, "下一条"), "third", &[8; 32], true)
            .unwrap()
            .unwrap();
        assert!(third.history.is_empty());
        store.finish(&third, Ok("正常回复".into())).unwrap();
        let remove = ConversationCommand {
            action: ConversationAction::RemoveFact.into(),
            thread: THREAD.into(),
            owner: OWNER.into(),
            fact: Some(FactEdit {
                revision: 3,
                id: first.id,
                ..Default::default()
            }),
            ..Default::default()
        };
        store.apply(&remove, "remove", &[9; 32], false).unwrap();
        store.apply(&remove, "remove", &[9; 32], false).unwrap();
        let book = view(&store);
        assert!(book.entries.is_empty() && book.suggestions.is_empty());
        assert_eq!(book.revision, 4);
        assert!(store
            .apply(&use_fact(4, vec![first.id]), "deleted", &[10; 32], true)
            .is_err());
        let after = store
            .apply(&send(THREAD, "删除后"), "after", &[11; 32], true)
            .unwrap()
            .unwrap();
        assert!(after.history.is_empty() && after.facts.is_empty());
        assert!(store
            .view(OWNER, THREAD, 0)
            .unwrap()
            .messages
            .iter()
            .any(|m| m.sequence == original));
    }
}
