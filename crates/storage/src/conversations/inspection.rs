//! Read-only status requests share the account mailbox, never the chat
//! selection, inference queue or files. Grants and received samples are
//! confined to this connection and a verified pair of device identities.
use super::*;
use serde::{Deserialize, Serialize};

pub const INSPECTION_KIND: &str = "host-status-v1";
pub(super) const REQUEST_TTL: u32 = 40;
const SHARE_TTL: u32 = 300;
const REPORT_TTL: u32 = 30;
const OFFLINE: &str = "请等待两台设备恢复连接后再试。";
const RESPONSE: &str = "status-reply";

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Frame {
    request: String,
    op: Status,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Status {
    Inspect {},
    Denied {},
    Report {
        model: String,
        api_default: bool,
        api_configured: bool,
        local_supported: bool,
        local_ready: bool,
        work: i32,
    },
}

fn valid_model(name: &str) -> bool {
    name.len() <= 80
        && name.trim() == name
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.' | ' ' | '·'))
}

fn report(value: HostReport) -> Status {
    Status::Report {
        model: if valid_model(&value.default_model) {
            value.default_model
        } else {
            String::new()
        },
        api_default: value.api_default,
        api_configured: value.api_configured,
        local_supported: value.local_supported,
        local_ready: value.local_ready,
        work: value.work,
    }
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TEMP TABLE host_share(
           owner TEXT NOT NULL, local TEXT NOT NULL, peer TEXT NOT NULL, cert TEXT NOT NULL,
           expires INTEGER NOT NULL, PRIMARY KEY(owner,peer));
         CREATE TEMP TABLE host_sample(
           owner TEXT NOT NULL, local TEXT NOT NULL, peer TEXT NOT NULL, cert TEXT NOT NULL,
           request TEXT NOT NULL, expires INTEGER NOT NULL, result BLOB NOT NULL,
           PRIMARY KEY(owner,peer));",
    )
    .map_err(db)?;
    clear(conn)
}

pub(super) fn clear(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("DELETE FROM host_share; DELETE FROM host_sample;")
        .map_err(db)?;
    conn.execute("DELETE FROM chat_outbox WHERE kind=?", [INSPECTION_KIND])
        .map_err(db)?;
    Ok(())
}

struct Route<'a> {
    owner: &'a str,
    local: &'a str,
    peer: &'a str,
    cert: &'a str,
}

impl Route<'_> {
    fn valid(&self) -> bool {
        key(self.owner)
            && key(self.local)
            && key(self.peer)
            && self.local != self.peer
            && self.cert.len() == 64
            && self.cert.bytes().all(|b| b.is_ascii_hexdigit())
    }

    fn online(&self, directory: &AccountDirectory) -> bool {
        self.valid()
            && directory.ready
            && !directory.sync_paused
            && directory
                .devices
                .iter()
                .any(|p| p.id == self.peer && p.host_id == self.cert && p.online)
    }

    fn grant(&self, db: &Connection) -> Result<u32, String> {
        let seconds = db
            .query_row(
                "SELECT expires FROM host_share WHERE owner=? AND local=? AND peer=? AND cert=?",
                params![self.owner, self.local, self.peer, self.cert],
                |r| r.get::<_, u32>(0),
            )
            .optional()
            .map_err(super::db)?
            .unwrap_or_default()
            .saturating_sub(now());
        Ok(if seconds <= SHARE_TTL { seconds } else { 0 })
    }

    fn sample(&self, conn: &Connection) -> Result<InspectionResult, String> {
        let row = conn.query_row(
            "SELECT expires,result FROM host_sample WHERE owner=? AND local=? AND peer=? AND cert=?",
            params![self.owner,self.local,self.peer,self.cert],
            |r|Ok((r.get::<_,u32>(0)?,r.get::<_,Vec<u8>>(1)?))
        ).optional().map_err(db)?;
        let mut result = InspectionResult {
            device_id: self.peer.into(),
            ..Default::default()
        };
        if let Some((expires, bytes)) = row {
            result = InspectionResult::decode(bytes.as_slice()).map_err(|_| DB)?;
            let seconds = expires.saturating_sub(now());
            let ttl = if result.state() == InspectionState::InspectionPending {
                REQUEST_TTL
            } else {
                REPORT_TTL
            };
            if seconds == 0 || seconds > ttl {
                result.set_state(InspectionState::InspectionExpired);
                result.report = None;
            } else {
                result.fresh_seconds = seconds;
            }
        }
        result.share_seconds = self.grant(conn)?;
        Ok(result)
    }

    fn record(&self, conn: &Connection, result: InspectionResult, ttl: u32) -> Result<(), String> {
        conn.execute(
            "INSERT OR REPLACE INTO host_sample VALUES(?,?,?,?,?,?,?)",
            params![
                self.owner,
                self.local,
                self.peer,
                self.cert,
                result.request_id,
                now().saturating_add(ttl),
                result.encode_to_vec()
            ],
        )
        .map_err(db)?;
        Ok(())
    }

    fn send(&self, conn: &Connection, request: &str, op: Status) -> Result<(), String> {
        let frame = Frame {
            request: request.to_owned(),
            op,
        };
        let data = serde_json::to_vec(&frame).map_err(|_| DB)?;
        let label = if matches!(frame.op, Status::Inspect { .. }) {
            "status-read"
        } else {
            RESPONSE
        };
        remote::enqueue(conn, self.owner, self.peer, label, INSPECTION_KIND, &data)
    }
}

