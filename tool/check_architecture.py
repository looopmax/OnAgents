"""Check production dependency graphs and the Android process boundary."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]

# Allowed local production dependencies. Tests may compose the same public APIs.
RUST = {
    "core": set(),
    "credentials": set(),
    "memory": set(),
    "tools": set(),
    "models": {"core", "memory"},
    "scheduler": {"core", "memory", "models", "tools"},
    "runtime": {"core", "models", "scheduler", "tools"},
    "bridge": {"core", "runtime"},
    "cluster": {"core"},
    "mail": {"credentials", "core", "cluster"},
    "network": {"credentials", "core", "cluster", "mail"},
    "mobile": {"bridge", "core", "mail", "network", "runtime", "storage", "tools"},
    "storage": {"credentials", "core", "cluster", "memory", "scheduler"},
    "host": {"credentials", "bridge", "core", "mobile", "models", "network", "runtime", "storage", "tools"},
    "updater": set(),
}
PORTABLE = {"cluster", "runtime", "bridge", "core", "memory", "models", "scheduler", "tools"}

DART = {
    "packages/client_sdk": set(),
    "packages/platform": {"client_sdk"},
    "packages/ui": set(),
    "packages/chat": {"ui", "client_sdk"},
    "apps/client": {"ui", "chat", "platform", "client_sdk"},
    "packages/demo": set(),
    "examples/demo": {"demo", "ui"},
}


def check(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(f"Architecture violation: {message}")


def cargo(*args: str) -> str:
    return subprocess.check_output(["cargo", *args, "--locked"], cwd=ROOT, text=True)


def portable_sources(name: str, folder: Path) -> None:
    # Dependency graphs cannot see a new process, socket or filesystem call
    # through std. Catch direct paths and grouped imports in first-party code.
    system = r"(?:fs|net|os|process|thread|env)"
    for source in (folder / "src").rglob("*.rs"):
        if name == "tools" and source == folder / "src/linux.rs":
            continue
        code = re.sub(r"(?m)//.*$|/\*[\s\S]*?\*/", "", source.read_text())
        direct = re.search(rf"\bstd\s*::\s*{system}\b", code)
        groups = re.findall(r"\bstd\s*::\s*(\{[^;]+);", code)
        grouped = any(re.search(rf"[{{,]\s*{system}\b", group) for group in groups)
        check(not (direct or grouped), f"{source} imports a system API via std")
        check(not re.search(r"\buse\s+std\s+(?:as\s+\w+\s*)?;", code),
              f"{source} aliases the entire standard library")


def rust(target: str | None) -> None:
    manifests = json.loads(cargo("metadata", "--no-deps", "--format-version", "1"))
    packages = {pkg["name"]: pkg for pkg in manifests["packages"]}
    # Cargo expands crates/* even if no existing crate depends on the new
    # member. Do not let a production component skip review by omission.
    production = {name for name, pkg in packages.items()
                  if not Path(pkg["manifest_path"]).is_relative_to(ROOT / "tests")}
    unknown = production - {f"onagents-{name}" for name in RUST}
    check(not unknown, f"unclassified Rust components: {sorted(unknown)}")
    for name, allowed in RUST.items():
        pkg = packages.get(f"onagents-{name}")
        folder = ROOT / ("apps" if name == "host" else "crates") / name
        check(pkg and Path(pkg["manifest_path"]) == folder / "Cargo.toml", f"missing {folder}")
        if name in PORTABLE:
            portable_sources(name, folder)
        for dep in pkg["dependencies"]:
            if dep["kind"] == "dev":
                continue
            if name == "mobile" and dep["name"] == "onagents-network":
                device = dep.get("target") == 'cfg(any(target_os = "ios", target_os = "android"))'
                controller_fixture = (
                    dep.get("target") == 'cfg(any(target_os = "macos", target_os = "linux"))'
                    and dep["optional"] and "dep:onagents-network" in pkg["features"].get("controller-test", [])
                )
                check(device or controller_fixture,
                      "Only Android, iOS and the controller test embed the mobile iroh adapter")
            if name == "host" and dep["name"] == "onagents-mobile":
                check(dep.get("target") == "cfg(windows)", "Only Windows uses the foreground process adapter")
            if dep.get("path") or dep["name"].startswith("onagents-"):
                check(dep.get("path") and dep["name"] in {f"onagents-{d}" for d in allowed}
                      and Path(dep["path"]) == ROOT / "crates" / dep["name"].removeprefix("onagents-"),
                      f'{name} imports {dep["name"]}')
            elif name in PORTABLE and dep["kind"] != "build":
                # The sole optional native dependency implements a Linux-only file capability.
                linux_only = (name == "tools" and dep["name"] == "rustix" and dep["optional"]
                              and ('target_os = "linux"' in (dep["target"] or "")
                                   or 'target_os = "macos"' in (dep["target"] or ""))
                              and (('target_os = "macos"' in (dep['target'] or '')) or 'not(target_env = "ohos")' in dep['target']))
                check(linux_only or dep["name"] in {"serde", "serde_json", "prost", "sha2"},
                      f'unexpected runtime dependency of {name}: {dep["name"]}')

    # Feature resolution matters: checking manifests alone would miss a default
    # feature that pulls in a native adapter or executor transitively.
    args = ["--target", target] if target else []
    tree = cargo("tree", "--edges", "normal", "--prefix", "none",
                 "-p", "onagents-runtime", "-p", "onagents-bridge", "-p", "onagents-cluster", *args)
    names = {line.split()[0] for line in tree.splitlines() if line.strip()}
    forbidden = {"rusqlite", "libsqlite3-sys", "tokio", "reqwest", "socket2", "quinn", "rustls", "rcgen", "fs2",
                 "llama-cpp-2", "llama-cpp-sys-2", "rustix"}
    blocked = (names & forbidden) | {
        name for name in names if name.startswith("onagents-")
        and name.removeprefix("onagents-") not in PORTABLE
    }
    check(not blocked, f"Harness links {sorted(blocked)}")
    mail = cargo("tree", "--edges", "normal", "--prefix", "none", "-p", "onagents-mail", *args)
    imported = {line.split()[0] for line in mail.splitlines() if line.strip()}
    denied = imported & (forbidden | {"onagents-host", "onagents-network", "onagents-storage",
                                      "onagents-runtime", "onagents-bridge", "onagents-mobile"})
    check(not denied, f"Account mail links {sorted(denied)}")
    # SQLite is shared. Android and iOS share the account network stack. No mobile
    # target may pull in the desktop executor or inference backend.
    mobile = cargo("tree", "--edges", "normal", "--prefix", "none", "-p", "onagents-mobile", *args)
    linked = {line.split()[0] for line in mobile.splitlines() if line.strip()}
    forbidden_mobile = (forbidden - {"rusqlite", "libsqlite3-sys", "fs2"}) | {
        "onagents-host", "onagents-network"
    }
    if target and ("-apple-ios" in target or "-linux-android" in target):
        # The foreground adapter uses the shared QUIC implementation. Core
        # and mail remain portable, and the desktop executor stays excluded.
        forbidden_mobile -= {"onagents-network","tokio","reqwest","socket2","quinn","rustls","rcgen","rustix"}
        check({"onagents-network", "iroh"} <= linked, "Missing mobile iroh account transport")
    check(not linked & forbidden_mobile, f"Mobile adapter links {sorted(linked & forbidden_mobile)}")
    print("PASS  Rust dependency boundaries", target or "(native)")


def android() -> None:
    root = ROOT / "apps/client/android/app/src/main"
    app = ET.parse(root / "AndroidManifest.xml").find("application")
    ns = "{http://schemas.android.com/apk/res/android}"
    check(app is not None and app.get(ns + "process") is None, "unexpected client process")
    clients = [a for a in app.findall("activity") if a.get(ns + "name") == ".MainActivity"]
    check(len(clients) == 1 and clients[0].get(ns + "process") is None,
          "MainActivity must run in the client process")
    check(clients[0].get(ns + "launchMode") == "singleTask"
          and clients[0].get(ns + "documentLaunchMode") == "never",
          "MainActivity must reuse the existing client task")
    services = [s for s in app.findall("service") if s.get(ns + "name") == ".HarnessService"]
    check(len(services) == 1 and services[0].get(ns + "process") == ":harness"
          and services[0].get(ns + "exported") == "false"
          and services[0].get(ns + "stopWithTask") == "false",
          "HarnessService must run privately and independently of the UI task")
    package = root / "kotlin/dev/looopmax/onagents"
    endpoint, service = package / "HarnessEndpoint.kt", package / "HarnessService.kt"
    check(endpoint.is_file() and service.is_file(), "missing private Harness service or endpoint")
    for source in root.rglob("*"):
        if source.suffix not in {".kt", ".java"} or source == endpoint:
            continue
        code = re.sub(r"(?m)//.*$|/\*[\s\S]*?\*/", "", source.read_text())
        check(source == service or not re.search(r"\bHarnessEndpoint\b", code),
              f"{source} references the service-side HarnessEndpoint")
        check(not re.search(r'\bNativeHarness\b|loadLibrary\s*\(\s*"onagents_mobile"', code),
              f"{source} bypasses the private Harness endpoint")
    print("PASS  Android client and private Harness service boundary")


def dart() -> None:
    manifests = {p.parent.relative_to(ROOT).as_posix()
                 for base in ("apps", "packages", "examples")
                 for p in (ROOT / base).glob("*/pubspec.yaml")}
    unknown = manifests - DART.keys()
    check(not unknown, f"unclassified Dart components: {sorted(unknown)}")
    for path, allowed in DART.items():
        folder = ROOT / path
        graph = folder / ".dart_tool/package_graph.json"
        if not graph.is_file():
            raise SystemExit(f"Missing {graph}. Resolve dependencies with tool/check.sh first.")
        data = json.loads(graph.read_text())
        root, = data["roots"]
        deps = {p["name"]: set(p.get("dependencies", [])) for p in data["packages"]}
        expected = {"apps/client": "onagents", "examples/demo": "onagents_demo_app"}
        check(root == expected.get(path, f"onagents_{folder.name}"), f"unexpected package at {path}")
        direct = deps[root]
        local = {name for name in direct if name == "onagents" or name.startswith("onagents_")}
        bad = local - {f"onagents_{d}" for d in allowed}
        check(not bad, f"{path} imports {sorted(bad)}")
        reachable = set()
        pending = [root]
        while pending:
            node = pending.pop()
            if node not in reachable:
                reachable.add(node)
                pending.extend(deps[node])
        if path not in {"packages/demo", "examples/demo"}:
            check("onagents_demo" not in reachable and "onagents_demo_app" not in reachable,
                  f"{path} links the synthetic prototype")
        if path == "packages/client_sdk":
            check("flutter" not in reachable, "Dart SDK depends on Flutter")
        for source in (folder / "lib").rglob("*.dart"):
            code = source.read_text()
            if path in {"packages/client_sdk", "packages/ui", "packages/chat", "apps/client"}:
                # A channel can bypass the adapter even without dart:io/ffi.
                uncommented = re.sub(r"(?m)//.*$|/\*[\s\S]*?\*/", "", code)
                channel = r"\b(?:MethodChannel|EventChannel|BasicMessageChannel)\s*(?:<[^;]+>)?\s*\("
                check(not re.search(channel, uncommented),
                      f"{source} must construct native channels in the platform adapter")
            # Conditional imports can select another library on non-Linux hosts.
            directives = re.findall(r"(?m)^\s*(?:import|export|part)\s+([^;]+);", code)
            for uri in re.findall(r"""['"]([^'"]+)['"]""", " ".join(directives)):
                if uri.startswith("package:"):
                    package, _, rest = uri[8:].partition("/")
                    check(package == root or (package in direct and not rest.startswith("src/")),
                          f"{source} uses private or undeclared {uri}")
                elif uri.startswith("dart:"):
                    if path in {"packages/client_sdk", "packages/ui", "packages/chat", "apps/client"}:
                        check(uri not in {"dart:io", "dart:ffi", "dart:html", "dart:js_interop"},
                              f"{source} must use a platform adapter for {uri}")
                else:
                    check((source.parent / uri).resolve().is_relative_to(folder / "lib"),
                          f"{source} crosses a package boundary via {uri}")
    print("PASS  Dart package boundaries and demo isolation")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rust-only", action="store_true", help="No Dart or Flutter setup required")
    parser.add_argument("--target", help="Rust target triple for the transitive dependency check")
    options = parser.parse_args()
    rust(options.target)
    if not options.rust_only:
        dart()
        android()
