//! Bridge-backed executor for the global coordinator Edge Function.
//!
//! Host polls groups where members run on this device, claims a ready step
//! lease, executes it through the local Harness isolated channel (one model
//! run at a time), renews its lease while running, and submits real model
//! output with a stable command_id. Cancelled epochs or lost leases abort the
//! local run without submitting stale results. Pure decision logic is kept
//! separate from oneshot transport so unit tests drive every transition.

use onagents_core::wire::Member;
use onagents_network::sync::AccountSync;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::time::{Duration, Instant};
use tokio::sync::oneshot;

const FN_PATH: &str = "/functions/v1/coordinator";
const LEASE_SECS: i64 = 120;
const HB_INTERVAL_SECS: u64 = 20;
const POLL_INTERVAL_SECS: u64 = 4;
const GROUP_LIST_INTERVAL_SECS: u64 = 15;
const MAX_BRIDGE_IN_FLIGHT: usize = 8;
const BRIDGE_TIMEOUT_SECS: u64 = 20;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CallTag {
    FindDevice,
    ListGroups,
    CheckGroup(String),
    SyncGroup(String),
    Heartbeat { key: String },
    TaskLeaseBeat { key: String },
    Claim { key: String },
    Submit { key: String },
}

pub struct OutRequest {
    pub method: &'static str,
    pub path: String,
    pub body: Option<Value>,
    pub tag: CallTag,
}

struct PendingCall {
    tag: CallTag,
    started: Instant,
    rx: oneshot::Receiver<Result<Value, String>>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JobStage {
    Claiming,
    AwaitingLocalStart,
    RunningLocal,
    Submitting,
}

#[derive(Clone, Debug)]
pub struct ActiveJob {
    pub key: String,
    pub cand_key: String,
    pub group_id: String,
    pub task_id: String,
    pub step_id: String,
    pub epoch: i64,
    pub agent_id: String,
    pub device_uuid: String,
    pub member: Member,
    pub prompt: String,
    pub stage: JobStage,
    pub claim_command_id: String,
    pub submit_command_id: String,
    pub result_text: String,
    pub claimed_at: Instant,
    pub last_hb: Instant,
    pub local_retry_at: Instant,
    pub submit_retry_at: Instant,
    pub claim_attempts: u32,
    pub submit_attempts: u32,
    pub abort_requested: bool,
}

pub enum CoordAction {
    StartLocal {
        key: String,
        member: Member,
        prompt: String,
    },
    AbortLocal {
        key: String,
    },
}

#[derive(Default)]
pub struct CoordinatorRunner {
    device_uuid: Option<String>,
    groups: HashMap<String, Value>,
    last_list_groups: Option<Instant>,
    last_sync: HashMap<String, Instant>,
    group_versions: HashMap<String, (i64, i64)>,
    sync_due_groups: std::collections::BTreeSet<String>,
    pending: Vec<PendingCall>,
    active: Option<ActiveJob>,
    cooldowns: HashMap<String, Instant>,
    pub last_notice: String,
}

impl CoordinatorRunner {
    pub fn reset_account(&mut self) {
        if let Some(job) = &mut self.active {
            job.abort_requested = true;
        }
        self.device_uuid = None;
        self.groups.clear();
        self.cooldowns.clear();
        self.pending.clear();
        self.last_list_groups = None;
        self.last_sync.clear();
        self.group_versions.clear();
        self.sync_due_groups.clear();
    }

    pub fn local_agent_registrations(&self) -> Vec<(String, String)> {
        let mut out = std::collections::BTreeMap::new();
        let Some(device_uuid) = self.device_uuid.as_deref() else {
            return Vec::new();
        };
        for snap in self.groups.values() {
            if let Some(members) = snap.get("members").and_then(|m| m.as_array()) {
                for m in members {
                    let bound =
                        m.get("host_device_id").and_then(|x| x.as_str()) == Some(device_uuid);
                    let left = m
                        .get("left_at")
                        .and_then(|x| x.as_i64())
                        .is_some_and(|v| v > 0);
                    if bound && !left {
                        if let Some(agent_id) = m.get("agent_id").and_then(|x| x.as_str()) {
                            if !agent_id.is_empty() {
                                out.entry(agent_id.to_owned())
                                    .or_insert_with(|| agent_id.to_owned());
                            }
                        }
                    }
                }
            }
        }
        out.into_iter().collect()
    }

    #[cfg(test)]
    pub fn active_stage(&self) -> Option<JobStage> {
        self.active.as_ref().map(|j| j.stage)
    }

    pub fn record_sent(&mut self, tag: CallTag, rx: oneshot::Receiver<Result<Value, String>>) {
        self.pending.push(PendingCall {
            tag,
            started: Instant::now(),
            rx,
        });
    }

    pub fn send_out(&mut self, reqs: Vec<OutRequest>, account: Option<&AccountSync>) {
        let Some(account) = account else { return };
        for r in reqs {
            if let Some(rx) = account.bridge(r.method, &r.path, r.body) {
                self.record_sent(r.tag, rx);
            }
        }
    }

    fn drain_completed(&mut self, now: Instant) {
        let mut keep = Vec::new();
        for mut p in std::mem::take(&mut self.pending) {
            if now.duration_since(p.started) > Duration::from_secs(BRIDGE_TIMEOUT_SECS) {
                self.handle_bridge_error(&p.tag);
                continue;
            }
            match p.rx.try_recv() {
                Ok(Ok(v)) => {
                    let status = v.get("http_status").and_then(|x| x.as_u64()).unwrap_or(0) as u16;
                    let data = v.get("data").cloned().unwrap_or(Value::Null);
                    self.handle_bridge_response(&p.tag, status, data);
                }
                Ok(Err(_)) | Err(oneshot::error::TryRecvError::Closed) => {
                    self.handle_bridge_error(&p.tag);
                }
                Err(oneshot::error::TryRecvError::Empty) => keep.push(p),
            }
        }
        self.pending = keep;
    }

