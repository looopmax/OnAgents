#![cfg(any(target_os = "linux", target_os = "macos"))]
//! Exercise the same executable, framing and database used by the desktop.
//! A fresh data directory keeps these tests independent of installed models.
use onagents_core::wire;
use prost::Message;
use std::{
    fs,
    io::{Read, Write},
    os::unix::{fs::PermissionsExt, net::UnixStream},
    path::Path,
    process::{Child, Command as Process, Stdio},
    thread,
    time::{Duration, Instant},
};
use wire::{Command, Member, Operation, Reply};

const TIMEOUT: Duration = Duration::from_secs(5);

struct Host(Child);

impl Host {
    fn start(data: &Path) -> Self {
        Self::with_storage(data, data)
    }
    fn with_storage(data: &Path, storage: &Path) -> Self {
        Self(
            Process::new(env!("CARGO_BIN_EXE_onagents-host"))
                .env("HOME", data)
                .env("XDG_DATA_HOME", storage)
                .stderr(Stdio::null())
                .spawn()
                .unwrap(),
        )
    }

    fn wait(&mut self, success: bool) {
        let start = Instant::now();
        loop {
            if let Some(status) = self.0.try_wait().unwrap() {
                assert_eq!(status.success(), success);
                return;
            }
            assert!(start.elapsed() < TIMEOUT, "Host failed to exit");
            thread::sleep(Duration::from_millis(20));
        }
    }
}

