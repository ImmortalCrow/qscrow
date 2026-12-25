import importlib.util
import json
import os
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPT_PATH = REPO_ROOT / "scripts" / "captions" / "caption_sources.py"
LYRICS_SCRIPT_PATH = REPO_ROOT / "scripts" / "lyrics" / "lyrics.py"


def load_module(name="caption_sources", path=SCRIPT_PATH):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class MockMpvServer:
    """Tiny AF_UNIX server emulating mpv JSON IPC for offline tests."""

    def __init__(self, sock_path: Path, track_list, sid=1, sub_text="Hello from mpv", events=None):
        self.sock_path = sock_path
        self.track_list = track_list
        self.sid = sid
        self.sub_text = sub_text
        self.events = list(events or [])
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(str(sock_path))
        self.server.listen(4)
        self.server.settimeout(0.2)
        self.stop_event = threading.Event()
        self.thread = threading.Thread(target=self._serve, daemon=True)
        self.thread.start()

    def _serve(self):
        while not self.stop_event.is_set():
            try:
                conn, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_client, args=(conn,), daemon=True).start()

    def _handle_client(self, conn: socket.socket):
        conn.settimeout(0.5)
        buf = b""
        observed = False
        try:
            while not self.stop_event.is_set():
                try:
                    chunk = conn.recv(4096)
                except socket.timeout:
                    if observed and self.events:
                        for ev in self.events:
                            conn.sendall((json.dumps(ev) + "\n").encode("utf-8"))
                        self.events.clear()
                    continue
                if not chunk:
                    break
                buf += chunk
                while b"\n" in buf:
                    raw, buf = buf.split(b"\n", 1)
                    if not raw.strip():
                        continue
                    msg = json.loads(raw.decode("utf-8"))
                    cmd = msg.get("command") or []
                    req_id = msg.get("request_id")
                    if cmd[:2] == ["get_property", "track-list"]:
                        resp = {"data": self.track_list, "request_id": req_id, "error": "success"}
                    elif cmd[:2] == ["get_property", "sid"]:
                        resp = {"data": self.sid, "request_id": req_id, "error": "success"}
                    elif cmd[:2] == ["get_property", "sub-text"]:
                        resp = {"data": self.sub_text, "request_id": req_id, "error": "success"}
                    elif cmd and cmd[0] == "observe_property":
                        observed = True
                        resp = {"data": None, "request_id": req_id, "error": "success"}
                    else:
                        resp = {"data": None, "request_id": req_id, "error": "success"}
                    conn.sendall((json.dumps(resp) + "\n").encode("utf-8"))
                if observed and self.events:
                    for ev in self.events:
                        conn.sendall((json.dumps(ev) + "\n").encode("utf-8"))
                    self.events.clear()
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def close(self):
        self.stop_event.set()
        try:
            self.server.close()
        except OSError:
            pass
        self.thread.join(timeout=1.0)
        try:
            self.sock_path.unlink(missing_ok=True)
        except OSError:
            pass


class CaptionSourcesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_module("caption_sources", SCRIPT_PATH)
        cls.lyrics_mod = load_module("lyrics_helper", LYRICS_SCRIPT_PATH)

    def test_tag_cleaning_and_artist_title_extraction(self):
        cands = self.mod.extract_artist_title_candidates(
            "Linkin Park - Numb (Official Music Video) [AMV 4K]",
            "AnimeEdits TV",
        )
        self.assertIn(("Numb", "Linkin Park"), cands)
        self.assertEqual(cands[0], ("Numb", "Linkin Park"))

        cands2 = self.mod.extract_artist_title_candidates(
            "Daft Punk – Harder Better Faster Stronger (1 Hour Loop) | Slowed + Reverb",
            "",
        )
        self.assertEqual(cands2[0], ("Harder Better Faster Stronger", "Daft Punk"))

        cands3 = self.mod.extract_artist_title_candidates(
            "Blinding Lights (Official Audio) feat. Someone",
            "The Weeknd - Topic",
        )
        self.assertIn(("Blinding Lights", "The Weeknd"), cands3)

    def test_loop_and_amv_detection(self):
        self.assertTrue(self.mod.detect_loop_or_amv("Song Name [AMV]", "Edits"))
        self.assertTrue(self.mod.detect_loop_or_amv("Song Name (1 Hour Loop)", "Channel"))
        self.assertTrue(self.mod.detect_loop_or_amv("Song Name (Slowed + Reverb)", "User"))
        self.assertTrue(
            self.mod.detect_loop_or_amv("Clean Title", "Artist", track_length=3600.0, matched_duration=210.0)
        )
        self.assertFalse(
            self.mod.detect_loop_or_amv("Clean Title", "Artist", track_length=215.0, matched_duration=210.0)
        )

    def test_fuzzy_search_ranking_and_loop_stage4(self):
        def fake_http(url, _timeout):
            if "lrclib.net/api/get" in url or "track_name=" in url or "lyrics.ovh" in url:
                return None
            if "lrclib.net/api/search?q=" in url:
                return [
                    {
                        "trackName": "Unrelated Track",
                        "artistName": "Someone Else",
                        "duration": 200,
                        "syncedLyrics": "[00:05.00] Wrong song line",
                    },
                    {
                        "trackName": "Numb",
                        "artistName": "Linkin Park",
                        "duration": 185,
                        "plainLyrics": "I'm tired of being what you want me to be\nFeeling so faithless lost under the surface",
                        "syncedLyrics": (
                            "[00:22.00] I'm tired of being what you want me to be\n"
                            "[00:27.50] Feeling so faithless lost under the surface\n"
                        ),
                    },
                ]
            return None

        res = self.mod.resolve_fallback(
            title="Linkin Park - Numb [AMV 1 Hour Loop]",
            artist="AnimeVibes AMV",
            length=3600.0,
            position=210.0,  # 210 % 185 = 25.0s; line 0 is at 22.0s -> offset = -3.0s
            dbus_name="org.mpris.MediaPlayer2.firefox.instance_1",
            asr_cue="i'm tired of being what you want me to be",
            http_get=fake_http,
            timeout=5.0,
        )
        self.assertTrue(res["found"])
        self.assertEqual(res["source"], "fuzzy_lyrics")
        self.assertEqual(res["stage"], 4)
        self.assertTrue(res["synced"])
        self.assertTrue(res["isLoopOrAmv"])
        self.assertEqual(res["matchedTitle"], "Numb")
        self.assertEqual(res["matchedArtist"], "Linkin Park")
        self.assertEqual(res["matchedDuration"], 185.0)
        self.assertEqual(res["suggestedIndex"], 0)
        self.assertAlmostEqual(res["offsetSeconds"], -3.0, places=2)

    def test_stage3_plain_lyrics_and_asr_cue_auto_offset(self):
        def fake_http(url, _timeout):
            if "lrclib.net/api/get" in url:
                return {
                    "trackName": "Midnight Road",
                    "artistName": "Night Driver",
                    "duration": 40,
                    "syncedLyrics": None,
                    "plainLyrics": (
                        "[Verse 1]\n"
                        "Starting out on the highway\n"
                        "City lights fading behind us\n"
                        "Walking down the midnight street\n"
                        "Watching shadows fade away\n"
                    ),
                }
            return None

        res = self.mod.resolve_fallback(
            title="Midnight Road",
            artist="Night Driver",
            length=40.0,
            position=14.0,
            dbus_name="org.mpris.MediaPlayer2.spotify",
            asr_cue="walking down the midnight street",
            http_get=fake_http,
            timeout=5.0,
        )
        self.assertTrue(res["found"])
        self.assertEqual(res["source"], "plain_lyrics")
        self.assertEqual(res["stage"], 3)
        self.assertFalse(res["synced"])
        # Section header "[Verse 1]" must be stripped -> 4 lyric lines.
        self.assertEqual(len(res["lines"]), 4)
        self.assertEqual(res["suggestedIndex"], 2)
        # Line 2 expected time = (2/4)*40 = 20.0s; pos=14.0s -> offset = +6.0s
        self.assertAlmostEqual(res["offsetSeconds"], 6.0, places=2)
        self.assertGreaterEqual(res["alignmentConfidence"], 0.7)

    def test_align_lines_with_cue_disambiguates_repeated_chorus_and_rejects_noise(self):
        lines = [
            {"time": 10.0, "text": "Opening verse line one"},
            {"time": 45.0, "text": "Never gonna give you up"},
            {"time": 80.0, "text": "Second verse in the middle"},
            {"time": 120.0, "text": "Never gonna give you up"},
        ]
        # Near first chorus (48s -> line 1 at 45s)
        a1 = self.mod.align_lines_with_cue(lines, current_pos=48.0, duration=180.0, asr_cue="never gonna give you up")
        self.assertTrue(a1["matched"])
        self.assertEqual(a1["suggestedIndex"], 1)
        self.assertAlmostEqual(a1["offsetSeconds"], -3.0, places=2)

        # Near second chorus (122s -> line 3 at 120s)
        a2 = self.mod.align_lines_with_cue(lines, current_pos=122.0, duration=180.0, asr_cue="never gonna give you up")
        self.assertTrue(a2["matched"])
        self.assertEqual(a2["suggestedIndex"], 3)
        self.assertAlmostEqual(a2["offsetSeconds"], -2.0, places=2)

        # Unrelated noise must not match
        a3 = self.mod.align_lines_with_cue(lines, current_pos=48.0, duration=180.0, asr_cue="welcome back to my channel")
        self.assertFalse(a3["matched"])
        self.assertEqual(a3["suggestedIndex"], -1)
        self.assertEqual(a3["offsetSeconds"], 0.0)

    def test_mpv_ipc_probe_excludes_mpvpaper_and_streams_subtitles(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            paper_sock = tmp_dir / "mpvpaper-DP-1.sock"
            media_sock = tmp_dir / "mpv-media.sock"

            paper_srv = MockMpvServer(
                paper_sock,
                track_list=[{"id": 1, "type": "sub", "lang": "eng", "selected": True}],
                sub_text="Wallpaper should never be probed",
            )
            media_srv = MockMpvServer(
                media_sock,
                track_list=[
                    {"id": 1, "type": "video", "selected": True},
                    {"id": 2, "type": "sub", "lang": "jpn", "selected": False},
                    {"id": 3, "type": "sub", "lang": "eng", "selected": True},
                ],
                sid=3,
                sub_text="Initial English line",
                events=[
                    {"event": "property-change", "id": 1, "name": "sub-text", "data": "Second line\nfrom mpv"},
                    {"event": "property-change", "id": 1, "name": "sub-text", "data": None},
                ],
            )
            try:
                discovered = self.mod.discover_mpv_sockets(search_dirs=[tmp_dir])
                self.assertEqual(discovered, [media_sock])
                self.assertIsNone(self.mod.probe_mpv_socket(paper_sock, timeout=0.3))

                res = self.mod.resolve_fallback(
                    title="Episode 1",
                    artist="",
                    dbus_name="org.mpris.MediaPlayer2.mpv",
                    mpv_search_dirs=[tmp_dir],
                    http_get=lambda _u, _t: None,
                    timeout=3.0,
                )
                self.assertTrue(res["found"])
                self.assertEqual(res["source"], "mpv_subs")
                self.assertEqual(res["stage"], 2)
                self.assertEqual(res["socket"], str(media_sock))
                self.assertEqual(res["sid"], 3)
                self.assertEqual(res["lang"], "eng")
                self.assertEqual(res["currentText"], "Initial English line")

                # Verify live --mpv-stream subprocess emits ready + sub updates and exits cleanly on SIGTERM.
                with subprocess.Popen(
                    [sys.executable, "-B", str(SCRIPT_PATH), "--mpv-stream", "--socket", str(media_sock)],
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                ) as proc:
                    received = []
                    assert proc.stdout is not None
                    for _ in range(4):
                        line = proc.stdout.readline().strip()
                        if not line:
                            break
                        received.append(json.loads(line))
                    proc.send_signal(signal.SIGTERM)
                    rc = proc.wait(timeout=2.0)
                self.assertEqual(rc, 0)
                self.assertEqual(received[0]["type"], "ready")
                sub_texts = [ev["text"] for ev in received if ev.get("type") == "sub"]
                self.assertIn("Initial English line", sub_texts)
                self.assertIn("Second line from mpv", sub_texts)
                self.assertIn("", sub_texts)
            finally:
                paper_srv.close()
                media_srv.close()

    def test_firefox_zen_skips_stage2_without_faking_or_hanging(self):
        t0 = time.monotonic()
        res = self.mod.resolve_fallback(
            title="Random YouTube Stream",
            artist="Some Channel",
            dbus_name="org.mpris.MediaPlayer2.zen",
            http_get=lambda _u, _t: None,
            timeout=2.0,
        )
        dt = time.monotonic() - t0
        self.assertFalse(res["found"])
        self.assertEqual(res["source"], "none")
        self.assertLess(dt, 0.5)

    def test_stage5_shazam_skips_when_disabled_or_missing_and_resolves_when_mocked(self):
        # Missing custom binary -> skips cleanly without erroring.
        res_missing = self.mod.resolve_fallback(
            title="",
            artist="",
            enable_shazam=True,
            shazam_cmd="/nonexistent/shazam-cli",
            http_get=lambda _u, _t: None,
            timeout=2.0,
        )
        self.assertFalse(res_missing["found"])

        # Disabled -> never invokes capture/recognition even if command exists.
        called = []
        res_disabled = self.mod.resolve_fallback(
            title="",
            artist="",
            enable_shazam=False,
            shazam_cmd=sys.executable,
            http_get=lambda _u, _t: None,
            shazam_capture_fn=lambda *_a: called.append(True) or True,
            timeout=2.0,
        )
        self.assertFalse(res_disabled["found"])
        self.assertEqual(called, [])

        # Enabled with mocked capture + recognition + LRCLIB hit -> returns Stage 5 result & cleans wav.
        created_wavs = []

        def fake_capture(wav_path, _parec, _secs):
            created_wavs.append(wav_path)
            Path(wav_path).write_bytes(b"RIFFfake")
            return True

        def fake_run(_argv, _timeout):
            return json.dumps({"track": {"title": "Starlight", "subtitle": "Muse"}})

        def fake_http(url, _timeout):
            if "Starlight" in url:
                return [
                    {
                        "trackName": "Starlight",
                        "artistName": "Muse",
                        "duration": 240,
                        "syncedLyrics": "[00:10.00] Far away\n[00:15.00] This ship is taking me far away\n",
                    }
                ]
            return None

        res_ok = self.mod.resolve_fallback(
            title="Unknown Mix",
            artist="",
            length=240.0,
            enable_shazam=True,
            shazam_cmd=sys.executable,  # any existing executable passes find_shazam_cmd
            http_get=fake_http,
            shazam_capture_fn=fake_capture,
            shazam_run_fn=fake_run,
            timeout=5.0,
        )
        self.assertTrue(res_ok["found"])
        self.assertEqual(res_ok["source"], "shazam_lyrics")
        self.assertEqual(res_ok["stage"], 5)
        self.assertEqual(res_ok["matchedTitle"], "Starlight")
        self.assertEqual(res_ok["matchedArtist"], "Muse")
        self.assertTrue(created_wavs)
        # Verify temp wav was cleaned up in finally.
        self.assertFalse(Path(created_wavs[0]).exists())

    def test_cli_align_and_check_subcommands(self):
        check_proc = subprocess.run(
            [sys.executable, "-B", str(SCRIPT_PATH), "--check"],
            capture_output=True,
            text=True,
            check=True,
        )
        check_data = json.loads(check_proc.stdout.strip())
        self.assertIn("shazamAvailable", check_data)
        self.assertIn("mpvInstalled", check_data)

        lines = json.dumps([
            {"time": 10.0, "text": "First line of the song"},
            {"time": 20.0, "text": "Second line with matching words"},
        ])
        align_proc = subprocess.run(
            [
                sys.executable, "-B", str(SCRIPT_PATH),
                "--align",
                "--position", "23.0",
                "--duration", "60.0",
                "--asr-cue", "second line with matching words",
                "--lines-json", lines,
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        align_data = json.loads(align_proc.stdout.strip())
        self.assertTrue(align_data["matched"])
        self.assertEqual(align_data["suggestedIndex"], 1)
        self.assertAlmostEqual(align_data["offsetSeconds"], -3.0, places=2)

    def test_stage1a_embedded_lyrics_and_local_only_cli(self):
        lrc = "[00:05.00] First embedded line\n[00:12.50] Second embedded line\n"
        proc = subprocess.run(
            [
                sys.executable, "-B", str(SCRIPT_PATH),
                "--local-only",
                "--title", "Demo Track",
                "--artist", "Demo Artist",
                "--embedded-lyrics", lrc,
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        data = json.loads(proc.stdout.strip())
        self.assertTrue(data["found"])
        self.assertEqual(data["source"], "local_lyrics")
        self.assertEqual(data["stage"], 1)
        self.assertTrue(data["synced"])
        self.assertEqual(len(data["lines"]), 2)
        self.assertEqual(data["lines"][0]["text"], "First embedded line")

        plain_hit = self.mod.resolve_stage1a_local_lyrics(
            title="Plain Demo",
            embedded_lyrics="eng||Line one\nLine two\n",
        )
        self.assertIsNotNone(plain_hit)
        self.assertFalse(plain_hit["synced"])
        self.assertEqual([ln["text"] for ln in plain_hit["lines"]], ["Line one", "Line two"])

    def test_stage1a_rox_hash_lrc_and_library_db_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            rox_dir = Path(tmp) / "rox"
            lyrics_dir = rox_dir / "lyrics"
            music_dir = Path(tmp) / "music"
            lyrics_dir.mkdir(parents=True)
            music_dir.mkdir(parents=True)

            # 1) Hash .lrc directly from artUrl
            lrc_hash = "4b63d0142a929637"
            (lyrics_dir / f"{lrc_hash}.lrc").write_text(
                "[00:18.43] Throw a stone and watch it roll\n[00:25.78] Why don't you see it?\n",
                encoding="utf-8",
            )
            hit_hash = self.mod.resolve_stage1a_local_lyrics(
                title="Stones",
                artist="Sonic Youth",
                dbus_name="org.mpris.MediaPlayer2.rox",
                art_url=f"file:///tmp/rox/nowplaying/{lrc_hash}.jpg",
                rox_data_dir=rox_dir,
            )
            self.assertIsNotNone(hit_hash)
            self.assertEqual(hit_hash["source"], "local_lyrics")
            self.assertTrue(hit_hash["synced"])
            self.assertEqual(hit_hash["lines"][0]["text"], "Throw a stone and watch it roll")

            # 2) Fallback via read-only library.db -> audio path -> sidecar .lrc
            audio_file = music_dir / "track_from_db.flac"
            audio_file.write_bytes(b"fLaC")
            (music_dir / "track_from_db.lrc").write_text(
                "[00:02.00] Loaded via rox library db\n",
                encoding="utf-8",
            )
            db_path = rox_dir / "library.db"
            conn = sqlite3.connect(db_path)
            conn.execute(
                "CREATE TABLE tracks (id INTEGER PRIMARY KEY, path TEXT NOT NULL, title TEXT NOT NULL, artist TEXT NOT NULL)"
            )
            conn.execute(
                "INSERT INTO tracks (id, path, title, artist) VALUES (?, ?, ?, ?)",
                (42, str(audio_file), "DB Track", "Primary Artist / Guest"),
            )
            conn.commit()
            conn.close()

            hit_db = self.mod.resolve_stage1a_local_lyrics(
                title="DB Track",
                artist="Primary Artist / Guest",
                dbus_name="org.mpris.MediaPlayer2.rox",
                rox_data_dir=rox_dir,
            )
            self.assertIsNotNone(hit_db)
            self.assertEqual(hit_db["source"], "local_lyrics")
            self.assertEqual(hit_db["lines"][0]["text"], "Loaded via rox library db")

    def test_stage1a_local_file_sidecar_and_ffprobe_tags(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            # Sidecar .en.lrc next to file:// audio
            audio1 = tmp_dir / "my song.mp3"
            audio1.write_bytes(b"ID3")
            (tmp_dir / "my song.en.lrc").write_text("[00:10.00] Sidecar lyric line\n", encoding="utf-8")

            hit_sidecar = self.mod.resolve_stage1a_local_lyrics(
                title="My Song",
                url=audio1.as_uri(),
            )
            self.assertIsNotNone(hit_sidecar)
            self.assertEqual(hit_sidecar["source"], "local_lyrics")
            self.assertTrue(hit_sidecar["synced"])
            self.assertEqual(hit_sidecar["lines"][0]["text"], "Sidecar lyric line")

            # Embedded tag via mocked ffprobe
            audio2 = tmp_dir / "tagged.flac"
            audio2.write_bytes(b"fLaC")

            def fake_ffprobe(_argv, _timeout):
                return json.dumps({
                    "format": {
                        "tags": {
                            "LYRICS-ENG": "[00:03.50] Embedded flac line\n[00:09.00] Second flac line\n"
                        }
                    }
                })

            hit_tag = self.mod.resolve_stage1a_local_lyrics(
                title="Tagged",
                url=audio2.as_uri(),
                ffprobe_run_fn=fake_ffprobe,
            )
            self.assertIsNotNone(hit_tag)
            self.assertEqual(hit_tag["source"], "local_lyrics")
            self.assertTrue(hit_tag["synced"])
            self.assertEqual(len(hit_tag["lines"]), 2)
            self.assertEqual(hit_tag["lines"][0]["text"], "Embedded flac line")

    def test_youtube_url_cleaning_parsers_and_stage2_ytdlp(self):
        self.assertEqual(
            self.mod.clean_youtube_url("https://music.youtube.com/watch?v=LEKXA_0mVfI&list=LM&index=4&start_radio=1"),
            "https://www.youtube.com/watch?v=LEKXA_0mVfI",
        )
        self.assertEqual(
            self.mod.clean_youtube_url("https://youtu.be/dQw4w9WgXcQ?si=abc123&list=PL123"),
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        )
        self.assertEqual(
            self.mod.clean_youtube_url("https://www.youtube.com/shorts/abcDEF12345?feature=share"),
            "https://www.youtube.com/watch?v=abcDEF12345",
        )
        self.assertEqual(self.mod.clean_youtube_url("https://example.com/watch?v=1234567"), "")

        # json3 parser with rolling duplicate collapse
        json3_sample = json.dumps({
            "events": [
                {"tStartMs": 1000, "segs": [{"utf8": "Hello "}]},
                {"tStartMs": 1100, "segs": [{"utf8": "Hello "}, {"utf8": "world"}]},
                {"tStartMs": 4500, "segs": [{"utf8": "Hello world"}]},
                {"tStartMs": 5000, "segs": [{"utf8": "Second &amp; final line"}]},
            ]
        })
        j_lines = self.mod.parse_json3(json3_sample)
        self.assertEqual(j_lines, [
            {"time": 1.0, "text": "Hello world"},
            {"time": 5.0, "text": "Second & final line"},
        ])

        # Rolling YouTube VTT cue deduplication + inline tag stripping
        vtt_sample = (
            "WEBVTT\nKind: captions\nLanguage: en\n\n"
            "00:00:01.000 --> 00:00:03.000\n"
            "<c>First</c> line here\n\n"
            "00:00:03.000 --> 00:00:05.000\n"
            "First line here\n"
            "Second<00:00:03.500><c> line</c> arrives\n"
        )
        v_lines = self.mod.parse_vtt_or_srt(vtt_sample)
        self.assertEqual(v_lines, [
            {"time": 1.0, "text": "First line here"},
            {"time": 3.0, "text": "Second line arrives"},
        ])

        # SRT & ASS parsers
        srt_sample = "1\n00:00:02,250 --> 00:00:04,000\n<i>SRT line</i>\n"
        self.assertEqual(self.mod.parse_vtt_or_srt(srt_sample), [{"time": 2.25, "text": "SRT line"}])
        ass_sample = "Dialogue: 0,0:00:07.50,0:00:10.00,Default,,0,0,0,,{\\i1}ASS\\Nline\n"
        self.assertEqual(self.mod.parse_ass(ass_sample), [{"time": 7.5, "text": "ASS line"}])

        # Mocked Stage 2 yt-dlp execution preferring manual en.json3 over en-orig.vtt
        seen_argv = []

        def fake_ytdlp(argv, _timeout, tmp_dir):
            seen_argv.extend(argv)
            (tmp_dir / "sub.en-orig.vtt").write_text(vtt_sample, encoding="utf-8")
            (tmp_dir / "sub.en.json3").write_text(json3_sample, encoding="utf-8")

        res = self.mod.resolve_fallback(
            title="Some Video",
            artist="Some Channel",
            dbus_name="org.mpris.MediaPlayer2.zen",
            url="https://www.youtube.com/watch?v=LEKXA_0mVfI&list=LM&index=2",
            ytdlp_run_fn=fake_ytdlp,
            http_get=lambda _u, _t: None,
            timeout=5.0,
        )
        self.assertTrue(res["found"])
        self.assertEqual(res["source"], "youtube_subs")
        self.assertEqual(res["stage"], 2)
        self.assertTrue(res["synced"])
        self.assertEqual(res["lines"][0]["text"], "Hello world")
        self.assertIn("https://www.youtube.com/watch?v=LEKXA_0mVfI", seen_argv)
        self.assertNotIn("list=LM", " ".join(seen_argv))

    def test_mpv_proc_cmdline_discovery_and_local_video_srt_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            # 1) /proc cmdline discovery finds media mpv socket and excludes mpvpaper
            media_sock = tmp_dir / "custom-ipc.sock"
            paper_sock = tmp_dir / "mpvpaper-HDMI.sock"
            s1 = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s2 = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s1.bind(str(media_sock))
            s2.bind(str(paper_sock))
            proc_root = tmp_dir / "proc"
            (proc_root / "1001").mkdir(parents=True)
            (proc_root / "1002").mkdir(parents=True)
            (proc_root / "1001" / "cmdline").write_bytes(
                b"/usr/bin/mpv\x00--input-ipc-server=" + str(media_sock).encode() + b"\x00video.mkv\x00"
            )
            (proc_root / "1002" / "cmdline").write_bytes(
                b"mpvpaper\x00-o\x00input-ipc-server=" + str(paper_sock).encode() + b"\x00"
            )
            try:
                found = self.mod.discover_mpv_sockets_from_proc(proc_root)
                self.assertEqual(found, [media_sock])
            finally:
                s1.close()
                s2.close()

            # 2) Local video .en.srt fallback when no mpv IPC socket exists
            video_file = tmp_dir / "episode01.mkv"
            video_file.write_bytes(b"matroska")
            (tmp_dir / "episode01.en.srt").write_text(
                "1\n00:00:04,500 --> 00:00:07,000\nLocal video subtitle line\n",
                encoding="utf-8",
            )
            res = self.mod.resolve_fallback(
                title="Episode 01",
                dbus_name="org.mpris.MediaPlayer2.mpv",
                url=video_file.as_uri(),
                mpv_search_dirs=[],
                proc_dir=tmp_dir / "empty_proc",
                http_get=lambda _u, _t: None,
                timeout=3.0,
            )
            self.assertTrue(res["found"])
            self.assertEqual(res["source"], "mpv_subs")
            self.assertEqual(res["stage"], 2)
            self.assertEqual(res["socket"], "")
            self.assertTrue(res["synced"])
            self.assertEqual(res["lines"], [{"time": 4.5, "text": "Local video subtitle line"}])

    def test_strict_wrong_artist_duration_and_title_only_guards(self):
        # 1) Wrong artist MUST be rejected even on exact title match
        wrong_artist = {
            "trackName": "Stones",
            "artistName": "Completely Different Band",
            "duration": 210,
            "syncedLyrics": "[00:10.00] Wrong lyrics",
        }
        self.assertEqual(
            self.mod.score_lrclib_candidate(wrong_artist, query_title="Stones", query_artist="Sonic Youth", track_length=210.0),
            -1.0,
        )

        # 2) Non-loop duration mismatch > 25s MUST be rejected
        wrong_dur = {
            "trackName": "Stones",
            "artistName": "Sonic Youth",
            "duration": 300,
            "syncedLyrics": "[00:10.00] Wrong version",
        }
        self.assertEqual(
            self.mod.score_lrclib_candidate(wrong_dur, query_title="Stones", query_artist="Sonic Youth", track_length=210.0),
            -1.0,
        )

        # 3) Multi-artist tag splits cleanly so primary artist matches
        parts = self.mod.split_artists('James "Duke" Crider/ Luis Mejia/ John Doe')
        self.assertIn('James "Duke" Crider', parts)
        multi_cand = {
            "trackName": "Desert Wind",
            "artistName": "James Duke Crider",
            "duration": 195,
            "plainLyrics": "Riding through the canyon\nUnder desert skies",
        }
        self.assertGreater(
            self.mod.score_lrclib_candidate(
                multi_cand,
                query_title="Desert Wind",
                query_artist='James "Duke" Crider/ Luis Mejia/ John Doe',
                track_length=192.0,
            ),
            0.0,
        )

        # 4) Title-only / channel search:
        #    - 15s off (> 8s title-only duration tolerance, <= 25s general cap): rejected without matching ASR cue,
        #      accepted once ASR cue validates the lyrics.
        def fake_title_only_195(_url, _timeout):
            return [
                {
                    "trackName": "Echo",
                    "artistName": "Random Artist",
                    "duration": 195,
                    "plainLyrics": "Totally unrelated words\nNothing like what is playing",
                }
            ]

        res_rejected = self.mod.resolve_fallback(
            title="Echo",
            artist="AnimeEdits Channel",
            length=180.0,  # 15s off (> 8s) and no matching ASR cue
            dbus_name="org.mpris.MediaPlayer2.zen",
            asr_cue="completely different spoken words",
            http_get=fake_title_only_195,
            timeout=3.0,
        )
        self.assertFalse(res_rejected["found"])

        # Same title-only search SUCCEEDS when ASR cue genuinely validates the lyrics
        res_validated = self.mod.resolve_fallback(
            title="Echo",
            artist="AnimeEdits Channel",
            length=180.0,
            dbus_name="org.mpris.MediaPlayer2.zen",
            asr_cue="totally unrelated words",
            http_get=fake_title_only_195,
            timeout=3.0,
        )
        self.assertTrue(res_validated["found"])
        self.assertEqual(res_validated["source"], "fuzzy_lyrics")

        # Shortened AMV edit (60s off): rejected without ASR cue, accepted with matching ASR cue
        def fake_amv_240(_url, _timeout):
            return [
                {
                    "trackName": "Echo",
                    "artistName": "Random Artist",
                    "duration": 240,
                    "plainLyrics": "Running through the storm tonight\nNever looking back again",
                }
            ]

        res_amv_no_cue = self.mod.resolve_fallback(
            title="Echo [AMV]",
            artist="AnimeEdits Channel",
            length=180.0,
            dbus_name="org.mpris.MediaPlayer2.zen",
            asr_cue="",
            http_get=fake_amv_240,
            timeout=3.0,
        )
        self.assertFalse(res_amv_no_cue["found"])

        res_amv_with_cue = self.mod.resolve_fallback(
            title="Echo [AMV]",
            artist="AnimeEdits Channel",
            length=180.0,
            dbus_name="org.mpris.MediaPlayer2.zen",
            asr_cue="running through the storm tonight",
            http_get=fake_amv_240,
            timeout=3.0,
        )
        self.assertTrue(res_amv_with_cue["found"])
        self.assertTrue(res_amv_with_cue["isLoopOrAmv"])

    def test_lyrics_py_is_match_hardening_and_timeouts(self):
        self.assertEqual(self.lyrics_mod.HTTP_TIMEOUT, 2.5)
        self.assertTrue(self.lyrics_mod.USER_AGENT.startswith("qscrow-lyrics/"))

        # Reject single 4-letter word coincidence
        coincidence = {
            "trackName": "True Love Forever",
            "artistName": "Some Other Artist",
            "duration": 200,
            "syncedLyrics": "[00:05.00] Line",
        }
        self.assertFalse(self.lyrics_mod._is_match(coincidence, "Love Story", "Artist Name", 200.0))

        # Reject duration mismatch > 25s
        bad_dur = {
            "trackName": "Stones",
            "artistName": "Sonic Youth",
            "duration": 260,
            "syncedLyrics": "[00:05.00] Line",
        }
        self.assertFalse(self.lyrics_mod._is_match(bad_dur, "Stones", "Sonic Youth", 200.0))

        # Accept multi-artist primary match within duration tolerance
        good_multi = {
            "trackName": "Desert Wind",
            "artistName": "James Duke Crider",
            "duration": 195,
            "syncedLyrics": "[00:05.00] Line",
        }
        self.assertTrue(
            self.lyrics_mod._is_match(
                good_multi,
                "Desert Wind",
                'James "Duke" Crider/ Luis Mejia/ John Doe',
                190.0,
            )
        )


if __name__ == "__main__":
    unittest.main()