    pub fn handle_bridge_error(&mut self, tag: &CallTag) {
        if let Some(job) = &mut self.active {
            match tag {
                CallTag::Claim { key } if *key == job.key => {
                    if job.stage == JobStage::Claiming {
                        if job.claim_attempts < 4 {
                            job.local_retry_at = Instant::now() + Duration::from_secs(3);
                        } else {
                            self.cooldowns.insert(
                                job.cand_key.clone(),
                                Instant::now() + Duration::from_secs(30),
                            );
                            self.active = None;
                        }
                    }
                }
                CallTag::Submit { key } if *key == job.key => {
                    if job.stage == JobStage::Submitting {
                        if job.submit_attempts < 5 {
                            job.submit_retry_at = Instant::now() + Duration::from_secs(3);
                        } else {
                            self.last_notice = format!(
                                "提交 {} 多次网络失败，释放本地状态等待租约回收。",
                                job.step_id
                            );
                            self.cooldowns.insert(
                                job.cand_key.clone(),
                                Instant::now() + Duration::from_secs(90),
                            );
                            self.active = None;
                        }
                    }
                }
                CallTag::Heartbeat { key } if *key == job.key => {}
                _ => {}
            }
        }
    }

    pub fn handle_bridge_response(&mut self, tag: &CallTag, status: u16, data: Value) {
        match tag {
            CallTag::FindDevice => {
                if status == 200 {
                    if let Some(rows) = data.as_array() {
                        if let Some(id) = rows
                            .first()
                            .and_then(|r| r.get("id"))
                            .and_then(|x| x.as_str())
                        {
                            self.device_uuid = Some(id.to_owned());
                            self.last_list_groups = None;
                            self.last_sync.clear();
                        }
                    }
                }
            }
            CallTag::ListGroups => {
                if status == 200 {
                    if let Some(arr) = data.as_array() {
                        let ids: std::collections::BTreeSet<String> = arr
                            .iter()
                            .filter_map(|g| {
                                g.get("group_id")
                                    .and_then(|x| x.as_str())
                                    .map(str::to_owned)
                            })
                            .collect();
                        self.groups.retain(|gid, _| ids.contains(gid));
                        self.group_versions.retain(|gid, _| ids.contains(gid));
                        for gid in ids {
                            self.groups.entry(gid).or_insert_with(
                                || json!({"members": [], "tasks": [], "steps": []}),
                            );
                        }
                    }
                }
            }
            CallTag::CheckGroup(gid) => {
                if status == 404 {
                    self.groups.remove(gid.as_str());
                    self.group_versions.remove(gid.as_str());
                    self.sync_due_groups.remove(gid.as_str());
                } else if status == 200 {
                    if let Some(row) = data.as_array().and_then(|a| a.first()) {
                        let last_seq = row.get("last_seq").and_then(|x| x.as_i64()).unwrap_or(0);
                        let revision = row.get("revision").and_then(|x| x.as_i64()).unwrap_or(0);
                        if self.group_versions.get(gid.as_str()) != Some(&(last_seq, revision)) {
                            self.sync_due_groups.insert(gid.clone());
                        }
                    }
                }
            }
            CallTag::SyncGroup(gid) => {
                if status == 404 {
                    self.groups.remove(gid.as_str());
                    self.group_versions.remove(gid.as_str());
                    self.sync_due_groups.remove(gid.as_str());
                } else if status == 200 {
                    let last_seq = data
                        .get("group")
                        .and_then(|g| g.get("last_seq"))
                        .and_then(|x| x.as_i64())
                        .unwrap_or(0);
                    let revision = data
                        .get("group")
                        .and_then(|g| g.get("revision"))
                        .and_then(|x| x.as_i64())
                        .unwrap_or(0);
                    self.group_versions
                        .insert(gid.clone(), (last_seq, revision));
                    self.sync_due_groups.remove(gid.as_str());
                    self.groups.insert(gid.clone(), data);
                    self.check_active_fencing();
                }
            }
            CallTag::Heartbeat { key } => {
                if status == 409 || status == 403 || status == 404 {
                    if let Some(job) = &mut self.active {
                        if &job.key == key {
                            job.abort_requested = true;
                        }
                    }
                }
            }
            CallTag::TaskLeaseBeat { .. } => {}
            CallTag::Claim { key } => {
                let ok = status == 200 && data.get("ok").and_then(|v| v.as_bool()) == Some(true);
                if let Some(job) = &mut self.active {
                    if &job.key == key && job.stage == JobStage::Claiming {
                        if ok {
                            job.stage = JobStage::AwaitingLocalStart;
                            job.local_retry_at = Instant::now() - Duration::from_secs(1);
                            job.last_hb = Instant::now();
                        } else {
                            self.cooldowns.insert(
                                job.cand_key.clone(),
                                Instant::now() + Duration::from_secs(15),
                            );
                            self.active = None;
                        }
                    }
                }
            }
            CallTag::Submit { key } => {
                if status >= 500 {
                    self.handle_bridge_error(tag);
                    return;
                }
                if let Some(job) = self.active.as_ref() {
                    if &job.key == key && job.stage == JobStage::Submitting {
                        // 200 means recorded or stale-audited by coordinator; 4xx means fenced out.
                        // Either way never resubmit the same result locally.
                        self.cooldowns
                            .insert(key.clone(), Instant::now() + Duration::from_secs(30));
                        self.active = None;
                    }
                }
            }
        }
    }
}

impl CoordinatorRunner {
    pub fn compute_step(
        &mut self,
        now: Instant,
        local_cert: &str,
        model_ready: bool,
        compute_free: bool,
        account_active: bool,
    ) -> (Vec<CoordAction>, Vec<OutRequest>) {
        let mut actions = Vec::new();
        let mut reqs = Vec::new();
        self.drain_completed(now);
        self.cooldowns.retain(|_, until| *until > now);
        if !account_active {
            return (actions, reqs);
        }

        if self.device_uuid.is_none() && !self.in_flight(|t| matches!(t, CallTag::FindDevice)) {
            reqs.push(OutRequest {
                method: "GET",
                path: format!("/rest/v1/devices?cert_sha256=eq.{local_cert}&select=id"),
                body: None,
                tag: CallTag::FindDevice,
            });
        }

        if self.device_uuid.is_some() {
            let list_due = self.last_list_groups.is_none_or(|t| {
                now.duration_since(t) >= Duration::from_secs(GROUP_LIST_INTERVAL_SECS)
            });
            if list_due
                && !self.in_flight(|t| matches!(t, CallTag::ListGroups))
                && self.pending.len() + reqs.len() < MAX_BRIDGE_IN_FLIGHT
            {
                self.last_list_groups = Some(now);
                reqs.push(OutRequest {
                    method: "GET",
                    path: "/rest/v1/groups?select=group_id&limit=200".to_owned(),
                    body: None,
                    tag: CallTag::ListGroups,
                });
            }
            let mut gids: Vec<String> = self.groups.keys().cloned().collect();
            gids.sort();
            for gid in gids {
                if self.pending.len() + reqs.len() >= MAX_BRIDGE_IN_FLIGHT {
                    break;
                }
                if self.sync_due_groups.contains(&gid) {
                    if !self.in_flight(|t| matches!(t, CallTag::SyncGroup(g) if g == &gid)) {
                        self.sync_due_groups.remove(gid.as_str());
                        reqs.push(fn_req(
                            json!({"action": "group.sync", "group_id": gid, "since_seq": 0, "limit": 200}),
                            CallTag::SyncGroup(gid.clone()),
                        ));
                    }
                    continue;
                }
                let due = self.last_sync.get(&gid).is_none_or(|t| {
                    now.duration_since(*t) >= Duration::from_secs(POLL_INTERVAL_SECS)
                });
                if due
                    && !self.in_flight(|t| {
                        matches!(t, CallTag::CheckGroup(g) if g == &gid)
                            || matches!(t, CallTag::SyncGroup(g) if g == &gid)
                    })
                {
                    self.last_sync.insert(gid.clone(), now);
                    reqs.push(OutRequest {
                        method: "GET",
                        path: format!(
                            "/rest/v1/groups?group_id=eq.{gid}&select=last_seq,revision&limit=1"
                        ),
                        body: None,
                        tag: CallTag::CheckGroup(gid),
                    });
                }
            }
        }

        // Progress existing job state machine.
        if let Some(job) = self.active.as_mut() {
            let jkey = job.key.clone();
            match job.stage {
                JobStage::Claiming => {
                    let in_flight = self
                        .pending
                        .iter()
                        .any(|p| matches!(&p.tag, CallTag::Claim { key } if key == &jkey));
                    if job.claim_attempts >= 4 && !in_flight {
                        self.cooldowns
                            .insert(job.cand_key.clone(), now + Duration::from_secs(30));
                        self.active = None;
                    } else if !in_flight && now >= job.local_retry_at {
                        job.claim_attempts += 1;
                        job.local_retry_at = now + Duration::from_secs(15);
                        reqs.push(fn_req(
                            json!({
                                "action": "task.claim",
                                "group_id": job.group_id,
                                "task_id": job.task_id,
                                "step_id": job.step_id,
                                "device_id": job.device_uuid,
                                "agent_id": job.agent_id,
                                "lease_seconds": LEASE_SECS,
                                "command_id": job.claim_command_id,
                            }),
                            CallTag::Claim {
                                key: job.key.clone(),
                            },
                        ));
                    }
                }
                JobStage::AwaitingLocalStart => {
                    if job.abort_requested
                        || now.duration_since(job.claimed_at) > Duration::from_secs(100)
                    {
                        self.cooldowns
                            .insert(job.cand_key.clone(), now + Duration::from_secs(20));
                        self.active = None;
                    } else {
                        if now.duration_since(job.last_hb) >= Duration::from_secs(HB_INTERVAL_SECS)
                        {
                            job.last_hb = now;
                            reqs.push(fn_req(
                                json!({
                                    "action": "task.heartbeat",
                                    "group_id": job.group_id,
                                    "task_id": job.task_id,
                                    "epoch": job.epoch,
                                    "device_id": job.device_uuid,
                                    "agent_id": job.agent_id,
                                    "lease_seconds": LEASE_SECS,
                                }),
                                CallTag::TaskLeaseBeat {
                                    key: job.key.clone(),
                                },
                            ));
                        }
                        if model_ready && compute_free && now >= job.local_retry_at {
                            actions.push(CoordAction::StartLocal {
                                key: job.key.clone(),
                                member: job.member.clone(),
                                prompt: job.prompt.clone(),
                            });
                        }
                    }
                }
                JobStage::RunningLocal => {
                    if job.abort_requested {
                        actions.push(CoordAction::AbortLocal {
                            key: job.key.clone(),
                        });
                    } else if now.duration_since(job.last_hb)
                        >= Duration::from_secs(HB_INTERVAL_SECS)
                    {
                        job.last_hb = now;
                        reqs.push(fn_req(
                            json!({
                                "action": "task.heartbeat",
                                "group_id": job.group_id,
                                "task_id": job.task_id,
                                "epoch": job.epoch,
                                "device_id": job.device_uuid,
                                "agent_id": job.agent_id,
                                "lease_seconds": LEASE_SECS,
                            }),
                            CallTag::TaskLeaseBeat {
                                key: job.key.clone(),
                            },
                        ));
                        reqs.push(fn_req(
                            json!({
                                "action": "task.heartbeat",
                                "group_id": job.group_id,
                                "task_id": job.task_id,
                                "step_id": job.step_id,
                                "epoch": job.epoch,
                                "device_id": job.device_uuid,
                                "agent_id": job.agent_id,
                                "lease_seconds": LEASE_SECS,
                            }),
                            CallTag::Heartbeat {
                                key: job.key.clone(),
                            },
                        ));
                    }
                }
                JobStage::Submitting => {
                    let in_flight = self
                        .pending
                        .iter()
                        .any(|p| matches!(&p.tag, CallTag::Submit { key } if key == &jkey));
                    if !in_flight && now >= job.submit_retry_at {
                        job.submit_attempts += 1;
                        job.submit_retry_at = now + Duration::from_secs(5);
                        let summary: String = job.result_text.chars().take(200).collect();
                        reqs.push(fn_req(
                            json!({
                                "action": "step.submit",
                                "group_id": job.group_id,
                                "task_id": job.task_id,
                                "step_id": job.step_id,
                                "epoch": job.epoch,
                                "device_id": job.device_uuid,
                                "agent_id": job.agent_id,
                                "result": {
                                    "text": job.result_text,
                                    "summary": summary,
                                    "engine": "local-harness-gguf",
                                },
                                "artifact": {
                                    "artifact_id": format!("art-{}", hash_hex(&job.task_id, 24)),
                                    "title": format!("{} / {}", truncate(&job.task_id, 40), job.step_id),
                                },
                                "command_id": job.submit_command_id,
                            }),
                            CallTag::Submit { key: job.key.clone() },
                        ));
                    }
                }
            }
        }

        if self.active.is_none()
            && account_active
            && model_ready
            && compute_free
            && self.device_uuid.is_some()
        {
            if let Some(mut job) =
                self.find_candidate(now, self.device_uuid.as_deref().unwrap_or(""))
            {
                job.claim_attempts = 1;
                job.local_retry_at = now + Duration::from_secs(15);
                reqs.push(fn_req(
                    json!({
                        "action": "task.claim",
                        "group_id": job.group_id,
                        "task_id": job.task_id,
                        "step_id": job.step_id,
                        "device_id": job.device_uuid,
                        "agent_id": job.agent_id,
                        "lease_seconds": LEASE_SECS,
                        "command_id": job.claim_command_id,
                    }),
                    CallTag::Claim {
                        key: job.key.clone(),
                    },
                ));
                self.active = Some(job);
            }
        }
        (actions, reqs)
    }