impl Drop for Host {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

fn connect(data: &Path) -> UnixStream {
    connect_path(&data.join(".local/share/onagents/host.sock"))
}

fn connect_path(path: &Path) -> UnixStream {
    let start = Instant::now();
    loop {
        if let Ok(stream) = UnixStream::connect(path) {
            stream.set_read_timeout(Some(TIMEOUT)).unwrap();
            stream.set_write_timeout(Some(TIMEOUT)).unwrap();
            return stream;
        }
        assert!(start.elapsed() < TIMEOUT, "Host did not bind its socket");
        thread::sleep(Duration::from_millis(20));
    }
}

fn exchange(data: &Path, length: u32, body: &[u8]) -> Reply {
    exchange_stream(connect(data), length, body)
}

fn exchange_stream(mut stream: UnixStream, length: u32, body: &[u8]) -> Reply {
    stream.write_all(&length.to_be_bytes()).unwrap();
    stream.write_all(body).unwrap();
    stream.shutdown(std::net::Shutdown::Write).unwrap();
    let mut bytes = Vec::new();
    stream.read_to_end(&mut bytes).unwrap();
    assert_eq!(
        u32::from_be_bytes(bytes[..4].try_into().unwrap()) as usize,
        bytes.len() - 4
    );
    let reply = Reply::decode(&bytes[4..]).unwrap();
    assert_eq!(reply.version, 3);
    reply
}

fn send(data: &Path, command: &Command) -> Reply {
    let body = command.encode_to_vec();
    exchange(data, body.len() as u32, &body)
}

fn cmd(op: Operation, id: &str) -> Command {
    Command {
        version: 3,
        command_id: id.into(),
        operation: op.into(),
        ..Default::default()
    }
}

#[test]
fn malformed_messages_and_duplicate_launch_leave_the_service_usable() {
    let dir = tempfile::tempdir().unwrap();
    let data = dir.path();
    let mut host = Host::start(data);
    let sync = cmd(Operation::Sync, "");
    assert!(send(data, &sync).snapshot.unwrap().member.is_none());
    let room = data.join(".local/share/onagents");
    for name in ["", "host.sock", "host.lock"] {
        assert_eq!(
            fs::metadata(room.join(name)).unwrap().permissions().mode() & 0o077,
            0
        );
    }
    assert_eq!(
        fs::metadata(data.join("onagents/workspace.sqlite3"))
            .unwrap()
            .permissions()
            .mode()
            & 0o077,
        0
    );
    Host::start(data).wait(true);
    let alternate = dir.path().join("different-app-location");
    Host::with_storage(data, &alternate).wait(true);
    assert!(
        !alternate.exists(),
        "A later launch must not create a second workspace"
    );
    for (n, body) in [(0, &[][..]), (65537, &[]), (3, &[8]), (1, &[0xff])] {
        let reply = exchange(data, n, body);
        assert!(!reply.error.is_empty() && reply.snapshot.is_none());
    }
    let wrong = Command {
        version: 77,
        ..sync.clone()
    };
    assert!(!send(data, &wrong).error.is_empty());
    let unknown = Command {
        operation: 500,
        ..cmd(Operation::Sync, "unknown")
    };
    assert!(!send(data, &unknown).error.is_empty());
    assert!(send(data, &sync).snapshot.unwrap().history.is_empty());
    assert!(send(data, &cmd(Operation::StopHost, "stop")).stopping);
    host.wait(true);
    assert!(!room.join("host.sock").exists());
}

#[test]
fn concurrent_launchers_share_one_owner_and_recover_after_a_crash() {
    let home = tempfile::tempdir().unwrap();
    let data = home.path();
    let roots: Vec<_> = (0..8).map(|n| data.join(format!("base-{n}"))).collect();
    let mut children: Vec<_> = roots.iter().map(|p| Host::with_storage(data, p)).collect();
    let sync = cmd(Operation::Sync, "");
    assert!(send(data, &sync).snapshot.is_some());
    let start = Instant::now();
    let winner = loop {
        let mut living = vec![];
        for (i, host) in children.iter_mut().enumerate() {
            match host.0.try_wait().unwrap() {
                Some(status) => assert!(status.success()),
                None => living.push(i),
            }
        }
        if let [index] = living[..] {
            break index;
        }
        assert!(start.elapsed() < TIMEOUT, "expected exactly one owner");
        thread::sleep(Duration::from_millis(20));
    };
    assert_eq!(roots.iter().filter(|root| root.exists()).count(), 1);
    let mut save = cmd(Operation::SaveMember, "before-crash");
    save.member = Some(Member {
        name: "木兰".into(),
        instructions: "中文编辑".into(),
        avatar: 1,
    });
    assert_eq!(send(data, &save).snapshot.unwrap().member, save.member);
    children[winner].0.kill().unwrap();
    children[winner].wait(false);
    assert!(data.join(".local/share/onagents/host.sock").exists());
    let mut next = Host::with_storage(data, &roots[winner]);
    assert_eq!(send(data, &sync).snapshot.unwrap().member, save.member);
    assert!(send(data, &cmd(Operation::StopHost, "stop-recovered")).stopping);
    next.wait(true);
}

#[test]
fn saved_member_and_receipts_survive_process_restart_without_a_model() {
    let dir = tempfile::tempdir().unwrap();
    let data = dir.path();
    let mut host = Host::start(data);
    let mut save = cmd(Operation::SaveMember, "edit-1");
    save.member = Some(Member {
        name: "木兰".into(),
        instructions: "中文编辑".into(),
        avatar: 1,
    });
    let view = send(data, &save).snapshot.unwrap();
    assert_eq!(view.member, save.member);
    assert_eq!(view.model.unwrap().stage(), wire::InstallStage::Missing);
    let start = Command {
        text: "此时没有模型".into(),
        ..cmd(Operation::Start, "no-model")
    };
    assert!(!send(data, &start).error.is_empty());
    let stop = cmd(Operation::StopHost, "shutdown-1");
    assert!(send(data, &stop).stopping);
    host.wait(true);
    let mut second = Host::start(data);
    let replay = send(data, &save);
    assert_eq!(replay.snapshot.unwrap().member, save.member);
    save.member.as_mut().unwrap().name = "另一位".into();
    assert!(!send(data, &save).error.is_empty());
    assert!(!send(data, &stop).stopping);
    let view = send(data, &cmd(Operation::Sync, "")).snapshot.unwrap();
    assert_eq!(view.member.unwrap().name, "木兰");
    assert_eq!(view.total, 0);
    assert!(send(data, &cmd(Operation::StopHost, "shutdown-2")).stopping);
    second.wait(true);
}

#[test]
fn unsafe_data_directory_is_rejected_before_creating_storage() {
    let dir = tempfile::tempdir().unwrap();
    let data = dir.path();
    let room = data.join("onagents");
    fs::create_dir(&room).unwrap();
    fs::set_permissions(&room, fs::Permissions::from_mode(0o755)).unwrap();
    Host::start(data).wait(false);
    assert!(fs::read_dir(&room).unwrap().next().is_none());
    let other = data.join("other");
    fs::rename(&room, &other).unwrap();
    fs::set_permissions(&other, fs::Permissions::from_mode(0o700)).unwrap();
    std::os::unix::fs::symlink(&other, &room).unwrap();
    Host::start(data).wait(false);
    assert!(fs::read_dir(&other).unwrap().next().is_none());
}

#[test]
fn unreadable_host_keys_do_not_reset_identity_or_disable_the_workspace() {
    let home = tempfile::tempdir().unwrap();
    let data = home.path();
    let trust = data.join("onagents/hosts.sqlite3");
    let sync = cmd(Operation::Sync, "");
    let mut first = Host::start(data);
    let initial = send(data, &sync).snapshot.unwrap();
    assert!(!trust.exists());
    assert!(initial.hosts.unwrap().host_id.is_empty());
    assert!(initial.discovery.is_none());
    for op in [Operation::DiscoverDevices, Operation::EndDiscovery] {
        assert!(!send(data, &cmd(op, "removed-discovery")).error.is_empty());
    }

    // Only an active account should open its transport. Never contact a real service.
    use onagents_network::account::{LoginProvider, SessionFile};
    SessionFile {
        provider: LoginProvider::Github,
        supabase_url: "http://127.0.0.1:9".into(),
        anon_key: "test".into(),
        refresh_token: "rt".into(),
        access_token: "at".into(),
        expires_at: i64::MAX,
        user_id: "00000000-0000-0000-0000-000000000001".into(),
    }
    .save(&data.join("onagents/supabase-account.json"))
    .unwrap();
    let before = send(data, &sync).snapshot.unwrap().hosts.unwrap();
    assert!(before.invitation.is_empty() && before.pending.is_none());
    assert!(before.collaboration.is_none() && before.change.is_empty());
    assert!(!before.supports_manager_retirement && !before.supports_manager_recovery);
    assert_eq!(before.host_id.len(), 64);
    assert_ne!(before.host_id, initial.device.as_ref().unwrap().id);
    assert_eq!(before.role(), wire::HostRole::Standalone);
    assert!(before.manager_address.is_empty() && before.peers.is_empty());
    assert_eq!(
        fs::metadata(&trust).unwrap().permissions().mode() & 0o777,
        0o600
    );
    assert!(send(data, &cmd(Operation::StopHost, "clean-stop")).stopping);
    first.wait(true);

    // Corrupt only the disposable installation's trust database. Neither
    // a silent replacement identity nor a change to workspace data is safe.
    let good = fs::read(&trust).unwrap();
    let damaged = b"invalid sqlite header in isolated fixture";
    fs::write(&trust, damaged).unwrap();
    let mut broken = Host::start(data);
    let blocked = send(data, &sync).snapshot.unwrap().hosts.unwrap();
    assert!(!blocked.notice.is_empty());
    assert!(blocked.host_id.is_empty() && blocked.change.is_empty());
    let stale = Command {
        hosts: Some(wire::HostControl {
            action: wire::HostAction::CreateInvite.into(),
            expected_change: before.change.clone(),
            ..Default::default()
        }),
        ..cmd(Operation::ManageHosts, "old-control")
    };
    assert!(!send(data, &stale).error.is_empty());
    let save = Command {
        member: Some(Member {
            name: "木兰".into(),
            instructions: "中文编辑".into(),
            avatar: 1,
        }),
        ..cmd(Operation::SaveMember, "local-during-outage")
    };
    assert_eq!(send(data, &save).snapshot.unwrap().member, save.member);
    assert!(send(data, &cmd(Operation::StopHost, "end-outage")).stopping);
    broken.wait(true);
    assert!(fs::read(&trust).unwrap() == damaged);

    fs::write(&trust, good).unwrap();
    let mut restored = Host::start(data);
    let after = send(data, &sync).snapshot.unwrap();
    assert_eq!(after.member, save.member);
    assert_eq!(after.device, initial.device);
    let active = after.hosts.unwrap();
    assert_eq!(active.host_id, before.host_id);
    assert!(active.change.is_empty());
    assert!(!send(data, &stale).error.is_empty());
    assert!(send(data, &cmd(Operation::StopHost, "end-recovery")).stopping);
    restored.wait(true);
}

#[test]
fn long_sandbox_home_connects_to_both_endpoints_and_keeps_one_writer() {
    let temp = tempfile::Builder::new()
        .prefix("oa")
        .tempdir_in("/tmp")
        .unwrap();
    // 82 bytes including a non-ASCII user name. Both normal socket names
    // would exceed the OS limit without the shorter rendezvous directory.
    let home = temp.path().join(format!(
        "家{}",
        "u".repeat(78 - temp.path().as_os_str().len())
    ));
    assert_eq!(home.as_os_str().len(), 82);
    fs::create_dir(&home).unwrap();
    let mut owner = Host::start(&home);
    let folder = home.join(".onagents");
    let request = |op| {
        let bytes = cmd(op, if op == Operation::Sync { "" } else { "long" }).encode_to_vec();
        exchange_stream(
            connect_path(&folder.join("host")),
            bytes.len() as u32,
            &bytes,
        )
    };
    assert!(request(Operation::Sync).snapshot.is_some());
    let mut sync = connect_path(&folder.join("sync"));
    sync.write_all(b"{}\n").unwrap();
    let mut data = Vec::new();
    sync.read_to_end(&mut data).unwrap();
    let value: serde_json::Value = serde_json::from_slice(&data).unwrap();
    assert_eq!(value["ok"], false);
    Host::start(&home).wait(true);
    assert!(home.join(".local/share/onagents/host.lock").is_file());
    assert!(home.join("onagents/workspace.sqlite3").is_file());
    assert_eq!(
        fs::metadata(&folder).unwrap().permissions().mode() & 0o077,
        0
    );
    assert!(request(Operation::StopHost).stopping);
    owner.wait(true);
    assert!(!folder.join("host").exists());
    assert!(!folder.join("sync").exists());
}
