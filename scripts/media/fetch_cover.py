#!/usr/bin/env python3
"""Fetch and cache album cover art for Quickshell media players.

Supports two modes:
  url  <dest_path> <art_url>
  meta <dest_path> <title> <artist> [album]

Prints the cached local file path on stdout (exit 0) when cover art is ready,
or exits non-zero when no cover art could be resolved.
"""

from __future__ import annotations

import json
import os
import re
import sys
import urllib.parse
import urllib.request

UA = "Mozilla/5.0 (X11; Linux x86_64) qscrow/1.0"
TIMEOUT = 10


def _clean_text(text: str) -> str:
    s = (text or "").strip()
    # Strip common audio file extensions
    s = re.sub(r"\.(opus|mp3|flac|m4a|ogg|wav|aac|webm|mkv|mp4)$", "", s, flags=re.I)
    # Strip bracketed release/video noise: [NCS Release], (Official Video), (Lyric Video), etc.
    s = re.sub(
        r"[\(\[]\s*(official|lyric|lyrics|audio|video|hd|4k|hq|visualizer|deleted|ncs|remaster|cover by)[^\)\]]*[\)\]]",
        " ",
        s,
        flags=re.I,
    )
    # Keep artist name inside "Cover by X" removed above, collapse whitespace
    s = re.sub(r"\s+", " ", s).strip(" -–—|")
    return s


def _download_atomic(url: str, dest: str) -> bool:
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    tmp = f"{dest}.tmp.{os.getpid()}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
            data = resp.read(10 * 1024 * 1024)
        if not data or len(data) < 256:
            return False
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, dest)
        return True
    except Exception:
        try:
            if os.path.exists(tmp):
                os.unlink(tmp)
        except OSError:
            pass
        return False


def _fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as resp:
        return json.loads(resp.read().decode("utf-8", "ignore"))


def _lookup_deezer(query: str) -> str:
    if not query:
        return ""
    try:
        q = urllib.parse.quote(query)
        data = _fetch_json(f"https://api.deezer.com/search?q={q}&limit=3")
        for item in data.get("data") or []:
            album = item.get("album") or {}
            cover = album.get("cover_big") or album.get("cover_xl") or album.get("cover_medium") or ""
            if cover:
                return cover
    except Exception:
        pass
    return ""


def _lookup_itunes(query: str) -> str:
    if not query:
        return ""
    try:
        q = urllib.parse.quote(query)
        data = _fetch_json(f"https://itunes.apple.com/search?term={q}&entity=song&limit=3")
        for item in data.get("results") or []:
            art = item.get("artworkUrl100") or item.get("artworkUrl60") or ""
            if art:
                return re.sub(r"/\d+x\d+bb\.", "/600x600bb.", art)
    except Exception:
        pass
    return ""


def _resolve_meta_url(title: str, artist: str, album: str) -> str:
    clean_title = _clean_text(title)
    clean_artist = _clean_text(artist)
    if clean_artist.lower() in ("unknown", "unknown artist", "various artists", ""):
        clean_artist = ""

    queries = []
    if clean_artist and clean_title:
        queries.append(f"{clean_artist} {clean_title}")
    if clean_title:
        queries.append(clean_title)
        # If filename had "Artist - Title", try without secondary dashes
        if " - " in clean_title:
            parts = [p.strip() for p in clean_title.split(" - ") if p.strip()]
            if len(parts) >= 2:
                queries.append(f"{parts[0]} {parts[1]}")
    clean_album = _clean_text(album)
    if clean_artist and clean_album:
        queries.append(f"{clean_artist} {clean_album}")

    seen = set()
    for q in queries:
        ql = q.lower()
        if not ql or ql in seen:
            continue
        seen.add(ql)
        url = _lookup_deezer(q)
        if url:
            return url
        url = _lookup_itunes(q)
        if url:
            return url
    return ""


def main() -> int:
    if len(sys.argv) < 4:
        return 2
    mode = sys.argv[1]
    dest = sys.argv[2]

    if os.path.isfile(dest) and os.path.getsize(dest) >= 256:
        print(dest)
        return 0

    if mode == "url":
        url = sys.argv[3].strip()
        if url and _download_atomic(url, dest):
            print(dest)
            return 0
        return 1

    if mode == "meta":
        title = sys.argv[3] if len(sys.argv) > 3 else ""
        artist = sys.argv[4] if len(sys.argv) > 4 else ""
        album = sys.argv[5] if len(sys.argv) > 5 else ""
        url = _resolve_meta_url(title, artist, album)
        if url and _download_atomic(url, dest):
            print(dest)
            return 0
        return 1

    return 2


if __name__ == "__main__":
    sys.exit(main())