    pub fn local_started(&mut self, key: &str) {
        if let Some(job) = &mut self.active {
            if job.key == key && job.stage == JobStage::AwaitingLocalStart {
                job.stage = JobStage::RunningLocal;
                job.last_hb = Instant::now();
            }
        }
    }

    pub fn local_start_failed(&mut self, key: &str) {
        if let Some(job) = &mut self.active {
            if job.key == key && job.stage == JobStage::AwaitingLocalStart {
                job.local_retry_at = Instant::now() + Duration::from_secs(3);
            }
        }
    }

    pub fn local_aborted(&mut self, key: &str) {
        if let Some(job) = self.active.as_ref() {
            if job.key == key {
                self.cooldowns.insert(
                    job.cand_key.clone(),
                    Instant::now() + Duration::from_secs(20),
                );
                self.active = None;
            }
        }
    }

    pub fn local_finished(&mut self, key: &str, result: Result<String, String>) {
        let now = Instant::now();
        if let Some(job) = self.active.as_mut() {
            if job.key == key && job.stage == JobStage::RunningLocal {
                match result {
                    Ok(text) if !text.trim().is_empty() => {
                        job.result_text = text;
                        job.stage = JobStage::Submitting;
                        job.submit_retry_at = now - Duration::from_secs(1);
                    }
                    Ok(_) => {
                        self.last_notice =
                            format!("步骤 {} 模型返回空文本，等待租约过期重派。", job.step_id);
                        self.cooldowns
                            .insert(job.cand_key.clone(), now + Duration::from_secs(60));
                        self.active = None;
                    }
                    Err(e) => {
                        self.last_notice = format!(
                            "步骤 {} 本地执行失败：{}（等待租约回收重派）",
                            job.step_id,
                            truncate(&e, 80)
                        );
                        self.cooldowns
                            .insert(job.cand_key.clone(), now + Duration::from_secs(60));
                        self.active = None;
                    }
                }
            }
        }
    }

