import importlib.util
import json
import os
import socket
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
MPV_SCRIPT = REPO_ROOT / "scripts" / "overlay" / "mpv_overlay.py"
CAPTION_SOURCES_SCRIPT = REPO_ROOT / "scripts" / "captions" / "caption_sources.py"


def load_mod(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class MpvOverlayTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_mod("mpv_overlay", MPV_SCRIPT)
        cls.cs_mod = load_mod("caption_sources_for_mpv", CAPTION_SOURCES_SCRIPT)

    def test_build_mpv_argv_has_watch_only_and_dedicated_flags(self):
        argv = self.mod.build_mpv_argv(
            mpv_bin="/usr/bin/mpv",
            socket_path="/run/user/1000/qscrow-overlay-mpv.sock",
            hwdec="auto-safe",
            volume=180.0,  # clamped to 150
            initial_url="https://example.com/video.mp4",
        )
        self.assertEqual(argv[0], "/usr/bin/mpv")
        self.assertIn("--wayland-app-id=qscrow-overlay-mpv", argv)
        self.assertIn("--title=qscrow-overlay-mpv", argv)
        self.assertIn("--input-ipc-server=/run/user/1000/qscrow-overlay-mpv.sock", argv)
        self.assertIn("--no-border", argv)
        self.assertIn("--osc=no", argv)
        self.assertIn("--osd-level=0", argv)
        self.assertIn("--no-input-default-bindings", argv)
        self.assertIn("--input-vo-keyboard=no", argv)
        self.assertIn("--input-cursor=no", argv)
        self.assertIn("--cursor-autohide=always", argv)
        self.assertIn("--idle=yes", argv)
        self.assertIn("--force-window=yes", argv)
        self.assertIn("--keep-open=yes", argv)
        self.assertIn("--hwdec=auto-safe", argv)
        self.assertIn("--volume-max=150", argv)
        self.assertIn("--volume=150.0", argv)
        self.assertEqual(argv[-2:], ["--", "https://example.com/video.mp4"])

    def test_command_translation_and_clamping(self):
        tr = self.mod.MpvStateTracker()

        cmds, quit_flag, emit_now = tr.translate_command({"cmd": "load", "url": "/tmp/demo.mkv", "pause": True})
        self.assertFalse(quit_flag)
        self.assertTrue(emit_now)
        self.assertEqual(cmds, [["loadfile", "/tmp/demo.mkv", "replace"], ["set_property", "pause", True]])

        self.assertEqual(tr.translate_command({"cmd": "toggle_pause"})[0], [["cycle", "pause"]])
        self.assertEqual(tr.translate_command({"cmd": "set_pause", "value": False})[0], [["set_property", "pause", False]])
        self.assertEqual(
            tr.translate_command({"cmd": "seek", "value": 42.5, "mode": "absolute"})[0],
            [["seek", 42.5, "absolute"]],
        )
        self.assertEqual(
            tr.translate_command({"cmd": "seek", "value": -5, "mode": "relative"})[0],
            [["seek", -5.0, "relative"]],
        )
        self.assertEqual(tr.translate_command({"cmd": "frame_step"})[0], [["frame-step"]])
        self.assertEqual(tr.translate_command({"cmd": "frame_back_step"})[0], [["frame-back-step"]])

        # Clamping checks
        self.assertEqual(tr.translate_command({"cmd": "set_speed", "value": 10.0})[0], [["set_property", "speed", 4.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_speed", "value": 0.05})[0], [["set_property", "speed", 0.25]])
        self.assertEqual(tr.translate_command({"cmd": "set_volume", "value": 250})[0], [["set_property", "volume", 150.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_volume", "value": -10})[0], [["set_property", "volume", 0.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_zoom", "value": 9.0})[0], [["set_property", "video-zoom", 4.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_zoom", "value": -9.0})[0], [["set_property", "video-zoom", -3.0]])
        zoom_zero = tr.translate_command({"cmd": "set_zoom", "value": -0.0})[0]
        self.assertEqual(zoom_zero, [["set_property", "video-zoom", 0.0]])
        self.assertEqual(str(zoom_zero[0][2]), "0.0")
        self.assertEqual(tr.translate_command({"cmd": "reset_zoom"})[0], [["set_property", "video-zoom", 0.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_x", "value": 1.2555})[0], [["set_property", "video-scale-x", 1.256]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_x", "value": 0.05})[0], [["set_property", "video-scale-x", 0.25]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_x", "value": 8.0})[0], [["set_property", "video-scale-x", 4.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_y", "value": 0.85})[0], [["set_property", "video-scale-y", 0.85]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_y", "value": 0.1})[0], [["set_property", "video-scale-y", 0.25]])
        self.assertEqual(tr.translate_command({"cmd": "set_scale_y", "value": 6.0})[0], [["set_property", "video-scale-y", 4.0]])
        self.assertEqual(
            tr.translate_command({"cmd": "reset_scale"})[0],
            [["set_property", "video-scale-x", 1.0], ["set_property", "video-scale-y", 1.0]],
        )

        # Picture EQ (1..8) and clamping (-100..100)
        self.assertEqual(tr.translate_command({"cmd": "set_contrast", "value": 25})[0], [["set_property", "contrast", 25]])
        self.assertEqual(tr.translate_command({"cmd": "set_contrast", "value": 999})[0], [["set_property", "contrast", 100]])
        self.assertEqual(tr.translate_command({"cmd": "set_brightness", "value": -150})[0], [["set_property", "brightness", -100]])
        self.assertEqual(tr.translate_command({"cmd": "set_gamma", "value": 12.6})[0], [["set_property", "gamma", 13]])
        self.assertEqual(tr.translate_command({"cmd": "set_saturation", "value": -20})[0], [["set_property", "saturation", -20]])
        self.assertEqual(
            tr.translate_command({"cmd": "reset_eq"})[0],
            [
                ["set_property", "contrast", 0],
                ["set_property", "brightness", 0],
                ["set_property", "gamma", 0],
                ["set_property", "saturation", 0],
            ],
        )

        # Video Pan (-1.0..1.0) & reset_pan / reset_view
        self.assertEqual(tr.translate_command({"cmd": "set_pan_x", "value": 2.5})[0], [["set_property", "video-pan-x", 1.0]])
        self.assertEqual(tr.translate_command({"cmd": "set_pan_x", "value": -2.5})[0], [["set_property", "video-pan-x", -1.0]])
        pan_zero = tr.translate_command({"cmd": "set_pan_y", "value": -0.0})[0]
        self.assertEqual(pan_zero, [["set_property", "video-pan-y", 0.0]])
        self.assertEqual(str(pan_zero[0][2]), "0.0")
        self.assertEqual(
            tr.translate_command({"cmd": "reset_pan"})[0],
            [["set_property", "video-pan-x", 0.0], ["set_property", "video-pan-y", 0.0]],
        )
        self.assertEqual(
            tr.translate_command({"cmd": "reset_view"})[0],
            [
                ["set_property", "video-zoom", 0.0],
                ["set_property", "video-scale-x", 1.0],
                ["set_property", "video-scale-y", 1.0],
                ["set_property", "video-pan-x", 0.0],
                ["set_property", "video-pan-y", 0.0],
            ],
        )
        self.assertEqual(tr.translate_command({"cmd": "set_sub_delay", "value": 99.0})[0], [["set_property", "sub-delay", 30.0]])

        # Loop / AB loop (including EOF restart when enabling loop-file or unpausing at EOF)
        loop_on_cmds, _, loop_on_emit = tr.translate_command({"cmd": "set_loop", "value": "inf"})
        self.assertEqual(loop_on_cmds, [["set_property", "loop-file", "inf"]])
        self.assertTrue(loop_on_emit)
        self.assertEqual(tr.state["loop_file"], "inf")
        self.assertEqual(tr.translate_command({"cmd": "set_loop", "value": "no"})[0], [["set_property", "loop-file", "no"]])

        tr.state["eof_reached"] = True
        tr.state["pause"] = True
        eof_loop_cmds, _, eof_loop_emit = tr.translate_command({"cmd": "set_loop", "value": "inf"})
        self.assertTrue(eof_loop_emit)
        self.assertEqual(
            eof_loop_cmds,
            [
                ["set_property", "loop-file", "inf"],
                ["seek", 0.0, "absolute"],
                ["set_property", "pause", False],
            ],
        )
        self.assertFalse(tr.state["eof_reached"])

        tr.state["eof_reached"] = True
        tr.state["pause"] = True
        eof_play_cmds, _, eof_play_emit = tr.translate_command({"cmd": "toggle_pause"})
        self.assertTrue(eof_play_emit)
        self.assertEqual(eof_play_cmds, [["seek", 0.0, "absolute"], ["set_property", "pause", False]])
        self.assertEqual(tr.translate_command({"cmd": "ab_loop"})[0], [["ab-loop"]])
        self.assertEqual(
            tr.translate_command({"cmd": "clear_ab_loop"})[0],
            [["set_property", "ab-loop-a", "no"], ["set_property", "ab-loop-b", "no"]],
        )

        # Rotate, hwdec, deinterlace, tracks, sub_add, quit
        self.assertEqual(tr.translate_command({"cmd": "set_rotate", "value": 90})[0], [["set_property", "video-rotate", 90]])
        self.assertEqual(tr.translate_command({"cmd": "set_rotate", "value": 360})[0], [["set_property", "video-rotate", 0]])
        self.assertEqual(tr.translate_command({"cmd": "set_hwdec", "value": "no"})[0], [["set_property", "hwdec", "no"]])
        self.assertEqual(tr.translate_command({"cmd": "set_deinterlace", "value": True})[0], [["set_property", "deinterlace", True]])
        self.assertEqual(tr.translate_command({"cmd": "set_track", "kind": "audio", "id": 2})[0], [["set_property", "aid", 2]])
        self.assertEqual(tr.translate_command({"cmd": "set_track", "kind": "sub", "id": "no"})[0], [["set_property", "sid", "no"]])
        self.assertEqual(tr.translate_command({"cmd": "set_sub_visibility", "value": False})[0], [["set_property", "sub-visibility", False]])
        self.assertEqual(tr.translate_command({"cmd": "sub_add", "path": "/tmp/a.srt"})[0], [["sub-add", "/tmp/a.srt", "select"]])
        self.assertEqual(tr.translate_command({"cmd": "quit"}), ([["quit"]], True, False))

    def test_fit_modes_and_labeled_hflip(self):
        tr = self.mod.MpvStateTracker()

        cmds_fill, _, emit_fill = tr.translate_command({"cmd": "set_fit_mode", "mode": "fill"})
        self.assertTrue(emit_fill)
        self.assertEqual(tr.state["fit_mode"], "fill")
        self.assertEqual(
            cmds_fill,
            [
                ["set_property", "keepaspect", True],
                ["set_property", "panscan", 1.0],
                ["set_property", "video-aspect-override", "-1"],
            ],
        )

        cmds_stretch, _, _ = tr.translate_command({"cmd": "set_fit_mode", "mode": "stretch"})
        self.assertEqual(tr.state["fit_mode"], "stretch")
        self.assertIn(["set_property", "keepaspect", False], cmds_stretch)

        cmds_43, _, _ = tr.translate_command({"cmd": "set_fit_mode", "mode": "4:3"})
        self.assertEqual(tr.state["fit_mode"], "4:3")
        self.assertIn(["set_property", "video-aspect-override", "4:3"], cmds_43)

        # Labeled hflip never clobbers other video filters
        cmds_on, _, _ = tr.translate_command({"cmd": "set_hflip", "value": True})
        self.assertEqual(cmds_on, [["vf", "add", "@qscrow_hflip:hflip"]])
        self.assertTrue(tr.state["hflip"])

        cmds_off, _, _ = tr.translate_command({"cmd": "set_hflip", "value": False})
        self.assertEqual(cmds_off, [["vf", "remove", "@qscrow_hflip"]])
        self.assertFalse(tr.state["hflip"])

    def test_state_normalization_and_track_list_parsing(self):
        tr = self.mod.MpvStateTracker()

        changed, immediate = tr.apply_property_change("time-pos", 12.3456)
        self.assertTrue(changed)
        self.assertFalse(immediate)  # throttled
        self.assertEqual(tr.state["time_pos"], 12.346)

        changed_p, imm_p = tr.apply_property_change("pause", True)
        self.assertTrue(changed_p and imm_p)
        self.assertTrue(tr.state["pause"])

        tr.apply_property_change("ab-loop-a", 15.25)
        tr.apply_property_change("ab-loop-b", "no")
        self.assertEqual(tr.state["ab_loop_a"], 15.25)
        self.assertIsNone(tr.state["ab_loop_b"])

        tr.apply_property_change("track-list", [
            {"id": 1, "type": "video", "codec": "h264", "selected": True},
            {"id": 1, "type": "audio", "lang": "jpn", "title": "Japanese", "codec": "aac", "selected": True},
            {"id": 2, "type": "audio", "lang": "eng", "codec": "opus", "selected": False},
            {"id": 1, "type": "sub", "lang": "eng", "title": "Signs & Songs", "codec": "ass", "selected": True},
        ])
        self.assertEqual(len(tr.state["audio_tracks"]), 2)
        self.assertEqual(tr.state["audio_tracks"][0]["label"], "#1 · JPN · Japanese")
        self.assertEqual(len(tr.state["sub_tracks"]), 1)
        self.assertEqual(tr.state["sub_tracks"][0]["label"], "#1 · ENG · Signs & Songs")

        tr.apply_property_change("vf", [{"name": "hflip", "label": "qscrow_hflip", "enabled": True}])
        self.assertTrue(tr.state["hflip"])
        tr.apply_property_change("vf", [])
        self.assertFalse(tr.state["hflip"])

        changed_z, imm_z = tr.apply_property_change("video-zoom", -0.0)
        self.assertFalse(changed_z)  # already 0.0
        self.assertTrue(imm_z)
        changed_z2, imm_z2 = tr.apply_property_change("video-zoom", 2.75)
        self.assertTrue(changed_z2 and imm_z2)
        self.assertEqual(tr.state["video_zoom"], 2.75)

        changed_sx, imm_sx = tr.apply_property_change("video-scale-x", 1.35)
        self.assertTrue(changed_sx and imm_sx)
        self.assertEqual(tr.state["video_scale_x"], 1.35)

        changed_sy, imm_sy = tr.apply_property_change("video-scale-y", 0.75)
        self.assertTrue(changed_sy and imm_sy)
        self.assertEqual(tr.state["video_scale_y"], 0.75)

        for eq_prop, raw_val, expected in (
            ("contrast", 15, 15),
            ("brightness", -120, -100),
            ("gamma", 10.4, 10),
            ("saturation", 130, 100),
        ):
            ch, imm = tr.apply_property_change(eq_prop, raw_val)
            self.assertTrue(ch and imm)
            self.assertEqual(tr.state[eq_prop], expected)

        ch_px, imm_px = tr.apply_property_change("video-pan-x", -0.25)
        self.assertTrue(ch_px and imm_px)
        self.assertEqual(tr.state["video_pan_x"], -0.25)

        ch_py, imm_py = tr.apply_property_change("video-pan-y", 1.5)
        self.assertTrue(ch_py and imm_py)
        self.assertEqual(tr.state["video_pan_y"], 1.0)

        snap = tr.snapshot()
        self.assertEqual(snap["type"], "state")
        for key in (
            "pause", "time_pos", "duration", "speed", "volume", "mute", "loop_file",
            "ab_loop_a", "ab_loop_b", "media_title", "path", "eof_reached",
            "video_width", "video_height", "aid", "sid", "sub_visibility",
            "sub_delay", "audio_tracks", "sub_tracks", "hwdec", "deinterlace",
            "video_rotate", "hflip", "fit_mode", "video_zoom",
            "video_scale_x", "video_scale_y",
            "contrast", "brightness", "gamma", "saturation",
            "video_pan_x", "video_pan_y",
        ):
            self.assertIn(key, snap)

    def test_missing_mpv_simulation_and_socket_cleanup(self):
        env = dict(os.environ)
        env["QSCROW_MPV_SIMULATE_MISSING"] = "1"
        proc = subprocess.run(
            [sys.executable, "-B", str(MPV_SCRIPT), "--check"],
            capture_output=True,
            text=True,
            env=env,
            check=True,
        )
        data = json.loads(proc.stdout.strip())
        self.assertFalse(data["installed"])
        self.assertEqual(data["binary"], "")

        # Controller run with simulated missing mpv emits error + exited cleanly without hanging.
        proc_run = subprocess.run(
            [sys.executable, "-B", str(MPV_SCRIPT), "--no-hypr-rule"],
            input="",
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )
        self.assertEqual(proc_run.returncode, 2)
        events = [json.loads(line) for line in proc_run.stdout.strip().splitlines() if line.strip()]
        self.assertEqual(events[0]["type"], "error")
        self.assertEqual(events[-1]["type"], "exited")

        # Socket cleanup helper unlinks dedicated socket but refuses mpvpaper sockets.
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            own_sock = tmp_dir / "qscrow-overlay-mpv.sock"
            paper_sock = tmp_dir / "mpvpaper-eDP-1.sock"
            own_sock.write_text("", encoding="utf-8")
            paper_sock.write_text("", encoding="utf-8")

            self.mod._unlink_socket(str(own_sock))
            self.mod._unlink_socket(str(paper_sock))
            self.assertFalse(own_sock.exists())
            self.assertTrue(paper_sock.exists())

    def test_caption_sources_excludes_qscrow_overlay_mpv_socket(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            overlay_sock = tmp_dir / "qscrow-overlay-mpv.sock"
            paper_sock = tmp_dir / "mpvpaper-eDP-1.sock"
            user_sock = tmp_dir / "mpv-user.sock"

            s_overlay = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s_paper = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s_user = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s_overlay.bind(str(overlay_sock))
            s_paper.bind(str(paper_sock))
            s_user.bind(str(user_sock))

            proc_root = tmp_dir / "proc"
            (proc_root / "2001").mkdir(parents=True)
            (proc_root / "2002").mkdir(parents=True)
            (proc_root / "2001" / "cmdline").write_bytes(
                b"/usr/bin/mpv\x00--input-ipc-server=" + str(overlay_sock).encode() + b"\x00"
            )
            (proc_root / "2002" / "cmdline").write_bytes(
                b"/usr/bin/mpv\x00--input-ipc-server=" + str(user_sock).encode() + b"\x00"
            )
            try:
                found_proc = self.cs_mod.discover_mpv_sockets_from_proc(proc_root)
                self.assertEqual(found_proc, [user_sock])

                found_dirs = self.cs_mod.discover_mpv_sockets(search_dirs=[tmp_dir], proc_dir=proc_root)
                self.assertEqual(found_dirs, [user_sock])
            finally:
                s_overlay.close()
                s_paper.close()
                s_user.close()


if __name__ == "__main__":
    unittest.main()
