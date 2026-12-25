#!/usr/bin/env python3
"""Headless-IPC controller for the Super+G real mpv overlay video player.

Usage:
  mpv_overlay.py --check
  mpv_overlay.py [--socket PATH] [--url PATH_OR_URL] [--hwdec auto-safe|no]
                 [--volume 0..150] [--no-hypr-rule]

Speaks newline-delimited JSON on stdin (commands) and stdout (ready/state/error/exited).
Spawns real `mpv` lazily with `--wayland-app-id=qscrow-overlay-mpv`, installs
PR_SET_PDEATHSIG(SIGTERM), and always quits mpv + unlinks its dedicated IPC socket
in `finally:` so zero background processes or sockets ever linger.
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import select
import shutil
import signal
import socket
import stat
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple


PR_SET_PDEATHSIG = 1
APP_ID = "qscrow-overlay-mpv"
DEFAULT_SOCKET_NAME = "qscrow-overlay-mpv.sock"

# Verified Hyprland 0.57.2 Lua window rule for watch-only, borderless, non-focusing pinned mpv.
HYPR_WINDOW_RULE_LUA = (
    'if not _G.__qscrow_overlay_mpv_rule then '
    '_G.__qscrow_overlay_mpv_rule = true; '
    'hl.window_rule({ '
    'match = { class = "^qscrow-overlay-mpv$" }, '
    'float = true, pin = true, border_size = 0, '
    'no_shadow = true, no_blur = true, no_anim = true, no_dim = true, '
    'no_focus = true, no_initial_focus = true, no_follow_mouse = true, '
    'decorate = false, allows_input = false, rounding = 14 '
    '}) end'
)

OBSERVED_PROPERTIES: Tuple[Tuple[int, str], ...] = (
    (1, "pause"),
    (2, "time-pos"),
    (3, "duration"),
    (4, "speed"),
    (5, "volume"),
    (6, "mute"),
    (7, "loop-file"),
    (8, "ab-loop-a"),
    (9, "ab-loop-b"),
    (10, "media-title"),
    (11, "path"),
    (12, "eof-reached"),
    (13, "video-params/w"),
    (14, "video-params/h"),
    (15, "aid"),
    (16, "sid"),
    (17, "sub-visibility"),
    (18, "sub-delay"),
    (19, "track-list"),
    (20, "hwdec"),
    (21, "deinterlace"),
    (22, "video-rotate"),
    (23, "video-zoom"),
    (24, "vf"),
    (25, "video-scale-x"),
    (26, "video-scale-y"),
    (27, "contrast"),
    (28, "brightness"),
    (29, "gamma"),
    (30, "saturation"),
    (31, "video-pan-x"),
    (32, "video-pan-y"),
)


def default_socket_path() -> str:
    xdg_runtime = os.environ.get("XDG_RUNTIME_DIR", "").strip()
    if xdg_runtime and os.path.isdir(xdg_runtime):
        return str(Path(xdg_runtime) / DEFAULT_SOCKET_NAME)
    return str(Path("/tmp") / f"qscrow-overlay-mpv-{os.getuid()}.sock")


def find_mpv_binary() -> str:
    if os.environ.get("QSCROW_MPV_SIMULATE_MISSING") == "1":
        return ""
    env_override = os.environ.get("QSCROW_MPV_BIN", "").strip()
    if env_override:
        return env_override if os.access(env_override, os.X_OK) else ""
    return shutil.which("mpv") or ""


def check_mpv_available(socket_path: Optional[str] = None) -> Dict[str, Any]:
    binary = find_mpv_binary()
    return {
        "installed": bool(binary),
        "binary": binary,
        "socket": socket_path or default_socket_path(),
    }


def _set_parent_death_signal(sig: int = signal.SIGTERM) -> bool:
    if not sys.platform.startswith("linux"):
        return False
    try:
        libc = ctypes.CDLL(None)
        libc.prctl.argtypes = [
            ctypes.c_int,
            ctypes.c_ulong,
            ctypes.c_ulong,
            ctypes.c_ulong,
            ctypes.c_ulong,
        ]
        libc.prctl.restype = ctypes.c_int
        return libc.prctl(PR_SET_PDEATHSIG, sig, 0, 0, 0) == 0
    except Exception:
        return False


def _should_watch_stdin(fd: int) -> bool:
    try:
        mode = os.fstat(fd).st_mode
    except OSError:
        return False
    if not (stat.S_ISFIFO(mode) or stat.S_ISSOCK(mode)):
        return False
    return True


def _emit(payload: Dict[str, Any]) -> bool:
    try:
        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        sys.stdout.flush()
        return True
    except (BrokenPipeError, OSError):
        return False


def _clamp(value: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, float(value)))


def _safe_float(value: Any, default: float = 0.0) -> float:
    if value is None or isinstance(value, bool):
        return default
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def _optional_float(value: Any) -> Optional[float]:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, str) and value.strip().lower() in ("", "no", "none", "auto"):
        return None
    try:
        return round(float(value), 3)
    except (TypeError, ValueError):
        return None


def _normalize_track_id(value: Any) -> Any:
    if value is None or value is False:
        return "no"
    if isinstance(value, str):
        cleaned = value.strip().lower()
        if cleaned in ("", "no", "none", "false"):
            return "no"
        if cleaned == "auto":
            return "auto"
        try:
            num = int(cleaned)
            return num if num > 0 else "no"
        except ValueError:
            return "no"
    if isinstance(value, int):
        return value if value > 0 else "no"
    return "no"


def _normalize_rotate(value: Any) -> int:
    try:
        deg = int(round(float(value))) % 360
    except (TypeError, ValueError):
        return 0
    # Snap to nearest 90-degree step
    snapped = (int(round(deg / 90.0)) * 90) % 360
    return snapped if snapped in (0, 90, 180, 270) else 0


def parse_track_list(track_list: Any) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    audio_tracks: List[Dict[str, Any]] = []
    sub_tracks: List[Dict[str, Any]] = []
    if not isinstance(track_list, list):
        return audio_tracks, sub_tracks

    for raw in track_list:
        if not isinstance(raw, dict):
            continue
        kind = str(raw.get("type") or "").lower()
        if kind not in ("audio", "sub"):
            continue
        tid = raw.get("id")
        if not isinstance(tid, int) or tid <= 0:
            continue
        lang = str(raw.get("lang") or "").strip()
        title = str(raw.get("title") or "").strip()
        codec = str(raw.get("codec") or "").strip()
        selected = bool(raw.get("selected", False))

        label_parts: List[str] = [f"#{tid}"]
        if lang:
            label_parts.append(lang.upper())
        if title:
            label_parts.append(title)
        elif codec:
            label_parts.append(codec)

        entry = {
            "id": tid,
            "lang": lang,
            "title": title,
            "codec": codec,
            "selected": selected,
            "label": " · ".join(label_parts),
        }
        if kind == "audio":
            audio_tracks.append(entry)
        else:
            sub_tracks.append(entry)

    return audio_tracks, sub_tracks


def _vf_has_hflip(vf_value: Any) -> bool:
    if not isinstance(vf_value, list):
        return False
    for item in vf_value:
        if not isinstance(item, dict):
            continue
        if item.get("enabled") is False:
            continue
        label = str(item.get("label") or "").lower()
        name = str(item.get("name") or "").lower()
        if label == "qscrow_hflip" or name == "hflip":
            return True
    return False


class MpvStateTracker:
    """Maintains normalized player state and translates high-level commands to mpv IPC."""

    def __init__(self, initial_hwdec: str = "auto-safe", initial_volume: float = 100.0) -> None:
        self.state: Dict[str, Any] = {
            "pause": False,
            "time_pos": 0.0,
            "duration": 0.0,
            "speed": 1.0,
            "volume": round(_clamp(initial_volume, 0.0, 150.0), 1),
            "mute": False,
            "loop_file": "no",
            "ab_loop_a": None,
            "ab_loop_b": None,
            "media_title": "",
            "path": "",
            "eof_reached": False,
            "video_width": 0,
            "video_height": 0,
            "aid": "auto",
            "sid": "auto",
            "sub_visibility": True,
            "sub_delay": 0.0,
            "audio_tracks": [],
            "sub_tracks": [],
            "hwdec": "no" if initial_hwdec == "no" else "auto-safe",
            "deinterlace": False,
            "video_rotate": 0,
            "hflip": False,
            "fit_mode": "fit",
            "video_zoom": 0.0,
            "video_scale_x": 1.0,
            "video_scale_y": 1.0,
            "contrast": 0,
            "brightness": 0,
            "gamma": 0,
            "saturation": 0,
            "video_pan_x": 0.0,
            "video_pan_y": 0.0,
        }

    def snapshot(self) -> Dict[str, Any]:
        payload = {"type": "state"}
        payload.update(self.state)
        return payload

    def apply_property_change(self, name: str, data: Any) -> Tuple[bool, bool]:
        """Apply an mpv property-change event.

        Returns (changed, immediate) where immediate=False for time-pos throttling.
        """
        st = self.state
        if name == "pause":
            val = bool(data)
            changed = st["pause"] != val
            st["pause"] = val
            return changed, True
        if name == "time-pos":
            val = round(max(0.0, _safe_float(data, 0.0)), 3)
            changed = abs(st["time_pos"] - val) >= 0.05
            st["time_pos"] = val
            return changed, False
        if name == "duration":
            val = round(max(0.0, _safe_float(data, 0.0)), 3)
            changed = abs(st["duration"] - val) >= 0.05
            st["duration"] = val
            return changed, True
        if name == "speed":
            val = round(_clamp(_safe_float(data, 1.0), 0.25, 4.0), 2)
            changed = st["speed"] != val
            st["speed"] = val
            return changed, True
        if name == "volume":
            val = round(_clamp(_safe_float(data, 100.0), 0.0, 150.0), 1)
            changed = st["volume"] != val
            st["volume"] = val
            return changed, True
        if name == "mute":
            val = bool(data)
            changed = st["mute"] != val
            st["mute"] = val
            return changed, True
        if name == "loop-file":
            if isinstance(data, str):
                cleaned = data.strip().lower()
                val = "inf" if cleaned in ("inf", "yes", "force") or (cleaned.isdigit() and int(cleaned) > 0) else "no"
            elif isinstance(data, bool):
                val = "inf" if data else "no"
            elif isinstance(data, (int, float)):
                val = "inf" if data > 0 else "no"
            else:
                val = "no"
            changed = st["loop_file"] != val
            st["loop_file"] = val
            return changed, True
        if name == "ab-loop-a":
            val = _optional_float(data)
            changed = st["ab_loop_a"] != val
            st["ab_loop_a"] = val
            return changed, True
        if name == "ab-loop-b":
            val = _optional_float(data)
            changed = st["ab_loop_b"] != val
            st["ab_loop_b"] = val
            return changed, True
        if name == "media-title":
            val = str(data or "").strip()
            changed = st["media_title"] != val
            st["media_title"] = val
            return changed, True
        if name == "path":
            val = str(data or "").strip()
            changed = st["path"] != val
            st["path"] = val
            return changed, True
        if name == "eof-reached":
            val = bool(data)
            changed = st["eof_reached"] != val
            st["eof_reached"] = val
            return changed, True
        if name == "video-params/w":
            val = max(0, int(_safe_float(data, 0)))
            changed = st["video_width"] != val
            st["video_width"] = val
            return changed, True
        if name == "video-params/h":
            val = max(0, int(_safe_float(data, 0)))
            changed = st["video_height"] != val
            st["video_height"] = val
            return changed, True
        if name == "aid":
            val = _normalize_track_id(data)
            changed = st["aid"] != val
            st["aid"] = val
            return changed, True
        if name == "sid":
            val = _normalize_track_id(data)
            changed = st["sid"] != val
            st["sid"] = val
            return changed, True
        if name == "sub-visibility":
            val = bool(data) if data is not None else True
            changed = st["sub_visibility"] != val
            st["sub_visibility"] = val
            return changed, True
        if name == "sub-delay":
            val = round(_clamp(_safe_float(data, 0.0), -30.0, 30.0), 3)
            changed = st["sub_delay"] != val
            st["sub_delay"] = val
            return changed, True
        if name == "track-list":
            audio_tracks, sub_tracks = parse_track_list(data)
            changed = (st["audio_tracks"] != audio_tracks) or (st["sub_tracks"] != sub_tracks)
            st["audio_tracks"] = audio_tracks
            st["sub_tracks"] = sub_tracks
            return changed, True
        if name == "hwdec":
            raw = str(data or "").strip().lower()
            val = "no" if raw in ("", "no", "false") else "auto-safe"
            changed = st["hwdec"] != val
            st["hwdec"] = val
            return changed, True
        if name == "deinterlace":
            val = bool(data)
            changed = st["deinterlace"] != val
            st["deinterlace"] = val
            return changed, True
        if name == "video-rotate":
            val = _normalize_rotate(data)
            changed = st["video_rotate"] != val
            st["video_rotate"] = val
            return changed, True
        if name == "video-zoom":
            val = round(_clamp(_safe_float(data, 0.0), -3.0, 4.0), 3)
            if val == 0.0:
                val = 0.0
            changed = st["video_zoom"] != val
            st["video_zoom"] = val
            return changed, True
        if name == "video-scale-x":
            val = round(_clamp(_safe_float(data, 1.0), 0.25, 4.0), 3)
            changed = st["video_scale_x"] != val
            st["video_scale_x"] = val
            return changed, True
        if name == "video-scale-y":
            val = round(_clamp(_safe_float(data, 1.0), 0.25, 4.0), 3)
            changed = st["video_scale_y"] != val
            st["video_scale_y"] = val
            return changed, True
        if name in ("contrast", "brightness", "gamma", "saturation"):
            val = int(round(_clamp(_safe_float(data, 0.0), -100.0, 100.0)))
            changed = st[name] != val
            st[name] = val
            return changed, True
        if name == "video-pan-x":
            val = round(_clamp(_safe_float(data, 0.0), -1.0, 1.0), 3)
            if val == 0.0:
                val = 0.0
            changed = st["video_pan_x"] != val
            st["video_pan_x"] = val
            return changed, True
        if name == "video-pan-y":
            val = round(_clamp(_safe_float(data, 0.0), -1.0, 1.0), 3)
            if val == 0.0:
                val = 0.0
            changed = st["video_pan_y"] != val
            st["video_pan_y"] = val
            return changed, True
        if name == "vf":
            val = _vf_has_hflip(data)
            changed = st["hflip"] != val
            st["hflip"] = val
            return changed, True
        return False, False

    def translate_command(self, msg: Dict[str, Any]) -> Tuple[List[List[Any]], bool, bool]:
        """Translate a JSON stdin command into mpv IPC command arrays.

        Returns (mpv_commands, should_quit, emit_state_immediately).
        """
        cmd = str(msg.get("cmd") or "").strip().lower()
        if not cmd:
            return [], False, False

        if cmd == "quit":
            return [["quit"]], True, False

        if cmd == "load":
            url = str(msg.get("url") or "").strip()
            if not url:
                return [], False, False
            want_pause = bool(msg.get("pause", False))
            self.state["path"] = url
            self.state["pause"] = want_pause
            self.state["eof_reached"] = False
            self.state["ab_loop_a"] = None
            self.state["ab_loop_b"] = None
            return [
                ["loadfile", url, "replace"],
                ["set_property", "pause", want_pause],
            ], False, True

        if cmd == "toggle_pause":
            if self.state.get("eof_reached") and self.state.get("pause"):
                self.state["eof_reached"] = False
                self.state["pause"] = False
                return [
                    ["seek", 0.0, "absolute"],
                    ["set_property", "pause", False],
                ], False, True
            return [["cycle", "pause"]], False, False

        if cmd == "set_pause":
            val = bool(msg.get("value", False))
            if not val and self.state.get("eof_reached"):
                self.state["eof_reached"] = False
                self.state["pause"] = False
                return [
                    ["seek", 0.0, "absolute"],
                    ["set_property", "pause", False],
                ], False, True
            return [["set_property", "pause", val]], False, False

        if cmd == "seek":
            val = _safe_float(msg.get("value"), 0.0)
            mode = str(msg.get("mode") or "relative").strip().lower()
            mpv_mode = "absolute" if mode == "absolute" else "relative"
            return [["seek", val, mpv_mode]], False, False

        if cmd == "frame_step":
            return [["frame-step"]], False, False

        if cmd == "frame_back_step":
            return [["frame-back-step"]], False, False

        if cmd == "set_speed":
            val = round(_clamp(_safe_float(msg.get("value"), 1.0), 0.25, 4.0), 2)
            return [["set_property", "speed", val]], False, False

        if cmd == "set_loop":
            raw = msg.get("value")
            val = "inf" if raw in ("inf", True, "yes") else "no"
            self.state["loop_file"] = val
            cmds: List[List[Any]] = [["set_property", "loop-file", val]]
            if val == "inf" and self.state.get("eof_reached"):
                self.state["eof_reached"] = False
                self.state["pause"] = False
                cmds.append(["seek", 0.0, "absolute"])
                cmds.append(["set_property", "pause", False])
            return cmds, False, True

        if cmd == "ab_loop":
            return [["ab-loop"]], False, False

        if cmd == "clear_ab_loop":
            return [
                ["set_property", "ab-loop-a", "no"],
                ["set_property", "ab-loop-b", "no"],
            ], False, False

        if cmd == "set_volume":
            val = round(_clamp(_safe_float(msg.get("value"), 100.0), 0.0, 150.0), 1)
            return [["set_property", "volume", val]], False, False

        if cmd == "toggle_mute":
            return [["cycle", "mute"]], False, False

        if cmd == "set_mute":
            val = bool(msg.get("value", False))
            return [["set_property", "mute", val]], False, False

        if cmd == "set_fit_mode":
            mode = str(msg.get("mode") or "fit").strip().lower()
            if mode == "fill":
                cmds = [
                    ["set_property", "keepaspect", True],
                    ["set_property", "panscan", 1.0],
                    ["set_property", "video-aspect-override", "-1"],
                ]
            elif mode == "stretch":
                cmds = [
                    ["set_property", "keepaspect", False],
                    ["set_property", "panscan", 0.0],
                    ["set_property", "video-aspect-override", "-1"],
                ]
            elif mode == "16:9":
                cmds = [
                    ["set_property", "keepaspect", True],
                    ["set_property", "panscan", 0.0],
                    ["set_property", "video-aspect-override", "16:9"],
                ]
            elif mode == "4:3":
                cmds = [
                    ["set_property", "keepaspect", True],
                    ["set_property", "panscan", 0.0],
                    ["set_property", "video-aspect-override", "4:3"],
                ]
            else:
                mode = "fit"
                cmds = [
                    ["set_property", "keepaspect", True],
                    ["set_property", "panscan", 0.0],
                    ["set_property", "video-aspect-override", "-1"],
                ]
            self.state["fit_mode"] = mode
            return cmds, False, True

        if cmd == "set_zoom":
            val = round(_clamp(_safe_float(msg.get("value"), 0.0), -3.0, 4.0), 3)
            if val == 0.0:
                val = 0.0
            return [["set_property", "video-zoom", val]], False, False

        if cmd == "reset_zoom":
            return [["set_property", "video-zoom", 0.0]], False, False

        if cmd == "set_scale_x":
            val = round(_clamp(_safe_float(msg.get("value"), 1.0), 0.25, 4.0), 3)
            return [["set_property", "video-scale-x", val]], False, False

        if cmd == "set_scale_y":
            val = round(_clamp(_safe_float(msg.get("value"), 1.0), 0.25, 4.0), 3)
            return [["set_property", "video-scale-y", val]], False, False

        if cmd == "reset_scale":
            return [
                ["set_property", "video-scale-x", 1.0],
                ["set_property", "video-scale-y", 1.0],
            ], False, False

        if cmd in ("set_contrast", "set_brightness", "set_gamma", "set_saturation"):
            prop = cmd[len("set_"):]
            val = int(round(_clamp(_safe_float(msg.get("value"), 0.0), -100.0, 100.0)))
            return [["set_property", prop, val]], False, False

        if cmd == "reset_eq":
            return [
                ["set_property", "contrast", 0],
                ["set_property", "brightness", 0],
                ["set_property", "gamma", 0],
                ["set_property", "saturation", 0],
            ], False, False

        if cmd == "set_pan_x":
            val = round(_clamp(_safe_float(msg.get("value"), 0.0), -1.0, 1.0), 3)
            if val == 0.0:
                val = 0.0
            return [["set_property", "video-pan-x", val]], False, False

        if cmd == "set_pan_y":
            val = round(_clamp(_safe_float(msg.get("value"), 0.0), -1.0, 1.0), 3)
            if val == 0.0:
                val = 0.0
            return [["set_property", "video-pan-y", val]], False, False

        if cmd == "reset_pan":
            return [
                ["set_property", "video-pan-x", 0.0],
                ["set_property", "video-pan-y", 0.0],
            ], False, False

        if cmd == "reset_view":
            return [
                ["set_property", "video-zoom", 0.0],
                ["set_property", "video-scale-x", 1.0],
                ["set_property", "video-scale-y", 1.0],
                ["set_property", "video-pan-x", 0.0],
                ["set_property", "video-pan-y", 0.0],
            ], False, False

        if cmd == "set_rotate":
            deg = _normalize_rotate(msg.get("value"))
            return [["set_property", "video-rotate", deg]], False, False

        if cmd == "set_hflip":
            enabled = bool(msg.get("value", False))
            self.state["hflip"] = enabled
            if enabled:
                return [["vf", "add", "@qscrow_hflip:hflip"]], False, True
            return [["vf", "remove", "@qscrow_hflip"]], False, True

        if cmd == "set_hwdec":
            raw = str(msg.get("value") or "auto-safe").strip().lower()
            val = "no" if raw in ("no", "false") else "auto-safe"
            return [["set_property", "hwdec", val]], False, False

        if cmd == "set_deinterlace":
            val = bool(msg.get("value", False))
            return [["set_property", "deinterlace", val]], False, False

        if cmd == "set_track":
            kind = str(msg.get("kind") or "").strip().lower()
            if kind not in ("audio", "sub"):
                return [], False, False
            prop = "aid" if kind == "audio" else "sid"
            tid = _normalize_track_id(msg.get("id"))
            return [["set_property", prop, tid]], False, False

        if cmd == "set_sub_visibility":
            val = bool(msg.get("value", True))
            return [["set_property", "sub-visibility", val]], False, False

        if cmd == "set_sub_delay":
            val = round(_clamp(_safe_float(msg.get("value"), 0.0), -30.0, 30.0), 3)
            return [["set_property", "sub-delay", val]], False, False

        if cmd == "sub_add":
            path = str(msg.get("path") or "").strip()
            if not path:
                return [], False, False
            return [["sub-add", path, "select"]], False, False

        return [], False, False


def build_mpv_argv(
    mpv_bin: str,
    socket_path: str,
    hwdec: str = "auto-safe",
    volume: float = 100.0,
    initial_url: str = "",
) -> List[str]:
    clean_hwdec = "no" if hwdec == "no" else "auto-safe"
    clean_vol = round(_clamp(volume, 0.0, 150.0), 1)
    argv = [
        mpv_bin,
        f"--wayland-app-id={APP_ID}",
        f"--title={APP_ID}",
        f"--input-ipc-server={socket_path}",
        "--no-border",
        "--osc=no",
        "--osd-level=0",
        "--no-input-default-bindings",
        "--input-vo-keyboard=no",
        "--input-cursor=no",
        "--cursor-autohide=always",
        "--idle=yes",
        "--force-window=yes",
        "--keep-open=yes",
        f"--hwdec={clean_hwdec}",
        "--volume-max=150",
        f"--volume={clean_vol}",
        "--vo=gpu-next,gpu",
        "--really-quiet",
    ]
    if initial_url.strip():
        argv.append("--")
        argv.append(initial_url.strip())
    return argv


def register_hyprland_window_rule() -> bool:
    """Register dynamic Hyprland 0.57.2 Lua window rule for qscrow-overlay-mpv (no-op off Hyprland)."""
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return False
    hyprctl = shutil.which("hyprctl")
    if not hyprctl:
        return False
    try:
        proc = subprocess.run(
            [hyprctl, "eval", HYPR_WINDOW_RULE_LUA],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        return proc.returncode == 0
    except (subprocess.TimeoutExpired, OSError):
        return False


def _send_mpv_commands(sock: socket.socket, commands: List[List[Any]]) -> bool:
    if not commands:
        return True
    payload = "".join(json.dumps({"command": cmd}) + "\n" for cmd in commands).encode("utf-8")
    try:
        sock.sendall(payload)
        return True
    except OSError:
        return False


def _connect_mpv_socket(socket_path: str, proc: subprocess.Popen, timeout: float = 5.0) -> Optional[socket.socket]:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            return None
        if os.path.exists(socket_path):
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                sock.settimeout(0.5)
                sock.connect(socket_path)
                sock.setblocking(False)
                return sock
            except OSError:
                try:
                    sock.close()
                except OSError:
                    pass
        time.sleep(0.04)
    return None


def _unlink_socket(socket_path: str) -> None:
    if not socket_path:
        return
    # Never touch mpvpaper sockets even if misconfigured.
    if "mpvpaper" in Path(socket_path).name.lower():
        return
    try:
        os.unlink(socket_path)
    except OSError:
        pass


def run_controller(args: argparse.Namespace) -> int:
    socket_path = (args.socket or "").strip() or default_socket_path()
    if "mpvpaper" in Path(socket_path).name.lower():
        _emit({"type": "error", "message": "Refusing to use an mpvpaper socket path"})
        return 1

    mpv_bin = find_mpv_binary()
    if not mpv_bin:
        _emit({"type": "error", "message": "mpv is not installed (install with: sudo pacman -S mpv)"})
        _emit({"type": "exited", "code": 2})
        return 2

    stop_requested = False
    wake_r, wake_w = os.pipe()
    os.set_blocking(wake_r, False)
    os.set_blocking(wake_w, False)

    def request_stop() -> None:
        nonlocal stop_requested
        if stop_requested:
            return
        stop_requested = True
        try:
            os.write(wake_w, b"\x01")
        except OSError:
            pass

    def handle_signal(_signum: int, _frame: object) -> None:
        request_stop()

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)
    _set_parent_death_signal(signal.SIGTERM)

    if not args.no_hypr_rule:
        register_hyprland_window_rule()

    _unlink_socket(socket_path)

    tracker = MpvStateTracker(initial_hwdec=args.hwdec, initial_volume=args.volume)
    mpv_argv = build_mpv_argv(
        mpv_bin=mpv_bin,
        socket_path=socket_path,
        hwdec=args.hwdec,
        volume=args.volume,
        initial_url=args.url,
    )

    mpv_proc: Optional[subprocess.Popen] = None
    mpv_sock: Optional[socket.socket] = None
    exit_code = 0

    try:
        mpv_proc = subprocess.Popen(
            mpv_argv,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        mpv_sock = _connect_mpv_socket(socket_path, mpv_proc, timeout=5.0)
        if mpv_sock is None:
            rc = mpv_proc.poll()
            _emit({"type": "error", "message": f"Failed to connect to mpv IPC socket (exit={rc})"})
            exit_code = 1
            return 1

        observe_cmds = [["observe_property", obs_id, prop] for obs_id, prop in OBSERVED_PROPERTIES]
        if not _send_mpv_commands(mpv_sock, observe_cmds):
            _emit({"type": "error", "message": "Failed to subscribe to mpv IPC properties"})
            exit_code = 1
            return 1

        if not _emit({"type": "ready", "socket": socket_path, "pid": mpv_proc.pid}):
            return 0
        if not _emit(tracker.snapshot()):
            return 0

        sock_fd = mpv_sock.fileno()
        watch_fds = [sock_fd, wake_r]
        stdin_fd: Optional[int] = None
        try:
            cand = sys.stdin.fileno()
            if _should_watch_stdin(cand):
                stdin_fd = cand
                os.set_blocking(stdin_fd, False)
                watch_fds.append(stdin_fd)
        except (OSError, ValueError, AttributeError):
            stdin_fd = None

        mpv_buf = b""
        stdin_buf = b""
        last_time_emit = 0.0
        dirty_time_pos = False

        while not stop_requested:
            timeout = 0.25 if dirty_time_pos else 1.0
            try:
                readable, _, _ = select.select(watch_fds, [], [], timeout)
            except InterruptedError:
                continue
            except (OSError, ValueError):
                break

            if stop_requested or wake_r in readable:
                break

            now = time.monotonic()

            # 1. Handle incoming JSON commands from QML on stdin
            if stdin_fd is not None and stdin_fd in readable:
                try:
                    chunk = os.read(stdin_fd, 4096)
                except BlockingIOError:
                    chunk = b""
                except OSError:
                    request_stop()
                    break

                if chunk == b"":
                    request_stop()
                    break

                stdin_buf += chunk
                while b"\n" in stdin_buf:
                    raw_line, stdin_buf = stdin_buf.split(b"\n", 1)
                    text = raw_line.decode("utf-8", errors="replace").strip()
                    if not text:
                        continue
                    try:
                        cmd_obj = json.loads(text)
                    except json.JSONDecodeError:
                        continue
                    if not isinstance(cmd_obj, dict):
                        continue
                    mpv_cmds, should_quit, emit_now = tracker.translate_command(cmd_obj)
                    if mpv_cmds and not _send_mpv_commands(mpv_sock, mpv_cmds):
                        request_stop()
                        break
                    if should_quit:
                        request_stop()
                        break
                    if emit_now:
                        dirty_time_pos = False
                        last_time_emit = now
                        if not _emit(tracker.snapshot()):
                            request_stop()
                            break

            if stop_requested:
                break

            # 2. Handle incoming property-change events from mpv IPC
            if sock_fd in readable:
                try:
                    chunk = mpv_sock.recv(8192)
                except BlockingIOError:
                    chunk = b""
                except OSError:
                    break

                if chunk == b"":
                    break

                mpv_buf += chunk
                immediate_needed = False
                while b"\n" in mpv_buf:
                    raw_line, mpv_buf = mpv_buf.split(b"\n", 1)
                    if not raw_line.strip():
                        continue
                    try:
                        ev = json.loads(raw_line.decode("utf-8", errors="replace"))
                    except json.JSONDecodeError:
                        continue
                    if not isinstance(ev, dict):
                        continue
                    if ev.get("event") == "property-change":
                        prop_name = str(ev.get("name") or "")
                        changed, immediate = tracker.apply_property_change(prop_name, ev.get("data"))
                        if changed:
                            if immediate:
                                immediate_needed = True
                            else:
                                dirty_time_pos = True
                    elif ev.get("event") == "shutdown":
                        request_stop()
                        break

                if immediate_needed and not stop_requested:
                    dirty_time_pos = False
                    last_time_emit = now
                    if not _emit(tracker.snapshot()):
                        request_stop()
                        break

            # 3. Flush throttled time-pos updates (~250ms)
            if dirty_time_pos and (now - last_time_emit) >= 0.25 and not stop_requested:
                dirty_time_pos = False
                last_time_emit = now
                if not _emit(tracker.snapshot()):
                    request_stop()
                    break

            if mpv_proc.poll() is not None:
                break

        return exit_code
    finally:
        if mpv_sock is not None:
            _send_mpv_commands(mpv_sock, [["quit"]])
            try:
                mpv_sock.close()
            except OSError:
                pass

        final_rc = exit_code
        if mpv_proc is not None:
            try:
                if mpv_proc.poll() is None:
                    try:
                        mpv_proc.wait(timeout=1.0)
                    except subprocess.TimeoutExpired:
                        mpv_proc.terminate()
                        try:
                            mpv_proc.wait(timeout=1.0)
                        except subprocess.TimeoutExpired:
                            mpv_proc.kill()
                            mpv_proc.wait(timeout=0.5)
                if mpv_proc.returncode is not None and exit_code == 0:
                    final_rc = int(mpv_proc.returncode)
            except OSError:
                pass

        _unlink_socket(socket_path)
        for fd in (wake_r, wake_w):
            try:
                os.close(fd)
            except OSError:
                pass
        _emit({"type": "exited", "code": 0 if stop_requested else final_rc})


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Overlay mpv IPC controller")
    parser.add_argument("--check", action="store_true", help="Check mpv availability and exit")
    parser.add_argument("--socket", default="", help="Dedicated mpv IPC socket path")
    parser.add_argument("--url", default="", help="Optional initial media path or URL")
    parser.add_argument("--hwdec", choices=("auto-safe", "no"), default="auto-safe", help="Initial hwdec mode")
    parser.add_argument("--volume", type=float, default=100.0, help="Initial volume (0..150)")
    parser.add_argument("--no-hypr-rule", action="store_true", help="Skip Hyprland Lua window rule registration")
    args = parser.parse_args(argv)

    if args.check:
        _emit(check_mpv_available(socket_path=args.socket or None))
        return 0

    return run_controller(args)


if __name__ == "__main__":
    sys.exit(main())
