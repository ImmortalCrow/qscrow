#!/usr/bin/env python3
"""
One-shot KDE Connect notifications helper for a single device id.

Uses Gio.DBus (PyGObject / gi.repository) — matching monitor.py — so there is
no separate python-dbus dependency, and every D-Bus call uses a bounded timeout
so an unreachable daemon never hangs Quickshell.

Modes:
    python3 fetch_notifications.py <device_id>
        Outputs a single JSON array of active notifications on stdout.

    python3 fetch_notifications.py --dismiss <device_id> <public_id> [public_id...]
        Dismisses one or more notifications on the phone in a single process.
"""

import json
import sys

try:
    from gi.repository import GLib, Gio
except Exception:
    if len(sys.argv) >= 2 and sys.argv[1] != "--dismiss":
        sys.stdout.write("[]\n")
        sys.stdout.flush()
    sys.exit(2)


BUS_NAME = "org.kde.kdeconnect"
DEVICE_IFACE = "org.kde.kdeconnect.device"
NOTIF_IFACE = f"{DEVICE_IFACE}.notifications"
NOTIF_LEAF_IFACE = f"{NOTIF_IFACE}.notification"
PROPS_IFACE = "org.freedesktop.DBus.Properties"
DBUS_TIMEOUT_MS = 4000


def _unpack_variant(v):
    if v is None:
        return None
    if isinstance(v, GLib.Variant):
        t = v.get_type_string()
        if t in ("s", "o", "g"):
            return v.get_string()
        if t == "b":
            return v.get_boolean()
        if t == "y":
            return int(v.get_byte())
        if t == "n":
            return int(v.get_int16())
        if t == "q":
            return int(v.get_uint16())
        if t == "i":
            return int(v.get_int32())
        if t == "u":
            return int(v.get_uint32())
        if t == "x":
            return int(v.get_int64())
        if t == "t":
            return int(v.get_uint64())
        if t == "d":
            return float(v.get_double())
        if t == "h":
            return int(v.get_handle())
        if t == "v":
            return _unpack_variant(v.get_variant())
        if t.startswith("a{"):
            d = {}
            for i in range(v.n_children()):
                entry = v.get_child_value(i)
                k = _unpack_variant(entry.get_child_value(0))
                val = _unpack_variant(entry.get_child_value(1))
                d[str(k)] = val
            return d
        if t.startswith("a"):
            return [_unpack_variant(v.get_child_value(i)) for i in range(v.n_children())]
        return v.unpack()
    if isinstance(v, (bytes, bytearray)):
        return v.decode("utf-8", errors="replace")
    return v


def _call(conn, path, iface, method, params=None):
    try:
        proxy = Gio.DBusProxy.new_sync(
            conn, Gio.DBusProxyFlags.NONE, None,
            BUS_NAME, path, iface, None)
        variant = proxy.call_sync(
            method, params, Gio.DBusCallFlags.NONE, DBUS_TIMEOUT_MS, None)
        if variant is None or variant.n_children() == 0:
            return None
        return _unpack_variant(variant.get_child_value(0))
    except Exception:
        return None


def _get_all_props(conn, path, iface):
    try:
        proxy = Gio.DBusProxy.new_sync(
            conn, Gio.DBusProxyFlags.NONE, None,
            BUS_NAME, path, PROPS_IFACE, None)
        variant = proxy.call_sync(
            "GetAll", GLib.Variant("(s)", (iface,)),
            Gio.DBusCallFlags.NONE, DBUS_TIMEOUT_MS, None)
        if variant is None or variant.n_children() == 0:
            return {}
        raw = variant.get_child_value(0)
        return _unpack_variant(raw) if isinstance(raw, GLib.Variant) else {}
    except Exception:
        return {}


def _extract_package(internal_id):
    if not internal_id:
        return ""
    parts = str(internal_id).split("|")
    if len(parts) >= 2 and parts[0] == "0":
        return parts[1].strip()
    return ""


def _valid_dbus_segment(seg):
    return bool(seg) and "/" not in seg and ".." not in seg and not any(c.isspace() for c in seg)


def fetch_active_notifications(dev_id):
    if not _valid_dbus_segment(dev_id):
        return []
    try:
        conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except Exception:
        return []

    notif_path = f"/modules/kdeconnect/devices/{dev_id}/notifications"
    public_ids = _call(conn, notif_path, NOTIF_IFACE, "activeNotifications") or []
    if not isinstance(public_ids, list):
        return []

    result = []
    for public_id_raw in public_ids:
        public_id = str(public_id_raw).strip()
        if not _valid_dbus_segment(public_id):
            continue
        leaf_path = f"{notif_path}/{public_id}"
        raw_props = _get_all_props(conn, leaf_path, NOTIF_LEAF_IFACE)
        if not isinstance(raw_props, dict) or not raw_props:
            continue
        notif = {"publicId": public_id}
        for k, v in raw_props.items():
            notif[str(k)] = v
        notif["package"] = _extract_package(notif.get("internalId", ""))
        notif["actions"] = []
        notif["publicId"] = public_id
        result.append(notif)
    return result


def dismiss_notifications(dev_id, public_ids):
    if not _valid_dbus_segment(dev_id):
        return 0
    try:
        conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    except Exception:
        return 0

    dismissed = 0
    for pid_raw in public_ids:
        pid = str(pid_raw).strip()
        if not _valid_dbus_segment(pid):
            continue
        leaf_path = f"/modules/kdeconnect/devices/{dev_id}/notifications/{pid}"
        try:
            proxy = Gio.DBusProxy.new_sync(
                conn, Gio.DBusProxyFlags.NONE, None,
                BUS_NAME, leaf_path, NOTIF_LEAF_IFACE, None)
            proxy.call_sync("dismiss", None, Gio.DBusCallFlags.NONE, DBUS_TIMEOUT_MS, None)
            dismissed += 1
        except Exception:
            pass
    return dismissed


def main():
    if len(sys.argv) >= 4 and sys.argv[1] == "--dismiss":
        dismiss_notifications(sys.argv[2], sys.argv[3:])
        return

    if len(sys.argv) < 2 or not sys.argv[1]:
        sys.stdout.write("[]\n")
        sys.stdout.flush()
        sys.exit(2)

    dev_id = sys.argv[1]
    notifications = fetch_active_notifications(dev_id)
    sys.stdout.write(json.dumps(notifications, default=str) + "\n")
    sys.stdout.flush()


if __name__ == "__main__":
    main()
