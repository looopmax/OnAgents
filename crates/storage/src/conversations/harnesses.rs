//! A device owns its adapter registry. Only profiles and adapter ids leave the
//! device, through a separate short-lived, fingerprint-bound management grant.
use super::*;
mod exchange;
pub mod models;
mod registry;
use exchange::*;
use HarnessAction::*;
use HarnessState::*;

pub const HARNESS_KIND: &str = "device-harness-v1";
pub(super) const REQUEST_TTL: u32 = 30;
const INTERNAL: &str = "onagents";
const OFFLINE: &str = "设备未连接或身份已变化，请刷新设备列表。";

/// A local projection made by the Host. An iOS controller never supplies one.
pub struct HarnessContext {
    pub builtin: AcpService,
    pub installed: Vec<String>,
    pub connected: Vec<String>,
    pub checked: Option<(String, AcpService)>,
    pub active: Option<String>,
}

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    registry::initialize(conn)?;
    exchange::initialize(conn)
}

pub(super) fn clear(conn: &Connection) -> Result<(), String> {
    exchange::clear(conn)
}

fn external(id: &str) -> bool {
    matches!(
        id,
        "claude" | "opencode" | "pi" | "commandcode" | "kimi" | "deepseek" | "minimax"
    )
}

fn adapter(id: &str) -> &str {
    if id.is_empty() {
        INTERNAL
    } else {
        id
    }
}

/// Rebuild the allowed shape for every operation, including received peer bodies.
fn valid_change(op: &HarnessCommand, remote: bool) -> bool {
    if !op.request_id.is_empty() || (!remote && !op.grant.is_empty()) {
        return false;
    }
    if op.action() == HarnessList {
        return op.grant.is_empty()
            && op.revision == 0
            && op.name.is_empty()
            && op.agent_id.is_empty()
            && op.harness_id.is_empty();
    }
    if op.revision == 0 || (remote && !key(&op.grant)) {
        return false;
    }
    let target = op.harness_id == INTERNAL || external(&op.harness_id);
    match op.action() {
        HarnessAssign => target && key(&op.agent_id) && op.name.is_empty(),
        HarnessRenameAgent => op.harness_id.is_empty() && key(&op.agent_id) && valid_name(&op.name),
        HarnessCreateAgent => target && op.agent_id.is_empty() && valid_name(&op.name),
        HarnessPause | HarnessEnable | HarnessRemove | HarnessProbe | HarnessMount => {
            external(&op.harness_id)
                && op.agent_id.is_empty()
                && op.name.is_empty()
                && !(remote && matches!(op.action(), HarnessMount | HarnessProbe))
        }
        _ => false,
    }
}

impl ConversationStore {
    /// Cheap projection for the chat screen. Do not probe all seven binaries on every refresh.
    pub fn mounted_harnesses(&self, owner: &str) -> Result<Vec<(String, bool)>, String> {
        let mut stmt = self
            .conn
            .prepare("SELECT id,enabled FROM harness_mounts WHERE owner=? ORDER BY id")
            .map_err(db)?;
        let rows = stmt
            .query_map([owner], |r| Ok((r.get(0)?, r.get(1)?)))
            .map_err(db)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(db)
    }

    pub fn harness_available(&self, owner: &str, id: &str) -> bool {
        id.is_empty()
            || (external(id)
                && self
                    .conn
                    .query_row(
                        "SELECT enabled FROM harness_mounts WHERE owner=? AND id=?",
                        params![owner, id],
                        |r| r.get(0),
                    )
                    .unwrap_or(false))
    }

    pub fn manage_harnesses(
        &mut self,
        op: &HarnessCommand,
        request: &str,
        digest: &[u8; 32],
        dir: &AccountDirectory,
        context: Option<&HarnessContext>,
    ) -> Result<HarnessDirectory, String> {
        if !key(&op.owner) || !key(request) || op.action() == HarnessUnspecified {
            return Err(INVALID.into());
        }
        let local = op.device_id.is_empty();
        let grant = matches!(op.action(), HarnessGrant | HarnessRevoke | HarnessAccess);
        if local && (!op.host_id.is_empty() || context.is_none() || !valid_change(op, false)) {
            return Err(INVALID.into());
        }
        if !local && !grant && op.action() != HarnessPoll && !valid_change(op, true) {
            return Err(INVALID.into());
        }
        if (grant || op.action() == HarnessPoll)
            && (local
                || (grant && context.is_none())
                || op.revision != 0
                || !op.name.is_empty()
                || !op.agent_id.is_empty()
                || !op.harness_id.is_empty()
                || !op.grant.is_empty()
                || (grant && !op.request_id.is_empty())
                || (!grant && !key(&op.request_id)))
        {
            return Err(INVALID.into());
        }
        let tx = self.conn.transaction().map_err(db)?;
        let route = if !local {
            Some(Route::new(
                &op.owner,
                dir,
                &op.device_id,
                &op.host_id,
                matches!(op.action(), HarnessAccess | HarnessRevoke),
            )?)
        } else {
            None
        };
        let mutate = !(op.action() == HarnessList && local
            || matches!(op.action(), HarnessPoll | HarnessAccess));
        if mutate {
            let previous: Option<Vec<u8>> = tx
                .query_row(
                    "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                    params![op.owner, request],
                    |r| r.get(0),
                )
                .optional()
                .map_err(db)?;
            if let Some(prior) = previous {
                if prior != digest {
                    return Err(INVALID.into());
                }
                return match route {
                    Some(r) if grant => r.access(&tx),
                    Some(r) => r.poll(&tx, request),
                    None => registry::list(&tx, &op.owner, context.ok_or(INVALID)?, None),
                };
            }
        }
        let result = match route {
            None => registry::execute(&tx, op, context.ok_or(INVALID)?, None)?,
            Some(r) if grant => r.control(&tx, op.action(), request)?,
            Some(r) if op.action() == HarnessPoll => r.poll(&tx, &op.request_id)?,
            Some(r) => r.request(&tx, op, request)?,
        };
        if mutate {
            tx.execute(
                "INSERT INTO chat_receipts(owner,id,digest) VALUES(?,?,?)",
                params![op.owner, request, digest],
            )
            .map_err(db)?;
        }
        tx.commit().map_err(db)?;
        Ok(result)
    }

    /// Called only after the signed, encrypted carrier has authenticated the peer.
    /// Controllers may receive results but cannot grant management or run adapters.
    pub fn receive_harnesses(
        &mut self,
        owner: &str,
        dir: &AccountDirectory,
        peer: &str,
        body: &[u8],
        ctx: Option<&HarnessContext>,
    ) -> Result<Option<String>, String> {
        let Some(cert) = dir
            .devices
            .iter()
            .find(|d| d.id == peer)
            .map(|d| d.host_id.as_str())
        else {
            return Ok(None);
        };
        let Ok(route) = Route::new(owner, dir, peer, cert, false) else {
            return Ok(None);
        };
        let tx = self.conn.transaction().map_err(db)?;
        let stopped = route.receive(&tx, body, ctx)?;
        tx.commit().map_err(db)?;
        Ok(stopped)
    }
}

#[cfg(test)]
mod tests;
