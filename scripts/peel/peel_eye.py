#!/usr/bin/env python3
"""peel_eye.py — RMBG-1.4 + MobileSAM object detector & die-cut vinyl sticker cutter for qscrow Peel.

JSON-lines protocol over stdin/stdout:
  In:
    ["look", image_path, monitor_name]
    ["hover", logical_x, logical_y]
    ["wheel", logical_x, logical_y, delta, current_id]
    ["take", thing_id, out_png_path, force_live]
    ["take_multi", [include_id, ...], [exclude_id, ...], out_png_path, force_live]
    ["restore", thing_id | [thing_id, ...]]
    ["rest"]
  Out (one JSON object per line):
    {"ev": "up", "has_sam": bool, "has_rmbg": bool}
    {"ev": "thing", "id": int, "x": float, "y": float, "w": float, "h": float,
                    "outline": str, "kind": str, "addr": str, "cls": str, "title": str}
    {"ev": "ready", "has_sam": bool, "has_rmbg": bool}
    {"ev": "done", "count": int}
    {"ev": "hover", "id": int}
    {"ev": "cut", "id": int, "ids": [int, ...], "path": str, "x": float, "y": float, "w": float, "h": float,
                  "liveAddr": str, "liveClass": str, "liveCrop": [rx, ry, rw, rh] | null,
                  "liveKind": str, "liveAccent": str}
    {"ev": "error", "what": str}
"""

import json
import math
import os
import re
import socket
import subprocess
import sys
import threading
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageSequence

LW, LH = 256, 144
RUN = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "qscrow-peel"
MODELS = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share")) / "qscrow/peel/models"
OUT_LOCK = threading.Lock()
cv2.setNumThreads(2)

# Window classes that typically contain live animations / visualizers (Cava, video, terminals)
LIVE_CLASSES = {
    "kitty", "foot", "alacritty", "wezterm", "org.wezfurlong.wezterm", "com.mitchellh.ghostty",
    "ghostty", "cava", "mpv", "vlc", "celluloid", "scrcpy", "obs", "com.obsproject.studio",
}


def say(**kwargs):
    with OUT_LOCK:
        sys.stdout.write(json.dumps(kwargs) + "\n")
        sys.stdout.flush()


def ask_hyprland(what: str):
    try:
        sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
        rt = os.environ.get("XDG_RUNTIME_DIR", "")
        if sig and rt:
            with socket.socket(socket.AF_UNIX) as sock:
                sock.settimeout(1.0)
                sock.connect(f"{rt}/hypr/{sig}/.socket.sock")
                sock.sendall(b"j/" + what.encode())
                chunks = []
                while True:
                    d = sock.recv(1 << 16)
                    if not d:
                        break
                    chunks.append(d)
            return json.loads(b"".join(chunks).decode(errors="replace"))
    except (OSError, ValueError, KeyError):
        pass
    try:
        res = subprocess.run(["hyprctl", "-j"] + what.split(), capture_output=True, timeout=2)
        return json.loads(res.stdout.decode(errors="replace"))
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None


def rounded_rect_sdf(X, Y, W, H, r, gx, gy):
    dx = np.abs(gx - X - W / 2.0) - (W / 2.0 - r)
    dy = np.abs(gy - Y - H / 2.0) - (H / 2.0 - r)
    return r - np.hypot(np.maximum(dx, 0.0), np.maximum(dy, 0.0)) - np.minimum(np.maximum(dx, dy), 0.0)


def _walk_descendant_pids(root_pid: int, max_depth: int = 3) -> list:
    """Return [root_pid, child_pids...] by reading /proc/<pid>/task/*/children."""
    if not root_pid or root_pid <= 0:
        return []
    found = [root_pid]
    frontier = [root_pid]
    seen = {root_pid}
    for _ in range(max_depth):
        nxt = []
        for pid in frontier:
            task_dir = Path(f"/proc/{pid}/task")
            if not task_dir.is_dir():
                continue
            try:
                for t in task_dir.iterdir():
                    ch = t / "children"
                    try:
                        txt = ch.read_text()
                    except OSError:
                        continue
                    for tok in txt.split():
                        if tok.isdigit():
                            cpid = int(tok)
                            if cpid not in seen:
                                seen.add(cpid)
                                found.append(cpid)
                                nxt.append(cpid)
            except OSError:
                continue
        if not nxt:
            break
        frontier = nxt
    return found


def _window_runs_cava(pid: int, title: str, cls: str) -> bool:
    if "cava" in (title or "").lower() or "cava" in (cls or "").lower():
        return True
    for p in _walk_descendant_pids(pid, max_depth=3):
        try:
            comm = Path(f"/proc/{p}/comm").read_text().strip().lower()
            if comm == "cava":
                return True
            cmd = Path(f"/proc/{p}/cmdline").read_bytes().replace(b"\x00", b" ").decode(errors="ignore").lower()
            if re.search(r"(?:^|[\s/])cava(?:\s|$)", cmd):
                return True
        except OSError:
            continue
    return False


def _is_animated_file(path: Path) -> bool:
    if not path.is_file():
        return False
    ext = path.suffix.lower()
    if ext not in (".gif", ".webp", ".apng"):
        return False
    try:
        with Image.open(path) as im:
            return getattr(im, "n_frames", 1) > 1
    except Exception:
        return False


def _find_animated_source(pid: int, title: str, cls: str):
    """Locate an open animated GIF/WebP file associated with a window's process tree or title."""
    candidates = []
    for p in _walk_descendant_pids(pid, max_depth=3):
        # 1. Command-line arguments (image viewers, mpv, kitty icat, chafa, etc.)
        try:
            args = [a.decode(errors="ignore") for a in Path(f"/proc/{p}/cmdline").read_bytes().split(b"\x00") if a]
            cwd = ""
            try:
                cwd = os.readlink(f"/proc/{p}/cwd")
            except OSError:
                cwd = str(Path.home())
            for arg in args[1:]:
                if any(arg.lower().endswith(ext) for ext in (".gif", ".webp")):
                    fp = Path(arg) if os.path.isabs(arg) else Path(cwd) / arg
                    candidates.append(fp)
        except OSError:
            pass
        # 2. Open file descriptors pointing to a .gif or .webp
        fd_dir = Path(f"/proc/{p}/fd")
        if fd_dir.is_dir():
            try:
                for fd in fd_dir.iterdir():
                    try:
                        target = os.readlink(str(fd))
                    except OSError:
                        continue
                    low = target.lower()
                    if low.endswith(".gif") or low.endswith(".webp"):
                        candidates.append(Path(target))
            except OSError:
                pass

    # 3. Filename mentioned in window title (e.g. "dance.gif — Loupe")
    m = re.search(r"([^\s/\\:*?\"<>|]+\.(?:gif|webp))", title or "", re.IGNORECASE)
    if m:
        fname = m.group(1)
        home = Path.home()
        for folder in (home / "Pictures", home / "Downloads", home / "Desktop", home / ".cache", home):
            if folder.is_dir():
                direct = folder / fname
                if direct.is_file():
                    candidates.append(direct)
                else:
                    try:
                        for hit in folder.glob(f"*/{fname}"):
                            candidates.append(hit)
                            break
                    except OSError:
                        pass

    seen = set()
    for c in candidates:
        try:
            rp = c.resolve()
        except OSError:
            continue
        if rp in seen:
            continue
        seen.add(rp)
        if _is_animated_file(rp):
            return rp
    return None


