//! Local control only. A versioned dialog cannot authorize a different
//! request, revive an old session or remove a re-admitted Host.
use super::*;

impl Links {
    pub(crate) fn control(&mut self, control: &HostControl) -> Result<(), String> {
        if self.retirement.is_some() {
            return Err(self.notice.clone());
        }
        self.expire();
        if control.expected_change != self.token() {
            return Err(STALE.into());
        }
        let action = HostAction::try_from(control.action).map_err(|_| STALE)?;
        let needs_target = matches!(
            action,
            HostAction::ConfirmHost
                | HostAction::RevokeHost
                | HostAction::RetireLostManager
                | HostAction::SetRecoveryManager
                | HostAction::ClearRecoveryManager
                | HostAction::RecoverManagement
        ) || action == HostAction::JoinSpace
            && self.book.requires_manual_pairing();
        let needs_collaboration = action == HostAction::Collaborate;
        let needs_code = action == HostAction::JoinSpace;
        let needs_address = action == HostAction::UpdateRoute;
        if needs_target == control.host_id.is_empty()
            || needs_code == control.invitation.is_empty()
            || needs_address == control.address.is_empty()
            || needs_collaboration != control.collaboration.is_some()
        {
            return Err(STALE.into());
        }
        let role = self.book.role();
        let idle = self.offer.is_none() && self.joining.is_none();
        if let Some(cmd) = &control.collaboration {
            return self.collaborate(cmd);
        }
        match action {
            HostAction::CreateInvite
                if idle && role != HostRole::Participant && !self.book.paused =>
            {
                if self.book.full() {
                    return Err(onagents_cluster::FULL.into());
                }
                let mut book = self.book.clone();
                if role == HostRole::Standalone {
                    book.create(format!("{:032x}", u128::from_be_bytes(random()?)))?;
                }
                let ticket = random::<32>()?.to_vec();
                let config = self.key.server(&book, true, None)?;
                if self.server.is_none() {
                    let addr = self.bind.map_or_else(route, Ok)?;
                    self.server = Some(Server::bind(addr, config.clone())?);
                }
                let endpoint = self.server.as_ref().unwrap().address()?;
                if let Err(error) = self.commit(book) {
                    self.reconfigure();
                    return Err(error);
                }
                self.server.as_ref().unwrap().configure(config);
                self.offer = Some(Offer {
                    invitation: Invitation {
                        version: PROTOCOL,
                        space_id: self.book.space_id.clone(),
                        endpoint,
                        manager_certificate: self.key.cert.clone(),
                        ticket,
                        retired_manager_id: self.book.latest_retired_manager().into(),
                        expires_at: now_secs() + WINDOW.as_secs(),
                    },
                    deadline: Instant::now() + WINDOW,
                    candidate: None,
                    proof: None,
                });
            }
            HostAction::JoinSpace if idle && role == HostRole::Standalone => {
                let inv = self.decode(&control.invitation)?;
                if self.book.requires_manual_pairing()
                    && fingerprint(&inv.manager_certificate) != control.host_id
                {
                    return Err("新管理设备的完整指纹与邀请不符。".into());
                }
                let seconds = inv
                    .expires_at
                    .saturating_sub(now_secs())
                    .clamp(1, WINDOW.as_secs());
                self.joining = Some(Joining {
                    owner: Binding {
                        certificate: inv.manager_certificate,
                        membership_id: fingerprint(&inv.ticket),
                    },
                    space: inv.space_id,
                    endpoint: inv.endpoint,
                    retired_manager_id: inv.retired_manager_id,
                    punch_remote: None,
                    ticket: Some(inv.ticket),
                    deadline: Instant::now() + Duration::from_secs(seconds),
                });
                self.next = Instant::now();
            }
            HostAction::ConfirmHost if role == HostRole::Manager => {
                let offer = self.offer.as_ref().ok_or(STALE)?;
                let binding = offer
                    .candidate
                    .as_ref()
                    .filter(|b| b.id() == control.host_id)
                    .ok_or(STALE)?;
                let proof = offer
                    .proof
                    .as_ref()
                    .filter(|proof| proof.fresh())
                    .ok_or(STALE)?;
                let mut next = self.book.clone();
                next.admit(binding.clone(), &proof.profile)?;
                self.commit(next)?;
                self.offer = None;
            }
            HostAction::CancelPairing if !idle => {
                if self.joining.is_some() {
                    self.stop_transient()
                }
                self.offer = None;
            }
            HostAction::RevokeHost if role == HostRole::Manager => {
                let mut next = self.book.clone();
                next.revoke(&control.host_id)?;
                self.commit(next)?;
                self.live.remove(&control.host_id);
                self.punch_endpoints.remove(&control.host_id);
                self.reset_routes();
            }
            HostAction::PauseLinks | HostAction::ResumeLinks if role != HostRole::Standalone => {
                let pause = action == HostAction::PauseLinks;
                if self.book.paused == pause {
                    return Err(STALE.into());
                }
                let mut next = self.book.clone();
                next.paused = pause;
                self.commit(next)?;
                self.stop_transient();
            }
            HostAction::RetryLink
                if idle
                    && role == HostRole::Participant
                    && !self.book.paused
                    && self.last_sync.is_none()
                    && self.route_probe.is_none() =>
            {
                // Only move the retry timer forward. Do not tear down an
                // in-flight request, rotate credentials or requeue work.
                self.next = Instant::now();
                self.next_route_check = self.next;
                self.issue = HostLinkIssue::NoLinkIssue;
            }
            HostAction::UpdateRoute
                if idle
                    && role == HostRole::Participant
                    && !self.book.paused
                    && self.route_probe.is_none() =>
            {
                // Only try a private IP on the fixed Host port. Do not change
                // the saved endpoint until an authenticated roster arrives.
                let ip = control
                    .address
                    .parse::<Ipv4Addr>()
                    .map_err(|_| BAD_ADDRESS)?;
                let address = SocketAddrV4::new(ip, PORT).to_string();
                self.remote(&address).map_err(|_| BAD_ADDRESS)?;
                if self.begin_probe(address).is_err() {
                    self.notice = ROUTE_RETAINED.into();
                    self.change += 1;
                    return Ok(());
                }
            }
            HostAction::SetRecoveryManager | HostAction::ClearRecoveryManager
                if idle && role == HostRole::Manager =>
            {
                let mut next = self.book.clone();
                if action == HostAction::SetRecoveryManager {
                    next.set_recovery_manager(&control.host_id)?;
                } else {
                    next.clear_recovery_manager(&control.host_id)?;
                }
                self.commit(next)?;
            }
            HostAction::RecoverManagement
                if idle && role == HostRole::Participant && self.book.paused =>
            {
                // The designation is local state from the pinned manager's last
                // authenticated roster. Never take an arbitrary space ID or a
                // new manager fingerprint from a caller or an invitation.
                let next = self.book.recover_management(&control.host_id)?;
                self.commit(next)?;
                self.stop_transient();
            }
            HostAction::RetireLostManager => {
                let next = self.book.retire_manager(&control.host_id)?;
                self.commit(next)?;
                self.stop_transient();
            }
            HostAction::LeaveSpace if !matches!(role, HostRole::Standalone) && idle => {
                if role == HostRole::Manager && self.book.cached().next().is_some() {
                    return Err("请先逐一移除已关联设备。".into());
                }
                self.commit(self.book.disconnected())?;
                self.stop_transient();
            }
            _ => return Err(STALE.into()),
        }
        self.change += 1;
        self.notice.clear();
        self.reconfigure();
        Ok(())
    }