    fn in_flight(&self, pred: impl Fn(&CallTag) -> bool) -> bool {
        self.pending.iter().any(|p| pred(&p.tag))
    }

    fn check_active_fencing(&mut self) {
        let mut lost = false;
        if let Some(job) = self.active.as_ref() {
            if matches!(
                job.stage,
                JobStage::AwaitingLocalStart | JobStage::RunningLocal
            ) {
                if let Some(snap) = self.groups.get(&job.group_id) {
                    let task = snap
                        .get("tasks")
                        .and_then(|t| t.as_array())
                        .and_then(|arr| {
                            arr.iter().find(|t| {
                                t.get("task_id").and_then(|x| x.as_str())
                                    == Some(job.task_id.as_str())
                            })
                        });
                    match task {
                        None => lost = true,
                        Some(t) => {
                            let st = t.get("status").and_then(|x| x.as_str()).unwrap_or("");
                            if matches!(st, "cancelled" | "completed" | "failed" | "paused") {
                                lost = true;
                            }
                            if t.get("epoch").and_then(|x| x.as_i64()) != Some(job.epoch) {
                                lost = true;
                            }
                            let step = latest_steps(
                                snap.get("steps").and_then(|s| s.as_array()),
                                job.epoch,
                                &job.task_id,
                            )
                            .get(job.step_id.as_str())
                            .copied();
                            match step {
                                None => lost = true,
                                Some(s) => {
                                    if s.get("status").and_then(|x| x.as_str()) != Some("running") {
                                        lost = true;
                                    }
                                    if let Some(owner) =
                                        s.get("claimed_by_device_id").and_then(|x| x.as_str())
                                    {
                                        if !owner.is_empty() && owner != job.device_uuid {
                                            lost = true;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if lost {
            if let Some(job) = &mut self.active {
                job.abort_requested = true;
            }
        }
    }

    fn find_candidate(&self, now: Instant, device_uuid: &str) -> Option<ActiveJob> {
        let mut gids: Vec<String> = self.groups.keys().cloned().collect();
        gids.sort();
        for gid in gids {
            let Some(snap) = self.groups.get(&gid) else {
                continue;
            };
            let allowed: BTreeSet<String> = snap
                .get("members")
                .and_then(|m| m.as_array())
                .into_iter()
                .flatten()
                .filter(|m| {
                    m.get("host_device_id").and_then(|x| x.as_str()) == Some(device_uuid)
                        && m.get("left_at").is_none_or(|v| v.is_null())
                })
                .filter_map(|m| {
                    m.get("agent_id")
                        .and_then(|x| x.as_str())
                        .map(str::to_owned)
                })
                .collect();
            if allowed.is_empty() {
                continue;
            }
            let mut tasks: Vec<&Value> = snap
                .get("tasks")
                .and_then(|t| t.as_array())
                .into_iter()
                .flatten()
                .filter(|t| {
                    matches!(
                        t.get("status").and_then(|x| x.as_str()),
                        Some("queued" | "running")
                    )
                })
                .collect();
            tasks.sort_by_key(|t| {
                (
                    t.get("created_at").and_then(|x| x.as_i64()).unwrap_or(0),
                    t.get("task_id").and_then(|x| x.as_str()).unwrap_or(""),
                )
            });
            for t in tasks {
                let task_id = t
                    .get("task_id")
                    .and_then(|x| x.as_str())
                    .unwrap_or("")
                    .to_owned();
                let epoch = t.get("epoch").and_then(|x| x.as_i64()).unwrap_or(1);
                let steps_map = latest_steps(
                    snap.get("steps").and_then(|s| s.as_array()),
                    epoch,
                    &task_id,
                );
                for (sid, s) in &steps_map {
                    let key = format!("{gid}/{task_id}/{sid}/{epoch}");
                    if self.cooldowns.get(&key).is_some_and(|until| *until > now) {
                        continue;
                    }
                    let st = s.get("status").and_then(|x| x.as_str()).unwrap_or("");
                    let agent_id = s
                        .get("assignee_agent_id")
                        .and_then(|x| x.as_str())
                        .unwrap_or("");
                    if !matches!(st, "pending" | "assigned") || !allowed.contains(agent_id) {
                        continue;
                    }
                    if !deps_satisfied(s, &steps_map) {
                        continue;
                    }
                    let goal = t.get("goal").and_then(|x| x.as_str()).unwrap_or("");
                    let accept = t.get("acceptance").and_then(|x| x.as_str()).unwrap_or("");
                    let prompt = build_prompt(goal, accept, sid, &steps_map);
                    let cid_seed = unique_seed(&key);
                    return Some(ActiveJob {
                        key: format!("coord-{}", hash_hex(&cid_seed, 20)),
                        cand_key: key.clone(),
                        group_id: gid.clone(),
                        task_id: task_id.clone(),
                        step_id: sid.to_string(),
                        epoch,
                        agent_id: agent_id.to_owned(),
                        device_uuid: device_uuid.to_owned(),
                        member: Member {
                            name: member_name(agent_id),
                            instructions: "你是群里的执行 Agent。根据任务目标、验收标准和上游成果完成当前步骤，直接输出可交付正文，不要复述要求。".into(),
                            avatar: 1,
                        },
                        prompt,
                        stage: JobStage::Claiming,
                        claim_command_id: format!("cl-{}", hash_hex(&cid_seed, 20)),
                        submit_command_id: format!("sb-{}", hash_hex(&cid_seed, 20)),
                        result_text: String::new(),
                        claimed_at: now,
                        last_hb: now,
                        local_retry_at: now,
                        submit_retry_at: now,
                        claim_attempts: 0,
                        submit_attempts: 0,
                        abort_requested: false,
                    });
                }
            }
        }
        None
    }
}

fn fn_req(body: Value, tag: CallTag) -> OutRequest {
    OutRequest {
        method: "POST",
        path: FN_PATH.to_owned(),
        body: Some(body),
        tag,
    }
}

fn hash_hex(input: &str, hex_chars: usize) -> String {
    let digest = Sha256::digest(input.as_bytes());
    let full = format!("{digest:x}");
    full.chars().take(hex_chars).collect()
}

fn unique_seed(key: &str) -> String {
    static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
    let seq = SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!("{}-{}-{}-{}", key, seq, nanos, std::process::id())
}

fn truncate(s: &str, max_chars: usize) -> String {
    s.chars()
        .filter(|c| !c.is_control() || *c == '\n')
        .take(max_chars)
        .collect()
}

fn member_name(agent_id: &str) -> String {
    let clean = truncate(agent_id.trim(), 24);
    if clean.is_empty() {
        "执行Agent".to_owned()
    } else {
        clean
    }
}

fn latest_steps<'a>(
    steps: Option<&'a Vec<Value>>,
    epoch: i64,
    task_id: &str,
) -> BTreeMap<String, &'a Value> {
    let mut out: BTreeMap<String, &'a Value> = BTreeMap::new();
    for s in steps.into_iter().flatten() {
        if s.get("task_id").and_then(|x| x.as_str()) != Some(task_id) {
            continue;
        }
        if s.get("epoch").and_then(|x| x.as_i64()) != Some(epoch) {
            continue;
        }
        let sid = s
            .get("step_id")
            .and_then(|x| x.as_str())
            .unwrap_or("")
            .to_owned();
        let attempt = s.get("attempt").and_then(|x| x.as_i64()).unwrap_or(1);
        let better = match out.get(&sid) {
            Some(prev) => attempt > prev.get("attempt").and_then(|x| x.as_i64()).unwrap_or(1),
            None => true,
        };
        if better {
            out.insert(sid, s);
        }
    }
    out
}

fn deps_satisfied(s: &Value, all: &BTreeMap<String, &Value>) -> bool {
    s.get("depends_on")
        .and_then(|d| d.as_array())
        .map(|deps| {
            deps.iter().all(|dep| {
                dep.as_str().is_some_and(|id| {
                    all.get(id).is_some_and(|ds| {
                        matches!(
                            ds.get("status").and_then(|x| x.as_str()),
                            Some("submitted" | "completed")
                        )
                    })
                })
            })
        })
        .unwrap_or(true)
}

fn build_prompt(goal: &str, accept: &str, step_id: &str, all: &BTreeMap<String, &Value>) -> String {
    let mut text = format!(
        "群任务目标：{}\n验收标准：{}\n你负责的当前步骤：{}\n",
        truncate(goal, 260),
        truncate(accept, 160),
        truncate(step_id, 30),
    );
    let mut upstream = String::from("上游已完成步骤成果：\n");
    let mut has_upstream = false;
    for (sid, s) in all {
        if matches!(
            s.get("status").and_then(|x| x.as_str()),
            Some("submitted" | "completed")
        ) {
            if let Some(t) = s
                .get("result")
                .and_then(|r| r.get("text"))
                .and_then(|t| t.as_str())
            {
                has_upstream = true;
                upstream.push_str(&format!("- 步骤 {sid}：{}\n", truncate(t, 260)));
            }
        }
    }
    if has_upstream {
        text.push_str(&upstream);
    }
    text.push_str("\n请只输出当前步骤可直接交付的正文结果，不要复述任务要求。");
    truncate(&text, 1350)
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Sim {
        runner: CoordinatorRunner,
        txs: Vec<(CallTag, oneshot::Sender<Result<Value, String>>)>,
        now: Instant,
        offset_ms: u64,
    }

    impl Sim {
        fn new() -> Self {
            Self {
                runner: CoordinatorRunner::default(),
                txs: Vec::new(),
                now: Instant::now(),
                offset_ms: 0,
            }
        }

        fn tick(
            &mut self,
            model_ready: bool,
            compute_free: bool,
        ) -> (Vec<CoordAction>, Vec<OutRequest>) {
            self.now = Instant::now() + Duration::from_millis(self.offset_ms);
            let (actions, reqs) = self.runner.compute_step(
                self.now,
                "a".repeat(64).as_str(),
                model_ready,
                compute_free,
                true,
            );
            let mut emitted = Vec::new();
            for r in reqs {
                let (tx, rx) = oneshot::channel();
                self.runner.record_sent(r.tag.clone(), rx);
                self.txs.push((r.tag.clone(), tx));
                emitted.push(OutRequest {
                    method: r.method,
                    path: r.path,
                    body: r.body,
                    tag: r.tag,
                });
            }
            (actions, emitted)
        }

        fn reply(&mut self, tag: &CallTag, status: u16, data: Value) {
            if let Some(pos) = self.txs.iter().position(|(t, _)| t == tag) {
                let (_, tx) = self.txs.remove(pos);
                let _ = tx.send(Ok(json!({"http_status": status, "data": data})));
            } else {
                panic!("no pending request for tag {:?}", tag);
            }
        }

        fn advance_secs(&mut self, secs: u64) {
            self.offset_ms += secs * 1000;
        }

        fn start_running(&mut self) -> (String, ActiveJobInfo) {
            let (_, reqs) = self.tick(true, true);
            assert!(reqs.iter().any(|r| matches!(r.tag, CallTag::FindDevice)));
            self.reply(&CallTag::FindDevice, 200, json!([{"id": "dev-uuid-1"}]));

            let (_, reqs) = self.tick(true, true);
            assert!(reqs.iter().any(|r| matches!(r.tag, CallTag::ListGroups)));
            self.reply(&CallTag::ListGroups, 200, json!([{"group_id": "g1"}]));

            let (_, reqs) = self.tick(true, true);
            assert!(reqs
                .iter()
                .any(|r| matches!(&r.tag, CallTag::CheckGroup(g) if g == "g1")));
            self.reply(
                &CallTag::CheckGroup("g1".into()),
                200,
                json!([{"last_seq": 1, "revision": 1}]),
            );

            let (_, reqs) = self.tick(true, true);
            assert!(reqs
                .iter()
                .any(|r| matches!(&r.tag, CallTag::SyncGroup(g) if g == "g1")));
            self.reply(
                &CallTag::SyncGroup("g1".into()),
                200,
                snapshot("queued", 1, "pending"),
            );

            let (_, reqs) = self.tick(true, true);
            let claim = reqs
                .iter()
                .find(|r| matches!(r.tag, CallTag::Claim { .. }))
                .expect("claim emitted");
            let body = claim.body.as_ref().unwrap();
            assert_eq!(body["step_id"], "s1");
            assert_eq!(body["device_id"], "dev-uuid-1");
            assert_eq!(body["agent_id"], "agent-1");
            let key = match &claim.tag {
                CallTag::Claim { key } => key.clone(),
                _ => unreachable!(),
            };
            self.reply(
                &CallTag::Claim { key: key.clone() },
                200,
                json!({"ok": true}),
            );

            let (actions, _) = self.tick(true, true);
            assert_eq!(actions.len(), 1);
            let prompt = match &actions[0] {
                CoordAction::StartLocal { prompt, .. } => prompt.clone(),
                _ => panic!("expected StartLocal"),
            };
            assert!(prompt.contains("撰写周报摘要"), "prompt contains goal");
            assert!(
                prompt.chars().count() <= 1500,
                "prompt within Harness limit"
            );
            self.runner.local_started(&key);
            assert_eq!(self.runner.active_stage(), Some(JobStage::RunningLocal));
            (key, ActiveJobInfo { prompt })
        }
    }

    struct ActiveJobInfo {
        #[allow(dead_code)]
        prompt: String,
    }

    fn snapshot(task_status: &str, epoch: i64, step_status: &str) -> Value {
        json!({
            "ok": true,
            "group": {"group_id": "g1", "last_seq": 1, "revision": 1},
            "members": [{"agent_id": "agent-1", "host_device_id": "dev-uuid-1"}],
            "tasks": [{"task_id": "t1", "goal": "撰写周报摘要", "acceptance": "不少于30字", "status": task_status, "epoch": epoch, "created_at": 1}],
            "steps": [{"step_id": "s1", "task_id": "t1", "epoch": epoch, "attempt": 1, "assignee_agent_id": "agent-1", "status": step_status, "depends_on": [], "claimed_by_device_id": "dev-uuid-1"}],
        })
    }

    #[test]
    fn full_claim_heartbeat_submit_flow_with_idempotent_retry() {
        let mut sim = Sim::new();
        let (key, _) = sim.start_running();

        // Occupied compute slot must not start another local job; after 25s heartbeat is sent.
        sim.advance_secs(25);
        let (actions, reqs) = sim.tick(true, false);
        assert!(actions.is_empty());
        let hb = reqs
            .iter()
            .find(|r| matches!(r.tag, CallTag::Heartbeat { .. }))
            .expect("heartbeat emitted");
        assert_eq!(hb.body.as_ref().unwrap()["lease_seconds"], 120);

        // Step completes locally with real model output -> step.submit emitted.
        sim.runner
            .local_finished(&key, Ok("这是本地模型生成的周报正文内容。".into()));
        sim.advance_secs(30);
        let (_, reqs) = sim.tick(true, true);
        let sub = reqs
            .iter()
            .find(|r| matches!(r.tag, CallTag::Submit { .. }))
            .expect("submit emitted");
        let cid1 = sub.body.as_ref().unwrap()["command_id"]
            .as_str()
            .unwrap()
            .to_owned();
        assert_eq!(
            sub.body.as_ref().unwrap()["result"]["text"],
            "这是本地模型生成的周报正文内容。"
        );
        assert_eq!(sub.body.as_ref().unwrap()["epoch"], 1);

        // Simulate transient network failure and retry after backoff with SAME command_id.
        sim.runner
            .handle_bridge_error(&CallTag::Submit { key: key.clone() });
        sim.advance_secs(4);
        let (_, reqs) = sim.tick(true, true);
        let sub2 = reqs
            .iter()
            .find(|r| matches!(r.tag, CallTag::Submit { .. }))
            .expect("retry submit emitted");
        assert_eq!(
            sub2.body.as_ref().unwrap()["command_id"].as_str().unwrap(),
            cid1
        );

        sim.runner.handle_bridge_response(
            &CallTag::Submit { key: key.clone() },
            200,
            json!({"ok": true}),
        );
        assert_eq!(sim.runner.active_stage(), None);
    }

    #[test]
    fn cancel_or_epoch_change_aborts_local_run_without_submit() {
        let mut sim = Sim::new();
        let (key, _) = sim.start_running();

        sim.runner.handle_bridge_response(
            &CallTag::SyncGroup("g1".into()),
            200,
            snapshot("cancelled", 2, "failed"),
        );
        let (actions, reqs) = sim.tick(true, false);
        assert_eq!(actions.len(), 1);
        assert!(matches!(actions[0], CoordAction::AbortLocal { .. }));
        assert!(!reqs.iter().any(|r| matches!(r.tag, CallTag::Submit { .. })));

        sim.runner.local_aborted(&key);
        assert_eq!(sim.runner.active_stage(), None);
        let (_, reqs) = sim.tick(true, true);
        assert!(!reqs.iter().any(|r| matches!(r.tag, CallTag::Submit { .. })));
    }

    #[test]
    fn unchanged_group_version_skips_edge_function_sync_and_deleted_group_removed() {
        let mut sim = Sim::new();
        sim.start_running();
        sim.advance_secs(5);
        let (_, reqs) = sim.tick(true, false);
        let check = reqs
            .iter()
            .find(|r| matches!(&r.tag, CallTag::CheckGroup(g) if g == "g1"))
            .expect("version check due after 5s");
        assert!(
            check.path.starts_with("/rest/v1/groups"),
            "version check uses PostgREST directly"
        );
        sim.reply(
            &CallTag::CheckGroup("g1".into()),
            200,
            json!([{"last_seq": 1, "revision": 1}]),
        );
        let (_, reqs) = sim.tick(true, false);
        assert!(
            !reqs.iter().any(|r| matches!(&r.tag, CallTag::SyncGroup(_))),
            "unchanged version must not call group.sync"
        );
        // Version bump triggers one sync.
        sim.advance_secs(5);
        let (_, reqs) = sim.tick(true, false);
        assert!(reqs
            .iter()
            .any(|r| matches!(&r.tag, CallTag::CheckGroup(g) if g == "g1")));
        sim.reply(
            &CallTag::CheckGroup("g1".into()),
            200,
            json!([{"last_seq": 2, "revision": 2}]),
        );
        let (_, reqs) = sim.tick(true, false);
        assert!(
            reqs.iter()
                .any(|r| matches!(&r.tag, CallTag::SyncGroup(g) if g == "g1")),
            "version change triggers group.sync"
        );
        // 404 on group removes stale local snapshot.
        sim.runner.handle_bridge_response(
            &CallTag::CheckGroup("g1".into()),
            404,
            json!({"code": "GROUP_NOT_FOUND"}),
        );
        assert!(!sim.runner.groups.contains_key("g1"));
    }

    #[test]
    fn heartbeat_lease_loss_aborts_and_409_claim_cools_down() {
        let mut sim = Sim::new();
        let (key, _) = sim.start_running();

        sim.runner.handle_bridge_response(
            &CallTag::Heartbeat { key: key.clone() },
            409,
            json!({"code": "LEASE_LOST"}),
        );
        let (actions, _) = sim.tick(true, false);
        assert!(matches!(
            actions.as_slice(),
            [CoordAction::AbortLocal { .. }]
        ));

        // Fresh runner: claim 409 puts cooldown preventing hot-loop reclaims.
        let mut sim2 = Sim::new();
        sim2.tick(true, true);
        sim2.reply(&CallTag::FindDevice, 200, json!([{"id": "dev-uuid-1"}]));
        sim2.tick(true, true);
        sim2.reply(&CallTag::ListGroups, 200, json!([{"group_id": "g1"}]));
        sim2.tick(true, true);
        sim2.reply(
            &CallTag::CheckGroup("g1".into()),
            200,
            json!([{"last_seq": 1, "revision": 1}]),
        );
        sim2.tick(true, true);
        sim2.reply(
            &CallTag::SyncGroup("g1".into()),
            200,
            snapshot("queued", 1, "pending"),
        );
        let (_, reqs) = sim2.tick(true, true);
        let claim = reqs
            .iter()
            .find(|r| matches!(r.tag, CallTag::Claim { .. }))
            .unwrap();
        let ckey = match &claim.tag {
            CallTag::Claim { key } => key.clone(),
            _ => unreachable!(),
        };
        sim2.runner.handle_bridge_response(
            &CallTag::Claim { key: ckey },
            409,
            json!({"code": "NO_CLAIMABLE_STEP"}),
        );
        let (_, reqs) = sim2.tick(true, true);
        assert!(
            !reqs.iter().any(|r| matches!(r.tag, CallTag::Claim { .. })),
            "cooldown suppresses immediate re-claim"
        );
    }

    #[test]
    fn ignores_steps_owned_by_other_devices_and_unsatisfied_dependencies() {
        let mut sim = Sim::new();
        sim.tick(true, true);
        sim.reply(&CallTag::FindDevice, 200, json!([{"id": "dev-uuid-1"}]));
        sim.tick(true, true);
        sim.reply(&CallTag::ListGroups, 200, json!([{"group_id": "g1"}]));
        sim.tick(true, true);
        let mut snap = snapshot("queued", 1, "pending");
        snap["members"][0]["host_device_id"] = json!("other-device");
        sim.runner
            .handle_bridge_response(&CallTag::SyncGroup("g1".into()), 200, snap);
        let (_, reqs) = sim.tick(true, true);
        assert!(!reqs.iter().any(|r| matches!(r.tag, CallTag::Claim { .. })));

        // Same device, but dependency s0 not completed -> no claim.
        let mut snap2 = snapshot("queued", 1, "pending");
        let mut s2 = snap2["steps"][0].clone();
        s2["step_id"] = json!("s0");
        s2["status"] = json!("running");
        s2["depends_on"] = json!([]);
        snap2["steps"][0]["depends_on"] = json!(["s0"]);
        snap2["steps"].as_array_mut().unwrap().push(s2);
        sim.runner
            .handle_bridge_response(&CallTag::SyncGroup("g1".into()), 200, snap2.clone());
        let (_, reqs) = sim.tick(true, true);
        assert!(!reqs.iter().any(|r| matches!(r.tag, CallTag::Claim { .. })));
        // Once upstream s0 reaches 'submitted' (coordinator semantics), s1 becomes claimable.
        for row in snap2["steps"].as_array_mut().unwrap() {
            if row["step_id"] == "s0" {
                row["status"] = json!("submitted");
            }
        }
        sim.runner
            .handle_bridge_response(&CallTag::SyncGroup("g1".into()), 200, snap2);
        sim.advance_secs(20);
        let (_, reqs) = sim.tick(true, true);
        assert!(
            reqs.iter().any(|r| matches!(r.tag, CallTag::Claim { .. })),
            "submitted dependency satisfies deps"
        );
    }
}
