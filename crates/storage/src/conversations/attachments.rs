//! Ephemeral, pull-only attachments. The durable chat outbox must never hold
//! plaintext previews or replay old file grants after a restart. The signed
//! account channel authenticates every packet before it reaches this module.
mod exchange;
use super::*;
use exchange::{Frame, Pending, Transit};
use std::collections::BTreeMap;
use AttachmentAction::*;
use AttachmentState::*;

pub const ATTACHMENT_KIND: &str = "device-attachment-v1";
const WINDOW: u32 = 18;
const LEASE: u32 = 12;
const MAX_BYTES: usize = 64 * 1024;
const LIMIT: usize = 8;
const DENIED: &str = "附件不可用，请确认授权和设备身份。";
const STALE: &str = "附件授权已变化，请刷新后重新选择。";

/// Constructed only from an approved tool result on the owning Host.
pub struct AttachmentPreview {
    pub scope: String,
    pub name: String,
    pub media_type: String,
    pub bytes: Vec<u8>,
}

#[derive(PartialEq, Eq, PartialOrd, Ord, Clone)]
struct Route {
    owner: String,
    local: String,
    peer: String,
    pin: String,
}

impl Route {
    fn new(owner: &str, dir: &AccountDirectory, peer: &str, cert: &str) -> Result<Self, String> {
        if !key(owner) || !key(peer) || peer == dir.local_device_id || !hex(cert, 64) {
            return Err(DENIED.into());
        }
        Ok(Self {
            owner: owner.into(),
            local: dir.local_device_id.clone(),
            peer: peer.into(),
            pin: cert.into(),
        })
    }

    fn online(&self, owner: &str, dir: &AccountDirectory) -> bool {
        self.owner == owner
            && !self.local.is_empty()
            && self.local == dir.local_device_id
            && dir.ready
            && !dir.sync_paused
            && dir
                .devices
                .iter()
                .any(|d| d.id == self.peer && d.host_id == self.pin && d.online)
    }

    fn same_peer(&self, other: &Self) -> bool {
        self.owner == other.owner && self.peer == other.peer && self.pin == other.pin
    }
}

struct Offer {
    route: Route,
    card: AttachmentCard,
    source: ToolAccessCommand,
    preview: AttachmentPreview,
}

#[derive(Default)]
pub(super) struct Exchange {
    offers: BTreeMap<String, Offer>,
    outgoing: BTreeMap<String, Transit>,
    pending: BTreeMap<Route, Pending>,
    index: BTreeMap<Route, Vec<AttachmentCard>>,
}

