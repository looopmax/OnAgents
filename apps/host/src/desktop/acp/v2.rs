//! ACP v2 acknowledges insertion separately from inference. Session ownership,
//! replay and idempotency last for this connection, never the signed-in app.
use super::{prompt_text, remember, Backend, MAX_SESSIONS};
use agent_client_protocol::{
    schema::ProtocolVersion,
    v2::{schema as s, ConnectionTo, Responder},
    Agent, Client, ConnectTo, Error, Result,
};
use onagents_core::wire::ChatMessage;
use std::{
    cmp::Reverse,
    collections::{HashMap, VecDeque},
    path::Path,
    sync::{Arc, Mutex},
};
use tokio::sync::oneshot;

type Link = ConnectionTo<Client>;
type Reply = Responder<s::PromptResponse>;

/// Requests held during a turn have no message ID yet. Retries share one
/// insertion and are cancelled together if the session closes first.
struct Pending {
    request: s::PromptRequest,
    text: String,
    replies: Vec<Reply>,
}

struct Session {
    cwd: s::AbsolutePath,
    open: bool,
    touched: u64,
    active: Option<(u64, oneshot::Sender<()>)>,
    queue: VecDeque<Pending>,
    keys: HashMap<s::IdempotencyKey, s::MessageId>,
    transcript: Vec<s::SessionUpdate>,
    history: Vec<ChatMessage>,
}

#[derive(Default)]
struct Book {
    initialized: bool,
    sessions: HashMap<s::SessionId, Session>,
    sequence: u64,
}

#[derive(Clone)]
struct Service {
    backend: Backend,
    book: Arc<Mutex<Book>>,
}

fn send(link: &Link, id: &s::SessionId, update: s::SessionUpdate) -> Result<()> {
    link.send_notification(s::UpdateSessionNotification::new(id.clone(), update))
}

fn status(active: bool, reason: Option<s::StopReason>) -> s::SessionUpdate {
    s::SessionUpdate::StateUpdate(if active {
        s::StateUpdate::Running(s::RunningStateUpdate::new())
    } else {
        s::StateUpdate::Idle(s::IdleStateUpdate::new().stop_reason(reason))
    })
}

fn missing(id: &s::SessionId) -> Error {
    s::Error::session_not_found(id.clone()).into()
}

fn absolute(cwd: &s::AbsolutePath) -> bool {
    let path: &Path = cwd.as_ref();
    path.is_absolute() && !path.as_os_str().as_encoded_bytes().contains(&0)
}

impl Service {
    fn new_session(&self, req: s::NewSessionRequest) -> Result<s::NewSessionResponse> {
        if !absolute(&req.cwd)
            || !req.additional_directories.is_empty()
            || !req.mcp_servers.is_empty()
            || req.system_prompt.is_some()
            || !req.config_options.is_empty()
        {
            return Err(Error::invalid_params());
        }
        let mut book = self.book.lock().unwrap();
        if !book.initialized {
            return Err(Error::invalid_request());
        }
        if book.sessions.len() >= MAX_SESSIONS {
            return Err(Error::internal_error().data("Connection session limit reached"));
        }
        book.sequence += 1;
        let id = s::SessionId::new(self.backend.session_id());
        let session = Session {
            cwd: req.cwd,
            open: true,
            touched: book.sequence,
            active: None,
            queue: VecDeque::new(),
            keys: HashMap::new(),
            transcript: Vec::new(),
            history: Vec::new(),
        };
        book.sessions.insert(id.clone(), session);
        Ok(s::NewSessionResponse::new(id))
    }

    fn list(&self, req: s::ListSessionsRequest) -> Result<s::ListSessionsResponse> {
        if req.cursor.is_some() || req.cwd.as_ref().is_some_and(|cwd| !absolute(cwd)) {
            return Err(Error::invalid_params());
        }
        let book = self.book.lock().unwrap();
        let mut items: Vec<_> = book
            .sessions
            .iter()
            .filter(|(_, session)| req.cwd.as_ref().is_none_or(|cwd| *cwd == session.cwd))
            .collect();
        items.sort_unstable_by_key(|(_, session)| Reverse(session.touched));
        Ok(s::ListSessionsResponse::new(
            items
                .into_iter()
                .map(|(id, session)| s::SessionInfo::new(id.clone(), session.cwd.clone()))
                .collect::<Vec<_>>(),
        ))
    }

