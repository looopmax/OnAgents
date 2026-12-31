use super::*;
use onagents_core::wire::{Command, Member, Operation, Snapshot};
use prost::Message;
use tempfile::tempdir;

fn command(operation: Operation, key: &str) -> Command {
    Command {
        version: PROTOCOL_VERSION,
        operation: operation.into(),
        command_id: key.into(),
        ..Default::default()
    }
}

fn save(key: &str, name: &str) -> Command {
    let mut cmd = command(Operation::SaveMember, key);
    cmd.member = Some(Member {
        name: name.into(),
        instructions: "核对事实".into(),
        avatar: 1,
    });
    cmd
}

fn send(host: &mut Mobile, token: i64, cmd: &Command) -> Reply {
    let bytes = host.exchange(token, &cmd.encode_to_vec()).unwrap();
    let reply = Reply::decode(bytes.as_slice()).unwrap();
    assert_eq!(reply.version, PROTOCOL_VERSION);
    reply
}

fn view(host: &mut Mobile, token: i64) -> Snapshot {
    send(host, token, &command(Operation::Sync, ""))
        .snapshot
        .unwrap()
}

#[test]
fn foreground_name_is_refreshed_on_resume_and_explicit_restart() {
    let dir = tempdir().unwrap();
    let mut host = Mobile::default();
    let owner = host
        .enter_with_device_name(dir.path(), Some("手机甲"))
        .unwrap();
    let original = view(&mut host, owner).device.unwrap();
    assert_eq!(original.name, "手机甲");
    host.leave(owner).unwrap();
    let owner = host
        .enter_with_device_name(dir.path(), Some("手机乙"))
        .unwrap();
    assert_eq!(view(&mut host, owner).device.unwrap().name, "手机乙");
    assert!(send(&mut host, owner, &command(Operation::StopHost, "stop")).stopping);
    host.restart_with_device_name(owner, Some("手机丙"))
        .unwrap();
    let refreshed = view(&mut host, owner).device.unwrap();
    assert_eq!(refreshed.name, "手机丙");
    assert_eq!(refreshed.id, original.id);
}

#[test]
fn replacing_an_engine_keeps_one_writer_and_rejects_late_calls() {
    let dir = tempdir().unwrap();
    let mut host = Mobile::default();
    let first = host.enter(dir.path()).unwrap();
    let original = view(&mut host, first).device.unwrap();
    let current = host.enter(&dir.path().join(".")).unwrap();
    assert!(current > first);
    assert_eq!(host.leave(first), Err(Error::Inactive));
    assert_eq!(host.restart(first), Err(Error::Inactive));
    let write = save("late", "迟到的写入").encode_to_vec();
    assert_eq!(host.exchange(first, &write), Err(Error::Inactive));
    assert_eq!(host.enter(tempdir().unwrap().path()), Err(Error::Invalid));
    assert_eq!(open(dir.path(), None).err(), Some(Error::Storage));
    let current_view = view(&mut host, current);
    assert_eq!(current_view.device.unwrap(), original);
    assert!(current_view.member.is_none());
    host.leave(current).unwrap();
    host.leave(current).unwrap();
    assert_eq!(host.restart(current), Err(Error::Inactive));
    assert_eq!(host.exchange(current, &write), Err(Error::Inactive));
    assert!(open(dir.path(), None).is_ok());
}

#[test]
fn suspended_workspace_reopens_without_replaying_or_rebinding_receipts() {
    let dir = tempdir().unwrap();
    let mut host = Mobile::default();
    let token = host.enter(dir.path()).unwrap();
    let first = save("first", "青禾");
    let id = send(&mut host, token, &first)
        .snapshot
        .unwrap()
        .device
        .unwrap()
        .id;
    host.leave(token).unwrap();
    let other = open(dir.path(), None).unwrap();
    assert_eq!(host.enter(dir.path()), Err(Error::Storage));
    assert_eq!(host.restart(token), Err(Error::Inactive));
    drop(other);

    let token = host.enter(dir.path()).unwrap();
    let stored = view(&mut host, token);
    assert_eq!(stored.device.unwrap().id, id);
    assert_eq!(stored.member.unwrap().name, "青禾");
    assert!(send(&mut host, token, &save("second", "青山"))
        .error
        .is_empty());
    let duplicate = send(&mut host, token, &first);
    assert_eq!(duplicate.snapshot.unwrap().member.unwrap().name, "青山");
    assert!(!send(&mut host, token, &save("first", "覆盖"))
        .error
        .is_empty());
    assert_eq!(view(&mut host, token).member.unwrap().name, "青山");
}

