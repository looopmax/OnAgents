//! Model grants share only the account route with Harness management. Each
//! capability covers one fixed operation on the state reviewed by the owner.
use super::exchange::Route;
use super::*;
use ModelAction::*;
use ModelState::*;

pub const MODEL_KIND: &str = "device-models-v1";
const TTL: u32 = 300;
const ANSWER: &str = "models-reply";

#[derive(Clone, PartialEq, Message)]
struct Frame {
    #[prost(string, tag = "1")]
    id: String,
    #[prost(uint32, tag = "2")]
    until: u32,
    #[prost(message, optional, tag = "3")]
    command: Option<ModelCommand>,
    #[prost(message, optional, tag = "4")]
    report: Option<ModelReport>,
}

pub(in crate::conversations) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("CREATE TEMP TABLE model_grants(
      owner TEXT,local TEXT,peer TEXT,cert TEXT,scope INTEGER,expires INTEGER,token TEXT,revision INTEGER,
      PRIMARY KEY(owner,peer));
      CREATE TEMP TABLE model_results(
      owner TEXT,local TEXT,peer TEXT,cert TEXT,id TEXT,expires INTEGER,result BLOB,
      PRIMARY KEY(owner,peer));").map_err(db)?;
    clear(conn)
}

pub(in crate::conversations) fn clear(conn: &Connection) -> Result<(), String> {
    conn.execute_batch("DELETE FROM model_grants; DELETE FROM model_results;")
        .map_err(db)?;
    conn.execute("DELETE FROM chat_outbox WHERE kind=?", [MODEL_KIND])
        .map_err(db)?;
    Ok(())
}

fn state(s: ModelState) -> ModelReport {
    ModelReport {
        state: s.into(),
        ..Default::default()
    }
}
fn change(a: ModelAction) -> bool {
    matches!(a, ModelInstall | ModelUseLocal | ModelUseApi | ModelStop)
}
fn valid(op: &ModelCommand, host: bool) -> bool {
    if ModelAction::try_from(op.action).is_err() || ModelAction::try_from(op.scope).is_err() {
        return false;
    }
    let action = op.action();
    if op.confirmed != (action == ModelAllow || change(action)) {
        return false;
    }
    if action == ModelPoll {
        return key(&op.request_id) && op.token.is_empty() && op.scope() == ModelNone;
    }
    if !op.request_id.is_empty() {
        return false;
    }
    if change(action) {
        return key(&op.token) && op.scope() == ModelNone;
    }
    if action == ModelAllow && change(op.scope()) {
        return host && key(&op.token);
    }
    if !op.token.is_empty() {
        return false;
    }
    if action == ModelAllow {
        return host && op.scope() == ModelRead;
    }
    op.scope() == ModelNone
        && (action == ModelRead || (host && matches!(action, ModelAccess | ModelRevoke)))
}

struct Grant {
    scope: ModelAction,
    seconds: u32,
    token: String,
    revision: i64,
}

impl Route<'_> {
    fn model_grant(&self, conn: &Connection) -> Result<Option<Grant>, String> {
        let grant = conn
            .query_row(
                "SELECT scope,expires,token,revision FROM model_grants
            WHERE owner=? AND local=? AND peer=? AND cert=?",
                self.keys(),
                |r| {
                    Ok(Grant {
                        scope: ModelAction::try_from(r.get::<_, i32>(0)?).unwrap_or(ModelNone),
                        seconds: r.get::<_, u32>(1)?.saturating_sub(now()),
                        token: r.get(2)?,
                        revision: r.get(3)?,
                    })
                },
            )
            .optional()
            .map_err(db)?;
        Ok(grant.filter(|g| (1..=TTL).contains(&g.seconds)))
    }
    fn model_access(&self, conn: &Connection) -> Result<ModelReport, String> {
        let mut result = state(ModelAllowed);
        if let Some(g) = self.model_grant(conn)? {
            result.scope = g.scope.into();
            result.seconds = g.seconds;
        }
        Ok(result)
    }
    fn revoke_model(&self, conn: &Connection) -> Result<(), String> {
        conn.execute(
            "DELETE FROM model_grants WHERE owner=? AND peer=?",
            params![self.owner, self.peer],
        )
        .map_err(db)?;
        conn.execute(
            "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request=?",
            params![self.owner, self.peer, MODEL_KIND, ANSWER],
        )
        .map_err(db)?;
        Ok(())
    }
    fn model_poll(&self, conn: &Connection, id: &str) -> Result<ModelReport, String> {
        let row:Option<(u32,Vec<u8>)>=conn.query_row(
            "SELECT expires,result FROM model_results WHERE owner=? AND local=? AND peer=? AND cert=? AND id=?",
            params![self.owner,self.local,self.peer,self.cert,id],|r|Ok((r.get(0)?,r.get(1)?))).optional().map_err(db)?;
        let mut report = match row {
            Some((end, body)) if (1..=REQUEST_TTL).contains(&end.saturating_sub(now())) => {
                ModelReport::decode(body.as_slice()).map_err(|_| DB)?
            }
            _ => state(ModelExpired),
        };
        report.request_id = id.into();
        Ok(report)
    }
}