def _bake_animated_vinyl(src_path: Path, out_webp: Path):
    """Turn an animated GIF/WebP into a die-cut transparent animated WebP vinyl sticker."""
    with Image.open(src_path) as im:
        raw_frames = []
        durations = []
        max_frames = 84
        total = getattr(im, "n_frames", 1)
        step = max(1, int(math.ceil(total / float(max_frames))))
        for idx, frame in enumerate(ImageSequence.Iterator(im)):
            if idx % step != 0:
                continue
            dur = int(frame.info.get("duration", im.info.get("duration", 70)) or 70)
            durations.append(max(25, dur * step))
            rgba = frame.convert("RGBA")
            raw_frames.append(rgba)
            if len(raw_frames) >= max_frames:
                break

    if len(raw_frames) < 2:
        return None

    # Cap resolution to 420px max side so animated WebP stays crisp, light, and smooth
    w0, h0 = raw_frames[0].size
    scale = min(1.0, 420.0 / float(max(w0, h0)))
    tw, th = max(32, int(round(w0 * scale))), max(32, int(round(h0 * scale)))

    # Check whether the source already has transparency; if fully opaque, key out uniform border color
    first_np = np.asarray(raw_frames[0].resize((tw, th), Image.Resampling.LANCZOS))
    has_alpha = float((first_np[..., 3] < 245).mean()) > 0.03
    bg_color = None
    if not has_alpha:
        rgb0 = first_np[..., :3].astype(np.float32)
        border = np.concatenate([
            rgb0[:3, :, :].reshape(-1, 3),
            rgb0[-3:, :, :].reshape(-1, 3),
            rgb0[:, :3, :].reshape(-1, 3),
            rgb0[:, -3:, :].reshape(-1, 3),
        ], axis=0)
        med = np.median(border, axis=0)
        spread = float(np.percentile(np.linalg.norm(border - med, axis=1), 75))
        if spread < 24.0:
            bg_color = (med, max(20.0, spread * 1.8))

    out_frames = []
    for f in raw_frames:
        fr = f.resize((tw, th), Image.Resampling.LANCZOS)
        arr = np.asarray(fr)
        bgr = cv2.cvtColor(arr[..., :3], cv2.COLOR_RGB2BGR)
        if has_alpha:
            alpha = arr[..., 3].astype(np.float32) / 255.0
        elif bg_color is not None:
            med, thresh = bg_color
            dist = np.linalg.norm(arr[..., :3].astype(np.float32) - med.reshape(1, 1, 3), axis=2)
            bg_cand = (dist <= thresh).astype(np.uint8)
            _, lab = cv2.connectedComponents(bg_cand, connectivity=4)
            edge_ids = set(np.unique(lab[0, :]).tolist()) | set(np.unique(lab[-1, :]).tolist()) | set(np.unique(lab[:, 0]).tolist()) | set(np.unique(lab[:, -1]).tolist())
            edge_ids.discard(0)
            fg = (~np.isin(lab, list(edge_ids))).astype(np.float32)
            alpha = cv2.GaussianBlur(fg, (3, 3), 0.7)
            alpha = np.clip((alpha - 0.35) / 0.35, 0.0, 1.0)
        else:
            # Fully opaque animated GIF with busy background -> rounded vinyl sticker card!
            gy, gx = np.mgrid[0:th, 0:tw].astype(np.float32)
            sdf = rounded_rect_sdf(0, 0, tw, th, min(14.0, tw * 0.08, th * 0.08), gx, gy)
            alpha = np.clip(sdf + 0.5, 0.0, 1.0).astype(np.float32)

        bgra, _ = render_vinyl_sticker(bgr, alpha)
        rgba_out = cv2.cvtColor(bgra, cv2.COLOR_BGRA2RGBA)
        out_frames.append(Image.fromarray(rgba_out, mode="RGBA"))

    out_webp.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_webp.with_suffix(".tmp.webp")
    out_frames[0].save(
        str(tmp),
        format="WEBP",
        save_all=True,
        append_images=out_frames[1:],
        duration=durations,
        loop=0,
        quality=88,
        method=4,
        background=(0, 0, 0, 0),
    )
    os.replace(tmp, out_webp)
    return out_frames[0].size


def _sample_cava_accent(bgr_crop: np.ndarray) -> str:
    """Extract the brightest vivid bar color from a Cava terminal screenshot, or empty string for theme."""
    if bgr_crop is None or bgr_crop.size == 0:
        return ""
    hsv = cv2.cvtColor(bgr_crop, cv2.COLOR_BGR2HSV)
    mask = (hsv[..., 1] >= 70) & (hsv[..., 2] >= 90)
    if int(mask.sum()) < 25:
        return ""
    pts = bgr_crop[mask]
    med = np.median(pts, axis=0).astype(int)
    return f"#{med[2]:02x}{med[1]:02x}{med[0]:02x}"


def render_outline_png(mask_u8: np.ndarray, out_path: Path, thickness: int = 2) -> bool:
    """Render a sleek white vinyl contour preview PNG for Peel overlay."""
    h, w = mask_u8.shape
    if h < 4 or w < 4:
        return False
    din = cv2.distanceTransform(mask_u8, cv2.DIST_L2, 5)
    dout = cv2.distanceTransform(1 - mask_u8, cv2.DIST_L2, 5)
    rim = np.clip((thickness + 1.0 - dout) / 1.35, 0.0, 1.0) * np.clip(1.0 - np.clip((din - 1.2) / 1.2, 0.0, 1.0), 0.0, 1.0)
    fill = np.clip(din / 2.0, 0.0, 1.0) * 0.08
    alpha = np.clip(np.maximum(rim, fill), 0.0, 1.0)
    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[..., 0] = 255
    rgba[..., 1] = 255
    rgba[..., 2] = 255
    rgba[..., 3] = np.clip(np.round(alpha * 255.0), 0, 255).astype(np.uint8)
    return bool(cv2.imwrite(str(out_path), rgba, [cv2.IMWRITE_PNG_COMPRESSION, 1]))


