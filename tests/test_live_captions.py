import importlib.util
import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / "scripts" / "captions" / "live_captions.py"


def load_module():
    spec = importlib.util.spec_from_file_location("live_captions", SCRIPT_PATH)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class LiveCaptionsHelperTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_module()

    def test_format_caption_text_sentence_case_default(self):
        # April English models natively emit ALL-CAPS tokens; default mode must sentence-case.
        self.assertEqual(self.mod.format_caption_text("  hello   world \n"), "Hello world")
        self.assertEqual(self.mod.format_caption_text("HELLO WORLD"), "Hello world")
        self.assertEqual(
            self.mod.format_caption_text("HELLO WORLD. HOW ARE YOU? GREAT! THANKS."),
            "Hello world. How are you? Great! Thanks.",
        )
        self.assertEqual(
            self.mod.format_caption_text("WAIT... WHAT?! REALLY! YES."),
            "Wait... What?! Really! Yes.",
        )
        self.assertEqual(
            self.mod.format_caption_text('HE SAID "HI." THEN LEFT.'),
            'He said "hi." Then left.',
        )
        self.assertEqual(
            self.mod.format_caption_text('"HELLO THERE," SHE SAID.'),
            '"Hello there," she said.',
        )
        self.assertEqual(
            self.mod.format_caption_text("IT COSTS 3.14 DOLLARS. VISIT EXAMPLE.COM TODAY."),
            "It costs 3.14 dollars. Visit example.com today.",
        )
        self.assertEqual(self.mod.format_caption_text("   "), "")

    def test_format_caption_text_pronoun_i_and_contractions(self):
        self.assertEqual(
            self.mod.format_caption_text("I THINK I'M READY, I'VE TRIED, I'LL GO, I'D LIKE THAT."),
            "I think I'm ready, I've tried, I'll go, I'd like that.",
        )
        self.assertEqual(
            self.mod.format_caption_text("DO YOU KNOW IF I CAN GO? I'M NOT SURE."),
            "Do you know if I can go? I'm not sure.",
        )
        self.assertEqual(
            self.mod.format_caption_text("I’M SURE I’VE SEEN IT AND I’LL TRY, I’D HOPE."),
            "I’m sure I’ve seen it and I’ll try, I’d hope.",
        )
        self.assertEqual(
            self.mod.format_caption_text("IN THIS IDEA IT'S FINE, HI TIM, (I) SAID 'I'."),
            "In this idea it's fine, hi tim, (I) said 'I'.",
        )
        self.assertEqual(
            self.mod.format_caption_text("DOT YOUR I'S AND CROSS YOUR T'S."),
            "Dot your i's and cross your t's.",
        )
        # Non-English models should not auto-capitalize standalone lowercase "i".
        self.assertEqual(
            self.mod.format_caption_text("NON I GATTI. I CANI ANCHE.", is_english=False),
            "Non i gatti. I cani anche.",
        )

    def test_format_caption_text_uppercase_and_profanity(self):
        self.assertEqual(self.mod.format_caption_text("hello world", uppercase=True), "HELLO WORLD")
        self.assertEqual(
            self.mod.format_caption_text("hello world. i'm fine!", uppercase=True),
            "HELLO WORLD. I'M FINE!",
        )
        self.assertEqual(
            self.mod.format_caption_text("WHAT THE FUCK IS THIS SHIT", filter_profanity=True),
            "What the f*** is this s***",
        )
        self.assertEqual(
            self.mod.format_caption_text("FUCK THIS SHIT. FUCK IT!", filter_profanity=True),
            "F*** this s***. F*** it!",
        )
        self.assertEqual(
            self.mod.format_caption_text("I FUCKING HATE THIS", filter_profanity=True),
            "I f****** hate this",
        )
        self.assertEqual(
            self.mod.format_caption_text("damn fucking test", uppercase=True, filter_profanity=True),
            "DAMN F****** TEST",
        )

    def test_caption_formatter_streaming_partials_and_finals_no_flicker(self):
        fmt = self.mod.CaptionFormatter(uppercase=False, filter_profanity=True, is_english=True)
        # First utterance: partials and final should have identical sentence-start casing.
        self.assertEqual(fmt.format_partial(" HELLO"), "Hello")
        self.assertEqual(fmt.format_partial(" HELLO WORLD"), "Hello world")
        self.assertEqual(fmt.format_final(" HELLO WORLD", ended_sentence=False), "Hello world")

        # Mid-sentence continuation: stays lowercase across partials and final without flickering.
        self.assertEqual(fmt.format_partial(" AND I"), "and I")
        self.assertEqual(fmt.format_partial(" AND I'M FUCKING DONE."), "and I'm f****** done.")
        self.assertEqual(fmt.format_final(" AND I'M FUCKING DONE.", ended_sentence=True), "and I'm f****** done.")

        # Next utterance after sentence end starts capitalized again.
        self.assertEqual(fmt.format_partial(" NEXT SENTENCE"), "Next sentence")
        self.assertEqual(fmt.format_final(" NEXT SENTENCE", ended_sentence=False), "Next sentence")

        # Silence resets sentence start so speech after a pause is capitalized.
        fmt.on_silence()
        self.assertEqual(fmt.format_partial(" AFTER A PAUSE"), "After a pause")
        self.assertEqual(fmt.format_final(" AFTER A PAUSE!", ended_sentence=False), "After a pause!")
        # Trailing punctuation triggers sentence-start even when token flag wasn't set.
        self.assertEqual(fmt.format_partial(" FRESH LINE"), "Fresh line")

    def test_caption_formatter_uppercase_mode(self):
        fmt = self.mod.CaptionFormatter(uppercase=True, filter_profanity=True, is_english=True)
        self.assertEqual(fmt.format_partial(" hello shit"), "HELLO S***")
        self.assertEqual(fmt.format_final(" hello shit.", ended_sentence=True), "HELLO S***.")

    def test_emit_handles_broken_pipe_cleanly(self):
        triggered = []

        class BrokenWriter:
            def write(self, _data):
                raise BrokenPipeError("pipe closed")

            def flush(self):
                pass

        old_stdout = sys.stdout
        try:
            sys.stdout = BrokenWriter()
            ok = self.mod._emit({"type": "partial", "text": "Hello"}, on_broken_pipe=lambda: triggered.append(True))
            self.assertFalse(ok)
            self.assertEqual(triggered, [True])
        finally:
            sys.stdout = old_stdout

    def test_should_watch_stdin_distinguishes_open_closed_and_non_pipe(self):
        r_fd, w_fd = os.pipe()
        try:
            # Open pipe with nothing written -> should watch for EOF.
            self.assertTrue(self.mod._should_watch_stdin(r_fd))
            # Pre-closed pipe -> already at EOF, must not falsely trigger immediate teardown.
            os.close(w_fd)
            w_fd = -1
            self.assertFalse(self.mod._should_watch_stdin(r_fd))
        finally:
            if w_fd >= 0:
                os.close(w_fd)
            os.close(r_fd)

        with tempfile.TemporaryFile() as tmp_file:
            self.assertFalse(self.mod._should_watch_stdin(tmp_file.fileno()))

    def test_find_models_discovers_and_deduplicates(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            dir_a = base / "user"
            dir_b = base / "system"
            dir_a.mkdir()
            dir_b.mkdir()
            m1 = dir_a / "custom_en.april"
            m2 = dir_b / "aprilv0_en-us.april"
            m1.write_bytes(b"fake")
            m2.write_bytes(b"fake")
            (dir_b / "ignore.txt").write_text("nope", encoding="utf-8")

            models = self.mod.find_models(search_dirs=[dir_a, dir_b], gsettings_active=str(m2))
            self.assertEqual(len(models), 2)
            # Active model comes first, no duplicate entry
            self.assertEqual(models[0]["name"], "aprilv0_en-us")
            self.assertEqual(models[1]["name"], "custom_en")

    def test_check_dependencies_reports_missing_and_installed(self):
        old = os.environ.pop("QSCROW_LIVECAPTIONS_SIMULATE_MISSING", None)
        try:
            missing_res = self.mod.check_dependencies(
                binary="", library="", capture_tool="/usr/bin/parec", models=[]
            )
            self.assertFalse(missing_res["installed"])
            self.assertEqual(missing_res["missing"], ["livecaptions", "libaprilasr", "model"])

            ok_res = self.mod.check_dependencies(
                binary="/usr/bin/livecaptions",
                library="/usr/lib/libaprilasr.so",
                capture_tool="/usr/bin/parec",
                models=[{"path": "/usr/share/LiveCaptions/models/aprilv0_en-us.april", "name": "aprilv0_en-us"}],
            )
            self.assertTrue(ok_res["installed"])
            self.assertEqual(ok_res["missing"], [])
        finally:
            if old is not None:
                os.environ["QSCROW_LIVECAPTIONS_SIMULATE_MISSING"] = old

    def test_compute_pcm16_level_silence_vs_signal(self):
        silent = b"\x00\x00" * 160
        level, has_sig = self.mod.compute_pcm16_level(silent)
        self.assertEqual(level, 0.0)
        self.assertFalse(has_sig)

        loud = struct.pack("<160h", *([8000] * 160))
        level2, has_sig2 = self.mod.compute_pcm16_level(loud)
        self.assertGreater(level2, 0.3)
        self.assertTrue(has_sig2)

    def test_cli_check_simulates_missing_cleanly(self):
        env = dict(os.environ)
        env["QSCROW_LIVECAPTIONS_SIMULATE_MISSING"] = "1"
        proc = subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), "--check"],
            capture_output=True,
            text=True,
            env=env,
            check=True,
        )
        data = json.loads(proc.stdout.strip())
        self.assertFalse(data["installed"])
        self.assertIn("livecaptions", data["missing"])


if __name__ == "__main__":
    unittest.main()