impl ConversationStore {
    /// None for iOS: it can query a peer but never mint permissions or execute.
    pub fn manage_models(
        &mut self,
        op: &ModelCommand,
        id: &str,
        digest: &[u8; 32],
        dir: &AccountDirectory,
        revision: Option<i64>,
    ) -> Result<ModelReport, String> {
        if !key(id) || !valid(op, revision.is_some()) {
            return Err(INVALID.into());
        }
        let action = op.action();
        let route = Route::new(
            &op.owner,
            dir,
            &op.device_id,
            &op.host_id,
            matches!(action, ModelAccess | ModelRevoke),
        )?;
        let tx = self.conn.transaction().map_err(db)?;
        if action == ModelAccess {
            let mut report = route.model_access(&tx)?;
            report.token = format!("review-{}", revision.ok_or(INVALID)?);
            return Ok(report);
        }
        if action == ModelAllow
            && change(op.scope())
            && op.token != format!("review-{}", revision.ok_or(INVALID)?)
        {
            return Ok(state(ModelChanged));
        }
        if action == ModelPoll {
            return route.model_poll(&tx, &op.request_id);
        }
        let inserted = tx
            .execute(
                "INSERT OR IGNORE INTO chat_receipts(owner,id,digest) VALUES(?,?,?)",
                params![op.owner, id, digest],
            )
            .map_err(db)?;
        let access = matches!(action, ModelAllow | ModelRevoke);
        if inserted == 0 {
            let previous: Vec<u8> = tx
                .query_row(
                    "SELECT digest FROM chat_receipts WHERE owner=? AND id=?",
                    params![op.owner, id],
                    |r| r.get(0),
                )
                .map_err(db)?;
            if previous != digest {
                return Err(INVALID.into());
            }
        } else if access {
            route.revoke_model(&tx)?;
            if action == ModelAllow {
                tx.execute(
                    "INSERT INTO model_grants VALUES(?,?,?,?,?,?,lower(hex(randomblob(16))),?)",
                    params![
                        op.owner,
                        route.local,
                        route.peer,
                        route.cert,
                        op.scope,
                        now().saturating_add(TTL),
                        revision
                    ],
                )
                .map_err(db)?;
            }
        } else {
            let mut command = op.clone();
            command.owner.clear();
            command.device_id.clear();
            command.host_id.clear();
            let frame = Frame {
                id: id.into(),
                until: now().saturating_add(REQUEST_TTL),
                command: Some(command),
                report: None,
            };
            tx.execute("DELETE FROM model_results WHERE expires<=?", [now()])
                .map_err(db)?;
            tx.execute(
                "INSERT OR REPLACE INTO model_results VALUES(?,?,?,?,?,?,?)",
                params![
                    op.owner,
                    route.local,
                    route.peer,
                    route.cert,
                    id,
                    frame.until,
                    state(ModelPending).encode_to_vec()
                ],
            )
            .map_err(db)?;
            remote::enqueue(
                &tx,
                &op.owner,
                route.peer,
                id,
                MODEL_KIND,
                &frame.encode_to_vec(),
            )?;
        }
        let mut result = if access {
            route.model_access(&tx)?
        } else {
            route.model_poll(&tx, id)?
        };
        if access {
            result.token = format!("review-{}", revision.ok_or(INVALID)?);
        }
        tx.commit().map_err(db)?;
        Ok(result)
    }