fn hex(s: &str, len: usize) -> bool {
    s.len() == len
        && s.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn result(phase: AttachmentState) -> AttachmentReply {
    AttachmentReply {
        state: phase.into(),
        ..Default::default()
    }
}

fn valid_card(card: &AttachmentCard, at: u32) -> bool {
    hex(&card.id,32) && card.revision>0 && card.expires>at && card.expires<=at+300
        && !card.name.is_empty() && card.name.len()<=255 && !card.name.contains(['/','\\'])
        && !card.name.chars().any(|c|c.is_control() || matches!(c,'\u{200b}'..='\u{200f}'|'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}'|'\u{feff}'))
        && matches!(card.kind(),AccessKind::AccessRead|AccessKind::AccessCount|AccessKind::AccessSort|AccessKind::AccessWeb)
        && card.bytes<=MAX_BYTES as u32 && matches!(card.media_type.as_str(),"text/plain"|"image/png"|"image/jpeg")
}

fn matches_body(card: &AttachmentCard, data: &[u8]) -> bool {
    data.len() == card.bytes as usize
        && match card.media_type.as_str() {
            "text/plain" => std::str::from_utf8(data).is_ok() && !data.contains(&0),
            "image/png" => {
                data.starts_with(b"\x89PNG\r\n\x1a\n")
                    && data.len() >= 24
                    && [16, 20].into_iter().all(|p| {
                        (1..=2048).contains(&u32::from_be_bytes(data[p..p + 4].try_into().unwrap()))
                    })
            }
            "image/jpeg" => data.starts_with(b"\xff\xd8\xff") && data.ends_with(b"\xff\xd9"),
            _ => false,
        }
}

fn shape(op: &AttachmentCommand) -> bool {
    let mut clean = AttachmentCommand {
        owner: op.owner.clone(),
        device_id: op.device_id.clone(),
        host_id: op.host_id.clone(),
        action: op.action,
        ..Default::default()
    };
    match op.action() {
        AttachmentOffer => {
            let Some(source) = &op.source else {
                return false;
            };
            if !hex(&source.receipt, 32)
                || source.revision == 0
                || !((source.task_id == 0 && key(&source.agent_id) && source.owner == op.owner)
                    || (source.task_id > 0
                        && source.owner.is_empty()
                        && source.agent_id.is_empty()))
            {
                return false;
            }
            clean.source = Some(ToolAccessCommand {
                owner: source.owner.clone(),
                agent_id: source.agent_id.clone(),
                task_id: source.task_id,
                revision: source.revision,
                receipt: source.receipt.clone(),
                ..Default::default()
            });
        }
        AttachmentList | AttachmentOutbox => {}
        AttachmentPoll | AttachmentCancel if hex(&op.request_id, 32) => {
            clean.request_id = op.request_id.clone()
        }
        AttachmentOpen | AttachmentWithdraw if hex(&op.id, 32) && op.revision > 0 => {
            clean.id = op.id.clone();
            clean.revision = op.revision;
        }
        _ => return false,
    }
    clean == *op
}

impl Exchange {
    fn remove(&mut self, id: &str) {
        self.offers.remove(id);
        // An unsent index must not advertise the withdrawn version. A data
        // packet must be purged before any reconnect can wake this queue.
        self.outgoing.retain(|_, p| !p.references(id));
    }

    fn expire(&mut self, at: u32) {
        self.offers.retain(|_, o| o.card.expires > at);
        self.outgoing.retain(|_, p| p.valid(at, &self.offers));
        self.pending.retain(|_, p| p.expires > at);
        self.index.retain(|_, cards| {
            cards.retain(|c| c.expires > at);
            !cards.is_empty()
        });
    }

    fn listing(&self, r: &Route) -> AttachmentReply {
        let mut cards = self
            .offers
            .values()
            .filter(|o| o.route == *r)
            .map(|o| o.card.clone())
            .collect::<Vec<_>>();
        cards.sort_by_key(|c| std::cmp::Reverse(c.expires));
        let remaining = cards
            .iter()
            .map(|c| c.expires.saturating_sub(now()))
            .min()
            .unwrap_or(LEASE);
        AttachmentReply {
            cards,
            lease_seconds: LEASE.min(remaining),
            ..result(AttachmentReady)
        }
    }
}

impl ConversationStore {
    /// The desktop re-resolves these local bindings before transmitting and on
    /// receipt of a new request, including task revision and account changes.
    pub fn attachment_sources(&self) -> Vec<(String, ToolAccessCommand)> {
        self.attachments
            .borrow()
            .offers
            .values()
            .map(|o| (o.card.id.clone(), o.source.clone()))
            .collect()
    }

    pub fn retire_attachment(&self, id: &str) {
        self.attachments.borrow_mut().remove(id);
    }

    pub fn attachment_command(
        &self,
        op: &AttachmentCommand,
        id: &str,
        dir: &AccountDirectory,
        preview: Option<AttachmentPreview>,
        source_host: bool,
    ) -> Result<AttachmentReply, String> {
        if !hex(id, 32) || !shape(op) || (preview.is_some() != (op.action() == AttachmentOffer)) {
            return Err(DENIED.into());
        }
        let route = Route::new(&op.owner, dir, &op.device_id, &op.host_id)?;
        let online = route.online(&op.owner, dir);
        let mut state = self.attachments.borrow_mut();
        let at = now();
        state.expire(at);
        match op.action() {
            AttachmentOffer if source_host => {
                if !online {
                    return Ok(result(AttachmentOffline));
                }
                let preview = preview.ok_or(DENIED)?;
                let source = op.source.as_ref().ok_or(DENIED)?;
                let receipt = self.tool_receipt(&preview.scope, &source.receipt)?;
                if receipt.phase() != AccessPhase::AccessReady
                    || receipt.expires <= at + 1
                    || receipt.revision != source.revision
                    || state.offers.len() >= LIMIT
                    || state
                        .offers
                        .values()
                        .any(|o| o.source.receipt == source.receipt && o.route.same_peer(&route))
                {
                    return Err(STALE.into());
                }
                let card = AttachmentCard {
                    id: id.to_owned(),
                    revision: receipt.revision,
                    expires: receipt.expires,
                    name: preview.name.clone(),
                    media_type: preview.media_type.clone(),
                    bytes: preview.bytes.len() as u32,
                    kind: receipt.kind,
                };
                if !valid_card(&card, at) || !matches_body(&card, &preview.bytes) {
                    return Err(DENIED.into());
                }
                // Idempotency survives withdrawal and process restart. Only
                // receipt references and the recipient pin enter the journal.
                if self
                    .conn
                    .execute(
                        "INSERT OR IGNORE INTO tool_shares(id,receipt,peer,pin,created,expires)
                      VALUES(?,?,?,?,?,?)",
                        params![id, source.receipt, route.peer, route.pin, at, card.expires],
                    )
                    .map_err(db)?
                    != 1
                {
                    return Err(STALE.into());
                }
                state.offers.insert(
                    id.into(),
                    Offer {
                        route: route.clone(),
                        source: source.clone(),
                        card,
                        preview,
                    },
                );
                Ok(state.listing(&route))
            }
            AttachmentOutbox if source_host => Ok(state.listing(&route)),
            AttachmentWithdraw if source_host => {
                if !state
                    .offers
                    .get(&op.id)
                    .is_some_and(|o| o.route.same_peer(&route) && o.card.revision == op.revision)
                {
                    return Err(STALE.into());
                }
                state.remove(&op.id);
                self.conn
                    .execute(
                        "UPDATE tool_shares SET withdrawn=? WHERE id=?",
                        params![at, op.id],
                    )
                    .map_err(db)?;
                Ok(state.listing(&route))
            }
            AttachmentCancel => {
                state.cancel(&route, &op.request_id);
                Ok(result(AttachmentReady))
            }
            AttachmentList | AttachmentOpen | AttachmentPoll => {
                if !online {
                    state.drop_peer(&route);
                    return Ok(result(AttachmentOffline));
                }
                if op.action() == AttachmentPoll {
                    Ok(state.poll(&route, &op.request_id, at))
                } else {
                    state.start(&self.conn, route, op, id, at)
                }
            }
            _ => Err(DENIED.into()),
        }
    }

    pub fn receive_attachment(
        &self,
        owner: &str,
        dir: &AccountDirectory,
        peer: &str,
        body: &[u8],
        source_host: bool,
    ) -> Result<(), String> {
        if body.len() > MAX_BYTES + 8192 {
            return Ok(());
        }
        let Some(d) = dir.devices.iter().find(|d| d.id == peer) else {
            return Ok(());
        };
        let Ok(route) = Route::new(owner, dir, peer, &d.host_id) else {
            return Ok(());
        };
        if !route.online(owner, dir) {
            return Ok(());
        }
        let Ok(frame) = Frame::decode(body) else {
            return Ok(());
        };
        let mut state = self.attachments.borrow_mut();
        let at = now();
        state.expire(at);
        state.receive(&self.conn, route, frame, source_host, at)
    }

    pub fn attachment_deliveries(
        &self,
        owner: &str,
        dir: &AccountDirectory,
    ) -> Vec<remote::DispatchItem> {
        self.attachments.borrow_mut().deliveries(owner, dir, now())
    }
}

#[cfg(test)]
mod tests;
