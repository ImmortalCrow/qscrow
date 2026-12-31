#!/usr/bin/env python3
"""Generate crisp, borderless HD (960px) JPEG thumbnails for video wallpapers.
Avoids ffmpegthumbnailer's low-res 256px output and ugly cinema film-sprocket borders.
Cache path: ~/.cache/quickshell/video_thumbs/<md5(file://encoded_path)>.jpg
"""

import concurrent.futures
import hashlib
import os
import subprocess
import sys
import urllib.parse

VIDEO_EXTS = {".mp4", ".webm", ".mkv", ".avi", ".mov", ".m4v", ".wmv", ".flv", ".ogv", ".3gp", ".qt"}


def cache_dir() -> str:
    base = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    d = os.path.join(base, "quickshell", "video_thumbs")
    os.makedirs(d, exist_ok=True)
    return d


def thumb_hash(abs_path: str) -> str:
    encoded = "/".join(urllib.parse.quote(part, safe="") for part in abs_path.split("/"))
    uri = f"file://{encoded}"
    return hashlib.md5(uri.encode("utf-8")).hexdigest()


def render_one(video_path: str, out_dir: str) -> bool:
    h = thumb_hash(video_path)
    out_path = os.path.join(out_dir, f"{h}.jpg")
    try:
        src_mtime = os.path.getmtime(video_path)
        if os.path.isfile(out_path) and os.path.getmtime(out_path) >= src_mtime and os.path.getsize(out_path) > 1024:
            return False
    except OSError:
        return False

    tmp_path = f"{out_path}.{os.getpid()}.tmp.jpg"
    # Try seeking to 1.0s first (avoids black intro frames); fall back to 0s for very short clips
    for seek in ("00:00:01", "00:00:00"):
        cmd = [
            "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
            "-ss", seek, "-i", video_path,
            "-frames:v", "1",
            "-vf", "scale='min(960,iw)':-2:flags=lanczos",
            "-q:v", "3",
            tmp_path,
        ]
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if res.returncode == 0 and os.path.isfile(tmp_path) and os.path.getsize(tmp_path) > 512:
            os.replace(tmp_path, out_path)
            return True
    try:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)
    except OSError:
        pass
    return False


def main():
    if len(sys.argv) < 2:
        sys.exit(0)
    target = os.path.abspath(os.path.expanduser(sys.argv[1]))
    out_dir = cache_dir()

    videos = []
    if os.path.isfile(target):
        if os.path.splitext(target)[1].lower() in VIDEO_EXTS:
            videos.append(target)
    elif os.path.isdir(target):
        try:
            for name in os.listdir(target):
                p = os.path.join(target, name)
                if os.path.isfile(p) and os.path.splitext(name)[1].lower() in VIDEO_EXTS:
                    videos.append(p)
        except OSError:
            pass

    if not videos:
        print("0")
        return

    generated = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        for changed in pool.map(lambda v: render_one(v, out_dir), videos):
            if changed:
                generated += 1
    print(str(generated))


if __name__ == "__main__":
    main()
