use super::*;
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields, tag = "type", rename_all = "snake_case")]
enum Frame {
    Hello { drafts: bool },
    Ready { drafts: bool },
    Value { data: Version },
}
fn enqueue(c: &Connection, owner: &str, peer: &str, id: &str, f: &Frame) -> Result<(), String> {
    c.execute(
        "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request=?",
        params![owner, peer, RESUME_KIND, id],
    )
    .map_err(db)?;
    super::super::remote::enqueue(
        c,
        owner,
        peer,
        id,
        RESUME_KIND,
        &serde_json::to_vec(f).map_err(|_| DB)?,
    )
}
fn mark(c: &Connection, owner: &str, peer: &str, drafts: bool, at: u32) -> Result<(), String> {
    c.execute("INSERT INTO chat_resume_peers(owner,peer,ready,drafts) VALUES(?,?,?,?) ON CONFLICT(owner,peer) DO UPDATE SET ready=excluded.ready,drafts=excluded.drafts",params![owner,peer,at,drafts]).map_err(db)?;
    if !drafts {
        c.execute("DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request LIKE 'draft:%'",params![owner,peer,RESUME_KIND]).map_err(db)?;
    }
    Ok(())
}
impl ConversationStore {
    pub fn poll_resume(&self, owner: &str, dir: &GroupDirectory, at: u32) -> Result<(), String> {
        let tx = self.conn.unchecked_transaction().map_err(db)?;
        if !bind(&tx, owner, dir)? {
            tx.execute(
                "DELETE FROM chat_outbox WHERE owner=? AND kind=?",
                params![owner, RESUME_KIND],
            )
            .map_err(db)?;
            return tx.commit().map_err(db);
        }
        let local_drafts = policy(&tx, owner)?.1;
        tx.execute("DELETE FROM chat_resume_sent WHERE owner=?1 AND id NOT IN(SELECT id FROM chat_resume_versions WHERE owner=?1 AND live=1)",[owner]).map_err(db)?;

        // A fresh directory check precedes every attempted private delivery.
        let pending: Vec<(String, String, Vec<u8>)> = {
            let mut q = tx
                .prepare("SELECT id,peer,body FROM chat_outbox WHERE owner=? AND kind=?")
                .map_err(db)?;
            let r = q
                .query_map(params![owner, RESUME_KIND], |r| {
                    Ok((r.get(0)?, r.get(1)?, r.get(2)?))
                })
                .map_err(db)?
                .collect::<rusqlite::Result<Vec<_>>>()
                .map_err(db)?;
            r
        };
        for (id, peer, body) in pending {
            let valid = dir.devices.contains(&peer)
                && match serde_json::from_slice::<Frame>(&body) {
                    Ok(Frame::Value { data }) => {
                        let allowed=tx.query_row("SELECT EXISTS(SELECT 1 FROM chat_resume_peers WHERE owner=? AND peer=? AND ready>=? AND (drafts=1 OR ?!='draft'))",params![owner,peer,at.saturating_sub(24),data.kind],|r|r.get::<_,bool>(0)).map_err(db)?;
                        allowed
                            && (data.kind != "draft" || local_drafts)
                            && mapped(&tx, owner, dir, &data.target, &peer)?.is_some()
                    }
                    Ok(_) => true,
                    Err(_) => false,
                };
            if !valid {
                tx.execute("DELETE FROM chat_outbox WHERE id=?", [id])
                    .map_err(db)?;
            }
        }
        let have_values = tx
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM chat_resume_versions WHERE owner=? AND live=1)",
                [owner],
                |r| r.get::<_, bool>(0),
            )
            .map_err(db)?;
        for peer in dir
            .online
            .iter()
            .filter(|d| *d != &dir.local && dir.devices.contains(*d))
            .take(64)
        {
            let (hello, ready, peer_drafts) = tx
                .query_row(
                    "SELECT hello,ready,drafts FROM chat_resume_peers WHERE owner=? AND peer=?",
                    params![owner, peer],
                    |r| {
                        Ok((
                            r.get::<_, u32>(0)?,
                            r.get::<_, u32>(1)?,
                            r.get::<_, bool>(2)?,
                        ))
                    },
                )
                .optional()
                .map_err(db)?
                .unwrap_or_default();
            if hello <= at && (have_values || local_drafts || ready > 0) {
                enqueue(
                    &tx,
                    owner,
                    peer,
                    "hello",
                    &Frame::Hello {
                        drafts: local_drafts,
                    },
                )?;
                tx.execute("INSERT INTO chat_resume_peers(owner,peer,hello) VALUES(?,?,?) ON CONFLICT(owner,peer) DO UPDATE SET hello=excluded.hello",params![owner,peer,at+10]).map_err(db)?;
            }
            if ready == 0 || ready < at.saturating_sub(24) {
                continue;
            }
            let mut q=tx.prepare("SELECT v.body,v.thread FROM chat_resume_versions v LEFT JOIN chat_resume_sent s ON s.owner=v.owner AND s.peer=? AND s.id=v.id WHERE v.owner=? AND v.live=1 AND coalesce(s.at,0)<=? AND (v.kind!='draft' OR ?) ORDER BY coalesce(s.at,0),v.rowid LIMIT 64").map_err(db)?;
            let rows = q
                .query_map(params![peer, owner, at, peer_drafts && local_drafts], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                })
                .map_err(db)?
                .collect::<rusqlite::Result<Vec<_>>>()
                .map_err(db)?;
            for (body, thread) in rows {
                let v: Version = serde_json::from_str(&body).map_err(|_| DB)?;
                tx.execute(
                    "INSERT OR REPLACE INTO chat_resume_sent VALUES(?,?,?,?)",
                    params![owner, peer, v.id(), at + 45],
                )
                .map_err(db)?;
                if v.writer != dir.local
                    || target(&tx, owner, dir, &thread, Some(peer)).as_ref() != Some(&v.target)
                {
                    continue;
                }
                let id = format!("{}:{}", v.kind, slot(&v.kind, &thread));
                enqueue(&tx, owner, peer, &id, &Frame::Value { data: v })?;
            }
        }
        tx.commit().map_err(db)
    }
    pub fn receive_resume(
        &mut self,
        owner: &str,
        dir: &GroupDirectory,
        peer: &str,
        body: &[u8],
    ) -> Result<bool, String> {
        if body.len() > 12500
            || !key(owner)
            || !key(peer)
            || dir.local == peer
            || !dir.devices.contains(peer)
        {
            return Ok(false);
        }
        let Ok(frame) = serde_json::from_slice::<Frame>(body) else {
            return Ok(false);
        };
        let tx = self.conn.transaction().map_err(db)?;
        if !bind(&tx, owner, dir)? {
            return Ok(false);
        }
        let enabled = policy(&tx, owner)?.1;
        match frame {
            Frame::Hello { drafts } => {
                mark(&tx, owner, peer, drafts, now())?;
                enqueue(&tx, owner, peer, "ready", &Frame::Ready { drafts: enabled })?;
            }
            Frame::Ready { drafts } => mark(&tx, owner, peer, drafts, now())?,
            Frame::Value { data: v } => {
                if v.writer != peer
                    || !(1..=64).contains(&v.clock.len())
                    || v.clock.get(peer).copied().unwrap_or_default() == 0
                    || v.clock
                        .iter()
                        .any(|(id, n)| !key(id) || *n == 0 || *n > i64::MAX as u64)
                {
                    return Ok(false);
                }
                let ready=tx.query_row("SELECT EXISTS(SELECT 1 FROM chat_resume_peers WHERE owner=? AND peer=? AND ready>=? AND (drafts=1 OR ?!='draft'))",params![owner,peer,now().saturating_sub(24),v.kind],|r|r.get::<_,bool>(0)).map_err(db)?;
                if !ready {
                    return Ok(false);
                }
                let valid = match v.kind.as_str() {
                    "draft" => enabled && valid_text(&v.value, 1500),
                    "selection" => v.value.is_empty(),
                    "position" => {
                        v.value == "end"
                            || v.value.split_once('/').is_some_and(|(t, h)| {
                                t.parse::<u32>().is_ok()
                                    && h.len() == 64
                                    && h.bytes().all(|b| b.is_ascii_hexdigit())
                            })
                    }
                    _ => false,
                };
                if !valid {
                    return Ok(false);
                }
                let Some(thread) = mapped(&tx, owner, dir, &v.target, peer)? else {
                    return Ok(false);
                };
                let n = tx
                    .query_row(
                        "SELECT n FROM chat_resume_settings WHERE owner=?",
                        [owner],
                        |r| r.get::<_, u64>(0),
                    )
                    .map_err(db)?;
                if v.clock.get(&dir.local).is_some_and(|prior| *prior > n) {
                    return Ok(false);
                }
                if v.kind == "draft" && heads(&tx, owner, "draft", &thread)?.is_empty() {
                    let old = tx
                        .query_row(
                            "SELECT draft FROM chat_threads WHERE owner=? AND thread=?",
                            params![owner, thread],
                            |r| r.get::<_, String>(0),
                        )
                        .map_err(db)?;
                    if !old.is_empty() && old != v.value {
                        local(
                            &tx,
                            owner,
                            &thread,
                            "draft",
                            &old,
                            v.target.clone(),
                            None,
                            false,
                        )?;
                    }
                }
                save_head(&tx, owner, &thread, &v)?;
            }
        }
        tx.commit().map_err(db)?;
        Ok(true)
    }
}
