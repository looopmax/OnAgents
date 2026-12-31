//! Owner-authorized edits of a narrow projection, carried in signed account
//! mail. A peer never sends a ChatAgent, picks a local id or edits an ACL.
use super::*;
use serde::{Deserialize, Serialize};

pub const SETTINGS_KIND: &str = "agent-settings-v1";
pub(super) const REQUEST_TTL: u32 = 40;
const EDIT_TTL: u32 = 300;
const MAX_FRAME: usize = 1024;
const REFRESH: &str = "编辑授权已失效，请重新读取设置。";

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Frame {
    request: String,
    agent: String,
    op: Operation,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Operation {
    Inspect {},
    Update { grant: String, value: Projection },
    Editable { value: Projection },
    Saved { value: Projection },
    Conflict {},
    ReadOnly {},
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Projection {
    revision: u32,
    name: String,
    style: String,
}

impl Projection {
    fn valid(&self) -> bool {
        self.revision > 0
            && valid_name(&self.name)
            && matches!(self.style.as_str(), "auto" | "concise" | "detailed")
    }

    fn from_local(a: &ChatAgent) -> Result<Self, String> {
        Ok(Self {
            revision: a.revision,
            name: member(a)?.name.clone(),
            style: a.style.clone(),
        })
    }

    fn wire(self) -> AgentSettings {
        AgentSettings {
            revision: self.revision,
            name: self.name,
            style: self.style,
        }
    }
}

// In-memory grants are scoped to a single Host session. Their IDs are
// carried only inside signed, encrypted requests to the granting device.
pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TEMP TABLE settings_exchange(
            owner TEXT NOT NULL, local TEXT NOT NULL, peer TEXT NOT NULL, thread TEXT NOT NULL,
            request TEXT NOT NULL, writing INTEGER NOT NULL, result BLOB NOT NULL, expires INTEGER NOT NULL,
            PRIMARY KEY(owner,thread));
         CREATE TEMP TABLE settings_grant(
            owner TEXT NOT NULL, local TEXT NOT NULL, peer TEXT NOT NULL, agent TEXT NOT NULL,
            request TEXT NOT NULL, revision INTEGER NOT NULL, expires INTEGER NOT NULL, saved TEXT NOT NULL,
            PRIMARY KEY(owner,local,peer,agent));"
    ).map_err(db)?;
    // Other mail survives a crash. Never resume a settings operation on restart.
    conn.execute("DELETE FROM chat_outbox WHERE kind=?", [SETTINGS_KIND])
        .map_err(db)?;
    Ok(())
}

pub(super) fn result(
    conn: &Connection,
    owner: &str,
    thread: &str,
) -> Result<Option<AgentSettingsResult>, String> {
    let row = conn
        .query_row(
            "SELECT result, expires FROM settings_exchange WHERE owner=? AND thread=?",
            params![owner, thread],
            |r| Ok((r.get::<_, Vec<u8>>(0)?, r.get::<_, u32>(1)?)),
        )
        .optional()
        .map_err(db)?;
    let Some((bytes, expires)) = row else {
        return Ok(None);
    };
    let mut view = AgentSettingsResult::decode(bytes.as_slice()).map_err(|_| DB)?;
    if expires <= now() {
        view.value = None;
        view.set_state(AgentSettingsState::SettingsExpired);
    }
    Ok(Some(view))
}

fn send(
    tx: &Connection,
    owner: &str,
    peer: &str,
    request: &str,
    agent: &str,
    op: Operation,
) -> Result<(), String> {
    let payload = serde_json::to_vec(&Frame {
        request: request.into(),
        agent: agent.into(),
        op,
    })
    .map_err(|_| DB)?;
    remote::enqueue(tx, owner, peer, request, SETTINGS_KIND, &payload)
}

impl ConversationStore {
    pub fn clear_account_controls(&mut self) -> Result<(), String> {
        self.attachments = Default::default();
        let tx = self.conn.transaction().map_err(db)?;
        inspection::clear(&tx)?;
        device_name::clear(&tx)?;
        harnesses::clear(&tx)?;
        harnesses::models::clear(&tx)?;
        tool_access::retire(&tx)?;
        tx.execute_batch("DELETE FROM settings_exchange; DELETE FROM settings_grant;")
            .map_err(db)?;
        tx.execute("DELETE FROM chat_outbox WHERE kind=?", [SETTINGS_KIND])
            .map_err(db)?;
        tx.commit().map_err(db)
    }

