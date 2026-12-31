#!/usr/bin/env python3
"""BlueZ D-Bus Agent1 bridge for Quickshell (inspired by pocket-dots bt-agent.py).

Exports org.bluez.Agent1 over GDBus (PyGObject / Gio, zero external pip deps)
and exchanges newline-delimited JSON messages with Quickshell over stdin/stdout
so Bluetooth keyboards, mice, gamepads, and phones can show interactive PIN and
passkey confirmation dialogs directly inside Quickshell.
"""

from __future__ import annotations

import json
import signal
import sys
import threading

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

AGENT_PATH = "/org/qscrow/BluetoothAgent"
AGENT_XML = """
<node>
  <interface name="org.bluez.Agent1">
    <method name="Release"/>
    <method name="RequestPinCode">
      <arg type="o" name="device" direction="in"/>
      <arg type="s" name="pincode" direction="out"/>
    </method>
    <method name="DisplayPinCode">
      <arg type="o" name="device" direction="in"/>
      <arg type="s" name="pincode" direction="in"/>
    </method>
    <method name="RequestPasskey">
      <arg type="o" name="device" direction="in"/>
      <arg type="u" name="passkey" direction="out"/>
    </method>
    <method name="DisplayPasskey">
      <arg type="o" name="device" direction="in"/>
      <arg type="u" name="passkey" direction="in"/>
      <arg type="q" name="entered" direction="in"/>
    </method>
    <method name="RequestConfirmation">
      <arg type="o" name="device" direction="in"/>
      <arg type="u" name="passkey" direction="in"/>
    </method>
    <method name="RequestAuthorization">
      <arg type="o" name="device" direction="in"/>
    </method>
    <method name="AuthorizeService">
      <arg type="o" name="device" direction="in"/>
      <arg type="s" name="uuid" direction="in"/>
    </method>
    <method name="Cancel"/>
  </interface>
</node>
"""


def emit(payload: dict) -> None:
    try:
        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        sys.stdout.flush()
    except BrokenPipeError:
        pass


