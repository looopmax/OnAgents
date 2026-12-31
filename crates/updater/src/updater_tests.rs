use crate::canonical::to_python_canonical;
use crate::job::{validate_job, verify_package, Job};
use crate::linux::{precheck_archive, run_linux_job, verify_manifest};
use crate::util::{hex_encode, now_unix};
use ring::digest;
use ring::rand::SystemRandom;
use ring::signature::{Ed25519KeyPair, KeyPair};
use serde_json::{json, Value};
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use tempfile::TempDir;

pub fn sha256_file(path: &Path) -> String {
    let mut f = fs::File::open(path).unwrap();
    let mut ctx = digest::Context::new(&digest::SHA256);
    let mut buf = [0u8; 65536];
    loop {
        let n = f.read(&mut buf).unwrap();
        if n == 0 {
            break;
        }
        ctx.update(&buf[..n]);
    }
    hex_encode(ctx.finish().as_ref())
}

pub fn make_job(pkg: &Path, channel: &str, target: &str, from: u64, to: u64, up: &Path) -> Job {
    let size = fs::metadata(pkg).unwrap().len();
    Job {
        from_build: from,
        to_build: to,
        channel: channel.to_string(),
        target: target.to_string(),
        package_path: pkg.to_string_lossy().into_owned(),
        sha256: sha256_file(pkg),
        size,
        workspace_schema: 8,
        parent_pid: 999_999,
        updates_root: up.to_string_lossy().into_owned(),
        relaunch: false,
        app_path: String::new(),
        install_root: String::new(),
        team_id: String::new(),
        allow_adhoc: true,
        manifest_path: String::new(),
        public_key_hex: String::new(),
        allowed_thumbprints: Vec::new(),
        previous_package_path: String::new(),
        lock_dir: up.join("test-locks").to_string_lossy().into_owned(),
    }
}

fn write_ustar_entry(buf: &mut Vec<u8>, name: &str, typeflag: u8, data: &[u8]) {
    let mut h = [0u8; 512];
    let nb = name.as_bytes();
    let n = nb.len().min(100);
    h[..n].copy_from_slice(&nb[..n]);
    h[100..108].copy_from_slice(b"0000755\0");
    h[108..116].copy_from_slice(b"0000000\0");
    h[116..124].copy_from_slice(b"0000000\0");
    let sz = format!("{:011o}\0", if typeflag == b'5' { 0 } else { data.len() });
    h[124..136].copy_from_slice(sz.as_bytes());
    h[136..148].copy_from_slice(b"00000000000\0");
    for b in &mut h[148..156] {
        *b = b' ';
    }
    h[156] = typeflag;
    h[257..263].copy_from_slice(b"ustar\0");
    h[263..265].copy_from_slice(b"00");
    let sum: u32 = h.iter().map(|&b| b as u32).sum();
    h[148..156].copy_from_slice(format!("{:06o}\0 ", sum).as_bytes());
    buf.extend_from_slice(&h);
    if typeflag != b'5' {
        buf.extend_from_slice(data);
        let pad = (512 - (data.len() % 512)) % 512;
        buf.resize(buf.len() + pad, 0);
    }
}

fn write_raw_tar_gz(path: &Path, entries: &[(&str, u8, &[u8])]) {
    let mut raw = Vec::new();
    for (name, tf, data) in entries {
        write_ustar_entry(&mut raw, name, *tf, data);
    }
    raw.resize(raw.len() + 1024, 0);
    let mut child = Command::new("gzip")
        .arg("-c")
        .stdin(std::process::Stdio::piped())
        .stdout(fs::File::create(path).unwrap())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(&raw).unwrap();
    assert!(child.wait().unwrap().success());
}