    pub(super) fn request_settings(
        &mut self,
        cmd: &ConversationCommand,
        id: &str,
        digest: &[u8; 32],
        local: &str,
        peer: &str,
        agent: &str,
    ) -> Result<(), String> {
        let owner = &cmd.owner;
        let thread = &cmd.thread;
        if ![owner.as_str(), id, local, peer, agent]
            .into_iter()
            .all(key)
            || local == peer
        {
            return Err(INVALID.into());
        }
        let tx = self.conn.transaction().map_err(db)?;
        if let Some(old) = tx
            .query_row(
                "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                params![owner, id],
                |r| r.get::<_, Vec<u8>>(0),
            )
            .optional()
            .map_err(db)?
        {
            return if old == digest {
                Ok(())
            } else {
                Err(INVALID.into())
            };
        }
        let previous = result(&tx, owner, thread)?;
        if previous
            .as_ref()
            .is_some_and(|v| v.state() == AgentSettingsState::SettingsPending)
        {
            return Err("正在等待所属设备确认。".into());
        }
        let op = match (cmd.action(), &cmd.settings) {
            (ConversationAction::FetchAgentSettings, None) => Operation::Inspect {},
            (ConversationAction::UpdateAgentSettings, Some(s)) => {
                let value = Projection {
                    revision: s.revision,
                    name: s.name.clone(),
                    style: s.style.clone(),
                };
                if !value.valid() {
                    return Err("请检查名称和回复风格。".into());
                }
                let read = previous
                    .filter(|v| {
                        v.state() == AgentSettingsState::SettingsEditable
                            && v.value
                                .as_ref()
                                .is_some_and(|p| p.revision == value.revision)
                    })
                    .ok_or(REFRESH)?;
                let same_route: bool=tx.query_row(
                    "SELECT EXISTS(SELECT 1 FROM settings_exchange WHERE owner=? AND thread=? AND local=? AND peer=?)",
                    params![owner,thread,local,peer],|r|r.get(0)).map_err(db)?;
                if !same_route {
                    return Err(REFRESH.into());
                }
                Operation::Update {
                    grant: read.request_id,
                    value,
                }
            }
            _ => return Err(INVALID.into()),
        };
        let pending = AgentSettingsResult {
            request_id: id.into(),
            ..Default::default()
        };
        let writing = matches!(op, Operation::Update { .. });
        tx.execute(
            "INSERT OR REPLACE INTO settings_exchange VALUES(?,?,?,?,?,?,?,?)",
            params![
                owner,
                local,
                peer,
                thread,
                id,
                writing,
                pending.encode_to_vec(),
                now().saturating_add(REQUEST_TTL)
            ],
        )
        .map_err(db)?;
        send(&tx, owner, peer, id, agent, op)?;
        tx.execute(
            "INSERT INTO chat_receipts(owner,id,digest) VALUES(?,?,?)",
            params![owner, id, digest],
        )
        .map_err(db)?;
        tx.commit().map_err(db)
    }

    /// The caller already verified the signature against this directory's
    /// peer identity. A controller directory has no local aliases to edit.
    pub fn receive_settings(
        &mut self,
        owner: &str,
        dir: &GroupDirectory,
        peer: &str,
        body: &[u8],
    ) -> Result<bool, String> {
        if body.len() > MAX_FRAME
            || !key(owner)
            || !key(&dir.local)
            || !key(peer)
            || dir.local == peer
            || !dir.online.contains(peer)
        {
            return Ok(false);
        }
        let Ok(frame) = serde_json::from_slice::<Frame>(body) else {
            return Ok(false);
        };
        if !key(&frame.request) || !key(&frame.agent) {
            return Ok(false);
        }
        let tx = self.conn.transaction().map_err(db)?;
        let changed = match &frame.op {
            Operation::Inspect {} | Operation::Update { .. } => {
                let answer = respond(&tx, owner, dir, peer, &frame)?;
                let saved = matches!(answer, Operation::Saved { .. });
                send(&tx, owner, peer, &frame.request, &frame.agent, answer)?;
                saved
            }
            _ => {
                accept(&tx, owner, dir, peer, frame)?;
                false
            }
        };
        tx.commit().map_err(db)?;
        Ok(changed)
    }
}