impl ConversationStore {
    /// Both adapters verify the signed-in owner first. A mobile controller
    /// can ask for a report, but can never authorize a grant on a Host.
    pub fn inspect_host(
        &mut self,
        cmd: &InspectionCommand,
        id: &str,
        digest: &[u8; 32],
        directory: &AccountDirectory,
        executing: bool,
    ) -> Result<InspectionResult, String> {
        use InspectionAction::*;
        let action = InspectionAction::try_from(cmd.action).map_err(|_| INVALID)?;
        let route = Route {
            owner: &cmd.owner,
            local: &directory.local_device_id,
            peer: &cmd.device_id,
            cert: &cmd.host_id,
        };
        if !key(id) || !key(&cmd.owner) || !key(&cmd.device_id) {
            return Err(INVALID.into());
        }
        if action == StopSharingHostStatus {
            if !executing {
                return Err(INVALID.into());
            }
        } else if !route.valid()
            || !directory
                .devices
                .iter()
                .any(|d| d.id == route.peer && d.host_id == route.cert)
        {
            return Err("设备身份已变化，请刷新目录。".into());
        }
        if action == CheckHostStatus {
            let mut state = route.sample(&self.conn)?;
            if !route.online(directory) && state.report.is_some() {
                state.set_state(InspectionState::InspectionExpired);
                state.report = None;
                state.fresh_seconds = 0;
            }
            return Ok(state);
        }
        let tx = self.conn.transaction().map_err(db)?;
        if let Some(old) = tx
            .query_row(
                "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                params![cmd.owner, id],
                |r| r.get::<_, Vec<u8>>(0),
            )
            .optional()
            .map_err(db)?
        {
            return if old == digest {
                route.sample(&tx)
            } else {
                Err(INVALID.into())
            };
        }
        match action {
            StopSharingHostStatus => {
                // Revocation also works while the directory is paused.
                tx.execute(
                    "DELETE FROM host_share WHERE owner=? AND peer=?",
                    params![cmd.owner, cmd.device_id],
                )
                .map_err(db)?;
                tx.execute(
                    "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request=?",
                    params![cmd.owner, cmd.device_id, INSPECTION_KIND, RESPONSE],
                )
                .map_err(db)?;
            }
            _ if !route.online(directory) => return Err(OFFLINE.into()),
            ShareHostStatus if executing => {
                tx.execute("DELETE FROM host_share WHERE expires<=?", [now()])
                    .map_err(db)?;
                tx.execute(
                    "INSERT OR REPLACE INTO host_share VALUES(?,?,?,?,?)",
                    params![
                        cmd.owner,
                        route.local,
                        route.peer,
                        route.cert,
                        now().saturating_add(SHARE_TTL)
                    ],
                )
                .map_err(db)?;
            }
            RequestHostStatus => {
                if route.sample(&tx)?.state() == InspectionState::InspectionPending {
                    return Err("上一次查询仍在等待回应。".into());
                }
                route.record(
                    &tx,
                    InspectionResult {
                        device_id: route.peer.into(),
                        request_id: id.into(),
                        state: InspectionState::InspectionPending as i32,
                        ..Default::default()
                    },
                    REQUEST_TTL,
                )?;
                route.send(&tx, id, Status::Inspect {})?;
            }
            _ => return Err(INVALID.into()),
        }
        tx.execute(
            "INSERT INTO chat_receipts VALUES(?,?,?)",
            params![cmd.owner, id, digest],
        )
        .map_err(db)?;
        let result = route.sample(&tx)?;
        tx.commit().map_err(db)?;
        Ok(result)
    }

    /// Only call after verifying this message's signature against this
    /// directory. Evaluate the private Host projection only on a valid grant.
    pub fn receive_inspection(
        &mut self,
        owner: &str,
        directory: &AccountDirectory,
        from: &str,
        body: &[u8],
        snapshot: impl FnOnce() -> Option<HostReport>,
    ) -> Result<(), String> {
        use InspectionState::*;
        if body.len() > 640 {
            return Ok(());
        }
        let Some(source) = directory.devices.iter().find(|peer| peer.id == from) else {
            return Ok(());
        };
        let route = Route {
            owner,
            local: &directory.local_device_id,
            peer: from,
            cert: &source.host_id,
        };
        if !route.online(directory) {
            return Ok(());
        }
        let Ok(frame) = serde_json::from_slice::<Frame>(body) else {
            return Ok(());
        };
        if !key(&frame.request) {
            return Ok(());
        }
        let tx = self.conn.transaction().map_err(db)?;
        if matches!(frame.op, Status::Inspect { .. }) {
            let value = if route.grant(&tx)? > 0 {
                snapshot()
            } else {
                None
            };
            route.send(
                &tx,
                &frame.request,
                value.map(report).unwrap_or(Status::Denied {}),
            )?;
        } else {
            let current = route.sample(&tx)?;
            if current.state() != InspectionPending || current.request_id != frame.request {
                return Ok(());
            }
            let response = match frame.op {
                Status::Denied {} => None,
                Status::Report {
                    model,
                    api_default,
                    api_configured,
                    local_supported,
                    local_ready,
                    work,
                } if valid_model(&model)
                    && HostWork::try_from(work).is_ok()
                    && (!local_ready || local_supported) =>
                {
                    Some(HostReport {
                        default_model: model,
                        api_default,
                        api_configured,
                        local_supported,
                        local_ready,
                        work,
                    })
                }
                _ => return Ok(()),
            };
            route.record(
                &tx,
                InspectionResult {
                    device_id: from.into(),
                    request_id: frame.request,
                    state: if response.is_some() {
                        InspectionReady
                    } else {
                        InspectionDenied
                    } as i32,
                    report: response,
                    ..Default::default()
                },
                REPORT_TTL,
            )?;
        }
        tx.commit().map_err(db)
    }
}

#[cfg(test)]
mod tests;
