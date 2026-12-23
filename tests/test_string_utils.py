"""Unit tests for StringUtils.shellSingleQuoteEscape in QML."""

from __future__ import annotations

import re
import subprocess
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
STRING_UTILS_QML = REPO_ROOT / "modules" / "common" / "functions" / "StringUtils.qml"


def _extract_escape_impl() -> str:
    src = STRING_UTILS_QML.read_text(encoding="utf-8")
    match = re.search(
        r"function\s+shellSingleQuoteEscape\s*\(\s*str\s*\)\s*\{(.*?)\}",
        src,
        re.S,
    )
    assert match, "shellSingleQuoteEscape(str) not found in StringUtils.qml"
    return match.group(1)


def _mirror_shell_single_quote_escape(value: str) -> str:
    # Mirrors String(str).replace(/'/g, "'\\''") from StringUtils.qml.
    return str(value).replace("'", "'\\''")


class StringUtilsShellEscapeTest(unittest.TestCase):
    def test_qml_implementation_uses_canonical_posix_single_quote_escape(self) -> None:
        body = _extract_escape_impl()
        self.assertIn(".replace(/'/g, \"'\\\\''\")", body)

    def test_bash_round_trip_for_hostile_payloads(self) -> None:
        payloads = [
            "",
            "simple.png",
            "path with spaces/file name.jpg",
            "it's a 'quoted' string",
            "$(touch /tmp/pwned)",
            "`id`",
            "$HOME/${USER}",
            "foo; rm -rf /; 'bar'",
            "back\\slash\\n\\t",
            "line1\nline2\n'line3'",
            "-o --option -rf",
        ]
        for payload in payloads:
            escaped = _mirror_shell_single_quote_escape(payload)
            proc = subprocess.run(
                ["bash", "-c", f"printf '%s' '{escaped}'"],
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertEqual(proc.stdout, payload, f"Round-trip failed for payload: {payload!r}")


if __name__ == "__main__":
    unittest.main()
