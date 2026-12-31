//! Read-only, owner-scoped archive projection. Membership and edition links
//! are display records; no grants, instructions, drafts or pending actions migrate.
use super::*;

impl ConversationStore {
    pub fn archive_contents(&self, owner: &str) -> Result<ArchiveContents, String> {
        if !key(owner) {
            return Err(INVALID.into());
        }
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        let mut result = ArchiveContents::default();
        let mut size = 0;
        let mut push = |entry: ArchiveEntry| -> Result<(), String> {
            size += entry.encoded_len() + 8;
            if size > 8 * 1024 * 1024
                || entry.encoded_len() > 48 * 1024
                || result.entries.len() >= 32768
            {
                return Err("历史超过单份备份上限，未导出部分内容。".into());
            }
            result.entries.push(entry);
            Ok(())
        };
        {
            let mut q = tx
                .prepare("SELECT thread FROM chat_threads WHERE owner=? ORDER BY thread")
                .map_err(db)?;
            for row in q
                .query_map([owner], |r| r.get::<_, String>(0))
                .map_err(db)?
            {
                let thread = row.map_err(db)?;
                let (title, member, revision, profiles) = if thread.starts_with("agent/") {
                    let agent: ChatAgent = record(&tx, owner, &thread)?;
                    (
                        agent.member.unwrap_or_default().name,
                        agent.id,
                        agent.revision,
                        vec![],
                    )
                } else if thread.starts_with("remote/") {
                    let agent: AccountAgent = record(&tx, owner, &thread)?;
                    (agent.name, agent.id, 0, vec![])
                } else if thread.starts_with("group/") {
                    let group: ChatGroup = record(&tx, owner, &thread)?;
                    let profiles = group
                        .agent_ids
                        .iter()
                        .map(|id| {
                            let name = group
                                .participants
                                .iter()
                                .find(|m| format!("remote/{}", m.id) == *id || m.id == *id)
                                .map(|m| m.name.clone())
                                .or_else(|| {
                                    record::<ChatAgent>(&tx, owner, &format!("agent/{id}"))
                                        .ok()
                                        .and_then(|a| a.member.map(|m| m.name))
                                })
                                .unwrap_or_else(|| id.clone());
                            (id.clone(), name)
                        })
                        .collect();
                    (group.name, String::new(), group.revision, profiles)
                } else {
                    continue;
                };
                push(ArchiveEntry {
                    kind: "thread".into(),
                    thread: thread.clone(),
                    title,
                    member,
                    version: revision,
                    ..Default::default()
                })?;
                for (member, title) in profiles {
                    push(ArchiveEntry {
                        kind: "member".into(),
                        thread: thread.clone(),
                        title,
                        member,
                        ..Default::default()
                    })?;
                }
            }
        }
        {
            let mut q=tx.prepare("SELECT m.thread,m.seq,m.created,m.author,m.name,m.body,coalesce(l.goal_id,''),coalesce(l.version,0) FROM chat_messages m LEFT JOIN goal_links l ON m.owner=l.owner AND m.thread=l.thread AND m.seq=l.seq WHERE m.owner=? AND m.state=0 ORDER BY m.thread,m.seq").map_err(db)?;
            for row in q
                .query_map([owner], |r| {
                    Ok(ArchiveEntry {
                        kind: "message".into(),
                        thread: r.get(0)?,
                        sequence: r.get(1)?,
                        created: r.get(2)?,
                        member: r.get(3)?,
                        title: r.get(4)?,
                        body: r.get(5)?,
                        goal_id: r.get(6)?,
                        version: r.get(7)?,
                    })
                })
                .map_err(db)?
            {
                push(row.map_err(db)?)?;
            }
        }
        tx.commit().map_err(db)?;
        Ok(result)
    }
}
