"""Apple bundle verification and detached release statements for macOS."""
import base64
import hashlib
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import stat
import subprocess
import tempfile
import time

PRODUCT = "dev.looopmax.onagents"
OPENSSL = "/usr/bin/openssl"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def run(*args, data=None):
    result = subprocess.run(args, input=data or b"", capture_output=True, timeout=90)
    require(result.returncode == 0, f"{Path(args[0]).name} rejected input: " +
            result.stderr.decode(errors="replace").strip()[:400])
    return result.stdout


def canonical(value):
    return json.dumps(value, separators=(",", ":"), sort_keys=True, allow_nan=False).encode()


def metadata(path):
    require(stat.S_ISREG(path.lstat().st_mode), "Expected a regular metadata file.")
    with path.open("rb") as source:
        data = source.read(65537)
    require(len(data) <= 65536, "Oversized release metadata.")
    return data


def public_key(pem):
    require(pem.startswith(b"-----BEGIN PUBLIC KEY-----"), "Supply a public PEM key.")
    details = run(OPENSSL, "ec", "-pubin", "-text", "-noout", data=pem)
    require(b"ASN1 OID: prime256v1" in details, "Use a P-256 release key.")
    return run(OPENSSL, "pkey", "-pubin", "-pubout", data=pem)


def key_id(pem):
    return hashlib.sha256(public_key(pem)).hexdigest()


def signed(body, private):
    mode = private.lstat()
    require(stat.S_ISREG(mode.st_mode) and mode.st_uid == os.geteuid() and not mode.st_mode & 0o077,
            "Use an owner-only private key.")
    key_options = []
    if body["channel"] == "stable":
        encoded = metadata(private)
        require(b"-----BEGIN ENCRYPTED PRIVATE KEY-----" in encoded or b"Proc-Type: 4,ENCRYPTED" in encoded,
                "Stable signing requires an encrypted PEM key.")
        require(os.getenv("ONAGENTS_RELEASE_PASSPHRASE"), "Missing signing key passphrase.")
        key_options = ["-passin", "env:ONAGENTS_RELEASE_PASSPHRASE"]
    signature = run(OPENSSL, "dgst", "-sha256", "-sign", private, *key_options, data=canonical(body))
    return canonical({"body": body, "signature": base64.b64encode(signature).decode()})


def verify(raw, pem, kind, channel):
    obj = json.loads(raw)
    require(isinstance(obj, dict) and set(obj) == {"body", "signature"}, "Invalid signed envelope.")
    body = obj["body"]
    with tempfile.TemporaryDirectory() as tmp:
        key, sig = Path(tmp) / "key.pem", Path(tmp) / "signature"
        key.write_bytes(public_key(pem))
        sig.write_bytes(base64.b64decode(obj["signature"], validate=True))
        run(OPENSSL, "dgst", "-sha256", "-verify", key, "-signature", sig, data=canonical(body))
    require(body["format"] == kind and body["product"] == PRODUCT and
            channel in ("preview", "stable") and body["channel"] == channel,
            "Unexpected release product, format or channel.")
    require(type(body["expires"]) is int and time.time() < body["expires"], "Expired release statement.")
    return body


def statement(kind, channel, days):
    require(1 <= days <= 90 and channel in ("preview", "stable"), "Invalid lifetime or channel.")
    return dict(format=kind, product=PRODUCT, channel=channel, expires=int(time.time()) + 86400 * days)


def policy(root, channel, epoch, keys, team, days):
    require(type(epoch) is int and epoch > 0 and 1 <= len(keys) <= 16, "Invalid release key policy.")
    require(not team and channel == "preview" or bool(re.fullmatch(r"[A-Z0-9]{10}", team)),
            "Stable releases require the expected Apple Developer Team ID.")
    authorized = {key_id(p): public_key(p).decode() for p in keys}
    require(len(keys) == len(authorized), "Duplicate release key.")
    return signed(dict(statement("mac-policy-1", channel, days), epoch=epoch, keys=authorized,
                       team=team), root)


