//! Account mail addresses directory devices. Only the receiving workspace
//! knows the private profile ID used for a revision-checked local rename.
use super::*;
use crate::Sqlite;
use serde::{Deserialize, Serialize};

pub const DEVICE_NAME_KIND: &str = "device-name-v1";
pub(super) const REQUEST_TTL: u32 = 30;
// A freshly issued read can appear to have more than 30 s left if the
// sender's clock leads ours. Never extend local expiry or rename authority.
const READ_CLOCK_LEAD: u32 = 5;

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Frame {
    request: String,
    expires: u32,
    op: DeviceOp,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum DeviceOp {
    Read {},
    Set {
        revision: u32,
        name: String,
    },
    Profile {
        revision: u32,
        name: String,
        conflict: bool,
    },
    Unavailable {},
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TEMP TABLE device_name_exchange(
            owner TEXT NOT NULL, local TEXT NOT NULL, peer TEXT NOT NULL, cert TEXT NOT NULL,
            request TEXT NOT NULL, expires INTEGER NOT NULL, result BLOB NOT NULL, read_only INTEGER NOT NULL,
            PRIMARY KEY(owner,peer));
         CREATE TEMP TABLE device_name_seen(
            owner TEXT NOT NULL, peer TEXT NOT NULL, request TEXT NOT NULL, expires INTEGER NOT NULL,
            PRIMARY KEY(owner,peer,request));",
    ).map_err(db)?;
    clear(conn)
}

pub(super) fn clear(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("DELETE FROM device_name_exchange; DELETE FROM device_name_seen;")
        .map_err(db)?;
    conn.execute("DELETE FROM chat_outbox WHERE kind=?", [DEVICE_NAME_KIND])
        .map_err(db)?;
    Ok(())
}

struct Route<'a> {
    owner: &'a str,
    local: &'a str,
    peer: &'a str,
    cert: &'a str,
}

impl<'a> Route<'a> {
    fn online(owner: &'a str, dir: &'a AccountDirectory, peer: &'a str) -> Option<Self> {
        let local = dir.local_device_id.as_str();
        let device = dir.devices.iter().find(|d| d.id == peer)?;
        let cert = device.host_id.as_str();
        (dir.ready
            && !dir.sync_paused
            && device.online
            && key(owner)
            && key(local)
            && key(peer)
            && peer != local
            && cert.len() == 64
            && cert.bytes().all(|b| b.is_ascii_hexdigit()))
        .then_some(Self {
            owner,
            local,
            peer,
            cert,
        })
    }

    fn send(&self, conn: &Connection, request: &str, op: DeviceOp) -> Result<(), String> {
        let payload = Frame {
            request: request.into(),
            expires: now().saturating_add(REQUEST_TTL),
            op,
        };
        let body = serde_json::to_vec(&payload).map_err(|_| DB)?;
        remote::enqueue(
            conn,
            self.owner,
            self.peer,
            request,
            DEVICE_NAME_KIND,
            &body,
        )
    }

    fn result(&self, conn: &Connection, request: &str) -> Result<DeviceNameResult, String> {
        let row = conn
            .query_row(
                "SELECT expires,result FROM device_name_exchange
             WHERE owner=? AND local=? AND peer=? AND cert=? AND request=?",
                params![self.owner, self.local, self.peer, self.cert, request],
                |r| Ok((r.get::<_, u32>(0)?, r.get::<_, Vec<u8>>(1)?)),
            )
            .optional()
            .map_err(db)?;
        if let Some((expires, bytes)) = row {
            if (1..=REQUEST_TTL).contains(&expires.saturating_sub(now())) {
                return DeviceNameResult::decode(bytes.as_slice()).map_err(|_| DB.into());
            }
        }
        Ok(DeviceNameResult {
            device_id: self.peer.into(),
            request_id: request.into(),
            state: DeviceNameState::NameExpired as i32,
            ..Default::default()
        })
    }
}

