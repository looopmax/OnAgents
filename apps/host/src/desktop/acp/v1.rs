//! A v1 connection owns its sessions and one cancellable foreground turn.
use super::{prompt_text, remember, Backend, MAX_SESSIONS};
use agent_client_protocol::{
    schema::ProtocolVersion,
    v1::{
        schema::{
            AgentCapabilities, CancelNotification, ContentBlock, ContentChunk, Implementation,
            InitializeRequest, InitializeResponse, NewSessionRequest, NewSessionResponse,
            PromptRequest, PromptResponse, SessionId, SessionNotification, SessionUpdate,
            StopReason, TextContent,
        },
        ConnectionTo, Responder,
    },
    Agent, Client, ConnectTo, Error,
};
use onagents_core::wire::ChatMessage;
use std::{collections::BTreeMap, sync::Arc};
use tokio::sync::{watch, Mutex};

#[derive(Default)]
struct ConnectionState {
    initialized: bool,
    sessions: BTreeMap<String, Vec<ChatMessage>>,
    active: Option<(SessionId, watch::Sender<bool>)>,
}

pub(super) fn builder(backend: Backend) -> impl ConnectTo<Client> {
    let state = Arc::new(Mutex::new(ConnectionState::default()));
    let init = state.clone();
    let sessions = state.clone();
    let prompts = state.clone();
    let service = backend.profile();
    let ids = backend.clone();

    Agent
        .v1()
        .on_receive_request(
            async move |_: InitializeRequest, responder, _connection| {
                let mut guard = init.lock().await;
                if guard.initialized {
                    return responder.respond_with_error(Error::invalid_request());
                }
                guard.initialized = true;
                responder.respond(
                    InitializeResponse::new(ProtocolVersion::V1)
                        .agent_info(
                            Implementation::new(service.name.clone(), service.version.clone())
                                .title(service.title.clone()),
                        )
                        .agent_capabilities(AgentCapabilities::new()),
                )
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |request: NewSessionRequest, responder, _connection| {
                let mut guard = sessions.lock().await;
                if !guard.initialized {
                    return responder.respond_with_error(Error::invalid_request());
                }
                if !request.cwd.is_absolute()
                    || request.cwd.as_os_str().as_encoded_bytes().contains(&0)
                    || !request.mcp_servers.is_empty()
                    || !request.additional_directories.is_empty()
                    || request.system_prompt.is_some()
                    || !request.config_options.is_empty()
                {
                    return responder.respond_with_error(Error::invalid_params());
                }
                if guard.sessions.len() >= MAX_SESSIONS {
                    return responder
                        .respond_with_error(Error::new(-32003, "Session limit reached"));
                }
                let id = ids.session_id();
                guard.sessions.insert(id.clone(), Vec::new());
                responder.respond(NewSessionResponse::new(id))
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_request(
            async move |request: PromptRequest,
                        responder: Responder<PromptResponse>,
                        connection: ConnectionTo<Client>| {
                let mut guard = prompts.lock().await;
                let session = request.session_id;
                let Some(history) = guard.sessions.get(session.0.as_ref()).cloned() else {
                    return responder.respond_with_error(Error::invalid_params());
                };
                if guard.active.is_some() {
                    return responder
                        .respond_with_error(Error::new(-32001, "Another prompt is active"));
                }
                let text = match prompt_text(&serde_json::to_value(request.prompt)?) {
                    Ok(text) => text,
                    Err(error) => return responder.respond_with_error(error),
                };
                let (cancel, mut cancelled) = watch::channel(false);
                guard.active = Some((session.clone(), cancel));
                drop(guard);

                // SDK dispatch awaits handlers in order. Return immediately so
                // session/cancel can reach the held inference on this connection.
                let worker = backend.clone();
                let state = prompts.clone();
                let output = connection.clone();
                connection.spawn(async move {
                    let result = tokio::select! {
                        biased;
                        _ = cancelled.changed() => None,
                        reply = worker.infer(session.0.as_ref(), &history, &text) => Some(reply),
                    };
                    let mut guard = state.lock().await;
                    guard.active = None;
                    // Cancellation may have arrived between inference and the
                    // lock. Publish and commit together without another await.
                    let answer = match (result, *cancelled.borrow()) {
                        (Some(Ok(answer)), false) => answer,
                        (Some(Err(error)), false) => return responder.respond_with_error(error),
                        _ => return responder.respond(PromptResponse::new(StopReason::Cancelled)),
                    };
                    let Some(history) = guard.sessions.get_mut(session.0.as_ref()) else {
                        return responder.respond_with_error(Error::invalid_params());
                    };
                    output.send_notification(SessionNotification::new(
                        session,
                        SessionUpdate::AgentMessageChunk(ContentChunk::new(ContentBlock::Text(
                            TextContent::new(answer.clone()),
                        ))),
                    ))?;
                    remember(history, text, answer);
                    responder.respond(PromptResponse::new(StopReason::EndTurn))
                })
            },
            agent_client_protocol::on_receive_request!(),
        )
        .on_receive_notification(
            async move |notice: CancelNotification, _connection: ConnectionTo<Client>| {
                let guard = state.lock().await;
                if let Some((session, cancel)) = &guard.active {
                    if *session == notice.session_id {
                        cancel.send_replace(true);
                    }
                }
                Ok(())
            },
            agent_client_protocol::on_receive_notification!(),
        )
}
