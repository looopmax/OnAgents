mod local;
use prost::Message;
use std::io::{self, Read, Write};

pub mod demo {
    include!(concat!(env!("OUT_DIR"), "/onagents.demo.v1.rs"));
}

fn emit() -> io::Result<()> {
    let command = demo::ClientCommand {
        protocol_version: 1,
        command_id: "rust-1".into(),
        action: demo::Action::Approve as i32,
        room_id: "weekly".into(),
        text: String::new(),
        task_id: "task-1".into(),
        revision: 1,
        sources: vec![1, 3],
        artifact_version: 0,
        agent: None,
        room: None,
        target_id: String::new(),
    };
    let mut bytes = Vec::new();
    command.encode(&mut bytes).map_err(io::Error::other)?;
    let mut stdout = io::stdout().lock();
    stdout.write_all(&bytes)?;
    stdout.flush()
}

fn check() -> Result<(), String> {
    let mut bytes = Vec::new();
    io::stdin()
        .read_to_end(&mut bytes)
        .map_err(|error| error.to_string())?;
    let command =
        demo::ClientCommand::decode(bytes.as_slice()).map_err(|error| error.to_string())?;
    validate(&command)
}

fn validate(command: &demo::ClientCommand) -> Result<(), String> {
    if command.protocol_version != 1 {
        return Err(format!(
            "unsupported protocol version {}",
            command.protocol_version
        ));
    }
    if command.command_id != "dart-1"
        || command.action != demo::Action::Revise as i32
        || command.room_id != "weekly"
        || command.task_id != "task-1"
        || command.revision != 5
        || command.artifact_version != 1
        || command.text != "风险优先"
    {
        return Err("ClientCommand did not match expected Dart fixture".into());
    }
    Ok(())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    match std::env::args().nth(1).as_deref() {
        Some("emit") => emit()?,
        Some("local") => local::check().map_err(io::Error::other)?,
        Some("check") => check().map_err(io::Error::other)?,
        _ => return Err("usage: onagents-interop <emit|check|local>".into()),
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn expected() -> demo::ClientCommand {
        demo::ClientCommand {
            protocol_version: 1,
            command_id: "dart-1".into(),
            action: demo::Action::Revise as i32,
            room_id: "weekly".into(),
            text: "风险优先".into(),
            task_id: "task-1".into(),
            revision: 5,
            sources: Vec::new(),
            artifact_version: 1,
            agent: None,
            room: None,
            target_id: String::new(),
        }
    }

    #[test]
    fn validates_expected_dart_command() {
        assert!(validate(&expected()).is_ok());
    }

    #[test]
    fn accepts_unknown_fields() {
        let mut bytes = expected().encode_to_vec();
        // Unknown field 100, wire type varint, value 7.
        bytes.extend_from_slice(&[0xa0, 0x06, 0x07]);
        let decoded = demo::ClientCommand::decode(bytes.as_slice()).unwrap();
        assert!(validate(&decoded).is_ok());
    }

    #[test]
    fn rejects_incompatible_protocol_version() {
        let mut command = expected();
        command.protocol_version = 2;
        assert!(validate(&command).is_err());
    }
}