#[test]
fn only_an_accepted_stop_latches_until_explicit_restart_or_cold_launch() {
    let dir = tempdir().unwrap();
    let mut host = Mobile::default();
    let owner = host.enter(dir.path()).unwrap();
    let mut stop = command(Operation::StopHost, "stop");
    stop.expected_activity = "expired".into();
    assert!(!send(&mut host, owner, &stop).error.is_empty());
    let id = view(&mut host, owner).device.unwrap().id;
    stop.expected_activity.clear();
    assert!(send(&mut host, owner, &stop).stopping);
    assert!(open(dir.path(), None).is_ok());
    host.leave(owner).unwrap();
    let owner = host.enter(dir.path()).unwrap();
    let sync = command(Operation::Sync, "").encode_to_vec();
    assert_eq!(host.exchange(owner, &sync), Err(Error::Stopped));
    let other = open(dir.path(), None).unwrap();
    assert_eq!(host.restart(owner), Err(Error::Storage));
    assert_eq!(host.exchange(owner, &sync), Err(Error::Stopped));
    drop(other);
    host.restart(owner).unwrap();
    host.restart(owner).unwrap();
    assert_eq!(view(&mut host, owner).device.unwrap().id, id);
    assert!(!send(&mut host, owner, &stop).stopping);
    assert!(send(&mut host, owner, &command(Operation::StopHost, "again")).stopping);
    drop(host);
    let mut cold = Mobile::default();
    let token = cold.enter(dir.path()).unwrap();
    assert_eq!(view(&mut cold, token).device.unwrap().id, id);
}

#[test]
fn unsupported_capabilities_and_malformed_commands_never_commit() {
    let dir = tempdir().unwrap();
    let mut host = Mobile::default();
    assert_eq!(host.enter(Path::new(".")), Err(Error::Invalid));
    let owner = host.enter(dir.path()).unwrap();
    for raw in [&[0xff][..], &[8, 1]] {
        let bytes = host.exchange(owner, raw).unwrap();
        assert!(!Reply::decode(bytes.as_slice()).unwrap().error.is_empty());
    }
    send(&mut host, owner, &save("setup", "白露"));
    for op in [
        Operation::DownloadModel,
        Operation::ImportModel,
        Operation::DiscoverDevices,
        Operation::Start,
    ] {
        let mut cmd = command(op, "same-id");
        cmd.text = "核对资料".into();
        let reply = send(&mut host, owner, &cmd);
        assert!(reply.error.contains("未接入"), "{op:?} {reply:?}");
        assert!(reply.snapshot.is_none());
    }
    let result = send(&mut host, owner, &save("same-id", "霜降"))
        .snapshot
        .unwrap();
    assert_eq!(result.member.unwrap().name, "霜降");
    assert!(result.history.is_empty());
    assert!(result.model.is_none() && result.discovery.is_none());
    assert_eq!(
        result.capabilities,
        Some(HostCapabilities {
            account_link: true,
            device_only: true,
            host_inspection: true,
            device_naming: true,
            harness_management: true,
            model_control: true,
            device_attachments: true,
            conversations: true,
            ..Default::default()
        })
    );
}

// Run the same native test executable in a second OS process. No access
// to an installed app directory, a debug key, or a rooted device is needed.
#[cfg(any(target_os = "linux", target_os = "android"))]
#[test]
fn process_writer_survives_a_stale_engine_and_releases_on_background() {
    const PHASE: &str = "ONAGENTS_TEST_MOBILE_WRITER_PHASE";
    const PREFIX: &str = "oa-writer-";
    let mut host = Mobile::default();
    if let Ok(phase) = std::env::var(PHASE) {
        let cwd = std::env::current_dir().unwrap();
        assert!(cwd
            .file_name()
            .unwrap()
            .to_string_lossy()
            .starts_with(PREFIX));
        if phase == "held" {
            assert_eq!(host.enter(&cwd), Err(Error::Storage));
        } else {
            assert_eq!(phase, "released");
            let owner = host.enter(&cwd).unwrap();
            assert_eq!(view(&mut host, owner).member.unwrap().name, "唯一写入者");
            host.leave(owner).unwrap();
        }
        println!("writer probe complete");
        return;
    }
    let dir = tempfile::Builder::new().prefix(PREFIX).tempdir().unwrap();
    let compete = |phase| {
        let output = std::process::Command::new(std::env::current_exe().unwrap())
            .current_dir(dir.path())
            .env(PHASE, phase)
            .args([
                "--exact",
                "tests::process_writer_survives_a_stale_engine_and_releases_on_background",
                "--nocapture",
            ])
            .output()
            .unwrap();
        assert!(
            output.status.success(),
            "{}",
            String::from_utf8_lossy(&output.stderr)
        );
        assert!(String::from_utf8_lossy(&output.stdout).contains("writer probe complete"));
    };
    let old = host.enter(dir.path()).unwrap();
    let owner = host.enter(dir.path()).unwrap();
    assert_eq!(host.leave(old), Err(Error::Inactive));
    assert!(send(&mut host, owner, &save("new", "唯一写入者"))
        .error
        .is_empty());
    compete("held");
    host.leave(owner).unwrap();
    compete("released");
    let again = host.enter(dir.path()).unwrap();
    assert_eq!(view(&mut host, again).member.unwrap().name, "唯一写入者");
    host.leave(again).unwrap();
}