def render_vinyl_sticker(bgr_crop: np.ndarray, alpha: np.ndarray, outline_px: int = 0):
    """Render a crisp transparent BGRA vinyl die-cut sticker with sleek white outline & soft shadow."""
    ch, cw = alpha.shape
    if outline_px <= 0:
        outline_px = max(3, min(7, int(round(math.sqrt(cw * ch) * 0.016))))

    shadow_pad = 4
    pad = outline_px + shadow_pad + 3
    out_h, out_w = ch + 2 * pad, cw + 2 * pad

    padded_bgr = np.zeros((out_h, out_w, 3), dtype=np.float32)
    padded_a = np.zeros((out_h, out_w), dtype=np.float32)
    padded_bgr[pad:pad + ch, pad:pad + cw] = bgr_crop.astype(np.float32)
    padded_a[pad:pad + ch, pad:pad + cw] = alpha

    inv_bin = (padded_a <= 0.42).astype(np.uint8)
    dist = cv2.distanceTransform(inv_bin, cv2.DIST_L2, 5)
    border_a = np.clip((outline_px + 0.7 - dist) / 1.4, 0.0, 1.0)
    k_smooth = max(3, (outline_px // 2) * 2 + 1)
    border_a = cv2.GaussianBlur(border_a, (k_smooth, k_smooth), max(0.8, outline_px * 0.25))
    border_a = np.clip((border_a - 0.38) / 0.24, 0.0, 1.0)

    # Soft drop shadow under the die-cut vinyl border
    shadow_src = np.roll(border_a, shift=3, axis=0)
    shadow_src[:3, :] = 0.0
    shadow_a = cv2.GaussianBlur(shadow_src, (9, 9), 2.6) * 0.28

    # Composite: shadow -> pure white die-cut border -> subject
    comp_bgr = np.zeros((out_h, out_w, 3), dtype=np.float32)
    comp_a = shadow_a

    white = np.full((out_h, out_w, 3), 255.0, dtype=np.float32)
    ba = border_a[..., None]
    out_a = border_a + comp_a * (1.0 - border_a)
    safe_a = np.where(out_a > 1e-6, out_a, 1.0)[..., None]
    comp_bgr = (white * ba + comp_bgr * comp_a[..., None] * (1.0 - ba)) / safe_a
    comp_a = out_a

    fa = padded_a[..., None]
    final_a = padded_a + comp_a * (1.0 - padded_a)
    safe_fa = np.where(final_a > 1e-6, final_a, 1.0)[..., None]
    final_bgr = (padded_bgr * fa + comp_bgr * comp_a[..., None] * (1.0 - fa)) / safe_fa

    bgra = np.zeros((out_h, out_w, 4), dtype=np.uint8)
    bgra[..., :3] = np.clip(np.round(final_bgr), 0, 255).astype(np.uint8)
    bgra[..., 3] = np.clip(np.round(final_a * 255.0), 0, 255).astype(np.uint8)
    return bgra, pad


class PeelEye:
    def __init__(self):
        self.lock = threading.Lock()
        self.sam_lock = threading.Lock()
        self.rmbg_lock = threading.Lock()
        self.gen = 0
        self.im = None
        self.H = 0
        self.W = 0
        self.scale = 1.0
        self.kx = 1.0
        self.ky = 1.0
        self.emb = None
        self.things = []
        self.wins = []
        self.blank = np.zeros((1, 1, LH, LW), np.float32)

        self.enc = None
        self.dec = None
        self.rmbg = None
        self.rmbg_input = "input"
        self.has_sam = False
        self.has_rmbg = False
        self._load_models()
        say(ev="up", has_sam=self.has_sam, has_rmbg=self.has_rmbg)

    def _load_models(self):
        try:
            import onnxruntime as ort
        except Exception as e:
            say(ev="error", what=f"onnxruntime unavailable: {e}")
            return

        enc_path = MODELS / "encoder.onnx"
        dec_path = MODELS / "decoder.onnx"
        if enc_path.is_file() and dec_path.is_file():
            try:
                opts_enc = ort.SessionOptions()
                opts_enc.intra_op_num_threads = max(2, min(4, (os.cpu_count() or 4) // 2))
                opts_enc.log_severity_level = 3
                opts_dec = ort.SessionOptions()
                opts_dec.intra_op_num_threads = 2
                opts_dec.log_severity_level = 3
                self.enc = ort.InferenceSession(str(enc_path), opts_enc, providers=["CPUExecutionProvider"])
                self.dec = ort.InferenceSession(str(dec_path), opts_dec, providers=["CPUExecutionProvider"])
                self.has_sam = True
            except Exception as e:
                say(ev="error", what=f"MobileSAM load skipped: {type(e).__name__}: {e}")

        rmbg_path = MODELS / "rmbg14.onnx"
        if rmbg_path.is_file():
            try:
                opts_r = ort.SessionOptions()
                opts_r.intra_op_num_threads = max(2, min(4, (os.cpu_count() or 4) // 2))
                opts_r.log_severity_level = 3
                self.rmbg = ort.InferenceSession(str(rmbg_path), opts_r, providers=["CPUExecutionProvider"])
                self.rmbg_input = self.rmbg.get_inputs()[0].name
                self.has_rmbg = True
            except Exception as e:
                say(ev="error", what=f"RMBG-1.4 load skipped: {type(e).__name__}: {e}")

    def _encode_rgb(self, rgb_1024x576: np.ndarray) -> np.ndarray:
        inp = rgb_1024x576.astype(np.float32)
        with self.sam_lock:
            out = self.enc.run(None, {"input_image": inp})[0]
        return out[:, :, :36]

    def _decode_point(self, emb: np.ndarray, px: float, py: float, kx: float, ky: float):
        coords = np.array([[[px * 4.0 / kx, py * 4.0 / ky], [0.0, 0.0]]], np.float32)
        labels = np.array([[1.0, -1.0]], np.float32)
        with self.sam_lock:
            iou, low = self.dec.run(None, {
                "image_embeddings": emb,
                "point_coords": coords,
                "point_labels": labels,
                "mask_input": self.blank,
                "has_mask_input": np.zeros(1, np.float32),
            })
        return [(float(iou[0, i]), low[0, i]) for i in (1, 2, 3)]

    def _run_rmbg(self, bgr: np.ndarray) -> np.ndarray:
        """Run RMBG-1.4 on full screen or crop -> float32 alpha [0, 1] matching bgr.shape[:2]."""
        h, w = bgr.shape[:2]
        rgb = cv2.cvtColor(cv2.resize(bgr, (1024, 1024), interpolation=cv2.INTER_LINEAR), cv2.COLOR_BGR2RGB)
        x = (rgb.astype(np.float32) / 255.0 - 0.5)
        x = np.transpose(x, (2, 0, 1))[None, ...]
        with self.rmbg_lock:
            out = self.rmbg.run(None, {self.rmbg_input: x})[0][0, 0]
        lo, hi = float(out.min()), float(out.max())
        norm = (out - lo) / max(1e-6, hi - lo)
        return cv2.resize(norm.astype(np.float32), (w, h), interpolation=cv2.INTER_LINEAR)

    def _query_hyprland_windows(self, output: str):
        monitors = ask_hyprland("monitors") or []
        mon = next((m for m in monitors if m.get("name") == output), None)
        if not mon:
            return 1.0, []

        scale = float(mon.get("scale") or 1.0)
        if scale <= 0:
            scale = 1.0
        mx, my = float(mon.get("x", 0)), float(mon.get("y", 0))

        rounding_opt = ask_hyprland("getoption decoration:rounding") or {}
        radius_px = float(rounding_opt.get("int", 12)) * scale
        special = (mon.get("specialWorkspace") or {}).get("name")
        active_ws = (mon.get("activeWorkspace") or {}).get("name")
        shown_ws = {active_ws, special} - {"", None}

        clients = ask_hyprland("clients") or []
        there = [
            c for c in clients
            if c.get("mapped") and not c.get("hidden")
            and c.get("monitor") == mon.get("id")
            and (c.get("workspace") or {}).get("name") in shown_ws
        ]
        full_ws = {(c.get("workspace") or {}).get("name") for c in there if c.get("fullscreen")}
        wins = []
        for c in sorted(there, key=lambda c: ((c.get("workspace") or {}).get("name") == special, bool(c.get("floating")))):
            ws_name = (c.get("workspace") or {}).get("name")
            if ws_name in full_ws and not (c.get("fullscreen") or c.get("pinned")):
                continue
            wx = int(round((c["at"][0] - mx) * scale))
            wy = int(round((c["at"][1] - my) * scale))
            ww = int(round(c["size"][0] * scale))
            wh = int(round(c["size"][1] * scale))
            if ww < 32 or wh < 32:
                continue
            cls = str(c.get("class") or "")
            title = str(c.get("title") or cls)
            pid = int(c.get("pid") or 0)
            is_cava = _window_runs_cava(pid, title, cls)
            is_live = is_cava or cls.lower() in LIVE_CLASSES
            wins.append({
                "x": wx, "y": wy, "w": ww, "h": wh,
                "r": 0.0 if c.get("fullscreen") else radius_px,
                "addr": str(c.get("address") or ""),
                "pid": pid,
                "cls": cls,
                "title": title,
                "live": is_live,
                "is_cava": is_cava,
            })
        return scale, wins

    def _publish_thing(self, t: dict, tid: int, gen: int):
        if t.get("rect"):
            x0, y0, w, h, r = t["rect"]
            X0, Y0 = max(0, x0), max(0, y0)
            X1, Y1 = min(self.W, x0 + w), min(self.H, y0 + h)
            pw, ph = X1 - X0, Y1 - Y0
            if pw < 12 or ph < 12:
                return
            pad = 5
            ow, oh = pw + 2 * pad, ph + 2 * pad
            gy, gx = np.mgrid[0:oh, 0:ow].astype(np.float32)
            sdf = rounded_rect_sdf(pad, pad, pw, ph, min(r, pw / 2, ph / 2), gx, gy)
            mask_u8 = (sdf > 0).astype(np.uint8)
            bx, by = X0 - pad, Y0 - pad
        elif t.get("rmbg_crop") is not None:
            rx0, ry0, r_alpha = t["rmbg_crop"]
            rh, rw = r_alpha.shape
            pad = 5
            mask_u8 = np.zeros((rh + 2 * pad, rw + 2 * pad), dtype=np.uint8)
            mask_u8[pad:pad + rh, pad:pad + rw] = (r_alpha > 0.45).astype(np.uint8)
            bx, by, ow, oh = rx0 - pad, ry0 - pad, rw + 2 * pad, rh + 2 * pad
        elif t.get("fine"):
            fx, fy, fm = t["fine"]
            fh, fw = fm.shape
            pad = 5
            mask_u8 = np.zeros((fh + 2 * pad, fw + 2 * pad), dtype=np.uint8)
            mask_u8[pad:pad + fh, pad:pad + fw] = fm
            bx, by, ow, oh = fx - pad, fy - pad, fw + 2 * pad, fh + 2 * pad
        else:
            ys, xs = np.nonzero(t["b"])
            if len(xs) < 4:
                return
            X0 = max(0, int(xs.min() * self.kx))
            Y0 = max(0, int(ys.min() * self.ky))
            X1 = min(self.W, int((xs.max() + 1) * self.kx))
            Y1 = min(self.H, int((ys.max() + 1) * self.ky))
            pw, ph = X1 - X0, Y1 - Y0
            if pw < 16 or ph < 16:
                return
            pad = 5
            ow, oh = pw + 2 * pad, ph + 2 * pad
            bx, by = X0 - pad, Y0 - pad
            M = np.float32([
                [1.0 / self.kx, 0, (bx + 0.5) / self.kx - 0.5],
                [0, 1.0 / self.ky, (by + 0.5) / self.ky - 0.5],
            ])
            up = cv2.warpAffine(t["m"], M, (ow, oh), flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
            mask_u8 = (up > 0).astype(np.uint8)

        out_path = RUN / f"outline_{gen}_{tid}.png"
        if not render_outline_png(mask_u8, out_path, thickness=max(2, int(round(2 * self.scale)))):
            return

        with self.lock:
            if gen != self.gen:
                return
        say(
            ev="thing",
            id=tid,
            x=bx / self.scale,
            y=by / self.scale,
            w=ow / self.scale,
            h=oh / self.scale,
            outline=str(out_path),
            kind=t.get("kind", "object"),
            addr=t.get("addr", ""),
            cls=t.get("cls", ""),
            title=t.get("title", ""),
        )

    def _detect_rmbg_characters(self, gen: int):
        """Use RMBG-1.4 to cleanly extract full studio-grade characters/subjects on wallpaper or desktop."""
        if not self.has_rmbg or self.rmbg is None:
            return
        try:
            alpha = self._run_rmbg(self.im)
        except Exception as e:
            say(ev="error", what=f"RMBG-1.4: {type(e).__name__}: {e}")
            return
        if gen != self.gen:
            return

        # Mask out pixels covered by open windows so RMBG focuses on uncovered wallpaper characters
        free_mask = np.ones((self.H, self.W), dtype=bool)
        for w in self.wins:
            X0, Y0 = max(0, w["x"]), max(0, w["y"])
            X1, Y1 = min(self.W, w["x"] + w["w"]), min(self.H, w["y"] + w["h"])
            free_mask[Y0:Y1, X0:X1] = False

        fg_bin = ((alpha > 0.45) & free_mask).astype(np.uint8)
        fg_ratio = float(fg_bin.mean())
        if fg_ratio < 0.005 or fg_ratio > 0.88:
            return

        # Group nearby hair strands/limbs belonging to the same character, separate distinct characters
        d = max(5, int(round(self.W * 0.010)) | 1)
        dil = cv2.dilate(fg_bin, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (d, d)))
        n_cc, lab, st, _ = cv2.connectedComponentsWithStats(dil, connectivity=8)
        min_area = max(900, int(0.006 * self.W * self.H))

        comps = []
        for cid in range(1, n_cc):
            real_mask = (lab == cid) & (fg_bin > 0)
            area = int(real_mask.sum())
            if area >= min_area:
                comps.append((area, real_mask))

        for _, cmask in sorted(comps, key=lambda v: -v[0])[:6]:
            if gen != self.gen:
                return
            ys, xs = np.nonzero(cmask)
            X0, X1 = max(0, int(xs.min()) - 4), min(self.W, int(xs.max()) + 5)
            Y0, Y1 = max(0, int(ys.min()) - 4), min(self.H, int(ys.max()) + 5)
            crop_alpha = np.where(cmask[Y0:Y1, X0:X1], alpha[Y0:Y1, X0:X1], 0.0).astype(np.float32)

            # Softly dilate inclusion mask by 2px so semi-transparent hair strands stay smooth
            c_dil = cv2.dilate(cmask[Y0:Y1, X0:X1].astype(np.uint8), np.ones((5, 5), np.uint8)) > 0
            crop_alpha = np.where(c_dil, alpha[Y0:Y1, X0:X1], 0.0).astype(np.float32)

            full_bin = cmask.astype(np.float32)
            low_f = cv2.resize(full_bin, (LW, LH), interpolation=cv2.INTER_AREA)
            b_low = low_f > 0.35
            n_px = int(b_low.sum())
            if n_px < 12:
                continue

            with self.lock:
                if gen != self.gen:
                    return
                tid = len(self.things)
                entry = {
                    "b": b_low,
                    "m": ((low_f - 0.35) * 14.0).astype(np.float32),
                    "n": n_px,
                    "q": 0.99,
                    "rect": None,
                    "rmbg_crop": (X0, Y0, crop_alpha),
                    "kind": "character",
                    "addr": "",
                    "cls": "",
                    "title": "Subject",
                    "parent_win": None,
                    "gone": False,
                }
                self.things.append(entry)
            self._publish_thing(entry, tid, gen)

    def _good_sam_mask(self, q: float, m: np.ndarray, loose: bool = False):
        b = m > 0
        area = float(b.mean())
        if area <= 0.0005 or area >= 0.72:
            return None
        # Allow touching bottom/one side (portraits!), reject masks spanning 3+ screen edges (full background)
        sides = int(b[0].mean() > 0.45) + int(b[-1].mean() > 0.45) + int(b[:, 0].mean() > 0.45) + int(b[:, -1].mean() > 0.45)
        if sides >= 3:
            return None
        if loose:
            return b if q > 0.42 else None
        if q < 0.76 or area > 0.55:
            return None
        if (m > 1.0).sum() / max(1, (m > -1.0).sum()) < 0.78:
            return None
        return b

    def _add_sam_thing(self, q: float, m: np.ndarray, gen: int, loose: bool = False):
        b = self._good_sam_mask(q, m, loose=loose)
        if b is None:
            return None
        n_cc, lab, st, _ = cv2.connectedComponentsWithStats(b.astype(np.uint8), connectivity=8)
        if n_cc > 2:
            big = st[1:, 4].max()
            b = np.isin(lab, [i for i in range(1, n_cc) if st[i, 4] > 0.12 * big])
            m = np.where(b, m, np.minimum(m, -1.0))

        n_px = int(b.sum())
        if n_px < 10:
            return None

        ys, xs = np.nonzero(b)
        cx = float(xs.mean() + 0.5) * self.kx
        cy = float(ys.mean() + 0.5) * self.ky
        parent_win = None
        for w in reversed(self.wins):
            if w["x"] <= cx < w["x"] + w["w"] and w["y"] <= cy < w["y"] + w["h"]:
                parent_win = w
                break
        parent_live = parent_win if (parent_win and parent_win["live"]) else None

        with self.lock:
            if gen != self.gen:
                return None
            for idx, t in enumerate(self.things):
                if t.get("rect"):
                    continue
                inter = int((b & t["b"]).sum())
                if inter / max(1, n_px + t["n"] - inter) > 0.72:
                    return idx
            tid = len(self.things)
            entry = {
                "b": b,
                "m": m.astype(np.float32),
                "n": n_px,
                "q": q,
                "rect": None,
                "kind": "live_region" if parent_live else "object",
                "addr": parent_live["addr"] if parent_live else "",
                "cls": parent_live["cls"] if parent_live else "",
                "title": parent_live["title"] if parent_live else "",
                "parent_win": parent_win,
                "gone": False,
            }
            self.things.append(entry)
        self._publish_thing(entry, tid, gen)
        return tid

    def _detect_inside_windows(self, gen: int):
        """Instant detection of graphics/characters standing on flat window backgrounds."""
        for k, w in enumerate(self.wins):
            if gen != self.gen:
                return
            X, Y = max(0, w["x"]), max(0, w["y"])
            X1, Y1 = min(self.W, w["x"] + w["w"]), min(self.H, w["y"] + w["h"])
            if min(X1 - X, Y1 - Y) < 80:
                continue
            im = self.im[Y:Y1, X:X1]
            small = cv2.resize(im, None, fx=0.25, fy=0.25, interpolation=cv2.INTER_AREA)
            ksize = min(min(small.shape[:2]) // 2 * 2 - 1, 91) | 1
            if ksize < 3:
                continue
            bg = cv2.medianBlur(small, ksize)
            far = cv2.absdiff(im, cv2.resize(bg, (X1 - X, Y1 - Y), interpolation=cv2.INTER_LINEAR)).max(axis=-1)
            fg = (far > 22).astype(np.uint8)
            for w2 in self.wins[k + 1:]:
                fg[max(0, w2["y"] - Y):max(0, w2["y"] + w2["h"] - Y),
                   max(0, w2["x"] - X):max(0, w2["x"] + w2["w"] - X)] = 0
            fg = cv2.morphologyEx(fg, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))

            n_cc, lab, st, _ = cv2.connectedComponentsWithStats(fg, connectivity=8)
            candidates = []
            for j in range(1, n_cc):
                a, b, c, d, area = [int(v) for v in st[j]]
                if min(c, d) < 34 or area < 0.25 * c * d or c * d > 0.28 * self.W * self.H:
                    continue
                if a < 4 or b < 4 or a + c > (X1 - X - 4) or b + d > (Y1 - Y - 4):
                    continue
                m = np.zeros((d + 2, c + 2), np.uint8)
                m[1:-1, 1:-1] = (lab[b:b + d, a:a + c] == j).astype(np.uint8)
                cnts = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)[0]
                if cnts:
                    cv2.drawContours(m, cnts, -1, 1, -1)
                candidates.append((c * d, X + a - 1, Y + b - 1, m))

            for _, x2, y2, m in sorted(candidates, key=lambda v: -v[0])[:10]:
                full = np.zeros((self.H, self.W), np.float32)
                a0, b0 = max(0, x2), max(0, y2)
                q_patch = m[b0 - y2:, a0 - x2:][:self.H - b0, :self.W - a0]
                full[b0:b0 + q_patch.shape[0], a0:a0 + q_patch.shape[1]] = q_patch
                low_f = cv2.resize(full, (LW, LH), interpolation=cv2.INTER_AREA)
                b_low = low_f > 0.4
                n_px = int(b_low.sum())
                if n_px < 6:
                    continue
                with self.lock:
                    if gen != self.gen:
                        return
                    tid = len(self.things)
                    entry = {
                        "b": b_low,
                        "m": ((low_f - 0.4) * 14.0).astype(np.float32),
                        "n": n_px,
                        "q": 0.94,
                        "rect": None,
                        "fine": (x2, y2, m),
                        "kind": "live_region" if w["live"] else "object",
                        "addr": w["addr"] if w["live"] else "",
                        "cls": w["cls"] if w["live"] else "",
                        "title": w["title"] if w["live"] else "",
                        "parent_win": w,
                        "gone": False,
                    }
                    self.things.append(entry)
                self._publish_thing(entry, tid, gen)

    def _salient_spots(self, small_rgb: np.ndarray):
        lab = cv2.resize(cv2.cvtColor(small_rgb, cv2.COLOR_RGB2LAB), (LW, LH), interpolation=cv2.INTER_AREA).astype(np.float32)
        out = []
        for r in (3.0, 6.0, 12.0, 20.0):
            diff = np.abs(cv2.GaussianBlur(lab, (0, 0), r * 0.55) - cv2.GaussianBlur(lab, (0, 0), r * 1.3)) @ np.float32([1.0, 1.4, 1.4])
            k = int(r * 1.5) | 1
            peaks = (diff == cv2.dilate(diff, np.ones((k, k), np.uint8))) & (diff > max(6.0, float(np.percentile(diff, 64))))
            for cy, cx in zip(*np.nonzero(peaks)):
                out.append((float(diff[cy, cx]), (cx + 0.5) * self.kx, (cy + 0.5) * self.ky))
        out.sort(key=lambda p: -p[0])
        chosen, seen = [], np.zeros((LH, LW), np.uint8)
        for _, px, py in out:
            c, r = int(px / self.kx), int(py / self.ky)
            if 0 <= r < LH and 0 <= c < LW and not seen[r, c]:
                cv2.circle(seen, (c, r), 6, 1, -1)
                chosen.append((px, py))
                if len(chosen) >= 34:
                    break
        return chosen

    def look(self, image_path: str, output: str):
        with self.lock:
            self.gen += 1
            gen = self.gen
            self.things = []
            self.emb = None
            self.wins = []

        RUN.mkdir(parents=True, exist_ok=True)
        # Clean only stale outlines from older generations
        for old in RUN.glob("outline_*.png"):
            parts = old.stem.split("_")
            if len(parts) >= 2 and parts[1].isdigit() and int(parts[1]) < gen:
                old.unlink(missing_ok=True)

        im = cv2.imread(image_path)
        if im is None:
            say(ev="error", what=f"Cannot read {image_path}")
            say(ev="done", count=0)
            return

        self.im = im
        self.H, self.W = im.shape[:2]
        self.kx, self.ky = self.W / float(LW), self.H / float(LH)

        scale, wins = self._query_hyprland_windows(output)
        self.scale = scale
        self.wins = wins

        # Stage 1 (Instant): Register open windows + inner flat-background graphics
        gy, gx = np.mgrid[0:LH, 0:LW].astype(np.float32)
        gx = (gx + 0.5) * self.kx
        gy = (gy + 0.5) * self.ky
        for w in wins:
            if gen != self.gen:
                return
            sdf = rounded_rect_sdf(w["x"], w["y"], w["w"], w["h"], w["r"], gx, gy)
            m = np.clip(sdf / min(self.kx, self.ky) * 3.0, -12.0, 12.0).astype(np.float32)
            b = m > 0
            n_px = int(b.sum())
            if n_px < 12:
                continue
            with self.lock:
                tid = len(self.things)
                entry = {
                    "b": b, "m": m, "n": n_px, "q": 0.97,
                    "rect": (w["x"], w["y"], w["w"], w["h"], w["r"]),
                    "kind": "live_window" if w["live"] else "window",
                    "addr": w["addr"], "cls": w["cls"], "title": w["title"],
                    "parent_win": w, "gone": False,
                }
                self.things.append(entry)
            self._publish_thing(entry, tid, gen)

        self._detect_inside_windows(gen)

        # Stage 2: Launch RMBG-1.4 full-character segmentation in parallel with MobileSAM!
        rmbg_thread = None
        if self.has_rmbg and gen == self.gen:
            rmbg_thread = threading.Thread(target=self._detect_rmbg_characters, args=(gen,), daemon=True)
            rmbg_thread.start()

        # Stage 3: MobileSAM screen embedding + salient spot discovery
        if self.has_sam and gen == self.gen:
            try:
                small_rgb = cv2.cvtColor(cv2.resize(self.im, (1024, 576), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2RGB)
                emb = self._encode_rgb(small_rgb)
                with self.lock:
                    if gen != self.gen:
                        return
                    self.emb = emb
                say(ev="ready", has_sam=True, has_rmbg=self.has_rmbg)

                spots = self._salient_spots(small_rgb)
                for px, py in spots:
                    if gen != self.gen:
                        return
                    c, r = int(px / self.kx), int(py / self.ky)
                    with self.lock:
                        already = any(
                            not t.get("rect") and t["b"][r, c] and t["n"] < 0.04 * LW * LH
                            for t in self.things
                        )
                    if already:
                        continue
                    # Pick the highest-quality mask per spot rather than adding noisy fragments
                    cands = self._decode_point(emb, px, py, self.kx, self.ky)
                    cands.sort(key=lambda pair: -pair[0])
                    for q, m in cands[:2]:
                        self._add_sam_thing(q, m, gen, loose=False)
            except Exception as e:
                say(ev="error", what=f"MobileSAM scan: {type(e).__name__}: {e}")
        else:
            say(ev="ready", has_sam=False, has_rmbg=self.has_rmbg)

        if rmbg_thread is not None:
            rmbg_thread.join(timeout=8.0)

        if gen == self.gen:
            say(ev="done", count=len(self.things))

    def _hit_priority(self, t: dict) -> tuple:
        """Prefer full studio RMBG characters & clean inner graphics over small SAM fragments and enclosing windows."""
        kind = t.get("kind", "object")
        if kind == "character":
            return (0, -t["q"], t["n"])
        if t.get("fine"):
            return (1, t["n"], -t["q"])
        if not t.get("rect"):
            # Among MobileSAM masks at this point, prefer higher quality coherent objects (~2%-20% of screen)
            ideal = abs(math.log10(max(1, t["n"]) / float(LW * LH) / 0.04))
            score = t["q"] - 0.14 * ideal
            return (2, -score, t["n"])
        return (3, t["n"], 0)

    def _pick_at(self, lx: float, ly: float, allow_sam: bool = True, wheel_delta: int = 0):
        if self.im is None:
            return -1
        px, py = lx * self.scale, ly * self.scale
        c = int(np.clip(px / self.kx, 0, LW - 1))
        r = int(np.clip(py / self.ky, 0, LH - 1))

        with self.lock:
            gen = self.gen
            emb = self.emb
            hits = [
                (self._hit_priority(t), t["n"], idx)
                for idx, t in enumerate(self.things)
                if not t.get("gone") and t["b"][r, c]
            ]

        if (not hits or wheel_delta != 0) and allow_sam and self.has_sam and emb is not None:
            try:
                for q, m in self._decode_point(emb, px, py, self.kx, self.ky):
                    self._add_sam_thing(q, m, gen, loose=True)
                with self.lock:
                    if gen == self.gen:
                        hits = [
                            (self._hit_priority(t), t["n"], idx)
                            for idx, t in enumerate(self.things)
                            if not t.get("gone") and t["b"][r, c]
                        ]
            except Exception:
                pass

        if not hits:
            return -1
        if wheel_delta == 0:
            hits.sort(key=lambda item: item[0])
            return hits[0][2]
        # Scroll wheel cycles smoothly by area (smallest detail -> character -> whole window)
        hits.sort(key=lambda item: item[1])
        return [item[2] for item in hits]

    def hover(self, lx: float, ly: float):
        tid = self._pick_at(lx, ly, allow_sam=True, wheel_delta=0)
        say(ev="hover", id=tid if isinstance(tid, int) else -1)

    def wheel(self, lx: float, ly: float, delta: int, current_id: int = -1):
        ids = self._pick_at(lx, ly, allow_sam=True, wheel_delta=delta)
        if not isinstance(ids, list) or not ids:
            say(ev="hover", id=-1)
            return
        if current_id in ids:
            pos = ids.index(current_id)
            next_pos = max(0, min(len(ids) - 1, pos + (1 if delta > 0 else -1)))
            say(ev="hover", id=ids[next_pos])
        else:
            say(ev="hover", id=ids[0])

    def restore(self, tid_or_list):
        ids = tid_or_list if isinstance(tid_or_list, list) else [tid_or_list]
        with self.lock:
            for raw in ids:
                tid = int(raw)
                if 0 <= tid < len(self.things):
                    self.things[tid]["gone"] = False

    def _closer_sam(self, t: dict):
        if not self.has_sam or self.enc is None or self.dec is None:
            return None
        ys, xs = np.nonzero(t["b"])
        w = (int(xs.max() - xs.min()) + 1) * self.kx
        h = (int(ys.max() - ys.min()) + 1) * self.ky
        cw = max(w * 1.28, h * 1.28 * 16.0 / 9.0, 128.0)
        if cw > self.W * 0.85:
            return None
        ch = cw * 9.0 / 16.0
        x0 = min(max(0.0, (xs.min() * self.kx + w / 2.0) - cw / 2.0), max(0.0, self.W - cw))
        y0 = min(max(0.0, (ys.min() * self.ky + h / 2.0) - ch / 2.0), max(0.0, self.H - ch))
        z = 1024.0 / cw
        M = np.float32([[1.0 / z, 0, x0 + 0.5 / z - 0.5], [0, 1.0 / z, y0 + 0.5 / z - 0.5]])
        crop = cv2.warpAffine(self.im, M, (1024, 576), flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
        emb = self._encode_rgb(cv2.cvtColor(crop, cv2.COLOR_BGR2RGB))

        M_old = np.float32([
            [cw / LW / self.kx, 0, x0 / self.kx + cw / LW / self.kx / 2.0 - 0.5],
            [0, ch / LH / self.ky, y0 / self.ky + ch / LH / self.ky / 2.0 - 0.5],
        ])
        old = cv2.warpAffine(t["m"], M_old, (LW, LH), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
        dist = cv2.distanceTransform((old > 0).astype(np.uint8), cv2.DIST_L2, 5)
        py, px = np.unravel_index(dist.argmax(), dist.shape)
        oy, ox = np.nonzero(old > 0)
        if len(ox) < 4:
            return None
        pts = np.array([[[px * 4 + 2, py * 4 + 2], [ox.min() * 4, oy.min() * 4], [ox.max() * 4 + 4, oy.max() * 4 + 4]]], np.float32)
        with self.sam_lock:
            _, low = self.dec.run(None, {
                "image_embeddings": emb,
                "point_coords": pts,
                "point_labels": np.array([[1.0, 2.0, 3.0]], np.float32),
                "mask_input": np.clip(old, -12.0, 12.0)[None, None].astype(np.float32),
                "has_mask_input": np.ones(1, np.float32),
            })
        o_bool = old > 0
        best_iou, best_m = 0.0, None
        for j in range(4):
            cand = low[0, j] > 0
            inter = float((cand & o_bool).sum())
            union = float((cand | o_bool).sum())
            iou = inter / max(1.0, union)
            if iou > best_iou:
                best_iou, best_m = iou, low[0, j]
        return (best_m, x0, y0, cw / float(LW)) if best_iou > 0.68 else None

    def _extract_thing_alpha(self, t: dict):
        """Extract (X0, Y0, alpha_f32) in full screen pixel coordinates for a single thing."""
        if t.get("rect"):
            x0, y0, w, h, r = t["rect"]
            X0, Y0 = max(0, x0), max(0, y0)
            X1, Y1 = min(self.W, x0 + w), min(self.H, y0 + h)
            ch, cw = max(1, Y1 - Y0), max(1, X1 - X0)
            gy, gx = np.mgrid[0:ch, 0:cw].astype(np.float32)
            sdf = rounded_rect_sdf(0, 0, cw, ch, min(r, cw / 2.0, ch / 2.0), gx, gy)
            alpha = np.clip(sdf + 0.5, 0.0, 1.0).astype(np.float32)
            return X0, Y0, alpha

        if t.get("rmbg_crop") is not None:
            X0, Y0, alpha = t["rmbg_crop"]
            hard = (alpha > 0.45).astype(np.uint8)
            h_cc, h_lab, h_st, _ = cv2.connectedComponentsWithStats(1 - hard, connectivity=4)
            fg_sum = max(1, int(hard.sum()))
            out_a = alpha.copy()
            for j in range(1, h_cc):
                if h_st[j, 4] < 0.0025 * fg_sum:
                    out_a = np.where(h_lab == j, 1.0, out_a)
            out_a = np.clip((out_a - 0.18) / 0.68, 0.0, 1.0).astype(np.float32)
            return X0, Y0, out_a

        if t.get("fine"):
            fx, fy, fm = t["fine"]
            ys, xs = np.nonzero(fm)
            X0 = max(0, fx + int(xs.min()) - 4)
            Y0 = max(0, fy + int(ys.min()) - 4)
            X1 = min(self.W, fx + int(xs.max()) + 5)
            Y1 = min(self.H, fy + int(ys.max()) + 5)
            cw, ch = max(4, X1 - X0), max(4, Y1 - Y0)
            M = np.float32([[1, 0, X0 - fx], [0, 1, Y0 - fy]])
            hard = cv2.warpAffine(fm, M, (cw, ch), flags=cv2.INTER_NEAREST | cv2.WARP_INVERSE_MAP)
            din = cv2.distanceTransform(hard, cv2.DIST_L2, 5)
            dout = cv2.distanceTransform(1 - hard, cv2.DIST_L2, 5)
            sd = cv2.GaussianBlur(np.where(hard > 0, din - 0.5, 0.5 - dout).astype(np.float32), (0, 0), 0.9)
            return X0, Y0, np.clip(sd + 0.85, 0.0, 1.0).astype(np.float32)

        closer = self._closer_sam(t)
        if closer is not None:
            m, ox, oy, kx = closer
            ky = kx
            ys, xs = np.nonzero(m > 0)
        else:
            m, ox, oy, kx, ky = t["m"], 0.0, 0.0, self.kx, self.ky
            ys, xs = np.nonzero(t["b"])

        X0 = max(0, int(math.floor(ox + xs.min() * kx)) - 8)
        Y0 = max(0, int(math.floor(oy + ys.min() * ky)) - 8)
        X1 = min(self.W, int(math.ceil(ox + (xs.max() + 1) * kx)) + 8)
        Y1 = min(self.H, int(math.ceil(oy + (ys.max() + 1) * ky)) + 8)
        cw, ch = max(4, X1 - X0), max(4, Y1 - Y0)
        M = np.float32([
            [1.0 / kx, 0, (X0 - ox + 0.5) / kx - 0.5],
            [0, 1.0 / ky, (Y0 - oy + 0.5) / ky - 0.5],
        ])
        up = cv2.warpAffine(m, M, (cw, ch), flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP, borderMode=cv2.BORDER_REPLICATE)
        hard = (cv2.GaussianBlur(up, (0, 0), max(0.6, kx * 0.4), sigmaY=max(0.6, ky * 0.4)) > 0).astype(np.uint8)
        n_cc, lab, st, _ = cv2.connectedComponentsWithStats(hard, connectivity=8)
        if n_cc > 2:
            big = st[1:, 4].max()
            hard = np.isin(lab, [j for j in range(1, n_cc) if st[j, 4] > 0.12 * big]).astype(np.uint8)
        h_cc, h_lab, h_st, _ = cv2.connectedComponentsWithStats(1 - hard, connectivity=4)
        fg_sum = max(1, int(hard.sum()))
        for j in range(1, h_cc):
            if h_st[j, 4] < 0.008 * fg_sum:
                hard[h_lab == j] = 1
        din = cv2.distanceTransform(hard, cv2.DIST_L2, 5)
        dout = cv2.distanceTransform(1 - hard, cv2.DIST_L2, 5)
        sd = cv2.GaussianBlur(np.where(hard > 0, din - 0.5, 0.5 - dout).astype(np.float32), (0, 0), 1.0)
        return X0, Y0, np.clip(sd + 0.9, 0.0, 1.0).astype(np.float32)

    def _finish_cut(self, tids: list, X0: int, Y0: int, alpha: np.ndarray, out_path: str,
                    live_addr: str, live_cls: str, live_crop, live_kind: str = "", live_accent: str = ""):
        ch, cw = alpha.shape
        crop_bgr = self.im[Y0:Y0 + ch, X0:X0 + cw]
        ys2, xs2 = np.nonzero(alpha > 0.45)
        if len(xs2) >= 16:
            ry0, ry1 = int(ys2.min()), int(ys2.max()) + 1
            rx0, rx1 = int(xs2.min()), int(xs2.max()) + 1
            crop_bgr = crop_bgr[ry0:ry1, rx0:rx1]
            alpha = alpha[ry0:ry1, rx0:rx1]
            X0 += rx0
            Y0 += ry0
        if live_kind == "cava" and not live_accent:
            live_accent = _sample_cava_accent(crop_bgr)
        bgra, pad = render_vinyl_sticker(crop_bgr, alpha)
        bx, by = X0 - pad, Y0 - pad

        out_p = Path(out_path)
        out_p.parent.mkdir(parents=True, exist_ok=True)
        tmp_p = out_p.with_suffix(".tmp.png")
        cv2.imwrite(str(tmp_p), bgra, [cv2.IMWRITE_PNG_COMPRESSION, 3])
        os.replace(tmp_p, out_p)

        try:
            subprocess.Popen(
                ["bash", "-c", 'command -v wl-copy >/dev/null 2>&1 && wl-copy --type image/png < "$1"', "--", str(out_p)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
        except OSError:
            pass

        out_h, out_w = bgra.shape[:2]
        say(
            ev="cut",
            id=int(tids[0]),
            ids=[int(i) for i in tids],
            path=str(out_p),
            x=bx / self.scale,
            y=by / self.scale,
            w=out_w / self.scale,
            h=out_h / self.scale,
            liveAddr=live_addr,
            liveClass=live_cls,
            liveCrop=live_crop,
            liveKind=live_kind,
            liveAccent=live_accent,
        )

    def take(self, tid: int, out_path: str, force_live: bool = False):
        self.take_multi([tid], [], out_path, force_live)

    def take_multi(self, raw_tids: list, raw_exclude_tids: list, out_path: str, force_live: bool = False):
        unique_tids = []
        seen = set()
        exclude_selected = []
        with self.lock:
            if self.im is None:
                say(ev="error", what="No screen image loaded")
                return
            selected = []
            for r in raw_tids:
                tid = int(r)
                if tid in seen or tid < 0 or tid >= len(self.things):
                    continue
                seen.add(tid)
                unique_tids.append(tid)
                self.things[tid]["gone"] = True
                selected.append(self.things[tid])
            ex_seen = set()
            for r in (raw_exclude_tids or []):
                eid = int(r)
                if eid in ex_seen or eid in seen or eid < 0 or eid >= len(self.things):
                    continue
                ex_seen.add(eid)
                exclude_selected.append(self.things[eid])

        if not selected:
            say(ev="error", what="No valid objects selected")
            return

        # Extract each included part and union into a single combined bounding box
        parts = [self._extract_thing_alpha(t) for t in selected]
        min_x = min(x0 for x0, _, _ in parts)
        min_y = min(y0 for _, y0, _ in parts)
        max_x = max(x0 + a.shape[1] for x0, _, a in parts)
        max_y = max(y0 + a.shape[0] for _, y0, a in parts)

        comb_w, comb_h = max(4, max_x - min_x), max(4, max_y - min_y)
        comb_alpha = np.zeros((comb_h, comb_w), dtype=np.float32)
        for x0, y0, a in parts:
            ph, pw = a.shape
            dx, dy = x0 - min_x, y0 - min_y
            comb_alpha[dy:dy + ph, dx:dx + pw] = np.maximum(comb_alpha[dy:dy + ph, dx:dx + pw], a)

        # If combining multiple parts, close tiny 1-3px seams between touching parts cleanly
        if len(parts) > 1:
            hard = (comb_alpha > 0.45).astype(np.uint8)
            k3 = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
            closed = cv2.morphologyEx(hard, cv2.MORPH_CLOSE, k3, iterations=1)
            seam = (closed > 0) & (hard == 0)
            if np.any(seam):
                comb_alpha = np.where(seam, 1.0, comb_alpha)

        # Subtract any Ctrl+Alt excluded parts cleanly!
        if exclude_selected:
            for ex_t in exclude_selected:
                ex_x0, ex_y0, ex_a = self._extract_thing_alpha(ex_t)
                eh, ew = ex_a.shape
                ix0 = max(min_x, ex_x0)
                iy0 = max(min_y, ex_y0)
                ix1 = min(min_x + comb_w, ex_x0 + ew)
                iy1 = min(min_y + comb_h, ex_y0 + eh)
                if ix1 > ix0 and iy1 > iy0:
                    comb_alpha[iy0 - min_y:iy1 - min_y, ix0 - min_x:ix1 - min_x] *= (
                        1.0 - ex_a[iy0 - ex_y0:iy1 - ex_y0, ix0 - ex_x0:ix1 - ex_x0]
                    )
            # Strip tiny isolated dust specks left after subtraction
            rem_hard = (comb_alpha > 0.45).astype(np.uint8)
            n_cc, lab, st, _ = cv2.connectedComponentsWithStats(rem_hard, connectivity=8)
            if n_cc > 2:
                big = st[1:, 4].max()
                keep = np.isin(lab, [j for j in range(1, n_cc) if st[j, 4] >= max(36, int(0.02 * big))])
                comb_alpha = np.where(keep, comb_alpha, 0.0).astype(np.float32)

        # Detect persistent native Cava OR live animated GIF source OR live window mirror!
        live_addr, live_cls, live_crop, live_kind, live_accent = "", "", None, "", ""
        first = selected[0]
        pw = first.get("parent_win")

        # 1. Persistent native Cava equalizer sticker (survives closing terminal AND reboot!)
        if pw and pw.get("is_cava"):
            live_kind = "cava"
            live_cls = pw.get("cls", "cava")
            self._finish_cut(unique_tids, min_x, min_y, comb_alpha, out_path, "", live_cls, None, live_kind, "")
            return

        # 2. Animated GIF / WebP source extraction (survives closing viewer AND reboot!)
        if len(selected) == 1 and not exclude_selected and pw and pw.get("pid"):
            anim_src = _find_animated_source(pw["pid"], pw.get("title", ""), pw.get("cls", ""))
            if anim_src is not None:
                webp_out = Path(out_path).with_suffix(".webp")
                try:
                    baked_size = _bake_animated_vinyl(anim_src, webp_out)
                except Exception as e:
                    baked_size = None
                    say(ev="error", what=f"GIF bake fallback: {e}")
                if baked_size is not None:
                    bw_px, bh_px = baked_size
                    # Scale to match on-screen object bounding box while preserving exact animated aspect ratio
                    target_max = max(comb_w, comb_h) / self.scale
                    anim_aspect = bw_px / max(1.0, float(bh_px))
                    out_w_l = target_max if anim_aspect >= 1.0 else target_max * anim_aspect
                    out_h_l = target_max / anim_aspect if anim_aspect >= 1.0 else target_max
                    say(
                        ev="cut",
                        id=int(unique_tids[0]),
                        ids=[int(i) for i in unique_tids],
                        path=str(webp_out),
                        x=min_x / self.scale,
                        y=min_y / self.scale,
                        w=out_w_l,
                        h=out_h_l,
                        liveAddr="",
                        liveClass="",
                        liveCrop=None,
                        liveKind="animated",
                        liveAccent="",
                    )
                    return

        # 3. Live window mirror (terminals, video players, or Right-click / Live toggle)
        if len(selected) == 1 and first.get("rect"):
            live_addr = first.get("addr", "")
            live_cls = first.get("cls", "")
            live_crop = [0.0, 0.0, 1.0, 1.0]
        elif pw and pw.get("addr") and all(t.get("parent_win") is pw for t in selected):
            if force_live or any(t.get("kind") == "live_region" for t in selected):
                live_addr = pw["addr"]
                live_cls = pw.get("cls", "")
                rx = max(0.0, min(1.0, (min_x - pw["x"]) / max(1.0, float(pw["w"]))))
                ry = max(0.0, min(1.0, (min_y - pw["y"]) / max(1.0, float(pw["h"]))))
                rw = max(0.05, min(1.0 - rx, comb_w / max(1.0, float(pw["w"]))))
                rh = max(0.05, min(1.0 - ry, comb_h / max(1.0, float(pw["h"]))))
                live_crop = [rx, ry, rw, rh]

        self._finish_cut(unique_tids, min_x, min_y, comb_alpha, out_path, live_addr, live_cls, live_crop, live_kind, live_accent)

    def rest(self):
        with self.lock:
            self.gen += 1


def main():
    eye = PeelEye()

    def run_bg(fn, *args):
        def _target():
            try:
                fn(*args)
            except Exception as e:
                say(ev="error", what=f"{fn.__name__}: {type(e).__name__}: {e}")
        threading.Thread(target=_target, daemon=True).start()

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
            cmd = msg[0]
            if cmd == "look":
                run_bg(eye.look, msg[1], msg[2])
            elif cmd == "hover":
                run_bg(eye.hover, float(msg[1]), float(msg[2]))
            elif cmd == "wheel":
                run_bg(eye.wheel, float(msg[1]), float(msg[2]), int(msg[3]), int(msg[4]) if len(msg) > 4 else -1)
            elif cmd == "take":
                run_bg(eye.take, int(msg[1]), str(msg[2]), bool(msg[3]) if len(msg) > 3 else False)
            elif cmd == "take_multi":
                # Support both [inc, out, live] and [inc, exc, out, live]
                if len(msg) >= 4 and isinstance(msg[2], list):
                    run_bg(eye.take_multi, list(msg[1]), list(msg[2]), str(msg[3]), bool(msg[4]) if len(msg) > 4 else False)
                else:
                    run_bg(eye.take_multi, list(msg[1]), [], str(msg[2]), bool(msg[3]) if len(msg) > 3 else False)
            elif cmd == "restore":
                eye.restore(msg[1])
            elif cmd == "rest":
                eye.rest()
        except Exception as e:
            say(ev="error", what=f"cmd: {type(e).__name__}: {e}")


if __name__ == "__main__":
    main()
