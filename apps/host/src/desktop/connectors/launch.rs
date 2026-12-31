//! Fixed installations only. No shell, user arguments, inherited environment,
//! caller filesystem, or credential passthrough.
use std::{
    fs,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::Stdio,
};
use tokio::process::Command;

pub(super) const IDS: &[&str] = &[
    "opencode",
    "commandcode",
    "kimi",
    "claude",
    "pi",
    "deepseek",
    "minimax",
];
#[derive(Clone)]
pub(super) struct Program {
    pub exe: PathBuf,
    pub args: Vec<String>,
    pub libraries: Vec<PathBuf>,
    pub electron: bool,
    pub private_server: bool,
    pub backend: Option<(&'static str, PathBuf, bool)>,
}
fn executable(p: &Path) -> bool {
    p.is_absolute()
        && fs::metadata(p).is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
}
fn native(header: &[u8]) -> bool {
    matches!(
        header.get(..4),
        Some(
            [0xcf, 0xfa, 0xed, 0xfe]
                | [0xfe, 0xed, 0xfa, 0xcf]
                | [0xca, 0xfe, 0xba, 0xbe]
                | [0xca, 0xfe, 0xba, 0xbf]
        )
    )
}
fn direct(p: PathBuf, args: &[&str]) -> Option<Program> {
    use std::io::Read;
    let mut magic = [0; 4];
    if !executable(&p)
        || fs::File::open(&p).ok()?.read_exact(&mut magic).is_err()
        || !native(&magic)
    {
        return None;
    }
    Some(Program {
        exe: p.canonicalize().ok()?,
        args: args.iter().map(|s| s.to_string()).collect(),
        libraries: vec![],
        electron: false,
        private_server: false,
        backend: None,
    })
}
fn node_runtimes() -> Vec<PathBuf> {
    // Native add-ons bundled with the CLIs target Node 24.
    let nvm = std::env::var_os("HOME")
        .map(PathBuf::from)
        .map(|p| p.join(".nvm/versions/node"));
    let mut runtimes = Vec::new();
    if let Some(versions) = nvm.and_then(|p| fs::read_dir(p).ok()) {
        for d in versions.flatten().take(64) {
            let v = d.file_name();
            if v.to_str().is_some_and(|v| {
                v.starts_with("v24.") && v[1..].bytes().all(|b| b.is_ascii_digit() || b == b'.')
            }) {
                runtimes.push(d.path().join("bin/node"));
            }
        }
        runtimes.sort_by(|a, b| b.cmp(a));
    }
    runtimes.extend([
        PathBuf::from("/opt/homebrew/bin/node"),
        PathBuf::from("/usr/local/bin/node"),
    ]);
    runtimes
}
fn node_program(script: PathBuf, library: PathBuf, args: &[&str]) -> Option<Program> {
    let script = script.canonicalize().ok()?;
    let library = library.canonicalize().ok()?;
    if !script.starts_with(&library) || !script.is_file() {
        return None;
    }
    let mut p = node_runtimes().into_iter().find_map(|n| direct(n, args))?;
    p.args.insert(0, script.to_str()?.into());
    // npm installs package dependencies beside the adapter in node_modules.
    // This directory carries application code only, separate from user profiles.
    let modules = library
        .ancestors()
        .find(|p| p.file_name().is_some_and(|n| n == "node_modules"))?;
    p.libraries.push(modules.to_owned());
    Some(p)
}
pub(super) fn find(id: &str) -> Option<Program> {
    if !cfg!(target_os = "macos") || !Path::new("/usr/bin/sandbox-exec").is_file() {
        return None;
    }
    let home = PathBuf::from(std::env::var_os("HOME")?);
    match id {
        "opencode" | "kimi" => {
            let suffix = if id == "kimi" {
                ".kimi-code/bin/kimi"
            } else {
                ".opencode/bin/opencode"
            };
            let exe = [
                home.join(suffix),
                Path::new("/opt/homebrew/bin").join(id),
                Path::new("/usr/local/bin").join(id),
            ]
            .into_iter()
            .find(|p| executable(p))?;
            let mut p = direct(exe, &["acp"])?;
            p.private_server = id == "opencode";
            Some(p)
        }
        "commandcode" => {
            let lib = home.join(".bun/install/global/node_modules/command-code");
            node_program(
                lib.join("dist/index.mjs"),
                lib,
                &["--no-auto-update", "--safe-mode", "--no-skills", "acp"],
            )
        }
        "deepseek" => {
            let bundle = Path::new("/Applications/DeepSeek Harness.app/Contents");
            let mut p = direct(bundle.join("MacOS/DeepSeek Harness"), &[])?;
            if !bundle.join("Resources/app.asar").is_file() {
                return None;
            }
            p.args=vec!["--expose-internals".into(),bundle.join("Resources/app.asar/dsh/node_modules/@deepseek-ai/dsh-desktop-host/lib/cli.js").to_str()?.into(),"acp".into()];
            p.electron = true;
            p.libraries.push(bundle.into());
            Some(p)
        }
        "minimax" => {
            let base = home.join(".minimax-code");
            let current = fs::read_to_string(base.join("current")).ok()?;
            let v = current.trim();
            if v.is_empty()
                || v.len() > 64
                || !v
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b".-_".contains(&b))
                || v.starts_with('.')
            {
                return None;
            }
            let lib = base
                .join("releases")
                .join(v)
                .join("lib/node_modules/@minimax-ai/code");
            node_program(lib.join("cli.js"), lib, &["acp"])
        }
        "claude" | "pi" => {
            let (package, script) = if id == "claude" {
                ("@agentclientprotocol/claude-agent-acp", "dist/index.js")
            } else {
                ("pi-acp", "dist/index.js")
            };
            let runtimes = node_runtimes();
            let mut roots = vec![
                home.join(".bun/install/global/node_modules"),
                home.join(".local/lib/node_modules"),
            ];
            roots.extend(
                runtimes
                    .iter()
                    .filter_map(|n| Some(n.parent()?.parent()?.join("lib/node_modules"))),
            );
            let mut p = roots.into_iter().find_map(|root| {
                let lib = root.join(package);
                node_program(lib.join(script), lib, &[])
            })?;
            let executable = runtimes
                .iter()
                .filter_map(|n| n.parent())
                .map(|bin| bin.join(id))
                .chain([home.join(".local/bin").join(id)])
                .find(|f| executable(f))
                .and_then(|f| f.canonicalize().ok());
            if let Some(path) = executable {
                use std::io::Read;
                let mut header = [0; 20];
                let count = fs::File::open(&path).ok()?.read(&mut header).ok()?;
                let script = header[..count].starts_with(b"#!/usr/bin/env node");
                if script || native(&header) {
                    if let Some(module_root) =
                        path.ancestors().find(|p| p.ends_with("node_modules"))
                    {
                        p.libraries.push(module_root.to_owned());
                    }
                    p.backend = Some((
                        if id == "claude" {
                            "CLAUDE_CODE_EXECUTABLE"
                        } else {
                            "PI_ACP_PI_COMMAND"
                        },
                        path,
                        script,
                    ));
                }
            }
            Some(p)
        }
        _ => None,
    }
}

