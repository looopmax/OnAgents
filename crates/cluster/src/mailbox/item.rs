use super::*;
use onagents_core::device::valid_name;

impl Header {
    /// Constructed exclusively from fixed-order, scalar Protobuf fields.
    pub fn id(&self) -> String {
        fingerprint(&self.encode_to_vec())
    }
    pub fn expires_at(&self) -> u32 {
        self.created_at.saturating_add(TTL)
    }
    pub(super) fn valid(&self) -> bool {
        super::super::valid_space(&self.space_id)
            && self.origin.as_ref().is_some_and(Party::valid)
            && self.target.as_ref().is_some_and(Party::valid)
            && self.origin.as_ref().unwrap().host_id != self.target.as_ref().unwrap().host_id
            && hex(&self.nonce, 32)
            && hex(&self.body_hash, 64)
            && self.created_at != 0
            && self.created_at.checked_add(TTL).is_some()
    }
}

#[derive(Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Item {
    pub header: Header,
    pub outgoing: bool,
    pub phase: Phase,
    // Receiver-local only. Older databases lack the order of past approvals.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub approval_order: Option<u64>,
    pub revision: u32,
    pub text: String,
    pub result: String,
    pub peer_name: String,
    pub peer_agent: String,
    pub local_agent: String,
}

pub(super) fn text_ok(text: &str, limit: usize) -> bool {
    !text.trim().is_empty()
        && text.len() <= limit
        && !text.chars().any(|c| {
            (c.is_control() && !matches!(c, '\n' | '\t' | '\r'))
                || matches!(c, '\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
        })
}
pub(super) fn valid_body(header: &Header, text: &str) -> bool {
    text_ok(text, MAX_TEXT)
        && text.chars().count() <= 1500
        && fingerprint(text.as_bytes()) == header.body_hash
}

impl Item {
    pub fn valid(&self, scope: &Scope) -> bool {
        self.header.valid()
            && self.header.space_id == scope.space
            && self.local().host_id == scope.host
            && self.local().admission == scope.admission
            && self.revision > 0
            && self.revision < 32
            && self.approval_order.is_none_or(|n| {
                !self.outgoing && self.phase == Phase::Authorized && n > 0 && n < u64::MAX
            })
            && valid_name(&self.peer_name)
            && valid_name(&self.peer_agent)
            && valid_name(&self.local_agent)
            && (valid_body(&self.header, &self.text)
                || (self.text.is_empty() && !self.outgoing && self.phase == Phase::Withdrawn))
            && match self.phase {
                Phase::Shared => self.header.work && text_ok(&self.result, MAX_RESULT),
                Phase::PrivateDraft if !self.outgoing => {
                    self.header.work && text_ok(&self.result, MAX_RESULT)
                }
                _ => self.result.is_empty(),
            }
            && match self.phase {
                Phase::Delivered => !self.header.work,
                Phase::Queued | Phase::Withdrawing => self.outgoing,
                Phase::Expired | Phase::Withdrawn | Phase::Invalidated | Phase::RunFailed => true,
                _ => self.header.work,
            }
    }
    pub fn local(&self) -> &Party {
        if self.outgoing {
            &self.header.origin
        } else {
            &self.header.target
        }
        .as_ref()
        .unwrap()
    }
    pub fn peer(&self) -> &Party {
        if self.outgoing {
            &self.header.target
        } else {
            &self.header.origin
        }
        .as_ref()
        .unwrap()
    }
    pub fn terminal(&self) -> bool {
        matches!(
            self.phase,
            Phase::Delivered
                | Phase::Shared
                | Phase::Refused
                | Phase::Withdrawn
                | Phase::RunFailed
                | Phase::Expired
                | Phase::Invalidated
        )
    }
    pub fn transition(&mut self, phase: Phase) {
        if self.phase == phase {
            return;
        }
        self.phase = phase;
        self.approval_order = None;
        if !matches!(phase, Phase::PrivateDraft | Phase::Shared) {
            self.result.clear();
        }
        self.revision += 1;
    }
    pub fn view(&self, id: &str, routes: &Routes) -> Delivery {
        Delivery {
            id: id.into(),
            outgoing: self.outgoing,
            revision: self.revision,
            work: self.header.work,
            phase: self.phase.into(),
            peer_id: self.peer().host_id.clone(),
            peer_name: self.peer_name.clone(),
            peer_agent: self.peer_agent.clone(),
            local_agent: self.local_agent.clone(),
            created_at: self.header.created_at,
            expires_at: self.header.expires_at(),
            preview: self.text.chars().take(72).collect(),
            reachable: routes.names(self.peer()).is_some(),
            local_address: self.local().address(),
            peer_address: self.peer().address(),
        }
    }
    pub fn exchange(&self) -> Option<Exchange> {
        if !self.outgoing || self.terminal() {
            return None;
        }
        let method = match self.phase {
            Phase::Queued => Method::Deliver,
            Phase::Withdrawing => Method::Withdraw,
            _ => Method::Poll,
        };
        Some(Exchange {
            method: method.into(),
            header: Some(self.header.clone()),
            text: if method == Method::Deliver {
                self.text.clone()
            } else {
                String::new()
            },
        })
    }
    pub fn receipt(&self) -> Result<Receipt, String> {
        let outcome = match self.phase {
            Phase::Delivered => Outcome::Delivered,
            Phase::AwaitingApproval => Outcome::Waiting,
            Phase::Authorized => Outcome::Accepted,
            Phase::Executing => Outcome::Running,
            Phase::PrivateDraft => Outcome::Review,
            Phase::Shared => Outcome::Shared,
            Phase::Refused => Outcome::Refused,
            Phase::Withdrawn => Outcome::Cancelled,
            Phase::RunFailed => Outcome::Interrupted,
            _ => return Err(INVALID.into()),
        };
        Ok(Receipt {
            id: self.header.id(),
            outcome: outcome.into(),
            result: if outcome == Outcome::Shared {
                self.result.clone()
            } else {
                String::new()
            },
        })
    }
    /// Match the exact outstanding call. A delayed response cannot undo a
    /// withdrawal, downgrade progress or disclose a pre-review draft.
    pub fn apply(&mut self, sent: &Exchange, receipt: &Receipt) -> Result<(), String> {
        if self.exchange().as_ref() != Some(sent)
            || self.header.id() != receipt.id
            || (receipt.outcome() != Outcome::Shared && !receipt.result.is_empty())
        {
            return Err(INVALID.into());
        }
        let work = self.header.work;
        let next = match receipt.outcome() {
            Outcome::Delivered if !work => Phase::Delivered,
            Outcome::Waiting if work => Phase::AwaitingApproval,
            Outcome::Accepted if work => Phase::Authorized,
            Outcome::Running if work => Phase::Executing,
            Outcome::Review if work => Phase::PrivateDraft,
            Outcome::Shared if work && text_ok(&receipt.result, MAX_RESULT) => Phase::Shared,
            Outcome::Refused if work => Phase::Refused,
            Outcome::Cancelled => Phase::Withdrawn,
            Outcome::Interrupted if work => Phase::RunFailed,
            // A previously acknowledged item vanished. Never recreate it.
            Outcome::Missing if sent.method() == Method::Poll => Phase::RunFailed,
            Outcome::Full if sent.method() != Method::Poll => return Ok(()),
            _ => return Err(INVALID.into()),
        };
        if matches!(
            next,
            Phase::AwaitingApproval | Phase::Authorized | Phase::Executing | Phase::PrivateDraft
        ) && (self.phase as i32 > next as i32 || sent.method() == Method::Withdraw)
        {
            return Err(INVALID.into());
        }
        self.transition(next);
        self.result.clone_from(&receipt.result);
        Ok(())
    }
}