impl ConversationStore {
    /// The authenticated adapter supplies the current owner's directory.
    pub fn device_name(
        &mut self,
        cmd: &DeviceNameCommand,
        id: &str,
        digest: &[u8; 32],
        directory: &AccountDirectory,
    ) -> Result<DeviceNameResult, String> {
        use DeviceNameAction::*;
        let route = Route::online(&cmd.owner, directory, &cmd.device_id)
            .filter(|r| r.cert == cmd.host_id)
            .ok_or("请等待两台设备恢复连接后再试。")?;
        if !key(id) {
            return Err(INVALID.into());
        }
        let op = match DeviceNameAction::try_from(cmd.action).map_err(|_| INVALID)? {
            CheckDeviceName if key(&cmd.request_id) && cmd.revision == 0 && cmd.name.is_empty() => {
                return route.result(&self.conn, &cmd.request_id)
            }
            RequestDeviceName
                if cmd.request_id.is_empty() && cmd.revision == 0 && cmd.name.is_empty() =>
            {
                DeviceOp::Read {}
            }
            SetDeviceName
                if cmd.request_id.is_empty() && cmd.revision > 0 && valid_name(&cmd.name) =>
            {
                DeviceOp::Set {
                    revision: cmd.revision,
                    name: cmd.name.clone(),
                }
            }
            _ => return Err(INVALID.into()),
        };
        let tx = self.conn.transaction().map_err(db)?;
        let inserted = tx
            .execute(
                "INSERT OR IGNORE INTO chat_receipts VALUES(?,?,?)",
                params![cmd.owner, id, digest],
            )
            .map_err(db)?;
        if inserted == 0 {
            let same: bool = tx
                .query_row(
                    "SELECT digest=? FROM chat_receipts WHERE owner=? AND id=?",
                    params![digest, cmd.owner, id],
                    |r| r.get(0),
                )
                .map_err(db)?;
            return if same {
                route.result(&tx, id)
            } else {
                Err(INVALID.into())
            };
        }
        let result = DeviceNameResult {
            device_id: cmd.device_id.clone(),
            request_id: id.into(),
            state: DeviceNameState::NamePending as i32,
            ..Default::default()
        };
        tx.execute(
            "INSERT OR REPLACE INTO device_name_exchange VALUES(?,?,?,?,?,?,?,?)",
            params![
                route.owner,
                route.local,
                route.peer,
                route.cert,
                id,
                now().saturating_add(REQUEST_TTL),
                result.encode_to_vec(),
                matches!(op, DeviceOp::Read {})
            ],
        )
        .map_err(db)?;
        route.send(&tx, id, op)?;
        tx.commit().map_err(db)?;
        Ok(result)
    }

    /// The caller has verified the signed route and current account. Never
    /// accept a peer-supplied local profile ID or echo private device fields.
    pub fn receive_device_name(
        &mut self,
        owner: &str,
        directory: &AccountDirectory,
        peer: &str,
        body: &[u8],
        workspace: &Sqlite,
        allow_rename: bool,
    ) -> Result<Option<DeviceProfile>, String> {
        use DeviceNameState::*;
        use DeviceOp::*;
        let Some(route) = Route::online(owner, directory, peer) else {
            return Ok(None);
        };
        if body.len() > 640 {
            return Ok(None);
        }
        let Ok(frame) = serde_json::from_slice::<Frame>(body) else {
            return Ok(None);
        };
        let remaining = frame.expires.saturating_sub(now());
        if !key(&frame.request) || !(1..=REQUEST_TTL + READ_CLOCK_LEAD).contains(&remaining) {
            return Ok(None);
        }
        if remaining > REQUEST_TTL {
            // Profile and Unavailable are also valid replies to a rename.
            // Only our pending exchange can establish the original operation.
            let read_only = match frame.op {
                Read {} => true,
                Set { .. } => false,
                Profile { conflict: true, .. } => false,
                Profile { .. } | Unavailable {} => self.conn.query_row(
                    "SELECT EXISTS(SELECT 1 FROM device_name_exchange
                     WHERE owner=? AND local=? AND peer=? AND cert=? AND request=? AND read_only=1)",
                    params![owner, route.local, peer, route.cert, frame.request],
                    |row| row.get::<_, bool>(0),
                ).map_err(db)?,
            };
            if !read_only {
                return Ok(None);
            }
        }
        let tx = self.conn.transaction().map_err(db)?;
        let mut updated = None;
        match frame.op {
            Read {} | Set { .. } => {
                tx.execute("DELETE FROM device_name_seen WHERE expires<=?", [now()])
                    .map_err(db)?;
                if tx
                    .execute(
                        "INSERT OR IGNORE INTO device_name_seen VALUES(?,?,?,?)",
                        params![owner, peer, frame.request, frame.expires],
                    )
                    .map_err(db)?
                    == 0
                {
                    return Ok(None);
                }
                let mut reply = Unavailable {};
                if allow_rename {
                    let mut profile = workspace.device_profile()?;
                    let mut conflict = false;
                    if let Set { revision, name } = frame.op {
                        if revision == 0 || !valid_name(&name) {
                            return Ok(None);
                        }
                        if profile.revision == revision {
                            crate::device::rename(&workspace.conn, &profile.id, revision, &name)?;
                            profile = workspace.device_profile()?;
                            updated = Some(profile.clone());
                        } else {
                            conflict = true;
                        }
                    }
                    reply = Profile {
                        revision: profile.revision,
                        name: profile.name,
                        conflict,
                    };
                }
                route.send(&tx, &frame.request, reply)?;
            }
            op => {
                let mut result = route.result(&tx, &frame.request)?;
                if result.state() != NamePending {
                    return Ok(None);
                }
                match op {
                    Unavailable {} => result.set_state(NameUnavailable),
                    Profile {
                        revision,
                        name,
                        conflict,
                    } if revision > 0 && valid_name(&name) => {
                        result.set_state(if conflict { NameConflict } else { NameReady });
                        result.name = name;
                        result.revision = revision;
                    }
                    _ => return Ok(None),
                }
                tx.execute("UPDATE device_name_exchange SET result=? WHERE owner=? AND peer=? AND request=?",
                    params![result.encode_to_vec(),owner,peer,frame.request]).map_err(db)?;
            }
        }
        tx.commit().map_err(db)?;
        Ok(updated)
    }
}

#[cfg(test)]
mod tests;