    fn resume(
        &self,
        req: s::ResumeSessionRequest,
        link: &Link,
    ) -> Result<s::ResumeSessionResponse> {
        let mut book = self.book.lock().unwrap();
        let id = &req.session_id;
        let session = book.sessions.get_mut(id).ok_or_else(|| missing(id))?;
        if req.cwd != session.cwd
            || !req.additional_directories.is_empty()
            || !req.mcp_servers.is_empty()
            || req.system_prompt.is_some()
            || !req.config_options.is_empty()
            || !matches!(req.replay_from, None | Some(s::ReplayFrom::Start(_)))
        {
            return Err(Error::invalid_params());
        }
        session.open = true;
        if req.replay_from.is_some() {
            for update in &session.transcript {
                send(link, id, update.clone())?;
            }
            send(
                link,
                id,
                s::SessionUpdate::ReplayComplete(s::ReplayComplete::new()),
            )?;
        }
        send(link, id, status(session.active.is_some(), None))?;
        Ok(s::ResumeSessionResponse::new())
    }

    fn prompt(&self, req: s::PromptRequest, reply: Reply, link: &Link) -> Result<()> {
        let mut book = self.book.lock().unwrap();
        let id = req.session_id.clone();
        let Some(session) = book.sessions.get_mut(&id).filter(|s| s.open) else {
            return reply.respond_with_error(missing(&id));
        };
        if let Some(key) = &req.idempotency_key {
            if let Some(message) = session.keys.get(key) {
                return reply.respond(s::PromptResponse::new(message.clone()));
            }
            if let Some(pending) = session
                .queue
                .iter_mut()
                .find(|p| p.request.idempotency_key.as_ref() == Some(key))
            {
                if pending.replies.len() >= 16 {
                    return reply.respond_with_error(
                        Error::internal_error().data("Too many pending retries"),
                    );
                }
                pending.replies.push(reply);
                return Ok(());
            }
        }
        let text = match prompt_text(&serde_json::to_value(&req.prompt)?) {
            Ok(text) => text,
            Err(error) => return reply.respond_with_error(error),
        };
        // Bound outstanding requests and user-controlled replay metadata.
        // Never evict a receipt and then insert a duplicate in the same session.
        if session.queue.len() >= 16 || session.transcript.len() + session.queue.len() * 2 >= 256 {
            return reply.respond_with_error(Error::internal_error().data("Session limit reached"));
        }
        if serde_json::to_vec(&req.prompt)?.len() > 32 * 1024 {
            return reply.respond_with_error(Error::invalid_params());
        }
        session.queue.push_back(Pending {
            request: req,
            text,
            replies: vec![reply],
        });
        self.start_next(&mut book, &id, link)
    }

    /// Called with the book locked. No lock is held while the model runs.
    fn start_next(&self, book: &mut Book, id: &s::SessionId, link: &Link) -> Result<()> {
        let session = book.sessions.get_mut(id).ok_or_else(|| missing(id))?;
        if !session.open || session.active.is_some() {
            return Ok(());
        }
        while let Some(pending) = session.queue.pop_front() {
            // ACP v2 treats pending retries with one key as one submission.
            // Cancelling any retry before insertion cancels all of its replies.
            if pending
                .replies
                .iter()
                .any(|r| r.cancellation().is_cancelled())
            {
                for reply in pending.replies {
                    reply.respond_with_error(Error::request_cancelled())?;
                }
                continue;
            }
            book.sequence += 1;
            let turn = book.sequence;
            session.touched = turn;
            let message_id = s::MessageId::new(format!("user-{turn}"));
            if let Some(key) = pending.request.idempotency_key {
                session.keys.insert(key, message_id.clone());
            }
            for reply in pending.replies {
                reply.respond(s::PromptResponse::new(message_id.clone()))?;
            }
            let message = s::SessionUpdate::UserMessage(
                s::UserMessage::new(message_id).content(pending.request.prompt),
            );
            send(link, id, message.clone())?;
            session.transcript.push(message);
            let (cancel, stopped) = oneshot::channel();
            session.active = Some((turn, cancel));
            send(link, id, status(true, None))?;
            let service = self.clone();
            let output = link.clone();
            let session_id = id.clone();
            let history = session.history.clone();
            let text = pending.text;
            return link.spawn(async move {
                let result = tokio::select! {
                    biased;
                    _ = stopped => return Ok(()),
                    answer = service.backend.infer(session_id.0.as_ref(), &history, &text) => answer,
                };
                service.finish(&session_id, turn, text, result, &output)
            });
        }
        Ok(())
    }