    /// Called after account authentication. Consume before dispatch, including
    /// failed work: a retry after a crash must not stop another generation.
    pub fn receive_models(
        &mut self,
        owner: &str,
        dir: &AccountDirectory,
        peer: &str,
        body: &[u8],
        revision: Option<i64>,
    ) -> Result<Option<ModelPermit>, String> {
        let Some(device) = dir.devices.iter().find(|d| d.id == peer) else {
            return Ok(None);
        };
        let Ok(route) = Route::new(owner, dir, peer, &device.host_id, false) else {
            return Ok(None);
        };
        if body.len() > 1024 {
            return Ok(None);
        }
        let Ok(mut frame) = Frame::decode(body) else {
            return Ok(None);
        };
        if frame.encode_to_vec() != body
            || !key(&frame.id)
            || !(1..=REQUEST_TTL).contains(&frame.until.saturating_sub(now()))
        {
            return Ok(None);
        }
        let tx = self.conn.transaction().map_err(db)?;
        if let Some(report) = frame.report.take() {
            if frame.command.is_none()
                && safe(&report)
                && route.model_poll(&tx, &frame.id)?.state() == ModelPending
            {
                tx.execute("UPDATE model_results SET result=? WHERE owner=? AND peer=? AND id=? AND expires=?",
                 params![report.encode_to_vec(),owner,peer,frame.id,frame.until]).map_err(db)?;
            }
            tx.commit().map_err(db)?;
            return Ok(None);
        }
        let (Some(op), Some(current)) = (frame.command.take(), revision) else {
            return Ok(None);
        };
        let action = op.action();
        if !op.owner.is_empty()
            || !op.device_id.is_empty()
            || !op.host_id.is_empty()
            || !valid(&op, false)
            || !(action == ModelRead || change(action))
        {
            return Ok(None);
        }
        let mut permit = ModelPermit {
            owner: owner.into(),
            peer: peer.into(),
            frame,
            action,
            report: state(ModelDenied),
        };
        if let Some(g) = route.model_grant(&tx)? {
            if action == ModelRead {
                permit.report = ModelReport {
                    scope: g.scope.into(),
                    seconds: g.seconds,
                    token: g.token,
                    ..state(ModelAllowed)
                };
            } else if action == g.scope && op.token == g.token {
                // Retain read-only progress until the original deadline. Only
                // the approved update is single-use; refreshes never renew it.
                tx.execute("UPDATE model_grants SET scope=?,token=lower(hex(randomblob(16))) WHERE owner=? AND peer=?",
                    params![i32::from(ModelRead),owner,peer]).map_err(db)?;
                permit.report = state(if current == g.revision {
                    ModelApplied
                } else {
                    ModelChanged
                });
            }
        }
        tx.commit().map_err(db)?;
        Ok(Some(permit))
    }
    pub fn answer_models(
        &mut self,
        mut permit: ModelPermit,
        snapshot: ModelReport,
    ) -> Result<(), String> {
        if permit.report.state() == ModelAllowed {
            permit.report = ModelReport {
                scope: permit.report.scope,
                seconds: permit.report.seconds,
                token: permit.report.token,
                ..snapshot
            };
        } else if permit.report.state() == ModelApplied {
            permit.report = state(snapshot.state());
        }
        if !safe(&permit.report) {
            return Err(INVALID.into());
        }
        permit.frame.report = Some(permit.report);
        remote::enqueue(
            &self.conn,
            &permit.owner,
            &permit.peer,
            ANSWER,
            MODEL_KIND,
            &permit.frame.encode_to_vec(),
        )
    }
}

fn safe(report: &ModelReport) -> bool {
    match report.state() {
        ModelAllowed => {
            report.request_id.is_empty()
                && key(&report.token)
                && (1..=TTL).contains(&report.seconds)
                && (report.scope() == ModelRead || change(report.scope()))
                && InstallStage::try_from(report.stage).is_ok()
                && report.received <= report.size
                && report.recent_calls <= 512
                && report.missing_usage <= report.recent_calls
                && (report.usage_ready
                    || (report.recent_calls == 0
                        && report.input_tokens == 0
                        && report.output_tokens == 0))
                && (!report.installing || report.size > 0)
        }
        ModelApplied | ModelDenied | ModelFailed | ModelChanged => report == &state(report.state()),
        _ => false,
    }
}

pub struct ModelPermit {
    owner: String,
    peer: String,
    frame: Frame,
    action: ModelAction,
    report: ModelReport,
}
impl ModelPermit {
    pub fn authorized(&self) -> Option<ModelAction> {
        matches!(self.report.state(), ModelAllowed | ModelApplied).then_some(self.action)
    }
}