def digest(app):
    """Bind all ordinary bytes, executable bits and links, including nested bundles."""
    require(stat.S_ISDIR(app.lstat().st_mode), "Expected an application directory.")
    base = app.resolve(strict=True)
    tree = hashlib.sha256()
    total = count = 0
    for parent, dirs, files in os.walk(app):
        dirs.sort()
        for name in sorted(dirs + files):
            path = Path(parent) / name
            st = path.lstat()
            count += 1
            require(count <= 50000 and not st.st_mode & (stat.S_ISUID | stat.S_ISGID),
                    "Unexpected bundle contents.")
            bits = st.st_mode & 0o111
            if stat.S_ISLNK(st.st_mode):
                dest = os.readlink(path)
                require(not os.path.isabs(dest) and base in path.resolve(strict=True).parents,
                        "Bundle link escapes the application.")
                kind, value = "link", dest
            elif stat.S_ISDIR(st.st_mode):
                kind, value = "dir", ""
            elif stat.S_ISREG(st.st_mode):
                total += st.st_size
                require(total <= 1024**3, "Bundle exceeds the size limit.")
                content = hashlib.sha256()
                with path.open("rb") as src:
                    for chunk in iter(lambda: src.read(1024**2), b""):
                        content.update(chunk)
                kind, value = "file", content.hexdigest()
            else:
                raise ValueError("Unexpected bundle entry.")
            tree.update(canonical([path.relative_to(app).as_posix(), bits, kind, value]) + b"\n")
    return tree.hexdigest()


def version_numbers(value):
    require(isinstance(value, str) and re.fullmatch(r"[0-9]{1,4}(\.[0-9]{1,4}){0,2}", value),
            "Invalid operating system version.")
    return tuple((list(map(int, value.split("."))) + [0, 0])[:3])


def bundle(app, channel, team=""):
    digest_value = digest(app)
    info = plistlib.loads(metadata(app / "Contents/Info.plist"))
    require(info.get("CFBundleIdentifier") == PRODUCT and info.get("CFBundleExecutable") == "OnAgents",
            "Unexpected macOS app identity.")
    issuer = ''
    if channel == "stable":
        require(re.fullmatch(r"[A-Z0-9]{10}", team), "Missing trusted Apple team.")
        issuer = (f' and anchor apple generic and certificate leaf[subject.OU] = "{team}"'
                        ' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists')
    requirement = f'identifier "{PRODUCT}"' + issuer + (" and notarized" if channel == "stable" else "")
    run("/usr/bin/codesign", "--verify", "--strict", "--deep", "--all-architectures", "-R=" + requirement, app)
    helper_requirement = f'identifier "{PRODUCT}.harness"' + issuer
    run("/usr/bin/codesign", "--verify", "--strict", "--all-architectures", "-R=" + helper_requirement,
        app / "Contents/MacOS/onagents-host")
    if channel == "stable":
        run("/usr/sbin/spctl", "--assess", "--type", "execute", app)
    version, build = info.get("CFBundleShortVersionString"), info.get("CFBundleVersion")
    require(isinstance(build, str) and re.fullmatch(r"[1-9][0-9]{0,9}", build) and isinstance(version, str)
            and re.fullmatch(r"[0-9]+(\.[0-9]+){1,2}", version), "Invalid release version.")
    binary = app / "Contents/MacOS"
    arches = sorted(run("/usr/bin/lipo", "-archs", binary / "OnAgents").decode().split())
    helper = sorted(run("/usr/bin/lipo", "-archs", binary / "onagents-host").decode().split())
    require(arches == helper and set(arches) <= {"arm64", "x86_64"} and platform.machine() in arches,
            "Application and Host must both support this Mac.")
    minimum = info["LSMinimumSystemVersion"]
    require(version_numbers(minimum) <= version_numbers(platform.mac_ver()[0]), "macOS version incompatible.")
    return dict(version=version, build=int(build), min_macos=minimum, arches=arches, sha256=digest_value)


def release(app, channel, key, pem, schema, days, team):
    info = bundle(app, channel, team)
    require(type(schema) is int and 0 < schema < 10000, "Invalid workspace schema.")
    raw = signed(dict(statement("mac-release-1", channel, days), package=info, schema=schema,
                      key=key_id(pem)), key)
    verify(raw, pem, "mac-release-1", channel)
    return raw
