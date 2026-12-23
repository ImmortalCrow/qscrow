"""Unit tests for phone / KDE Connect Python helper scripts (offline)."""

from __future__ import annotations

import importlib.util
import json
import subprocess
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parents[1]


def _load_module(name: str, rel_path: str):
    path = REPO_ROOT / rel_path
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class KdeConnectRunCommandsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.mod = _load_module("qscrow_runcommands", "scripts/phone/kdeconnect_runcommands.py")

    def test_parse_and_preserve_user_commands(self) -> None:
        lines = [
            "[General]",
            'commands={"user-cmd":{"name":"Backup","command":"echo hi"},"ii-lock":{"name":"Old","command":"old"}}',
            "",
            "[OtherSection]",
            "foo=bar",
        ]
        parsed = self.mod.current_commands(lines)
        self.assertIn("user-cmd", parsed)
        self.assertIn("ii-lock", parsed)

        kept = {k: v for k, v in parsed.items() if not k.startswith(self.mod.PREFIX)}
        written = self.mod.write_commands(lines, kept)
        reparsed = self.mod.current_commands(written.splitlines())
        self.assertEqual(list(reparsed.keys()), ["user-cmd"])
        self.assertIn("[OtherSection]", written)
        self.assertIn("foo=bar", written)

    def test_bytearray_syntax_is_parsed(self) -> None:
        raw = json.dumps({"custom": {"name": "Custom", "command": "true"}})
        lines = ["[General]", f"commands=@ByteArray({raw})"]
        self.assertEqual(self.mod.current_commands(lines)["custom"]["name"], "Custom")

    def test_write_commands_creates_general_section_when_missing(self) -> None:
        written = self.mod.write_commands([], {"ii-lock": {"name": "Lock", "command": "true"}})
        self.assertTrue(written.startswith("[General]\ncommands="))

    def test_main_rejects_path_traversal_device_id(self) -> None:
        with mock.patch("sys.argv", ["kdeconnect_runcommands.py", "../evil", "enable"]):
            self.assertEqual(self.mod.main(), 2)


class ScrcpySessionManagerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.mod = _load_module("qscrow_scrcpy_mgr", "scripts/phone/scrcpy_session_manager.py")

    def _completed(self, stdout: str) -> subprocess.CompletedProcess:
        return subprocess.CompletedProcess(["adb", "devices"], 0, stdout=stdout, stderr="")

    def test_resolve_adb_target_prefers_wanted_then_usb_then_pinned_5555(self) -> None:
        mgr = self.mod.ScrcpySessionManager()

        adb_out = (
            "List of devices attached\n"
            "R58M123456\tdevice\n"
            "192.168.1.50:41234\tdevice\n"
            "192.168.1.50:5555\tdevice\n"
        )
        with mock.patch("subprocess.run", return_value=self._completed(adb_out)):
            # Live wanted serial wins
            self.assertEqual(mgr.resolve_adb_target(["-s", "192.168.1.50:41234"]), ["-s", "192.168.1.50:41234"])
            # Stale serial falls back to USB first
            self.assertEqual(mgr.resolve_adb_target(["-s", "192.168.1.50:9999"]), ["-s", "R58M123456"])

        wireless_only = (
            "List of devices attached\n"
            "192.168.1.50:41234\tdevice\n"
            "192.168.1.50:5555\tdevice\n"
            "192.168.1.99:5555\tdevice\n"
        )
        with mock.patch("subprocess.run", return_value=self._completed(wireless_only)):
            # Stale port on .50 stays on .50 and prefers pinned :5555 over random port
            self.assertEqual(mgr.resolve_adb_target(["-s", "192.168.1.50:39999"]), ["-s", "192.168.1.50:5555"])


class FetchNotificationsHelperTest(unittest.TestCase):
    def test_helper_validators(self) -> None:
        try:
            mod = _load_module("qscrow_fetch_notifs", "scripts/kdeconnect/fetch_notifications.py")
        except SystemExit:
            self.skipTest("PyGObject (gi) not available in this Python environment")

        self.assertEqual(mod._extract_package("0|com.whatsapp|123|null|1000"), "com.whatsapp")
        self.assertEqual(mod._extract_package("invalid"), "")
        self.assertTrue(mod._valid_dbus_segment("a1b2c3d4_e5f6"))
        self.assertFalse(mod._valid_dbus_segment("../etc"))
        self.assertFalse(mod._valid_dbus_segment("bad/id"))
        self.assertFalse(mod._valid_dbus_segment("has space"))
        self.assertFalse(mod._valid_dbus_segment(""))


if __name__ == "__main__":
    unittest.main()
