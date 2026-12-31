use super::*;
use sha2::{Digest, Sha256};

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
      "CREATE TABLE IF NOT EXISTS harness_catalog(owner TEXT PRIMARY KEY,rev INTEGER NOT NULL);
       CREATE TABLE IF NOT EXISTS harness_mounts(
            owner TEXT NOT NULL,id TEXT NOT NULL,enabled INTEGER NOT NULL,
            service BLOB NOT NULL,checked INTEGER NOT NULL,PRIMARY KEY(owner,id));
       CREATE TRIGGER IF NOT EXISTS harness_new_member AFTER INSERT ON chat_threads
            WHEN NEW.thread LIKE 'agent/%' BEGIN
            INSERT INTO harness_catalog VALUES(NEW.owner,2) ON CONFLICT(owner) DO UPDATE SET rev=rev+1;
       END;
       CREATE TRIGGER IF NOT EXISTS harness_member_changed AFTER UPDATE OF profile ON chat_threads
            WHEN NEW.thread LIKE 'agent/%' BEGIN
            INSERT INTO harness_catalog VALUES(NEW.owner,2) ON CONFLICT(owner) DO UPDATE SET rev=rev+1;
       END;
       CREATE TRIGGER IF NOT EXISTS harness_member_removed AFTER DELETE ON chat_threads
            WHEN OLD.thread LIKE 'agent/%' BEGIN
            INSERT INTO harness_catalog VALUES(OLD.owner,2) ON CONFLICT(owner) DO UPDATE SET rev=rev+1;
       END;"
    ).map_err(db)
}

fn members(conn: &Connection, owner: &str) -> Result<Vec<ChatAgent>, String> {
    let mut stmt=conn.prepare("SELECT profile FROM chat_threads WHERE owner=? AND thread LIKE 'agent/%' ORDER BY rowid LIMIT 65").map_err(db)?;
    let data = stmt
        .query_map([owner], |r| r.get::<_, Vec<u8>>(0))
        .map_err(db)?;
    data.map(|v| ChatAgent::decode(v.map_err(db)?.as_slice()).map_err(|_| DB.into()))
        .collect()
}

fn handle(id: &str, grant: Option<&str>) -> String {
    // Private slot names never leave the owner. Re-granting changes every handle.
    grant.map_or_else(
        || id.to_string(),
        |g| format!("{:x}", Sha256::digest(format!("{g}/{id}"))),
    )
}

pub(super) fn list(
    conn: &Connection,
    owner: &str,
    context: &HarnessContext,
    grant: Option<&str>,
) -> Result<HarnessDirectory, String> {
    let revision = conn
        .query_row(
            "SELECT rev FROM harness_catalog WHERE owner=?",
            [owner],
            |r| r.get(0),
        )
        .optional()
        .map_err(db)?
        .unwrap_or(1);
    let mut entries = vec![HarnessEntry {
        id: INTERNAL.into(),
        enabled: true,
        available: true,
        service: Some(context.builtin.clone()),
        busy: context.active.as_deref() == Some(INTERNAL),
        ..Default::default()
    }];
    let mut stmt = conn
        .prepare("SELECT id,enabled,service,checked FROM harness_mounts WHERE owner=? ORDER BY id")
        .map_err(db)?;
    let mut rows = stmt.query([owner]).map_err(db)?;
    while let Some(r) = rows.next().map_err(db)? {
        let id: String = r.get(0).map_err(db)?;
        if !external(&id) {
            continue;
        }
        let mut service =
            AcpService::decode(r.get::<_, Vec<u8>>(2).map_err(db)?.as_slice()).map_err(|_| DB)?;
        if grant.is_some() {
            // The handshake is untrusted. Share only fixed identifiers and numeric versions.
            service.title.clear();
            service.name = id.clone();
            if service.version.len() > 24
                || !service
                    .version
                    .bytes()
                    .all(|b| b.is_ascii_digit() || b == b'.')
            {
                service.version.clear();
            }
        }
        entries.push(HarnessEntry {
            busy: context.active.as_ref() == Some(&id),
            available: context.installed.contains(&id),
            connected: context.connected.contains(&id),
            id,
            enabled: r.get(1).map_err(db)?,
            service: Some(service),
            checked_at: r.get(3).map_err(db)?,
        });
    }
    let installable = if grant.is_some() {
        vec![]
    } else {
        context
            .installed
            .iter()
            .filter(|id| external(id) && !entries.iter().any(|e| e.id == **id))
            .cloned()
            .collect()
    };
    let agents = members(conn, owner)?
        .into_iter()
        .filter(|a| grant.is_none() || a.account_visible())
        .map(|a| {
            let profile = member(&a)?;
            Ok(ManagedAgent {
                id: handle(&a.id, grant),
                name: profile.name.clone(),
                avatar: profile.avatar,
                harness_id: adapter(&a.harness_id).into(),
                listed: a.account_visible(),
                editable: grant.is_none() || a.allow_remote_settings == Some(true),
            })
        })
        .collect::<Result<Vec<_>, String>>()?;
    Ok(HarnessDirectory {
        revision,
        entries,
        installable,
        agents,
        state: HarnessReady.into(),
        ..Default::default()
    })
}

