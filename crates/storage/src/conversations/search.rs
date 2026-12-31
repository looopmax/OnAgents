//! Explicit local transcript reads. No receipts, selection, drafts, model
//! context, attachment bodies or network requests on this path.
use super::*;
use onagents_memory::facts::Query;
use std::collections::HashMap;

const SCAN: usize = 96;
const HITS: usize = 12;
const EXCERPT: usize = 148;
const LOCAL: &str = "local";

enum Scope {
    Direct {
        title: String,
        speaker: String,
        device: String,
    },
    Group(ChatGroup),
}

impl Scope {
    fn decode(thread: &str, profile: &[u8], dir: &GroupDirectory) -> Result<Option<Self>, String> {
        let current = |id: &str, public: &AccountAgent| {
            dir.members
                .get(id)
                .is_some_and(|p| p.id == public.id && p.device_id == public.device_id)
        };
        if let Some(id) = thread.strip_prefix("agent/") {
            let a = ChatAgent::decode(profile).map_err(|_| DB)?;
            if id != a.id {
                return Ok(None);
            }
            return Ok(Some(Self::Direct {
                title: a.member.ok_or(DB)?.name,
                speaker: id.into(),
                device: LOCAL.into(),
            }));
        }
        if let Some(id) = thread.strip_prefix("remote/") {
            let a = AccountAgent::decode(profile).map_err(|_| DB)?;
            if dir.local.is_empty() || id != a.id || !current(thread, &a) {
                return Ok(None);
            }
            return Ok(Some(Self::Direct {
                title: dir.members[thread].name.clone(),
                speaker: thread.into(),
                device: a.device_id,
            }));
        }
        let Some(id) = thread.strip_prefix("group/") else {
            return Ok(None);
        };
        let g = ChatGroup::decode(profile).map_err(|_| DB)?;
        if id != g.id || g.archived {
            return Ok(None);
        }
        if !g.home_device_id.is_empty() {
            let local_home = g.home_device_id == dir.local;
            let invited = g.controllers.contains(&dir.local)
                || g.participants.iter().any(|p| p.device_id == dir.local);
            if dir.local.is_empty()
                || (!local_home && (!invited || !dir.devices.contains(&g.home_device_id)))
                || g.agent_ids.len() != g.participants.len()
                || g.agent_ids
                    .iter()
                    .zip(&g.participants)
                    .any(|(id, p)| !current(id, p))
            {
                return Ok(None);
            }
        }
        Ok(Some(Self::Group(g)))
    }

    fn labels(&self, speaker: &str) -> Option<(&str, &str)> {
        match self {
            Self::Direct {
                title,
                speaker: agent,
                device,
            } => (speaker.is_empty() || speaker == agent).then_some((title, device)),
            Self::Group(g) => {
                // The group transcript does not reliably record which of the
                // owner's devices sent a plain post. Never invent that origin.
                let device = if speaker.is_empty() {
                    ""
                } else {
                    let at = g.agent_ids.iter().position(|x| x == speaker)?;
                    if speaker.starts_with("remote/") {
                        g.participants.get(at)?.device_id.as_str()
                    } else {
                        LOCAL
                    }
                };
                Some((&g.name, device))
            }
        }
    }
}

fn excerpt(body: &mut String, at: usize) -> bool {
    let total = body.chars().count();
    if total <= EXCERPT {
        return false;
    }
    let start = at.saturating_sub(40).min(total - EXCERPT);
    let mut value = String::new();
    if start > 0 {
        value.push('…');
    }
    value.extend(body.chars().skip(start).take(EXCERPT));
    if start + EXCERPT < total {
        value.push('…');
    }
    *body = value;
    true
}

impl ConversationStore {
    /// The desktop session or mobile foreground lease authenticates the owner.
    /// Scan a bounded, immutable sequence range before testing optional filters
    /// so an unsuccessful search never blocks the single writer indefinitely.
    pub fn search_chat(
        &self,
        op: &ConversationCommand,
        dir: &GroupDirectory,
    ) -> Result<ConversationView, String> {
        search(&self.conn, op, dir)
    }
}