fn respond(
    tx: &Connection,
    owner: &str,
    dir: &GroupDirectory,
    peer: &str,
    frame: &Frame,
) -> Result<Operation, String> {
    let Some((local, _)) = dir
        .members
        .iter()
        .find(|(id, p)| key(id) && p.device_id == dir.local && p.id == frame.agent)
    else {
        return Ok(Operation::ReadOnly {});
    };
    let thread = format!("agent/{local}");
    let mut a = record::<ChatAgent>(tx, owner, &thread)?;
    if a.id != *local || !a.account_visible() || a.allow_remote_settings != Some(true) {
        return Ok(Operation::ReadOnly {});
    }
    let current = Projection::from_local(&a)?;
    let Operation::Update { grant, value } = &frame.op else {
        // Bind to the public id and the actual, verified pair of devices.
        tx.execute("DELETE FROM settings_grant WHERE expires<=?", [now()])
            .map_err(db)?;
        tx.execute(
            "INSERT OR REPLACE INTO settings_grant VALUES(?,?,?,?,?,?,?,'')",
            params![
                owner,
                dir.local,
                peer,
                frame.agent,
                frame.request,
                current.revision,
                now().saturating_add(EDIT_TTL)
            ],
        )
        .map_err(db)?;
        return Ok(Operation::Editable { value: current });
    };
    if !key(grant) || !value.valid() {
        return Ok(Operation::Conflict {});
    }
    let saved: Option<String> = tx
        .query_row(
            "SELECT saved FROM settings_grant WHERE owner=? AND local=? AND peer=? AND agent=?
         AND request=? AND revision=? AND expires>?",
            params![
                owner,
                dir.local,
                peer,
                frame.agent,
                grant,
                value.revision,
                now()
            ],
            |r| r.get(0),
        )
        .optional()
        .map_err(db)?;
    let Some(saved) = saved else {
        return Ok(Operation::Conflict {});
    };
    if !saved.is_empty() {
        // A duplicate delivery can acknowledge its original write, never apply twice.
        if saved == frame.request
            && current.revision.checked_sub(1) == Some(value.revision)
            && current.name == value.name
            && current.style == value.style
        {
            return Ok(Operation::Saved { value: current });
        }
        return Ok(Operation::Conflict {});
    }
    if current.revision != value.revision || a.revision == u32::MAX {
        return Ok(Operation::Conflict {});
    }
    // Only these two fields may be patched. Validate and compare-and-swap
    // the actual owner's profile in the same transaction as the response.
    a.member.as_mut().ok_or(INVALID)?.name = value.name.clone();
    a.style = value.style.clone();
    save_agent(
        tx,
        &ConversationCommand {
            owner: owner.into(),
            thread: thread.clone(),
            action: ConversationAction::SaveAgent as i32,
            agent: Some(a),
            ..Default::default()
        },
    )?;
    tx.execute(
        "UPDATE settings_grant SET saved=? WHERE owner=? AND local=? AND peer=? AND agent=?",
        params![frame.request, owner, dir.local, peer, frame.agent],
    )
    .map_err(db)?;
    let updated = record::<ChatAgent>(tx, owner, &thread)?;
    Ok(Operation::Saved {
        value: Projection::from_local(&updated)?,
    })
}

fn accept(
    tx: &Connection,
    owner: &str,
    dir: &GroupDirectory,
    peer: &str,
    frame: Frame,
) -> Result<(), String> {
    let thread = format!("remote/{}", frame.agent);
    if !dir
        .members
        .get(&thread)
        .is_some_and(|p| p.device_id == peer && p.id == frame.agent)
    {
        return Ok(());
    }
    let Some(mut status) = result(tx, owner, &thread)? else {
        return Ok(());
    };
    if status.request_id != frame.request || status.state() != AgentSettingsState::SettingsPending {
        return Ok(());
    }
    let writing:Option<bool>=tx.query_row(
        "SELECT writing FROM settings_exchange WHERE owner=? AND local=? AND peer=? AND thread=? AND request=?",
        params![owner,dir.local,peer,thread,frame.request], |r|r.get(0)
    ).optional().map_err(db)?;
    let Some(writing) = writing else {
        return Ok(());
    };
    use AgentSettingsState::*;
    let (state, value) = match frame.op {
        Operation::ReadOnly {} => (SettingsReadOnly, None),
        Operation::Editable { value } if !writing && value.valid() => {
            (SettingsEditable, Some(value.wire()))
        }
        Operation::Saved { value } if writing && value.valid() => {
            (SettingsSaved, Some(value.wire()))
        }
        Operation::Conflict {} if writing => (SettingsConflict, None),
        _ => return Ok(()),
    };
    status.set_state(state);
    status.value = value;
    tx.execute(
        "UPDATE settings_exchange SET result=?,expires=? WHERE owner=? AND thread=?",
        params![
            status.encode_to_vec(),
            now().saturating_add(EDIT_TTL),
            owner,
            thread
        ],
    )
    .map_err(db)?;
    tx.execute(
        "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request=?",
        params![owner, peer, SETTINGS_KIND, frame.request],
    )
    .map_err(db)?;
    Ok(())
}

#[cfg(test)]
mod tests;