fn state(result: HarnessState) -> HarnessDirectory {
    HarnessDirectory {
        state: result.into(),
        ..Default::default()
    }
}

pub(super) fn execute(
    conn: &Connection,
    op: &HarnessCommand,
    ctx: &HarnessContext,
    grant: Option<&str>,
) -> Result<HarnessDirectory, String> {
    let owner = &op.owner;
    let current = list(conn, owner, ctx, grant)?;
    if op.action() == HarnessList {
        return Ok(current);
    }
    if current.revision != op.revision {
        return Ok(state(HarnessStale));
    }
    let id = &op.harness_id;
    let target = current.entries.iter().find(|e| e.id == *id);
    let members = members(conn, owner)?;
    let changed = matches!(
        op.action(),
        HarnessCreateAgent | HarnessAssign | HarnessRenameAgent
    );
    if changed {
        if op.action() != HarnessRenameAgent && !target.is_some_and(|e| e.available && e.enabled) {
            return Ok(state(HarnessUnavailable));
        }
        let mut agent = if op.action() == HarnessCreateAgent {
            let local_id: String = conn
                .query_row("SELECT lower(hex(randomblob(16)))", [], |r| r.get(0))
                .map_err(db)?;
            ChatAgent {
                id: local_id,
                role: "助手".into(),
                style: "auto".into(),
                member: Some(Member {
                    name: op.name.clone(),
                    instructions: "根据用户明确提出的要求协助完成工作。".into(),
                    avatar: 0,
                }),
                allow_remote_settings: Some(grant.is_some()),
                ..Default::default()
            }
        } else {
            let Some(a) = members.iter().find(|a| handle(&a.id, grant) == op.agent_id) else {
                return Ok(state(HarnessStale));
            };
            if grant.is_some() && (!a.account_visible() || a.allow_remote_settings != Some(true)) {
                return Ok(state(HarnessDenied));
            }
            if ctx.active.as_deref() == Some(adapter(&a.harness_id)) {
                return Ok(state(HarnessBusy));
            }
            a.clone()
        };
        if op.action() == HarnessRenameAgent {
            agent
                .member
                .as_mut()
                .ok_or(INVALID)?
                .name
                .clone_from(&op.name);
        } else {
            agent.harness_id = if id == INTERNAL {
                String::new()
            } else {
                id.clone()
            };
        }
        member(&agent)?;
        let before = agent.revision;
        agent.revision = before.checked_add(1).ok_or(INVALID)?;
        put(
            conn,
            owner,
            &format!("agent/{}", agent.id),
            before,
            agent.encode_to_vec(),
        )?;
    } else {
        if target.is_some_and(|e| e.busy) {
            return Ok(state(HarnessBusy));
        }
        match op.action() {
            HarnessMount | HarnessProbe if grant.is_none() => {
                if (op.action() == HarnessMount) != target.is_none() || !ctx.installed.contains(id)
                {
                    return Ok(state(HarnessStale));
                }
                let Some((_, service)) = ctx.checked.as_ref().filter(|(name, svc)| {
                    name == id
                        && matches!(svc.protocol_version, 1 | 2)
                        && svc.transport == "stdio"
                        && svc.text_prompt
                        && svc.encoded_len() <= 768
                }) else {
                    return Ok(state(HarnessUnavailable));
                };
                conn.execute("INSERT INTO harness_mounts(owner,id,enabled,service,checked) VALUES(?,?,1,?,?)
                     ON CONFLICT(owner,id) DO UPDATE SET service=excluded.service,checked=excluded.checked",
                     params![owner,id,service.encode_to_vec(),now()]).map_err(db)?;
            }
            HarnessPause | HarnessEnable if target.is_some() => {
                let enable = op.action() == HarnessEnable;
                if enable && !ctx.installed.contains(id) {
                    return Ok(state(HarnessUnavailable));
                }
                conn.execute(
                    "UPDATE harness_mounts SET enabled=? WHERE owner=? AND id=?",
                    params![enable, owner, id],
                )
                .map_err(db)?;
            }
            HarnessRemove if target.is_some() => {
                if members.iter().any(|a| a.harness_id == *id) {
                    return Ok(state(HarnessBusy));
                }
                conn.execute(
                    "DELETE FROM harness_mounts WHERE owner=? AND id=?",
                    params![owner, id],
                )
                .map_err(db)?;
            }
            _ => return Ok(state(HarnessUnavailable)),
        }
        conn.execute(
            "INSERT INTO harness_catalog VALUES(?,2) ON CONFLICT(owner) DO UPDATE SET rev=rev+1",
            [owner],
        )
        .map_err(db)?;
    }
    list(conn, owner, ctx, grant)
}