#[test]
fn canonical_matches_python() {
    let v: Value = serde_json::from_str(
        r#"{"z": "中文😀\"\\\n\r\t\u0008\f\u0001\u001f\u007f", "a": [{"b": true, "a": null}, -12, 0], "é": "ü"}"#,
    )
    .unwrap();
    let out = to_python_canonical(&v).unwrap();
    let expected = "{\"a\":[{\"a\":null,\"b\":true},-12,0],\"z\":\"\\u4e2d\\u6587\\ud83d\\ude00\\\"\\\\\\n\\r\\t\\b\\f\\u0001\\u001f\\u007f\",\"\\u00e9\":\"\\u00fc\"}";
    assert_eq!(std::str::from_utf8(&out).unwrap(), expected);

    let float_v: Value = serde_json::from_str(r#"{"x": 1.5}"#).unwrap();
    assert!(to_python_canonical(&float_v).is_err());
}

fn build_tar_bundle(base: &Path, omit: Option<&str>) -> PathBuf {
    let src_dir = base.join(format!("src-{}", crate::util::random_hex(4)));
    let app = src_dir.join("OnAgents");
    fs::create_dir_all(app.join("lib")).unwrap();
    fs::create_dir_all(app.join("data")).unwrap();
    let files: [(&str, &[u8]); 5] = [
        ("onagents", b"#!/bin/sh\nexit 0\n"),
        ("onagents-host", b"#!/bin/sh\nexit 0\n"),
        ("data/release.json", b"{}\n"),
        ("lib/libapp.so", b"\x7fELF"),
        ("lib/libflutter_linux_gtk.so", b"\x7fELF"),
    ];
    for (rel, content) in files {
        if omit == Some(rel) {
            continue;
        }
        fs::write(app.join(rel), content).unwrap();
    }
    let tar_path = base.join(format!("bundle-{}.tar.gz", crate::util::random_hex(4)));
    assert!(Command::new("/usr/bin/tar")
        .arg("-czf")
        .arg(&tar_path)
        .arg("-C")
        .arg(&src_dir)
        .arg("OnAgents")
        .status()
        .unwrap()
        .success());
    tar_path
}

#[test]
fn linux_archive_precheck_paths_and_links() {
    let tmp = TempDir::new().unwrap();
    let good = build_tar_bundle(tmp.path(), None);
    assert!(precheck_archive(&good).is_ok());

    let traversal = tmp.path().join("traversal.tar.gz");
    write_raw_tar_gz(&traversal, &[("../evil", b'-', b"pwn")]);
    assert_eq!(
        precheck_archive(&traversal).unwrap_err().code,
        "package_invalid"
    );

    let abs = tmp.path().join("abs.tar.gz");
    write_raw_tar_gz(&abs, &[("/abs", b'-', b"pwn")]);
    assert_eq!(precheck_archive(&abs).unwrap_err().code, "package_invalid");

    let dup = tmp.path().join("dup.tar.gz");
    write_raw_tar_gz(
        &dup,
        &[("OnAgents/a", b'-', b"1"), ("OnAgents/a", b'-', b"2")],
    );
    assert_eq!(precheck_archive(&dup).unwrap_err().code, "package_invalid");

    let link = tmp.path().join("link.tar.gz");
    write_raw_tar_gz(
        &link,
        &[("OnAgents/", b'5', b""), ("OnAgents/l", b'2', b"")],
    );
    assert_eq!(precheck_archive(&link).unwrap_err().code, "package_invalid");
}

#[test]
fn linux_manifest_ed25519_verify() {
    let tmp = TempDir::new().unwrap();
    let pkg = build_tar_bundle(tmp.path(), None);
    let job_base = make_job(
        &pkg,
        "preview",
        "linux-x64-tar",
        10,
        11,
        &tmp.path().join("upd"),
    );
    let rng = SystemRandom::new();
    let pkcs8 = Ed25519KeyPair::generate_pkcs8(&rng).unwrap();
    let kp = Ed25519KeyPair::from_pkcs8(pkcs8.as_ref()).unwrap();
    let body = json!({
        "channel": "preview",
        "size": job_base.size,
        "sha256": job_base.sha256,
        "package": {"build": 11, "login": true, "workspace": 8},
        "issued": now_unix() - 10,
        "expires": now_unix() + 3600,
    });
    let mut msg = b"OnAgents/Linux/package/v1\x00".to_vec();
    msg.extend_from_slice(&to_python_canonical(&body).unwrap());
    let sig = kp.sign(&msg);
    let envelope = json!({"body": body, "signature": hex_encode(sig.as_ref())});
    let mpath = tmp.path().join("manifest.json");
    fs::write(&mpath, serde_json::to_vec(&envelope).unwrap()).unwrap();

    let mut j = job_base.clone();
    j.manifest_path = mpath.to_string_lossy().into_owned();
    j.public_key_hex = hex_encode(kp.public_key().as_ref());
    assert!(verify_manifest(&j).is_ok());

    j.public_key_hex = hex_encode(&[7u8; 32]);
    assert_eq!(verify_manifest(&j).unwrap_err().code, "manifest_invalid");
}

#[test]
fn linux_slots_atomic_install_and_replay_protection() {
    let tmp = TempDir::new().unwrap();
    let root = tmp.path().join("slots-root");
    let updates = tmp.path().join("updates");
    let pkg1 = build_tar_bundle(tmp.path(), None);
    let mut j1 = make_job(&pkg1, "preview", "linux-x64-tar", 10, 11, &updates);
    j1.install_root = root.to_string_lossy().into_owned();

    run_linux_job(&j1, true).unwrap();
    assert!(!root.exists(), "verify-only must not touch install root");

    fs::create_dir_all(&j1.lock_dir).unwrap();
    let lock_file = fs::File::create(Path::new(&j1.lock_dir).join("host.lock")).unwrap();
    crate::util::flock_exclusive_nb(&lock_file).unwrap();
    assert_eq!(run_linux_job(&j1, false).unwrap_err().code, "host_busy");
    drop(lock_file);
    run_linux_job(&j1, false).unwrap();
    assert!(root.join("current").is_symlink());
    let s1: Value = serde_json::from_slice(&fs::read(current_state_path(&root)).unwrap()).unwrap();
    assert_eq!(s1["highest"].as_u64(), Some(11));
    assert!(s1["previous"].is_null());

    let pkg2 = build_tar_bundle(tmp.path(), None);
    let mut j2 = make_job(&pkg2, "preview", "linux-x64-tar", 11, 12, &jpg_upd(&tmp));
    j2.install_root = j1.install_root.clone();
    run_linux_job(&j2, false).unwrap();
    let s2: Value = serde_json::from_slice(&fs::read(current_state_path(&root)).unwrap()).unwrap();
    assert_eq!(s2["highest"].as_u64(), Some(12));
    assert!(s2["previous"].as_str().is_some());

    let current_before = fs::read_link(root.join("current")).unwrap();
    let mut replay = make_job(&pkg1, "preview", "linux-x64-tar", 11, 11, &updates);
    replay.install_root = j1.install_root.clone();
    assert_eq!(
        run_linux_job(&replay, false).unwrap_err().code,
        "build_replay"
    );

    let mut bad_hash = make_job(&pkg2, "preview", "linux-x64-tar", 12, 13, &updates);
    bad_hash.install_root = j1.install_root.clone();
    bad_hash.sha256 = "0".repeat(64);
    assert_eq!(
        verify_package(&bad_hash).unwrap_err().code,
        "package_hash_mismatch"
    );

    let missing_pkg = build_tar_bundle(tmp.path(), Some("lib/libapp.so"));
    let mut j_missing = make_job(&missing_pkg, "preview", "linux-x64-tar", 12, 13, &updates);
    j_missing.install_root = j1.install_root.clone();
    assert_eq!(
        run_linux_job(&j_missing, false).unwrap_err().code,
        "package_invalid"
    );
    assert_eq!(fs::read_link(root.join("current")).unwrap(), current_before);
}

fn current_state_path(root: &Path) -> PathBuf {
    let link = fs::read_link(root.join("current")).unwrap();
    root.join(link.parent().unwrap()).join("state.json")
}

fn jpg_upd(tmp: &TempDir) -> PathBuf {
    tmp.path().join("updates2")
}

#[test]
fn job_validation_and_symlink_package_rejected() {
    let tmp = TempDir::new().unwrap();
    let pkg = tmp.path().join("pkg.bin");
    fs::write(&pkg, b"hello").unwrap();
    let mut job = make_job(&pkg, "stable", "linux-x64-tar", 1, 2, &tmp.path().join("u"));
    assert_eq!(validate_job(&job, true).unwrap_err().code, "invalid_job");

    let link = tmp.path().join("pkg-link.bin");
    std::os::unix::fs::symlink(&pkg, &link).unwrap();
    job.channel = "preview".to_string();
    job.package_path = link.to_string_lossy().into_owned();
    assert_eq!(
        verify_package(&job).unwrap_err().code,
        "package_hash_mismatch"
    );
}

#[cfg(target_os = "macos")]
mod mac_tests {
    use super::*;
    use crate::macos::{rollback_macos, run_macos_job};
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn macos_verify_only_and_atomic_install_and_rollback() {
        let tmp = TempDir::new().unwrap();
        let (_h_old, old_parent) = (TempDir::new().unwrap(), PathBuf::new());
        let _ = (old_parent, _h_old);

        let h_old = make_holder("old");
        let old_app = h_old.path().join("OnAgents.app");
        sign_app(&old_app, "dev.looopmax.onagents", "old");

        let h_new = make_holder("new");
        let new_app = h_new.path().join("OnAgents.app");
        sign_app(&new_app, "dev.looopmax.onagents", "new");
        let z_new = tmp.path().join("new.zip");
        zip_of(&new_app, &z_new);

        let updates = tmp.path().join("updates");
        let install_dir = tmp.path().join("install");
        let dest_app = install_dir.join("OnAgents.app");
        copy_old(&old_app, &dest_app);

        let mut job = make_job(&z_new, "preview", "macos", 10, 11, &updates);
        job.app_path = dest_app.to_string_lossy().into_owned();
        job.install_root = install_dir.to_string_lossy().into_owned();

        assert!(run_macos_job(&job, true).is_ok());
        assert!(!updates.exists());

        run_macos_job(&job, false).unwrap();
        let payload = fs::read_to_string(dest_app.join("Contents/Resources/payload.txt")).unwrap();
        assert_eq!(payload.trim(), "new");
        let rec: Value =
            serde_json::from_slice(&fs::read(updates.join("updater-state.json")).unwrap()).unwrap();
        assert_eq!(rec["highestBuild"].as_u64(), Some(11));
        assert!(updates.join("rollback-meta.json").is_file());
        assert!(updates.join("rollback-backup/OnAgents.app").is_dir());

        assert_eq!(run_macos_job(&job, false).unwrap_err().code, "build_replay");
        assert_eq!(
            fs::read_to_string(dest_app.join("Contents/Resources/payload.txt"))
                .unwrap()
                .trim(),
            "new"
        );

        rollback_macos(&dest_app, &updates).unwrap();
        assert_eq!(
            fs::read_to_string(dest_app.join("Contents/Resources/payload.txt"))
                .unwrap()
                .trim(),
            "old"
        );

        // tamper after signing must fail codesign verify
        let h_t = make_holder("tamper");
        let t_app = h_t.path().join("OnAgents.app");
        sign_app(&t_app, "dev.looopmax.onagents", "tamper");
        fs::remove_file(t_app.join("Contents/Resources/payload.txt")).unwrap();
        fs::write(
            t_app.join("Contents/Resources/payload.txt"),
            b"after-signature-change",
        )
        .unwrap();
        let z_t = tmp.path().join("tamper.zip");
        zip_of(&t_app, &z_t);
        let j_t = make_job(&z_t, "preview", "macos", 10, 12, &updates);
        assert_eq!(
            run_macos_job(&j_t, true).unwrap_err().code,
            "signature_invalid"
        );

        // wrong bundle id
        let h_b = make_holder("badid");
        let b_app = h_b.path().join("OnAgents.app");
        sign_app(&b_app, "com.wrong.id", "bad");
        let z_b = tmp.path().join("bad.zip");
        zip_of(&b_app, &z_b);
        let j_b = make_job(&z_b, "preview", "macos", 10, 12, &updates);
        assert_eq!(
            run_macos_job(&j_b, true).unwrap_err().code,
            "package_invalid"
        );

        // stable channel rejects ad-hoc
        let mut j_s = make_job(&z_new, "preview", "macos", 10, 12, &updates);
        j_s.allow_adhoc = false;
        assert_eq!(
            run_macos_job(&j_s, true).unwrap_err().code,
            "missing_team_id"
        );
        j_s.channel = "stable".to_string();
        j_s.allow_adhoc = true;
        assert_eq!(validate_job(&j_s, true).unwrap_err().code, "invalid_job");
    }

    fn zip_of(app: &Path, zip: &Path) {
        assert!(Command::new("/usr/bin/ditto")
            .args(["-c", "-k", "--keepParent"])
            .arg(app)
            .arg(zip)
            .status()
            .unwrap()
            .success());
    }

    fn make_holder(prefix: &str) -> TempDir {
        tempfile::Builder::new()
            .prefix(prefix)
            .tempdir_in("/tmp")
            .unwrap()
    }

    fn copy_old(src: &Path, dst: &Path) {
        assert!(Command::new("/usr/bin/ditto")
            .arg(src)
            .arg(dst)
            .status()
            .unwrap()
            .success());
    }

    fn sign_app(app: &Path, bundle_id: &str, marker: &str) {
        let macos = app.join("Contents/MacOS");
        fs::create_dir_all(&macos).unwrap();
        let res = app.join("Contents/Resources");
        fs::create_dir_all(&res).unwrap();
        fs::write(res.join("payload.txt"), format!("{marker}\n")).unwrap();
        fs::write(
            macos.join("OnAgents"),
            format!("#!/bin/sh\necho {marker}\n"),
        )
        .unwrap();
        fs::write(macos.join("onagents-host"), b"#!/bin/sh\nexit 0\n").unwrap();
        fs::set_permissions(macos.join("OnAgents"), fs::Permissions::from_mode(0o755)).unwrap();
        fs::set_permissions(
            macos.join("onagents-host"),
            fs::Permissions::from_mode(0o755),
        )
        .unwrap();
        let plist = format!(
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>{bundle_id}</string><key>CFBundleExecutable</key><string>OnAgents</string></dict></plist>"
        );
        fs::write(app.join("Contents/Info.plist"), plist).unwrap();
        assert!(Command::new("/usr/bin/codesign")
            .args([
                "--force",
                "--sign",
                "-",
                "--identifier",
                "dev.looopmax.onagents.host"
            ])
            .arg(macos.join("onagents-host"))
            .status()
            .unwrap()
            .success());
        assert!(Command::new("/usr/bin/codesign")
            .args(["--force", "--sign", "-"])
            .arg(app)
            .status()
            .unwrap()
            .success());
    }
}
