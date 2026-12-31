//! Spawn independent desktop Host processes, each with a fresh HOME, real
//! local IPC and QUIC on an ephemeral loopback port. No account or model.
use super::*;
use onagents_core::wire::{
    Command, HostAction, HostControl, HostDirectory, HostRole, Operation, Reply,
};
use prost::Message;
use std::{
    io::{Read, Write},
    os::unix::net::UnixStream as LocalSocket,
    process::{Child, Command as Process, Stdio},
    thread,
    time::Instant,
};
use tempfile::TempDir;

const WORKER: &str = "desktop::manager_recovery_fixture::loopback_worker";

#[tokio::test]
#[ignore = "spawned only by the recovery process test with a new disposable HOME"]
async fn loopback_worker() {
    let home = home_dir().unwrap();
    if env::var_os("ONAGENTS_RECOVERY_TEST").as_deref() != Some(std::ffi::OsStr::new("1"))
        || !home.parent().is_some_and(|p| {
            p.file_name()
                .is_some_and(|n| n.to_string_lossy().starts_with("oa-recovery-"))
        })
        || !home.starts_with(env::temp_dir().canonicalize().unwrap())
    {
        return;
    }
    if let Some(worker) = env::var_os("ONAGENTS_RECOVERY_INFERENCE_BIN") {
        super::engine::set_test_inference_worker(PathBuf::from(worker)).unwrap();
    }
    serve(Host::open_loopback_for_test).await.unwrap();
}

struct Node {
    child: Child,
    home: PathBuf,
}