    fn finish(
        &self,
        id: &s::SessionId,
        turn: u64,
        text: String,
        answer: Result<String>,
        link: &Link,
    ) -> Result<()> {
        let mut book = self.book.lock().unwrap();
        let session = book.sessions.get_mut(id).ok_or_else(|| missing(id))?;
        // A cancellation or a close can win immediately before this lock.
        if session.active.as_ref().is_none_or(|(n, _)| *n != turn) {
            return Ok(());
        }
        session.active = None;
        let reason = match answer {
            Ok(answer) => {
                let mid = s::MessageId::new(format!("agent-{turn}"));
                let content = s::ContentBlock::from(answer.clone());
                send(
                    link,
                    id,
                    s::SessionUpdate::AgentMessageChunk(s::ContentChunk::new(
                        content.clone(),
                        mid.clone(),
                    )),
                )?;
                let complete = s::SessionUpdate::AgentMessage(
                    s::AgentMessage::new(mid).content(vec![content]),
                );
                send(link, id, complete.clone())?;
                session.transcript.push(complete);
                remember(&mut session.history, text, answer);
                s::StopReason::EndTurn
            }
            Err(_) => s::StopReason::Error(
                s::ErrorStopReason::new().error(
                    s::Error::internal_error()
                        .data("The configured model could not complete this prompt"),
                ),
            ),
        };
        send(link, id, status(false, Some(reason)))?;
        self.start_next(&mut book, id, link)
    }

    fn stop(&self, id: &s::SessionId, close: bool, link: &Link) -> Result<()> {
        let mut book = self.book.lock().unwrap();
        let Some(session) = book.sessions.get_mut(id) else {
            return Ok(());
        };
        if close {
            session.open = false;
        }
        for pending in session.queue.drain(..) {
            for reply in pending.replies {
                reply.respond_with_error(Error::request_cancelled())?;
            }
        }
        if let Some((_, cancel)) = session.active.take() {
            let _ = cancel.send(());
            send(link, id, status(false, Some(s::StopReason::Cancelled)))?;
        }
        Ok(())
    }
}

pub(super) fn builder(backend: Backend) -> impl ConnectTo<Client> {
    let profile = backend.profile();
    let service = Service {
        backend,
        book: Arc::default(),
    };
    let init = service.clone();
    let create = service.clone();
    let list = service.clone();
    let resume = service.clone();
    let prompt = service.clone();
    let close = service.clone();
    Agent
        .v2()
        .on_receive_request(
            async move |_: s::InitializeRequest, reply, _link| {
                let mut book = init.book.lock().unwrap();
                if book.initialized {
                    return reply.respond_with_error(Error::invalid_request());
                }
                book.initialized = true;
                reply.respond(
                    s::InitializeResponse::new(
                        ProtocolVersion::V2,
                        s::Implementation::new(profile.name.clone(), profile.version.clone())
                            .title(profile.title.clone()),
                    )
                    .capabilities(
                        s::AgentCapabilities::new().session(s::SessionCapabilities::new()),
                    ),
                )
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |req: s::NewSessionRequest, reply, link| {
                let session = match create.new_session(req) {
                    Ok(session) => session,
                    Err(e) => return reply.respond_with_error(e),
                };
                let id = session.session_id.clone();
                reply.respond(session)?;
                send(&link, &id, status(false, None))
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |req: s::ListSessionsRequest, reply, _link| {
                reply.respond_with_result(list.list(req))
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |req: s::ResumeSessionRequest, reply, link| {
                reply.respond_with_result(resume.resume(req, &link))
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |req: s::CloseSessionRequest, reply, link| {
                close.stop(&req.session_id, true, &link)?;
                reply.respond(s::CloseSessionResponse::new())
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |req: s::PromptRequest, reply, link| prompt.prompt(req, reply, &link),
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_notification(
            async move |req: s::CancelSessionNotification, link| {
                service.stop(&req.session_id, false, &link)
            },
            agent_client_protocol::on_receive_notification!(),
        )
}