class BluezAgent:
    def __init__(self, conn: Gio.DBusConnection, loop: GLib.MainLoop) -> None:
        self.conn = conn
        self.loop = loop
        self.next_id = 1
        self.pending: dict[int, tuple[str, Gio.DBusMethodInvocation, int]] = {}
        self.reg_id = 0

    def _device_name(self, device_path: str) -> str:
        try:
            res = self.conn.call_sync(
                "org.bluez",
                device_path,
                "org.freedesktop.DBus.Properties",
                "Get",
                GLib.Variant("(ss)", ("org.bluez.Device1", "Alias")),
                GLib.VariantType("(v)"),
                Gio.DBusCallFlags.NONE,
                1500,
                None,
            )
            alias = res.unpack()[0]
            if alias:
                return str(alias)
        except Exception:
            pass
        # Fallback to MAC extracted from /org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF
        tail = device_path.rsplit("/", 1)[-1]
        if tail.startswith("dev_"):
            return tail[4:].replace("_", ":")
        return tail or "Bluetooth Device"

    def _cancel_all(self, reason: str = "Canceled") -> None:
        for req_id, (_, inv, timeout_id) in list(self.pending.items()):
            GLib.source_remove(timeout_id)
            try:
                inv.return_dbus_error("org.bluez.Error.Canceled", reason)
            except Exception:
                pass
            self.pending.pop(req_id, None)
        emit({"event": "cancel"})

    def _store_pending(self, kind: str, inv: Gio.DBusMethodInvocation) -> int:
        req_id = self.next_id
        self.next_id += 1

        def on_timeout() -> bool:
            item = self.pending.pop(req_id, None)
            if item:
                _, pending_inv, _ = item
                try:
                    pending_inv.return_dbus_error("org.bluez.Error.Canceled", "Timed out")
                except Exception:
                    pass
                emit({"event": "cancel", "id": req_id})
            return False

        timeout_id = GLib.timeout_add_seconds(60, on_timeout)
        self.pending[req_id] = (kind, inv, timeout_id)
        return req_id

    def handle_reply(self, msg: dict) -> bool:
        req_id = int(msg.get("id", 0))
        item = self.pending.pop(req_id, None)
        if not item:
            return False
        kind, inv, timeout_id = item
        GLib.source_remove(timeout_id)
        accepted = bool(msg.get("accept", False))
        if not accepted:
            inv.return_dbus_error("org.bluez.Error.Rejected", "Rejected by user")
            return False
        try:
            if kind in ("confirm", "authorize"):
                inv.return_value(None)
            elif kind == "passkey":
                val = int(str(msg.get("value", "0")).strip())
                inv.return_value(GLib.Variant("(u)", (max(0, min(999999, val)),)))
            elif kind == "pincode":
                val = str(msg.get("value", "")).strip()
                inv.return_value(GLib.Variant("(s)", (val,)))
        except Exception as exc:
            inv.return_dbus_error("org.bluez.Error.Rejected", str(exc))
        return False

    def on_method_call(
        self,
        _conn: Gio.DBusConnection,
        _sender: str,
        _obj_path: str,
        _iface: str,
        method: str,
        params: GLib.Variant,
        invocation: Gio.DBusMethodInvocation,
    ) -> None:
        args = params.unpack()
        if method == "Release":
            self._cancel_all("Agent released")
            invocation.return_value(None)
            return
        if method == "Cancel":
            self._cancel_all("Pairing canceled")
            invocation.return_value(None)
            return
        if method == "RequestConfirmation":
            dev_path, passkey = args
            req_id = self._store_pending("confirm", invocation)
            emit({
                "event": "confirm",
                "id": req_id,
                "device": self._device_name(dev_path),
                "passkey": f"{int(passkey):06d}",
            })
            return
        if method == "RequestAuthorization":
            (dev_path,) = args
            req_id = self._store_pending("authorize", invocation)
            emit({
                "event": "authorize",
                "id": req_id,
                "device": self._device_name(dev_path),
            })
            return
        if method == "AuthorizeService":
            dev_path, uuid = args
            req_id = self._store_pending("authorize", invocation)
            emit({
                "event": "authorize",
                "id": req_id,
                "device": self._device_name(dev_path),
                "uuid": str(uuid),
            })
            return
        if method == "RequestPasskey":
            (dev_path,) = args
            req_id = self._store_pending("passkey", invocation)
            emit({
                "event": "pin",
                "id": req_id,
                "device": self._device_name(dev_path),
                "numeric": True,
            })
            return
        if method == "RequestPinCode":
            (dev_path,) = args
            req_id = self._store_pending("pincode", invocation)
            emit({
                "event": "pin",
                "id": req_id,
                "device": self._device_name(dev_path),
                "numeric": False,
            })
            return
        if method == "DisplayPasskey":
            dev_path, passkey, entered = args
            emit({
                "event": "display",
                "device": self._device_name(dev_path),
                "passkey": f"{int(passkey):06d}",
                "entered": int(entered),
            })
            invocation.return_value(None)
            return
        if method == "DisplayPinCode":
            dev_path, pincode = args
            emit({
                "event": "display",
                "device": self._device_name(dev_path),
                "passkey": str(pincode),
                "entered": 0,
            })
            invocation.return_value(None)
            return
        invocation.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)

    def register(self) -> bool:
        node = Gio.DBusNodeInfo.new_for_xml(AGENT_XML)
        self.reg_id = self.conn.register_object(
            AGENT_PATH,
            node.interfaces[0],
            self.on_method_call,
            None,
            None,
        )
        try:
            self.conn.call_sync(
                "org.bluez",
                "/org/bluez",
                "org.bluez.AgentManager1",
                "RegisterAgent",
                GLib.Variant("(os)", (AGENT_PATH, "KeyboardDisplay")),
                None,
                Gio.DBusCallFlags.NONE,
                3000,
                None,
            )
            try:
                self.conn.call_sync(
                    "org.bluez",
                    "/org/bluez",
                    "org.bluez.AgentManager1",
                    "RequestDefaultAgent",
                    GLib.Variant("(o)", (AGENT_PATH,)),
                    None,
                    Gio.DBusCallFlags.NONE,
                    3000,
                    None,
                )
            except Exception:
                # Non-fatal if another agent already requested default
                pass
            emit({"event": "ready"})
            return True
        except Exception as exc:
            emit({"event": "error", "message": str(exc)})
            return False

    def unregister(self) -> None:
        self._cancel_all("Shutting down")
        try:
            self.conn.call_sync(
                "org.bluez",
                "/org/bluez",
                "org.bluez.AgentManager1",
                "UnregisterAgent",
                GLib.Variant("(o)", (AGENT_PATH,)),
                None,
                Gio.DBusCallFlags.NONE,
                1500,
                None,
            )
        except Exception:
            pass
        if self.reg_id:
            try:
                self.conn.unregister_object(self.reg_id)
            except Exception:
                pass
            self.reg_id = 0


def main() -> int:
    try:
        conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    except Exception as exc:
        emit({"event": "error", "message": f"system bus unavailable: {exc}"})
        return 1

    loop = GLib.MainLoop()
    agent = BluezAgent(conn, loop)
    if not agent.register():
        return 1

    def stdin_reader() -> None:
        for raw in sys.stdin:
            line = raw.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
                if isinstance(msg, dict):
                    GLib.idle_add(agent.handle_reply, msg)
            except Exception:
                continue
        GLib.idle_add(loop.quit)

    t = threading.Thread(target=stdin_reader, daemon=True)
    t.start()

    def _stop(*_args) -> None:
        GLib.idle_add(loop.quit)

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    try:
        loop.run()
    finally:
        agent.unregister()
    return 0


if __name__ == "__main__":
    sys.exit(main())
