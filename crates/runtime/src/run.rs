use super::{FileAccess, Invocation, Ticket};
use onagents_core::wire::{Command, Operation};
use onagents_models::{Call, Completion, Mode, BAD_REPLY, MAX_TEXT};
use onagents_scheduler::{
    agent_loop,
    collaboration::{Flow, Next},
    Record, LIMIT_MS,
};
use std::time::{Duration, Instant};

const LIMIT: Duration = Duration::from_millis(LIMIT_MS);
const TIMEOUT: &str = "已达到任务的 15 分钟执行上限。";

pub(super) struct Active {
    pub(super) ticket: Ticket,
    pub(super) id: String,
    pub(super) flow: Flow,
    mode: Mode,
    started: Instant,
    spent: Duration,
}

impl Active {
    pub(super) fn begin(
        files: &dyn FileAccess,
        rec: Record,
        command: &Command,
        ticket: Ticket,
        started: Instant,
    ) -> Result<(Self, Invocation), String> {
        let spent = Duration::from_millis(rec.spent_ms);
        rec.validate_sources()?;
        // This entry is reachable only from the scheduler's committed Run.
        // Later steps get bounded in-memory handoffs, never a second grant.
        let docs = if agent_loop::designing(&rec.task) || rec.files.is_empty() {
            vec![]
        } else {
            if command.operation() != Operation::Approve {
                return Err("读取资料需要本次任务的明确批准。".into());
            }
            onagents_tools::read_granted(files, &rec.files)?
        };
        let (mut flow, mut call) = Flow::begin(rec.task, docs)?;
        flow.set_history(&mut call, rec.context);
        let run = Self {
            ticket,
            id: command.command_id.clone(),
            mode: call.mode,
            flow,
            started,
            spent,
        };
        let remaining = LIMIT.saturating_sub(run.elapsed());
        if remaining.is_zero() {
            return Err(TIMEOUT.into());
        }
        Ok((
            run,
            Invocation {
                ticket,
                call,
                remaining,
            },
        ))
    }

    pub(super) fn elapsed(&self) -> Duration {
        self.spent.saturating_add(self.started.elapsed())
    }

    pub(super) fn preview<'a>(&self, preview: Option<(Ticket, &'a str)>) -> &'a str {
        match preview {
            Some((ticket, text))
                if ticket == self.ticket
                    && self.mode == Mode::Text
                    && !self.flow.uses_tools()
                    && text.len() <= MAX_TEXT =>
            {
                text
            }
            _ => "",
        }
    }

    pub(super) fn advance(&mut self, result: Result<Completion, String>) -> Result<Next, String> {
        if self.elapsed() >= LIMIT {
            return Err(TIMEOUT.into());
        }
        let mut result = result.map_err(|reason| {
            if reason.is_empty() || reason.len() > MAX_TEXT {
                BAD_REPLY.into()
            } else {
                reason
            }
        })?;
        // Handoffs belong to the Harness. An inference backend may only
        // return its own answer and accounting for this one call.
        if result.text.len() > MAX_TEXT
            || result.text.trim().is_empty()
            || !result.turns.is_empty()
            || !self
                .mode
                .valid_usage(result.input_tokens, result.output_tokens)
        {
            return Err(BAD_REPLY.into());
        }
        result.text = result.text.trim().to_owned();
        self.flow
            .advance_with_budget(result, LIMIT.saturating_sub(self.elapsed()))
    }

    pub(super) fn next(&mut self, call: Call) -> Invocation {
        self.ticket.attempt += 1;
        self.mode = call.mode;
        Invocation {
            ticket: self.ticket,
            call,
            remaining: LIMIT.saturating_sub(self.elapsed()),
        }
    }
}