impl Drop for Node {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Node {
    fn start(root: &TempDir, name: &str) -> Self {
        let home = root.path().join(name);
        std::fs::create_dir_all(&home).unwrap();
        let child = Process::new(env::current_exe().unwrap())
            .env_clear()
            .env("HOME", &home)
            .env("TMPDIR", root.path().parent().unwrap())
            .env("PATH", "/usr/bin:/bin")
            .env("ONAGENTS_RECOVERY_TEST", "1")
            .args(["--exact", WORKER, "--ignored"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::inherit())
            .spawn()
            .unwrap();
        let node = Self { child, home };
        node.until(|d| d.supports_manager_retirement);
        node
    }

    fn call(&self, control: Option<HostControl>) -> Option<Reply> {
        // macOS runner homes can force serve() to use the short endpoint.
        let [path, _] = socket_paths(&self.home, SOCKET_PATH_LIMIT).unwrap();
        let mut socket = LocalSocket::connect(path).ok()?;
        socket
            .set_read_timeout(Some(Duration::from_secs(4)))
            .unwrap();
        let request = Command {
            version: onagents_core::PROTOCOL_VERSION,
            command_id: "recovery-fixture".into(),
            operation: if control.is_some() {
                Operation::ManageHosts
            } else {
                Operation::Sync
            }
            .into(),
            hosts: control,
            ..Default::default()
        }
        .encode_to_vec();
        socket
            .write_all(&(request.len() as u32).to_be_bytes())
            .unwrap();
        socket.write_all(&request).unwrap();
        let mut header = [0; 4];
        socket.read_exact(&mut header).unwrap();
        let size = u32::from_be_bytes(header) as usize;
        assert!((1..=1024 * 1024).contains(&size));
        let mut body = vec![0; size];
        socket.read_exact(&mut body).unwrap();
        Some(Reply::decode(body.as_slice()).unwrap())
    }

    #[track_caller]
    fn until(&self, done: impl Fn(&HostDirectory) -> bool) -> HostDirectory {
        let end = Instant::now() + Duration::from_secs(15);
        loop {
            if let Some(view) = self
                .call(None)
                .and_then(|r| r.snapshot)
                .and_then(|v| v.hosts)
            {
                if done(&view) {
                    return view;
                }
            }
            assert!(Instant::now() < end, "Host state timed out");
            thread::sleep(Duration::from_millis(50));
        }
    }

    fn action(&self, action: HostAction, target: &str, invitation: &str) -> Reply {
        let d = self.until(|_| true);
        self.call(Some(HostControl {
            action: action.into(),
            expected_change: d.change,
            host_id: target.into(),
            invitation: invitation.into(),
            ..Default::default()
        }))
        .unwrap()
    }

    fn pair(&self, member: &Node, pin: &str) -> HostDirectory {
        let created = self.action(HostAction::CreateInvite, "", "");
        assert!(created.error.is_empty());
        let offer = created.snapshot.unwrap().hosts.unwrap();
        assert_eq!(offer.manager_address, "127.0.0.1");
        let reply = member.action(HostAction::JoinSpace, pin, &offer.invitation);
        assert!(reply.error.is_empty(), "{}", reply.error);
        let id = member.until(|_| true).host_id;
        self.until(|d| d.pending.as_ref().is_some_and(|p| p.host_id == id));
        assert!(self
            .action(HostAction::ConfirmHost, &id, "")
            .error
            .is_empty());
        member.until(|d| d.role() == HostRole::Participant)
    }
}

#[test]
fn independent_host_processes_reauthorize_and_reject_the_lost_manager_after_restart() {
    let base = env::temp_dir().canonicalize().unwrap();
    let root = tempfile::Builder::new()
        .prefix("oa-recovery-")
        .tempdir_in(base)
        .unwrap();
    let old = Node::start(&root, "old");
    let survivor = Node::start(&root, "survivor");
    let offline = Node::start(&root, "offline");
    let new = Node::start(&root, "new");
    let original = old.pair(&survivor, "");
    old.pair(&offline, "");
    drop((old, offline)); // both process deaths are abrupt
    assert!(survivor
        .action(HostAction::RetireLostManager, &original.manager_id, "")
        .error
        .is_empty());
    assert!(new
        .action(HostAction::RetireLostManager, &original.manager_id, "")
        .error
        .is_empty());
    let current = new.until(|_| true).host_id;
    let updated = new.pair(&survivor, &current);
    assert_ne!(original.space_id, updated.space_id);
    assert_eq!(updated.manager_id, current);
    assert!(updated.requires_manual_pairing);
    drop((new, survivor));
    let survivor = Node::start(&root, "survivor");
    let new = Node::start(&root, "new");
    let old = Node::start(&root, "old");
    let offline = Node::start(&root, "offline");
    assert_eq!(survivor.until(|_| true).manager_id, current);
    assert_eq!(offline.until(|_| true).manager_id, original.manager_id);
    let new_view = new.until(|_| true);
    assert!(new_view.requires_manual_pairing && new_view.peers.len() == 1);
    assert_eq!(new_view.peers[0].host_id, survivor.until(|_| true).host_id);
    assert!(survivor
        .action(HostAction::LeaveSpace, "", "")
        .error
        .is_empty());
    let old_offer = old
        .action(HostAction::CreateInvite, "", "")
        .snapshot
        .unwrap()
        .hosts
        .unwrap();
    assert!(old_offer.invitation.starts_with("oa-space-1."));
    assert!(!survivor
        .action(
            HostAction::JoinSpace,
            &original.manager_id,
            &old_offer.invitation
        )
        .error
        .is_empty());
    assert_eq!(survivor.until(|_| true).role(), HostRole::Standalone);
}

#[test]
fn only_the_nominated_member_recovers_the_same_space_across_process_deaths() {
    let root = tempfile::Builder::new()
        .prefix("oa-recovery-")
        .tempdir_in(env::temp_dir().canonicalize().unwrap())
        .unwrap();
    let old = Node::start(&root, "original");
    let standby = Node::start(&root, "standby");
    let other = Node::start(&root, "other");
    let offline = Node::start(&root, "offline");
    let first = old.pair(&standby, "");
    let original = first.manager_id;
    let appointed = first.host_id;
    let space = first.space_id;
    old.pair(&other, "");
    old.pair(&offline, "");
    drop(offline);
    let manager = old.until(|d| d.peers.len() == 3);
    assert!(manager.supports_manager_recovery);
    let set = old.action(HostAction::SetRecoveryManager, &appointed, "");
    assert!(set.error.is_empty(), "{}", set.error);
    let binding = standby.until(|d| d.recovery_manager_id == appointed);
    other.until(|d| d.recovery_manager_id == appointed);
    assert!(binding.trust_version > manager.trust_version);
    assert!(!standby
        .action(HostAction::RecoverManagement, &original, "")
        .error
        .is_empty());
    drop((old, standby));

    // Only the predesignated participant can act, even with the full public
    // fingerprints known on each locally controlled member.
    let standby = Node::start(&root, "standby");
    for member in [&other, &standby] {
        assert!(member
            .action(HostAction::PauseLinks, "", "")
            .error
            .is_empty());
    }
    assert!(!other
        .action(HostAction::RecoverManagement, &original, "")
        .error
        .is_empty());
    assert!(!standby
        .action(HostAction::RecoverManagement, &appointed, "")
        .error
        .is_empty());
    let restored = standby.action(HostAction::RecoverManagement, &original, "");
    assert!(restored.error.is_empty(), "{}", restored.error);
    let restored = restored.snapshot.unwrap().hosts.unwrap();
    assert_eq!(restored.role(), HostRole::Manager);
    assert!(restored.paused && restored.requires_manual_pairing);
    assert_eq!(restored.manager_id, appointed);
    assert_eq!(restored.retired_manager_id, original);
    assert!(restored.peers.is_empty() && restored.recovery_manager_id.is_empty());
    assert!(restored.trust_version > binding.trust_version);
    assert_eq!(restored.space_id, space);
    assert!(!standby
        .action(HostAction::CreateInvite, "", "")
        .error
        .is_empty());
    drop(standby);

    let standby = Node::start(&root, "standby");
    assert!(standby.until(|_| true).paused);
    assert!(standby
        .action(HostAction::ResumeLinks, "", "")
        .error
        .is_empty());
    assert!(other
        .action(HostAction::RetireLostManager, &original, "")
        .error
        .is_empty());
    let fresh = standby.pair(&other, &appointed);
    assert_eq!(fresh.space_id, space);
    assert_eq!(fresh.manager_id, appointed);
    assert!(fresh.requires_manual_pairing);
    drop((standby, other));

    let standby = Node::start(&root, "standby");
    let other = Node::start(&root, "other");
    let old = Node::start(&root, "original");
    let offline = Node::start(&root, "offline");
    assert_eq!(offline.until(|_| true).manager_id, original);
    let active = standby.until(|_| true);
    assert_eq!(active.space_id, space);
    assert_eq!(active.peers.len(), 1);
    assert_eq!(active.peers[0].host_id, other.until(|_| true).host_id);
    assert_eq!(other.until(|_| true).manager_id, appointed);
    assert!(other
        .action(HostAction::LeaveSpace, "", "")
        .error
        .is_empty());
    let old_offer = old.action(HostAction::CreateInvite, "", "");
    let offer = old_offer.snapshot.unwrap().hosts.unwrap();
    assert_eq!(offer.space_id, space);
    assert!(!other
        .action(HostAction::JoinSpace, &original, &offer.invitation)
        .error
        .is_empty());
    assert_eq!(other.until(|_| true).role(), HostRole::Standalone);
}
