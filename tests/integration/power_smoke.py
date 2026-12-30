"""Exercise the Linux Host's logind integration on a disposable bus.

Requires dbus-daemon and PyGObject. The machine's system bus and power state
are never used. No Flutter process or real session is required.
"""
from contextlib import ExitStack
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from gi.repository import Gio, GLib

from account_cluster import stop
from account_fixture import AccountFixture


def private_bus(children):
    bus = subprocess.Popen(
        ["dbus-daemon", "--session", "--nofork", "--nopidfile", "--print-address=1"],
        stdout=subprocess.PIPE, text=True,
    )
    children.callback(stop, bus)
    address = bus.stdout.readline().strip()
    if not address.startswith("unix:"):
        raise RuntimeError("Cannot open the private test bus")
    connection = Gio.DBusConnection.new_for_address_sync(
        address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
        Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None,
    )
    children.callback(connection.close_sync, None)
    result, = connection.call_sync(
        "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        "RequestName", GLib.Variant("(su)", ("org.freedesktop.login1", 4)),
        GLib.VariantType.new("(u)"), Gio.DBusCallFlags.NONE, 3000, None,
    ).unpack()
    if result != 1:
        raise RuntimeError("Could not register the isolated login manager")
    return address, connection


def main(binary):
    with tempfile.TemporaryDirectory(prefix="oa-power-") as tmp, AccountFixture() as fx, ExitStack() as children:
        address, bus = private_bus(children)
        fx.sign_in(Path(tmp), "power")
        child = subprocess.Popen(
            [binary],
            env={**os.environ, "DBUS_SYSTEM_BUS_ADDRESS": address,
                 "HOME": tmp, "XDG_DATA_HOME": str(Path(tmp) / ".local/share"),
                 "NO_PROXY": "127.0.0.1,localhost", "no_proxy": "127.0.0.1,localhost"},
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        )
        children.callback(stop, child)

        def expect(label, timeout=5):
            limit = time.monotonic() + timeout
            while time.monotonic() < limit and child.poll() is None:
                with fx._lock:
                    if len(fx._devices) == 1:
                        row = fx._devices[0]
                        if row.get("activity") == label and row.get("activity_at") == row["last_seen_at"]:
                            print("PASS  Linux Host heartbeat:", label, flush=True)
                            return
                time.sleep(.05)
            raise RuntimeError("Missing Host activity: " + label)

        expect("idle", timeout=15)
        for preparing in (True, False):
            bus.emit_signal(None, "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                            "PrepareForSleep", GLib.Variant("(b)", (preparing,)))
            bus.flush_sync(None)
            expect("suspending" if preparing else "idle")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(strict=True))