    pub(super) fn decode(&self, code: &str) -> Result<Invitation, String> {
        self.decode_inner(code, false)
    }

    // Only the punched-join path may pass `allow_punched = true`, after an
    // authenticated UDP hole punch to the manager established `peer_remote`.
    // Public callers keep strict private/loopback LAN invitation validation.
    pub(super) fn decode_inner(
        &self,
        code: &str,
        allow_punched: bool,
    ) -> Result<Invitation, String> {
        if code.len() > MAX_CODE {
            return Err(BAD_CODE.into());
        }
        let raw = URL_SAFE_NO_PAD
            .decode(code.trim().strip_prefix(PREFIX).ok_or(BAD_CODE)?)
            .map_err(|_| BAD_CODE)?;
        let inv = Invitation::decode(raw.as_slice()).map_err(|_| BAD_CODE)?;
        let now = now_secs();
        if inv.version != PROTOCOL
            || !valid_space(&inv.space_id)
            || inv.ticket.len() != 32
            || inv.expires_at <= now
            || inv.expires_at > now + WINDOW.as_secs() + 30
            || !self
                .book
                .accepts_manager(&inv.space_id, &fingerprint(&inv.manager_certificate))
            || inv.manager_certificate == self.key.cert
            || !tls::valid_cert(&inv.manager_certificate)
        {
            return Err(BAD_CODE.into());
        }
        if inv.retired_manager_id.is_empty() && self.book.requires_manual_pairing()
            || !inv.retired_manager_id.is_empty() && !self.book.retired(&inv.retired_manager_id)
        {
            return Err("请先在两台设备分别停用旧管理证书，再使用新管理设备的恢复邀请。".into());
        }
        if !allow_punched {
            self.remote(&inv.endpoint)?;
        }
        Ok(inv)
    }
}
