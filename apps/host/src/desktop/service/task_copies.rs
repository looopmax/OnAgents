//! Local, single-use review of the signed-in desktop's cloud task copies.
//! No scheduled erasure, retry on timeout, body download or caller-supplied origin.
use super::{
    BridgeTransport, ConversationAction, ConversationCommand, Sqlite, TaskCopyReview,
    TaskSyncPolicy,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::time::{Duration, Instant};
use tokio::sync::oneshot::{error::TryRecvError, Receiver};

const RPC: &str = "/rest/v1/rpc/onagents_task_copies";
const RECHECK: &str = "设备或副本信息已变化，请重新核对。";
const UNKNOWN: &str = "未能确认请求结果，请重新查看云端副本。";
const UNAVAILABLE: &str = "当前账号服务暂不支持查看或清理任务副本。";

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Counts {
    device_id: String,
    generation: String,
    sessions: u32,
    events: u32,
    deleted: bool,
}

struct Reviewed {
    policy: TaskSyncPolicy,
    counts: Counts,
    expires: Instant,
}

struct Pending {
    policy: TaskSyncPolicy,
    device: String,
    confirm: Option<Counts>,
    response: Receiver<Result<Value, String>>,
    expires: Instant,
}

#[derive(Default)]
pub(super) struct Copies {
    view: TaskCopyReview,
    reviewed: Option<Reviewed>,
    pending: Option<Pending>,
}

impl Copies {
    pub(super) fn busy(&self) -> bool {
        self.pending.is_some()
    }

    pub(super) fn snapshot(&self, db: &Sqlite) -> Result<TaskCopyReview, String> {
        Ok(TaskCopyReview {
            recheck_required: db.task_copy_unconfirmed()?,
            ..self.view.clone()
        })
    }

    pub(super) fn request(
        &mut self,
        op: &ConversationCommand,
        id: &str,
        db: &Sqlite,
        device: Option<&str>,
        transport: &dyn BridgeTransport,
    ) -> Result<(), String> {
        if self.busy() {
            return Err("正在核对本机云端副本，请稍等。".into());
        }
        let device = device
            .filter(|id| !id.is_empty())
            .ok_or("本机尚未连接账号服务，请稍后再试。")?;
        let policy = op.task_sync.as_ref().ok_or(RECHECK)?;
        if !op.thread.is_empty()
            || op.confirm_task_upload
            || policy.enabled
            || db.task_sync_policy()?.as_ref() != Some(policy)
        {
            return Err(RECHECK.into());
        }
        let confirm = match op.action() {
            ConversationAction::CheckTaskCopies if op.copy_review_id.is_empty() => None,
            ConversationAction::DeleteTaskCopies => {
                let review = self.reviewed.as_ref().ok_or(RECHECK)?;
                if review.expires <= Instant::now()
                    || review.policy != *policy
                    || op.copy_review_id.is_empty()
                    || op.copy_review_id != self.view.review_id
                    || review.counts.device_id != device
                {
                    return Err(RECHECK.into());
                }
                db.begin_task_copy_erasure(policy)?;
                Some(self.reviewed.take().ok_or(RECHECK)?.counts)
            }
            _ => return Err(RECHECK.into()),
        };
        *self = Self::default();
        let body = json!({"p_device_id": device, "p_confirm": confirm});
        self.view.request_id = id.to_owned();
        if let Some(response) = transport.send("POST", RPC, Some(body)) {
            self.pending = Some(Pending {
                device: device.to_owned(),
                policy: policy.clone(),
                confirm,
                response,
                expires: Instant::now() + Duration::from_secs(30),
            });
            self.view.pending = true;
        } else {
            self.view.error = UNKNOWN.into();
        }
        Ok(())
    }

    pub(super) fn poll(&mut self, db: &Sqlite, device: Option<&str>) {
        let now = Instant::now();
        if self
            .reviewed
            .as_ref()
            .is_some_and(|r| r.expires <= now || Some(r.counts.device_id.as_str()) != device)
        {
            self.reviewed = None;
            self.view.review_id.clear();
            self.view.error = RECHECK.into();
        }
        let Some(mut task) = self.pending.take() else {
            return;
        };
        let reply = match task.response.try_recv() {
            Err(TryRecvError::Empty) if now < task.expires && device == Some(&task.device) => {
                self.pending = Some(task);
                return;
            }
            Ok(Ok(value)) if device == Some(&task.device) => Ok(value),
            _ => Err(UNKNOWN),
        };
        self.view.pending = false;
        if let Err(error) = reply.and_then(|reply| self.record(db, task, reply)) {
            self.view.error = error.into();
        }
    }

    fn record(&mut self, db: &Sqlite, task: Pending, response: Value) -> Result<(), &'static str> {
        match response["http_status"].as_u64() {
            Some(200) => {}
            Some(404) => return Err(UNAVAILABLE),
            Some(401 | 403) => return Err("请确认当前账号和设备仍然有效。"),
            _ if response["data"]["code"] == "40001" => return Err(RECHECK),
            _ => return Err(UNKNOWN),
        }
        let counts: Counts =
            serde_json::from_value(response["data"].clone()).map_err(|_| UNKNOWN)?;
        if counts.device_id != task.device || counts.deleted != task.confirm.is_some() {
            return Err(RECHECK);
        }
        if let Some(old) = task.confirm {
            if old.sessions != counts.sessions
                || old.events != counts.events
                || old.generation == counts.generation
                || counts.generation == "initial"
            {
                return Err(RECHECK);
            }
        }
        let handle = db
            .reconcile_task_copies(&task.policy, &counts.generation)
            .map_err(|_| UNKNOWN)?;
        self.view.deleted = counts.deleted;
        self.view.sessions = counts.sessions;
        self.view.events = counts.events;
        if !counts.deleted && (counts.sessions > 0 || counts.events > 0) {
            self.reviewed = Some(Reviewed {
                policy: db.task_sync_policy().map_err(|_| UNKNOWN)?.ok_or(RECHECK)?,
                counts,
                expires: Instant::now() + Duration::from_secs(120),
            });
            self.view.review_id = handle;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;
    use tokio::sync::oneshot;

    #[derive(Default)]
    struct Transport {
        reply: RefCell<Option<oneshot::Sender<Result<Value, String>>>>,
        sent: RefCell<Vec<Value>>,
    }

    impl BridgeTransport for Transport {
        fn send(
            &self,
            method: &str,
            path: &str,
            body: Option<Value>,
        ) -> Option<Receiver<Result<Value, String>>> {
            assert_eq!((method, path), ("POST", RPC));
            let (tx, rx) = oneshot::channel();
            self.reply.replace(Some(tx));
            self.sent.borrow_mut().push(body.unwrap());
            Some(rx)
        }
    }

    impl Transport {
        fn respond(&self, code: u16, data: Value) {
            self.reply
                .take()
                .unwrap()
                .send(Ok(json!({"http_status":code,"data":data})))
                .unwrap();
        }
    }

    fn check(db: &Sqlite) -> ConversationCommand {
        ConversationCommand {
            action: ConversationAction::CheckTaskCopies.into(),
            task_sync: db.task_sync_policy().unwrap(),
            ..Default::default()
        }
    }

    fn counts() -> Value {
        json!({"device_id":"here","generation":"initial","sessions":2,"events":4,"deleted":false})
    }

    #[test]
    fn server_mismatch_or_timeout_never_enables_delete() {
        let dir = tempfile::tempdir().unwrap();
        let db = Sqlite::open(&dir.path().join("workspace.sqlite3")).unwrap();
        db.set_sync_scope("alice").unwrap();
        let mut state = Copies::default();
        let net = Transport::default();
        for (status, data) in [
            (404, json!({"message":"internal server details"})),
            (500, json!({"message":"internal server details"})),
            (200, json!({"sessions":2})),
            (
                200,
                json!({"device_id":"here","generation":"initial","sessions":-1,"events":0,"deleted":false}),
            ),
            (
                200,
                json!({"device_id":"here","generation":"initial","sessions":1,"events":0,"deleted":true}),
            ),
            (
                200,
                json!({"device_id":"elsewhere","generation":"initial","sessions":1,"events":0,"deleted":false}),
            ),
        ] {
            state
                .request(&check(&db), "look", &db, Some("here"), &net)
                .unwrap();
            net.respond(status, data);
            state.poll(&db, Some("here"));
            let view = state.snapshot(&db).unwrap();
            assert!(!view.pending && !view.error.is_empty() && view.review_id.is_empty());
            assert!(!view.error.contains("internal"));
        }
        state
            .request(&check(&db), "look", &db, Some("here"), &net)
            .unwrap();
        state.pending.as_mut().unwrap().expires = Instant::now();
        state.poll(&db, Some("here"));
        assert!(net.reply.borrow().as_ref().unwrap().is_closed());
        assert!(!state.view.error.is_empty());
        assert!(net
            .sent
            .borrow()
            .iter()
            .all(|body| body["p_confirm"].is_null()));
    }

    #[test]
    fn erasure_requires_a_current_local_review_and_is_never_retried() {
        let dir = tempfile::tempdir().unwrap();
        let db = Sqlite::open(&dir.path().join("workspace.sqlite3")).unwrap();
        db.set_sync_scope("alice").unwrap();
        let mut state = Copies::default();
        let net = Transport::default();
        let now = Some("here");
        let mut erase = check(&db);
        erase.set_action(ConversationAction::DeleteTaskCopies);
        for expire in [true, false] {
            state.request(&check(&db), "look", &db, now, &net).unwrap();
            assert!(state
                .request(&check(&db), "second", &db, now, &net)
                .is_err());
            net.respond(200, counts());
            state.poll(&db, now);
            assert!(state.request(&erase, "clear", &db, now, &net).is_err());
            erase.copy_review_id = state.view.review_id.clone();
            assert!(state
                .request(&erase, "clear", &db, Some("there"), &net)
                .is_err());
            if expire {
                state.reviewed.as_mut().unwrap().expires = Instant::now();
                assert!(state.request(&erase, "clear", &db, now, &net).is_err());
                state.poll(&db, now);
                assert!(state.view.review_id.is_empty());
            }
        }
        state.request(&erase, "clear", &db, now, &net).unwrap();
        assert!(db.task_copy_unconfirmed().unwrap());
        assert_eq!(net.sent.borrow().last().unwrap()["p_confirm"], counts());
        let mut wrong = counts();
        wrong["deleted"] = json!(true);
        wrong["generation"] = json!("1".repeat(32));
        wrong["events"] = json!(10);
        net.respond(200, wrong);
        state.poll(&db, now);
        assert!(!state.view.deleted && !state.view.error.is_empty());
        assert!(db.task_copy_unconfirmed().unwrap());
        assert!(state.request(&erase, "clear", &db, now, &net).is_err());
        assert_eq!(net.sent.borrow().len(), 3);
        state.request(&check(&db), "new", &db, now, &net).unwrap();
        net.respond(200, counts());
        state.poll(&db, now);
        assert!(!db.task_copy_unconfirmed().unwrap());
        assert!(!state.view.review_id.is_empty());
        assert!(state.request(&erase, "clear", &db, now, &net).is_err());
    }
}
