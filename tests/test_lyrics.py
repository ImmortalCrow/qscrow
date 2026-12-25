import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
LYRICS_SCRIPT = REPO_ROOT / "scripts" / "lyrics" / "lyrics.py"


def load_lyrics_module():
    spec = importlib.util.spec_from_file_location("qscrow_lyrics_mod", LYRICS_SCRIPT)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class UnifiedLyricsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_lyrics_module()

    def test_rox_local_lrc_offline_without_livecaptions(self):
        with tempfile.TemporaryDirectory() as tmp:
            rox_dir = Path(tmp) / "rox"
            lyrics_dir = rox_dir / "lyrics"
            lyrics_dir.mkdir(parents=True)
            lrc_hash = "0123456789abcdef"
            (lyrics_dir / f"{lrc_hash}.lrc").write_text(
                "[00:04.20] Local rox line one\n[00:10.00] Local rox line two\n",
                encoding="utf-8",
            )

            res = self.mod.resolve_unified_lyrics(
                title="Track Without Artist",
                artist="",
                dbus_name="org.mpris.MediaPlayer2.rox",
                art_url=f"file:///tmp/rox/nowplaying/{lrc_hash}.jpg",
                rox_data_dir=rox_dir,
                http_get=lambda _u, _t: (_ for _ in ()).throw(AssertionError("must not hit network")),
            )
            self.assertEqual(res["status"], "ok")
            self.assertEqual(res["source"], "local_lyrics")
            self.assertTrue(res["synced"])
            self.assertEqual(len(res["lines"]), 2)
            self.assertEqual(res["lines"][0]["text"], "Local rox line one")

    def test_local_file_sidecar_lrc_and_cli_with_simulated_missing_livecaptions(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            audio = tmp_dir / "track.flac"
            audio.write_bytes(b"fLaC")
            (tmp_dir / "track.lrc").write_text(
                "[00:01.50] Sidecar line alpha\n[00:06.00] Sidecar line beta\n",
                encoding="utf-8",
            )

            env = dict(os.environ)
            env["QSCROW_LIVECAPTIONS_SIMULATE_MISSING"] = "1"
            proc = subprocess.run(
                [
                    sys.executable, "-B", str(LYRICS_SCRIPT),
                    "--json",
                    "--title", "Track",
                    "--artist", "",
                    "--url", audio.as_uri(),
                ],
                capture_output=True,
                text=True,
                env=env,
                check=True,
            )
            data = json.loads(proc.stdout.strip())
            self.assertEqual(data["status"], "ok")
            self.assertEqual(data["source"], "local_lyrics")
            self.assertTrue(data["synced"])
            self.assertEqual(data["lines"][0]["text"], "Sidecar line alpha")

    def test_regular_youtube_routes_to_ytdlp_before_lrclib(self):
        http_calls = []

        def fake_http(url, _timeout):
            http_calls.append(url)
            return None

        def fake_ytdlp(_argv, _timeout, tmp_dir):
            payload = {
                "events": [
                    {"tStartMs": 1500, "segs": [{"utf8": "YouTube caption one"}]},
                    {"tStartMs": 4200, "segs": [{"utf8": "YouTube caption two"}]},
                ]
            }
            (tmp_dir / "sub.en.json3").write_text(json.dumps(payload), encoding="utf-8")

        res = self.mod.resolve_unified_lyrics(
            title="Regular YouTube Video",
            artist="",
            url="https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ",
            http_get=fake_http,
            ytdlp_run_fn=fake_ytdlp,
        )
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["source"], "youtube_subs")
        self.assertTrue(res["synced"])
        self.assertEqual(res["lines"][0]["text"], "YouTube caption one")
        self.assertEqual(http_calls, [])

    def test_music_youtube_tries_synced_lrclib_before_ytdlp(self):
        ytdlp_calls = []

        def fake_http(url, _timeout):
            if "lrclib.net/api/get" in url:
                return {
                    "trackName": "Numb",
                    "artistName": "Linkin Park",
                    "duration": 185,
                    "syncedLyrics": "[00:22.00] I'm tired of being what you want me to be\n",
                }
            return None

        def fake_ytdlp(argv, _timeout, _tmp_dir):
            ytdlp_calls.append(argv)

        res = self.mod.resolve_unified_lyrics(
            title="Numb",
            artist="Linkin Park",
            duration=185.0,
            url="https://music.youtube.com/watch?v=kXYiU_JCYtU&list=LM",
            http_get=fake_http,
            ytdlp_run_fn=fake_ytdlp,
        )
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["source"], "synced_lyrics")
        self.assertTrue(res["synced"])
        self.assertEqual(res["matchedDuration"], 185.0)
        self.assertEqual(ytdlp_calls, [])

    def test_plain_lyrics_fallback_and_wrong_artist_rejection(self):
        def fake_plain_http(url, _timeout):
            if "lrclib.net/api/get" in url:
                return {
                    "trackName": "Midnight Drive",
                    "artistName": "Synthwave Band",
                    "duration": 200,
                    "syncedLyrics": None,
                    "plainLyrics": "Neon lights along the road\nDriving through the quiet night\n",
                }
            return None

        res = self.mod.resolve_unified_lyrics(
            title="Midnight Drive",
            artist="Synthwave Band",
            duration=200.0,
            http_get=fake_plain_http,
        )
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["source"], "plain_lyrics")
        self.assertFalse(res["synced"])
        self.assertEqual(len(res["lines"]), 2)
        self.assertEqual(res["lines"][0]["time"], -1)

        # Wrong artist must return not_found, never bogus lyrics
        def fake_wrong_artist(_url, _timeout):
            return [
                {
                    "trackName": "Stones",
                    "artistName": "Totally Wrong Artist",
                    "duration": 210,
                    "syncedLyrics": "[00:10.00] Wrong lyrics\n",
                }
            ]

        res_wrong = self.mod.resolve_unified_lyrics(
            title="Stones",
            artist="Real Band",
            duration=210.0,
            http_get=fake_wrong_artist,
        )
        self.assertEqual(res_wrong["status"], "not_found")
        self.assertEqual(res_wrong["lines"], [])

    def test_fuzzy_amv_loop_fallback_and_local_video_srt(self):
        def fake_fuzzy_http(url, _timeout):
            if "lrclib.net/api/search?q=" in url:
                return [
                    {
                        "trackName": "Numb",
                        "artistName": "Linkin Park",
                        "duration": 185,
                        "syncedLyrics": "[00:22.00] I'm tired of being what you want me to be\n",
                    }
                ]
            return None

        res = self.mod.resolve_unified_lyrics(
            title="Linkin Park - Numb [AMV 1 Hour Loop]",
            artist="AnimeEdits TV",
            duration=3600.0,
            http_get=fake_fuzzy_http,
        )
        self.assertEqual(res["status"], "ok")
        self.assertEqual(res["source"], "fuzzy_lyrics")
        self.assertTrue(res["synced"])
        self.assertTrue(res["isLoopOrAmv"])
        self.assertEqual(res["matchedDuration"], 185.0)

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            mkv = tmp_dir / "movie.mkv"
            mkv.write_bytes(b"matroska")
            (tmp_dir / "movie.en.srt").write_text(
                "1\n00:00:03,000 --> 00:00:06,000\nMovie subtitle line\n",
                encoding="utf-8",
            )
            res_vid = self.mod.resolve_unified_lyrics(
                title="Movie",
                artist="",
                url=mkv.as_uri(),
                http_get=lambda _u, _t: None,
            )
            self.assertEqual(res_vid["status"], "ok")
            self.assertEqual(res_vid["source"], "mpv_subs")
            self.assertTrue(res_vid["synced"])
            self.assertEqual(res_vid["lines"], [{"time": 3.0, "text": "Movie subtitle line"}])

    def test_no_info_and_legacy_positional_cli(self):
        res_empty = self.mod.resolve_unified_lyrics(title="", artist="", url="", art_url="", embedded_lyrics="")
        self.assertEqual(res_empty["status"], "no_info")

        proc_legacy_empty = subprocess.run(
            [sys.executable, "-B", str(LYRICS_SCRIPT), "TitleOnly", "", "180"],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(proc_legacy_empty.stdout.strip(), "no_info")


if __name__ == "__main__":
    unittest.main()
