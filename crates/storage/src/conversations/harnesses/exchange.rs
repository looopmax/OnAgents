//! Short-lived management capabilities, separate from read-only inspection.
//! A grant binds both device ids, the controller certificate and this login.
use super::*;

#[derive(Clone, PartialEq, Message)]
struct Packet {
    #[prost(string, tag = "1")]
    id: String,
    #[prost(uint32, tag = "2")]
    deadline: u32,
    #[prost(message, optional, tag = "3")]
    op: Option<HarnessCommand>,
    #[prost(message, optional, tag = "4")]
    answer: Option<HarnessDirectory>,
}

type Params<'a> = (&'a str, &'a str, &'a str, &'a str);
pub(super) struct Route<'a> {
    pub(super) owner: &'a str,
    pub(super) local: &'a str,
    pub(super) peer: &'a str,
    pub(super) cert: &'a str,
}
const GRANT_SECONDS: u32 = 300;
const ANSWER: &str = "harness-reply";

pub(super) fn initialize(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "CREATE TEMP TABLE harness_grants(
        owner TEXT,local TEXT,peer TEXT,cert TEXT,token TEXT,expires INTEGER,
        PRIMARY KEY(owner,peer));
       CREATE TEMP TABLE harness_results(
        owner TEXT,local TEXT,peer TEXT,cert TEXT,id TEXT,expires INTEGER,answer BLOB,
        PRIMARY KEY(owner,peer));
       CREATE TEMP TABLE harness_seen(
        owner TEXT,peer TEXT,id TEXT,expires INTEGER,PRIMARY KEY(owner,peer,id));",
    )
    .map_err(db)?;
    clear(conn)
}

pub(super) fn clear(conn: &Connection) -> Result<(), String> {
    conn.execute_batch(
        "DELETE FROM harness_grants; DELETE FROM harness_results; DELETE FROM harness_seen;",
    )
    .map_err(db)?;
    conn.execute("DELETE FROM chat_outbox WHERE kind=?", [HARNESS_KIND])
        .map_err(db)?;
    Ok(())
}

fn empty(state: HarnessState) -> HarnessDirectory {
    HarnessDirectory {
        state: state.into(),
        ..Default::default()
    }
}

fn safe_answer(r: &HarnessDirectory) -> bool {
    r.installable.is_empty()
        && r.request_id.is_empty()
        && match r.state() {
            HarnessReady => {
                r.revision != 0
                    && key(&r.grant)
                    && (1..=GRANT_SECONDS).contains(&r.seconds)
                    && (1..=8).contains(&r.entries.len())
                    && r.agents.len() <= 64
                    && r.entries.iter().all(|e| {
                        (e.id == INTERNAL || external(&e.id))
                            && e.service.as_ref().is_some_and(|svc| {
                                svc.transport == "stdio"
                                    && svc.encoded_len() <= 768
                                    && matches!(svc.protocol_version, 1 | 2)
                                    && (svc.title.is_empty() || valid_name(&svc.title))
                                    && valid_name(&svc.name)
                                    && (svc.version.is_empty() || valid_name(&svc.version))
                            })
                    })
                    && r.agents.iter().all(|a| {
                        a.listed
                            && key(&a.id)
                            && valid_name(&a.name)
                            && a.avatar <= 4
                            && r.entries.iter().any(|e| e.id == a.harness_id)
                    })
            }
            HarnessDenied | HarnessStale | HarnessBusy | HarnessUnavailable => {
                r == &empty(r.state())
            }
            _ => false,
        }
}

impl<'a> Route<'a> {
    pub(super) fn new(
        owner: &'a str,
        dir: &'a AccountDirectory,
        peer: &'a str,
        cert: &'a str,
        offline: bool,
    ) -> Result<Self, String> {
        let local = &dir.local_device_id;
        if !key(owner)
            || !key(peer)
            || local == peer
            || cert.len() != 64
            || !cert.bytes().all(|b| b.is_ascii_hexdigit())
            || (!offline
                && (!key(local)
                    || !dir.ready
                    || dir.sync_paused
                    || !dir
                        .devices
                        .iter()
                        .any(|p| p.id == peer && p.host_id == cert && p.online)))
        {
            return Err(OFFLINE.into());
        }
        Ok(Self {
            owner,
            local,
            peer,
            cert,
        })
    }