pub(super) fn spawn(
    p: &Program,
    dir: &tempfile::TempDir,
    network: bool,
) -> Result<tokio::process::Child, String> {
    let root = dir
        .path()
        .canonicalize()
        .map_err(|_| "无法创建隔离目录。")?;
    let cwd = root.join("workspace");
    let home = root.join("home");
    let temp = root.join("tmp");
    for path in [&cwd, &home, &temp] {
        std::fs::create_dir(path).map_err(|_| "无法创建隔离目录。")?;
    }
    let mut cmd = Command::new("/usr/bin/sandbox-exec");
    // Paths are passed as sandbox parameters, never interpolated into policy syntax.
    let mut policy = String::from(
        r#"(version 1)
(deny default)
(import "system.sb")
(allow process-fork sysctl-read dynamic-code-generation)
(allow file-read-metadata)
(allow file-read* file-map-executable (literal (param "EXE")) (subpath "/opt/homebrew/Cellar") (subpath "/usr/local/Cellar"))
(allow file-read* (literal "/opt/homebrew/etc/openssl@4/openssl.cnf") (literal "/opt/homebrew/etc/openssl@3/openssl.cnf") (literal "/usr/local/etc/openssl@3/openssl.cnf") (literal "/etc/ssl/cert.pem") (literal "/private/etc/ssl/cert.pem"))
(allow file-read* file-write* (subpath (param "BOX")))
(allow process-exec (literal (param "EXE")) (literal "/usr/bin/false"))
(allow signal (target self))
"#,
    );
    if p.private_server {
        // OpenCode 2.7 launches its own "serve --stdio --port 0" process.
        // Kernel rules forbid listening outside localhost (even for real turns).
        policy.push_str("(allow network-bind network-inbound (local ip \"localhost:*\"))\n(allow network-outbound (remote ip \"localhost:*\"))\n");
    } else if network {
        policy.push_str("(allow network-outbound (remote tcp))\n");
    }
    if let Some((_, path, script)) = &p.backend {
        cmd.arg("-D").arg(format!("BACKEND={}", path.display()));
        policy.push_str(
            "(allow file-read* file-map-executable process-exec (literal (param \"BACKEND\")))\n",
        );
        if *script {
            policy.push_str("(allow process-exec (literal \"/usr/bin/env\"))\n");
        }
    }
    for (i, path) in p.libraries.iter().enumerate() {
        cmd.arg("-D").arg(format!("LIB{i}={}", path.display()));
        policy.push_str(&format!(
            "(allow file-read* file-map-executable (subpath (param \"LIB{i}\")))\n"
        ));
    }
    cmd.arg("-D")
        .arg(format!("EXE={}", p.exe.display()))
        .arg("-D")
        .arg(format!("BOX={}", root.display()))
        .arg("-p")
        .arg(policy)
        .arg(&p.exe)
        .args(&p.args)
        .current_dir(cwd)
        .env_clear()
        .env("HOME", &home)
        .env("TMPDIR", &temp)
        .env("XDG_CONFIG_HOME", home.join(".config"))
        .env("XDG_DATA_HOME", home.join(".local/share"))
        .env("XDG_CACHE_HOME", home.join(".cache"))
        .env("PATH", "/usr/bin:/bin")
        .env("SHELL", "/usr/bin/false")
        .env("NO_COLOR", "1")
        .env("CI", "1")
        .env("LANG", "en_US.UTF-8")
        .env("OPENCODE_DISABLE_AUTOUPDATE", "true")
        .env("OPENCODE_CONFIG_CONTENT", r#"{"permission":"deny"}"#)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .process_group(0);
    if p.private_server {
        use std::io::Read;
        let mut random = [0u8; 32];
        fs::File::open("/dev/urandom")
            .and_then(|mut f| f.read_exact(&mut random))
            .map_err(|_| "无法保护本机私有服务。")?;
        let secret = random
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect::<String>();
        cmd.env("OPENCODE_SERVER_PASSWORD", secret);
    }
    if let Some((var, path, script)) = &p.backend {
        cmd.env(var, path);
        if *script {
            let bin = p.exe.parent().ok_or("Node 运行环境不可用。")?;
            cmd.env(
                "PATH",
                std::env::join_paths([bin, Path::new("/usr/bin"), Path::new("/bin")])
                    .map_err(|_| "Node 路径无效。")?,
            );
        }
    }
    cmd.env("PI_SKIP_VERSION_CHECK", "1");
    if p.electron {
        cmd.env("ELECTRON_RUN_AS_NODE", "1");
    }
    cmd.spawn().map_err(|_| "无法启动本机 ACP 程序。".into())
}
