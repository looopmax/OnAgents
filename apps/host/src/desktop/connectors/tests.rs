use super::*;
use std::{fs, path::Path, process::Command};
fn fixture(version: &str) -> (tempfile::TempDir, tempfile::TempDir, launch::Program) {
    let code = tempfile::tempdir().unwrap();
    let secret = tempfile::tempdir().unwrap();
    let script = code.path().join("peer.py");
    fs::write(&script, include_str!("fixture.py")).unwrap();
    let forbidden = secret.path().join("private.txt");
    fs::write(&forbidden, "test-only").unwrap();
    let found = Command::new("/usr/bin/xcrun")
        .args(["--find", "python3"])
        .output()
        .unwrap();
    let executable = Path::new(std::str::from_utf8(&found.stdout).unwrap().trim());
    let developer = executable
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .parent()
        .unwrap();
    let toolchain = developer
        .join("Library/Frameworks/Python3.framework")
        .canonicalize()
        .unwrap();
    let exe = toolchain
        .join("Versions/Current/Resources/Python.app/Contents/MacOS/Python")
        .canonicalize()
        .unwrap();
    let program = launch::Program {
        exe,
        args: vec![
            "-ISB".into(),
            script.display().to_string(),
            version.into(),
            forbidden.display().to_string(),
        ],
        libraries: vec![code.path().canonicalize().unwrap(), toolchain],
        electron: false,
        backend: None,
    };
    (code, secret, program)
}
fn key(name: &str, agent: &str, thread: &str) -> Key {
    (
        "test-connector".into(),
        name.into(),
        agent.into(),
        thread.into(),
    )
}
fn on() -> Arc<AtomicBool> {
    Arc::new(AtomicBool::new(false))
}
#[tokio::test]
async fn text_sessions_scope_callbacks_cancellation_and_output_bounds() {
    let (_code, _private, p) = fixture("both");
    let info = probe_program("fixture", &p).await.unwrap();
    assert_eq!(info.supported_protocol_versions, [1, 2]);
    assert_eq!(info.version, "1.2.3");
    assert!(!info.model_ready);
    let a = key("one", "member", "thread");
    for (k, input, output) in [
        (a.clone(), "one", "1:one"),
        (a.clone(), "two", "2:two"),
        (key("one", "other", "thread"), "isolated", "1:isolated"),
        (key("two", "member", "thread"), "owner", "1:owner"),
        (key("one", "member", "other"), "thread", "1:thread"),
        (a.clone(), "check", "permissions-denied"),
    ] {
        assert_eq!(start(k, p.clone(), input, on()).await.unwrap(), output);
    }
    let cancel = on();
    let hold = tokio::spawn(start(a.clone(), p.clone(), "hold", cancel.clone()));
    tokio::time::sleep(Duration::from_millis(100)).await;
    cancel.store(true, Ordering::Release);
    assert!(hold.await.unwrap().unwrap_err().contains("取消"));
    assert_eq!(
        start(a.clone(), p.clone(), "fresh", on()).await.unwrap(),
        "1:fresh"
    );
    assert!(start(a, p.clone(), "oversize", on())
        .await
        .unwrap_err()
        .contains("上限"));
    stop("test-connector", "one");
    stop("test-connector", "two");
}
#[tokio::test]
async fn v2_only_waits_for_completed_message_and_stop_cleans_active_turn() {
    let (_code, _secret, p) = fixture("2");
    let k = key("v2", "member", "thread");
    assert_eq!(
        start(k.clone(), p.clone(), "hello", on()).await.unwrap(),
        "1:hello"
    );
    let location = start(k.clone(), p.clone(), "location", on()).await.unwrap();
    let (pid, dir) = location.split_once(':').unwrap();
    let pid = pid.parse::<i32>().unwrap();
    use std::os::unix::fs::PermissionsExt;
    assert_eq!(fs::metadata(dir).unwrap().permissions().mode() & 0o077, 0);
    let hold = tokio::spawn(start(k, p, "hold", on()));
    tokio::time::sleep(Duration::from_millis(100)).await;
    stop("test-connector", "v2");
    assert!(hold.await.unwrap().is_err());
    tokio::time::timeout(Duration::from_secs(3), async {
        while Path::new(dir).exists() || unsafe { libc::kill(pid, 0) } == 0 {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
    })
    .await
    .expect("child and private workspace were not cleaned up");
}
#[tokio::test]
#[ignore = "only runs on machines with installed third-party CLIs; performs initialize only"]
async fn installed_programs_initialize_without_a_user_workspace() {
    let mut successes = 0;
    for id in installed() {
        match probe(&id).await {
            Ok(p) => {
                println!(
                    "{id}: ACP {:?} (initialize only)",
                    p.supported_protocol_versions
                );
                successes += 1;
            }
            Err(reason) => println!("{id}: {reason}"),
        }
    }
    assert!(
        successes > 0,
        "No installed ACP program completed initialize"
    );
}