pub(super) fn search(
    conn: &Connection,
    op: &ConversationCommand,
    dir: &GroupDirectory,
) -> Result<ConversationView, String> {
    let q = op.search.as_ref().filter(|q| q.is_valid()).ok_or(INVALID)?;
    if !key(&op.owner) || op.action() != ConversationAction::SearchChat || !op.thread.is_empty() {
        return Err(INVALID.into());
    }
    let query = Query::new(&q.text);
    let last = if q.source != 0 {
        q.source
    } else {
        q.before.checked_sub(1).unwrap_or(u32::MAX)
    };
    let mut stmt = conn.prepare(
            "SELECT m.seq,m.created,m.author,m.name,m.avatar,m.body,m.state,m.target,m.thread,t.profile,
                  coalesce(g.shared_since,0),coalesce(f.excluded_through,0)
             FROM chat_messages m INDEXED BY chat_by_owner
             JOIN chat_threads t ON t.owner=m.owner AND t.thread=m.thread
             LEFT JOIN group_search_scope g ON g.owner=m.owner AND g.thread=m.thread
             LEFT JOIN chat_fact_scopes f ON f.owner=m.owner AND f.thread=m.thread
             WHERE m.owner=? AND m.seq BETWEEN ? AND ? ORDER BY m.seq DESC LIMIT ?"
        ).map_err(db)?;
    let mut rows = stmt
        .query(params![op.owner, q.source, last, SCAN + 1])
        .map_err(db)?;
    let mut scopes = HashMap::new();
    let mut ranked = Vec::new();
    let mut results = ChatSearchResults::default();
    let mut cursor = 0;
    for i in 0..=SCAN {
        let Some(row) = rows.next().map_err(db)? else {
            break;
        };
        if i == SCAN || ranked.len() == HITS {
            results.before = cursor;
            break;
        }
        cursor = row.get(0).map_err(db)?;
        let thread: String = row.get(8).map_err(db)?;
        let created: u32 = row.get(1).map_err(db)?;
        if (!q.thread.is_empty() && thread != q.thread)
            || row.get::<_, i32>(6).map_err(db)? != ChatState::Posted as i32
            || cursor <= row.get::<_, u32>(10).map_err(db)?
            || created < q.since
            || (q.until != 0 && created >= q.until)
        {
            continue;
        }
        let scope = match scopes.entry(thread.clone()) {
            std::collections::hash_map::Entry::Occupied(v) => v.into_mut(),
            std::collections::hash_map::Entry::Vacant(v) => {
                let profile: Vec<u8> = row.get(9).map_err(db)?;
                v.insert(Scope::decode(&thread, &profile, dir)?)
            }
        };
        let author: String = row.get(2).map_err(db)?;
        let Some((title, device)) = scope.as_ref().and_then(|s| s.labels(&author)) else {
            continue;
        };
        if q.author.as_ref().is_some_and(|id| id != &author)
            || (!q.device_id.is_empty() && device != q.device_id)
        {
            continue;
        }
        let mut message = message_row(row).map_err(db)?;
        // Keep the visible original available for literal searches, but
        // suppress suggestions from a superseded private prompt history.
        let related = q.related && cursor > row.get::<_, u32>(11).map_err(db)?;
        let (score, at) = query.find(&message.text, related);
        if score == 0 {
            continue;
        }
        let truncated = q.source == 0 && excerpt(&mut message.text, at);
        let (citation_stamp, citation_text) = if q.source > 0 {
            citations::preview(&op.owner, &thread, title, &message)
        } else {
            Default::default()
        };
        ranked.push((
            score,
            ChatSearchHit {
                thread,
                title: title.into(),
                device_id: device.into(),
                message: Some(message),
                related: score < 1000,
                truncated,
                citation_stamp,
                citation_text,
            },
        ));
    }
    ranked.sort_by_key(|(score, _)| std::cmp::Reverse(*score));
    results.hits = ranked.into_iter().map(|(_, hit)| hit).collect();
    Ok(ConversationView {
        search_results: Some(results),
        supports_search: true,
        ..Default::default()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::conversations::tests::agent;

    fn search(db: &ConversationStore, q: &ChatSearch, dir: &GroupDirectory) -> ChatSearchResults {
        let op = ConversationCommand {
            owner: "user-a".into(),
            action: ConversationAction::SearchChat.into(),
            search: Some(q.clone()),
            ..Default::default()
        };
        let view = db.search_chat(&op, dir).unwrap();
        assert!(
            view.agents.is_empty()
                && view.draft.is_empty()
                && view.facts.is_none()
                && view.messages.is_empty()
        );
        view.search_results.unwrap()
    }

    #[test]
    fn search_is_owner_scoped_read_only_and_source_checked_with_unicode_snippets() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        let dir = GroupDirectory::default();
        db.apply(&agent("one"), "a", &[1; 32], true).unwrap();
        let mut other = agent("one");
        other.owner = "user-b".into();
        db.apply(&other, "a", &[2; 32], true).unwrap();
        let long = format!("{}BUDGET 预算{}", "🌙".repeat(200), "文本".repeat(230));
        db.conn
            .execute_batch(
                "UPDATE chat_threads SET unread=6, draft='预算不能检索草稿';
             INSERT INTO chat_messages(owner,thread,created,body,state) VALUES
             ('user-a','agent/one',13,'预算已中断',2),
             ('user-a','agent/one',12,'预算生成中',1),
             ('user-b','agent/one',12,'预算其他账户',0),
             ('user-a','agent/one',11,'交付费用不变',0);",
            )
            .unwrap();
        db.conn.execute("INSERT INTO chat_messages(owner,thread,created,body,author,name) VALUES('user-a','agent/one',10,?,'one','原名')",[&long]).unwrap();
        let original = db.view("user-a", "agent/one", 0).unwrap();
        let writes = db.conn.total_changes();
        let mut q = ChatSearch {
            text: "预算".into(),
            related: true,
            ..Default::default()
        };
        let hits = search(&db, &q, &dir).hits;
        assert_eq!(hits.len(), 2);
        assert!(hits[0].truncated && !hits[0].related && hits[1].related);
        let m = hits[0].message.as_ref().unwrap();
        assert!(m.text.contains("BUDGET 预算") && m.text.starts_with('…') && m.text.ends_with('…'));
        assert_eq!(m.name, "原名");
        assert_eq!(hits[0].title, "阿墨");
        q.author = Some(String::new());
        assert_eq!(search(&db, &q, &dir).hits.len(), 1);
        q.related = false;
        assert!(search(&db, &q, &dir).hits.is_empty());
        q.author = Some("one".into());
        q.thread = "agent/one".into();
        q.device_id = "local".into();
        q.text = "budget".into();
        q.since = 10;
        q.until = 11;
        q.source = m.sequence;
        let source = search(&db, &q, &dir).hits.pop().unwrap();
        assert!(!source.truncated);
        assert_eq!(source.message.unwrap().text, long);
        q.thread = "agent/different".into();
        assert!(search(&db, &q, &dir).hits.is_empty());
        q.thread = "agent/one".into();
        q.until = 10;
        q.since = 0;
        assert!(search(&db, &q, &dir).hits.is_empty());
        q.until = 0;
        q.since = 11;
        assert!(search(&db, &q, &dir).hits.is_empty());
        assert_eq!(writes, db.conn.total_changes());
        assert_eq!(original, db.view("user-a", "agent/one", 0).unwrap());
    }

    #[test]
    fn older_history_is_literal_only_after_an_explicit_fact_change() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        db.apply(&agent("one"), "a", &[1; 32], true).unwrap();
        db.conn.execute_batch(
            "INSERT INTO chat_messages(owner,thread,created,body) VALUES('user-a','agent/one',1,'发布');
             INSERT INTO chat_fact_scopes VALUES('user-a','agent/one',2,1);"
        ).unwrap();
        let mut q = ChatSearch {
            text: "上线".into(),
            related: true,
            ..Default::default()
        };
        assert!(search(&db, &q, &Default::default()).hits.is_empty());
        q.text = "发布".into();
        assert_eq!(search(&db, &q, &Default::default()).hits.len(), 1);
    }

    #[test]
    fn search_cursor_pages_across_empty_windows_without_duplicates_or_gaps() {
        let mut db = ConversationStore::open(Path::new(":memory:")).unwrap();
        db.apply(&agent("one"), "a", &[1; 32], true).unwrap();
        for i in 1..=124 {
            db.conn.execute("INSERT INTO chat_messages(owner,thread,created,body) VALUES('user-a','agent/one',?,?)",params![i, if i<=28 {"命中"} else {"其他"}]).unwrap();
        }
        let mut q = ChatSearch {
            text: "命中".into(),
            ..Default::default()
        };
        let mut ids = vec![];
        for count in [0, 12, 12, 4] {
            let page = search(&db, &q, &Default::default());
            assert_eq!(page.hits.len(), count);
            q.before = page.before;
            ids.extend(
                page.hits
                    .into_iter()
                    .map(|hit| hit.message.unwrap().sequence),
            );
        }
        assert_eq!(q.before, 0);
        assert_eq!(ids, (1..=28).rev().collect::<Vec<_>>());
    }

    #[test]
    fn withdrawing_or_reassigning_a_remote_profile_hides_previews_and_originals() {
        let db = ConversationStore::open(Path::new(":memory:")).unwrap();
        let profile = AccountAgent {
            id: "writer".into(),
            device_id: "B".into(),
            name: "编辑".into(),
            ..Default::default()
        };
        db.remember_remote("user-a", &profile).unwrap();
        db.conn.execute_batch("INSERT INTO chat_messages(owner,thread,created,body) VALUES('user-a','remote/writer',1,'交付');").unwrap();
        let mut dir = GroupDirectory {
            local: "A".into(),
            ..Default::default()
        };
        dir.members.insert("remote/writer".into(), profile);
        let mut q = ChatSearch {
            text: "交付".into(),
            device_id: "B".into(),
            ..Default::default()
        };
        let hit = search(&db, &q, &dir).hits.pop().unwrap();
        q.source = hit.message.unwrap().sequence;
        q.thread = hit.thread;
        assert_eq!(search(&db, &q, &dir).hits.len(), 1);
        dir.members.get_mut("remote/writer").unwrap().device_id = "C".into();
        q.device_id.clear();
        assert!(search(&db, &q, &dir).hits.is_empty());
        q.source = 0;
        dir.members.clear();
        assert!(search(&db, &q, &dir).hits.is_empty());
    }
}