    pub(super) fn keys(&self) -> Params<'_> {
        (self.owner, self.local, self.peer, self.cert)
    }

    fn current(&self, conn: &Connection) -> Result<Option<(String, u32)>, String> {
        let pair:Option<(String,u32)>=conn.query_row(
           "SELECT token,expires FROM harness_grants WHERE owner=? AND local=? AND peer=? AND cert=?",self.keys(),
           |r|Ok((r.get(0)?,r.get(1)?))).optional().map_err(db)?;
        Ok(pair.and_then(|(id, end)| {
            let left = end.saturating_sub(now());
            (1..=GRANT_SECONDS).contains(&left).then_some((id, left))
        }))
    }
    pub(super) fn access(&self, conn: &Connection) -> Result<HarnessDirectory, String> {
        Ok(HarnessDirectory {
            seconds: self.current(conn)?.map_or(0, |s| s.1),
            ..empty(HarnessReady)
        })
    }
    pub(super) fn control(
        &self,
        conn: &Connection,
        action: HarnessAction,
        request: &str,
    ) -> Result<HarnessDirectory, String> {
        if action != HarnessAccess {
            conn.execute(
                "DELETE FROM harness_grants WHERE owner=? AND peer=?",
                params![self.owner, self.peer],
            )
            .map_err(db)?;
            conn.execute(
                "DELETE FROM chat_outbox WHERE owner=? AND peer=? AND kind=? AND request=?",
                params![self.owner, self.peer, HARNESS_KIND, ANSWER],
            )
            .map_err(db)?;
            if action == HarnessGrant {
                conn.execute(
                    "INSERT INTO harness_grants VALUES(?,?,?,?,?,?)",
                    params![
                        self.owner,
                        self.local,
                        self.peer,
                        self.cert,
                        request,
                        now().saturating_add(GRANT_SECONDS)
                    ],
                )
                .map_err(db)?;
            }
        }
        self.access(conn)
    }
    pub(super) fn poll(&self, conn: &Connection, id: &str) -> Result<HarnessDirectory, String> {
        let row:Option<(u32,Vec<u8>)>=conn.query_row(
            "SELECT expires,answer FROM harness_results WHERE owner=? AND local=? AND peer=? AND cert=? AND id=?",
            params![self.owner,self.local,self.peer,self.cert,id],|r|Ok((r.get(0)?,r.get(1)?))).optional().map_err(db)?;
        let left = row.as_ref().map_or(0, |(end, _)| end.saturating_sub(now()));
        let mut result = match row {
            Some((_, bytes)) if (1..=REQUEST_TTL).contains(&left) => {
                HarnessDirectory::decode(bytes.as_slice()).map_err(|_| DB)?
            }
            _ => empty(HarnessExpired),
        };
        result.request_id = id.into();
        Ok(result)
    }
    pub(super) fn request(
        &self,
        conn: &Connection,
        op: &HarnessCommand,
        id: &str,
    ) -> Result<HarnessDirectory, String> {
        let mut clean = op.clone();
        clean.owner.clear();
        clean.device_id.clear();
        clean.host_id.clear();
        let packet = Packet {
            id: id.into(),
            deadline: now().saturating_add(REQUEST_TTL),
            op: Some(clean),
            answer: None,
        };
        let pending = empty(HarnessPending);
        conn.execute(
            "INSERT OR REPLACE INTO harness_results VALUES(?,?,?,?,?,?,?)",
            params![
                self.owner,
                self.local,
                self.peer,
                self.cert,
                id,
                packet.deadline,
                pending.encode_to_vec()
            ],
        )
        .map_err(db)?;
        remote::enqueue(
            conn,
            self.owner,
            self.peer,
            id,
            HARNESS_KIND,
            &packet.encode_to_vec(),
        )?;
        self.poll(conn, id)
    }

    pub(super) fn receive(
        &self,
        conn: &Connection,
        body: &[u8],
        ctx: Option<&HarnessContext>,
    ) -> Result<Option<String>, String> {
        if body.len() > 24 * 1024 {
            return Ok(None);
        }
        let Ok(mut packet) = Packet::decode(body) else {
            return Ok(None);
        };
        if !key(&packet.id) || !(1..=REQUEST_TTL).contains(&packet.deadline.saturating_sub(now())) {
            return Ok(None);
        }
        if let Some(answer) = packet.answer.take() {
            if packet.op.is_none()
                && safe_answer(&answer)
                && self.poll(conn, &packet.id)?.state() == HarnessPending
            {
                conn.execute(
                    "UPDATE harness_results SET answer=? WHERE owner=? AND peer=? AND id=?",
                    params![answer.encode_to_vec(), self.owner, self.peer, packet.id],
                )
                .map_err(db)?;
            }
            return Ok(None);
        }
        let Some(mut op) = packet.op.take() else {
            return Ok(None);
        };
        if !op.owner.is_empty()
            || !op.device_id.is_empty()
            || !op.host_id.is_empty()
            || !valid_change(&op, true)
        {
            return Ok(None);
        }
        conn.execute("DELETE FROM harness_seen WHERE expires<=?", [now()])
            .map_err(db)?;
        if conn
            .execute(
                "INSERT OR IGNORE INTO harness_seen VALUES(?,?,?,?)",
                params![self.owner, self.peer, packet.id, packet.deadline],
            )
            .map_err(db)?
            == 0
        {
            return Ok(None);
        }
        let mut answer = empty(HarnessDenied);
        let mut stop = None;
        if let (Some(context), Some((token, seconds))) = (ctx, self.current(conn)?) {
            if op.action() == HarnessList || op.grant == token {
                op.owner = self.owner.into();
                answer = registry::execute(conn, &op, context, Some(&token))?;
                if answer.state() == HarnessReady {
                    answer.seconds = seconds;
                    answer.grant = token;
                    if matches!(op.action(), HarnessPause | HarnessRemove) {
                        stop = Some(op.harness_id);
                    }
                }
            }
        }
        if !safe_answer(&answer) {
            return Err(INVALID.into());
        }
        packet.answer = Some(answer);
        remote::enqueue(
            conn,
            self.owner,
            self.peer,
            ANSWER,
            HARNESS_KIND,
            &packet.encode_to_vec(),
        )?;
        Ok(stop)
    }
}
