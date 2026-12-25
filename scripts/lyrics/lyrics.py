#!/usr/bin/env python3
"""Unified non-ASR lyrics & captions resolver for qscrow media widgets & LyricsService.

Usage:
  # Unified JSON mode (used by LyricsService.qml for all cards, desktop widgets, sidebar):
  lyrics.py --json [--title TITLE] [--artist ARTIST] [--duration SEC] \\
      [--url URL] [--art-url URL] [--track-id ID] [--dbus-name BUS] \\
      [--embedded-lyrics TEXT] [--timeout SEC]

  # Legacy positional mode (backwards-compatible):
  lyrics.py <title> <artist> <duration>

Never invokes livecaptions, libaprilasr, parec, songrec, or mpv IPC sockets.
"""

from __future__ import annotations

import argparse
import difflib
import json
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple


_CAPTIONS_DIR = Path(__file__).resolve().parents[1] / "captions"
if str(_CAPTIONS_DIR) not in sys.path:
    sys.path.insert(0, str(_CAPTIONS_DIR))

import caption_sources  # noqa: E402


USER_AGENT = "qscrow-lyrics/1.0"
HTTP_TIMEOUT = 2.5

_WORD_RE = re.compile(r"[^\W_']+(?:'[^\W_']+)*", re.UNICODE)
_ARTIST_SPLIT_RE = re.compile(
    r"(?:\s*[/;,]\s*|\s+(?:feat\.?|ft\.?|featuring)\s+)",
    re.IGNORECASE,
)

BOIDU_BASES = ["https://api.betterlyrics.org", "https://lyrics-api.boidu.dev"]


def _normalize_words(text: str) -> List[str]:
    return _WORD_RE.findall((text or "").lower())


def _overlap_score(query: str, target: str) -> float:
    q_all = _normalize_words(query)
    t_all = _normalize_words(target)
    if not q_all or not t_all:
        return 0.0
    if len(q_all) <= 3 or len(t_all) <= 3:
        q_words, t_words = q_all, t_all
    else:
        q_words = [w for w in q_all if len(w) >= 2] or q_all
        t_words = [w for w in t_all if len(w) >= 2] or t_all

    q_set = set(q_words)
    t_set = set(t_words)
    overlap = q_set & t_set
    if not overlap:
        return 0.0

    recall_q = len(overlap) / len(q_set)
    recall_t = len(overlap) / len(t_set)
    seq = difflib.SequenceMatcher(None, " ".join(q_words), " ".join(t_words)).ratio()
    return 0.50 * recall_q + 0.25 * recall_t + 0.25 * seq


def split_artists(artist: str) -> List[str]:
    cleaned = re.sub(r"\s*-\s*topic\s*$", "", (artist or "").strip(), flags=re.IGNORECASE)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    if not cleaned:
        return []
    parts = [cleaned]
    seen = {cleaned.lower()}
    for piece in _ARTIST_SPLIT_RE.split(cleaned):
        piece = re.sub(r"\s+", " ", piece).strip(" \"'")
        if len(piece) >= 2 and piece.lower() not in seen:
            seen.add(piece.lower())
            parts.append(piece)
    return parts


def _parse_lrc(lrc_text: str) -> List[Dict[str, Any]]:
    return caption_sources.parse_lrc(lrc_text)


def _is_match(d: Dict[str, Any], title: str, artist: str, duration: float = 0.0) -> bool:
    if not isinstance(d, dict) or not d.get("syncedLyrics"):
        return False
    if d.get("instrumental"):
        return False

    r_title = str(d.get("trackName") or "")
    r_artist = str(d.get("artistName") or "")

    title_score = _overlap_score(title, r_title)
    if title_score < 0.55:
        return False

    artist_candidates = split_artists(artist)
    if not artist_candidates:
        return False
    artist_score = max(_overlap_score(cand, r_artist) for cand in artist_candidates)
    if artist_score < 0.45:
        return False

    cand_dur = float(d.get("duration") or 0.0)
    if duration > 0.0 and cand_dur > 0.0 and abs(duration - cand_dur) > 25.0:
        return False

    return True


def _default_http_get_json(url: str, timeout: float) -> Optional[Any]:
    if timeout <= 0.05:
        return None
    try:
        req = urllib.request.Request(
            url,
            headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
        )
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8", errors="replace"))
    except Exception:
        return None


def _fetch_lrclib_with_meta(
    title: str,
    artist: str,
    duration: float,
    deadline: Optional[caption_sources.Deadline] = None,
    http_get: Optional[Callable[[str, float], Optional[Any]]] = None,
) -> Tuple[List[Dict[str, Any]], float]:
    artist_queries = split_artists(artist)[:2]
    if not title or not artist_queries:
        return [], 0.0

    fetcher = http_get or _default_http_get_json
    urls: List[str] = []
    seen = set()
    for a in artist_queries:
        cand_urls = [
            f"https://lrclib.net/api/get?track_name={urllib.parse.quote(title)}&artist_name={urllib.parse.quote(a)}&duration={int(duration)}",
            f"https://lrclib.net/api/search?track_name={urllib.parse.quote(title)}&artist_name={urllib.parse.quote(a)}",
            f"https://lrclib.net/api/search?q={urllib.parse.quote(title + ' ' + a)}",
        ]
        for u in cand_urls:
            if u not in seen:
                seen.add(u)
                urls.append(u)

    for url in urls:
        cap = deadline.cap(HTTP_TIMEOUT) if deadline is not None else HTTP_TIMEOUT
        if cap <= 0.05:
            break
        data = fetcher(url, cap)
        if isinstance(data, list):
            data = next((d for d in data if _is_match(d, title, artist, duration)), None)
        if data and _is_match(data, title, artist, duration):
            lines = _parse_lrc(str(data.get("syncedLyrics") or ""))
            if lines:
                return lines, float(data.get("duration") or duration or 0.0)
    return [], 0.0


def fetch_lrclib(title: str, artist: str, duration: float) -> List[Dict[str, Any]]:
    lines, _ = _fetch_lrclib_with_meta(title, artist, duration)
    return lines


def _ttml_seconds(value: str) -> float:
    total = 0.0
    for part in value.replace("s", "").split(":"):
        total = total * 60 + float(part)
    return total


def _parse_ttml(ttml: str) -> List[Dict[str, Any]]:
    root = ET.fromstring(ttml)
    lines: List[Dict[str, Any]] = []
    for p in root.iter():
        if not p.tag.endswith("}p") and p.tag != "p":
            continue
        begin = p.get("begin")
        if begin is None:
            continue
        text = re.sub(r"\s+", " ", "".join(p.itertext())).strip()
        try:
            lines.append({"time": _ttml_seconds(begin), "text": text})
        except ValueError:
            continue
    return sorted(lines, key=lambda x: x["time"])


def fetch_boidu(
    title: str,
    artist: str,
    duration: float,
    deadline: Optional[caption_sources.Deadline] = None,
    http_get: Optional[Callable[[str, float], Optional[Any]]] = None,
) -> List[Dict[str, Any]]:
    artist_queries = split_artists(artist)[:2]
    if not title or not artist_queries:
        return []

    fetcher = http_get or _default_http_get_json
    for a in artist_queries:
        query = f"/getLyrics?s={urllib.parse.quote(title)}&a={urllib.parse.quote(a)}"
        if duration > 0:
            query += f"&d={int(duration)}"
        for base in BOIDU_BASES:
            cap = deadline.cap(HTTP_TIMEOUT) if deadline is not None else HTTP_TIMEOUT
            if cap <= 0.05:
                return []
            data = fetcher(base + query, cap)
            if not isinstance(data, dict):
                continue
            try:
                lines = _parse_ttml(str(data.get("ttml") or ""))
            except ET.ParseError:
                continue
            if len(lines) >= 3:
                return lines
    return []


def _json_payload(
    status: str,
    source: str = "none",
    synced: bool = False,
    is_loop_or_amv: bool = False,
    matched_duration: float = 0.0,
    lines: Optional[List[Dict[str, Any]]] = None,
) -> Dict[str, Any]:
    return {
        "status": status,
        "source": source,
        "synced": bool(synced),
        "isLoopOrAmv": bool(is_loop_or_amv),
        "matchedDuration": round(float(matched_duration or 0.0), 3),
        "lines": list(lines or []),
    }


def _has_lookup_info(
    title: str,
    artist: str,
    url: str,
    art_url: str,
    embedded_lyrics: str,
) -> bool:
    if (embedded_lyrics or "").strip():
        return True
    if (url or "").strip() or (art_url or "").strip():
        return True
    clean_title = (title or "").strip()
    if clean_title and ((artist or "").strip() or re.search(r"\s+[-–—]\s+", clean_title)):
        return True
    return False


def resolve_unified_lyrics(
    title: str = "",
    artist: str = "",
    duration: float = 0.0,
    url: str = "",
    art_url: str = "",
    track_id: str = "",
    dbus_name: str = "",
    embedded_lyrics: str = "",
    timeout: float = 8.0,
    http_get: Optional[Callable[[str, float], Optional[Any]]] = None,
    rox_data_dir: Optional[Path] = None,
    ffprobe_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
    ytdlp_run_fn: Optional[Callable[[List[str], float, Path], None]] = None,
) -> Dict[str, Any]:
    """Run strict non-ASR ordered lyrics/captions chain (zero livecaptions/parec/songrec/mpv-IPC)."""
    if not _has_lookup_info(title, artist, url, art_url, embedded_lyrics):
        return _json_payload("no_info")

    deadline = caption_sources.Deadline(timeout)
    fetcher = http_get or _default_http_get_json

    # 1. Local player / local file lyrics (<50ms offline: xesam:asText, rox .lrc/DB, file:// sidecar/tags)
    local_hit = caption_sources.resolve_stage1a_local_lyrics(
        title=title,
        artist=artist,
        length=duration,
        dbus_name=dbus_name,
        url=url,
        art_url=art_url,
        track_id=track_id,
        embedded_lyrics=embedded_lyrics,
        rox_data_dir=rox_data_dir,
        ffprobe_run_fn=ffprobe_run_fn,
    )
    if local_hit and local_hit.get("lines"):
        return _json_payload(
            "ok",
            source="local_lyrics",
            synced=bool(local_hit.get("synced")),
            is_loop_or_amv=bool(local_hit.get("isLoopOrAmv")),
            matched_duration=float(local_hit.get("matchedDuration") or duration or 0.0),
            lines=local_hit["lines"],
        )

    # 2. Smart YouTube routing & Online synced lyrics
    is_regular_yt = caption_sources.is_regular_youtube_url(url)
    tried_ytdlp = False

    if is_regular_yt and not deadline.expired():
        tried_ytdlp = True
        yt_hit = caption_sources.resolve_youtube_subtitles(
            url=url,
            title=title,
            artist=artist,
            track_length=duration,
            deadline=deadline,
            ytdlp_run_fn=ytdlp_run_fn,
        )
        if yt_hit and yt_hit.get("lines"):
            return _json_payload(
                "ok",
                source="youtube_subs",
                synced=True,
                is_loop_or_amv=False,
                matched_duration=float(yt_hit.get("matchedDuration") or duration or 0.0),
                lines=yt_hit["lines"],
            )

    if title and artist and not caption_sources.is_channel_artist_hint(artist) and not deadline.expired():
        synced_lines, matched_dur = _fetch_lrclib_with_meta(
            title, artist, duration, deadline=deadline, http_get=fetcher
        )
        if not synced_lines and not deadline.expired():
            synced_lines = fetch_boidu(title, artist, duration, deadline=deadline, http_get=fetcher)
            matched_dur = duration
        if synced_lines:
            is_loop = caption_sources.detect_loop_or_amv(
                title, artist, track_length=duration, matched_duration=matched_dur
            )
            return _json_payload(
                "ok",
                source="synced_lyrics",
                synced=True,
                is_loop_or_amv=is_loop,
                matched_duration=matched_dur,
                lines=synced_lines,
            )

    # 3. Video captions (yt-dlp for music.youtube.com/YouTube if Stage 2 missed; or local file:// video subs)
    if not tried_ytdlp and caption_sources.clean_youtube_url(url) and not deadline.expired():
        yt_hit = caption_sources.resolve_youtube_subtitles(
            url=url,
            title=title,
            artist=artist,
            track_length=duration,
            deadline=deadline,
            ytdlp_run_fn=ytdlp_run_fn,
        )
        if yt_hit and yt_hit.get("lines"):
            return _json_payload(
                "ok",
                source="youtube_subs",
                synced=True,
                is_loop_or_amv=False,
                matched_duration=float(yt_hit.get("matchedDuration") or duration or 0.0),
                lines=yt_hit["lines"],
            )

    local_file = caption_sources.file_url_to_path(url)
    if (
        local_file is not None
        and not deadline.expired()
        and (
            local_file.suffix.lower() in caption_sources._VIDEO_EXTENSIONS
            or any(v in (dbus_name or "").lower() for v in ("mpv", "vlc", "celluloid", "haruna", "totem", "smplayer"))
        )
    ):
        vid_hit = caption_sources.resolve_local_video_subtitles(
            video_path=local_file,
            title=title,
            artist=artist,
            track_length=duration,
            deadline=deadline,
            run_cmd_fn=ffprobe_run_fn,
        )
        if vid_hit and vid_hit.get("lines"):
            return _json_payload(
                "ok",
                source="mpv_subs",
                synced=True,
                is_loop_or_amv=False,
                matched_duration=float(vid_hit.get("matchedDuration") or duration or 0.0),
                lines=vid_hit["lines"],
            )

    # 4. Strict plain/unsynced lyrics (LRCLIB plainLyrics + lyrics.ovh)
    if title and artist and not deadline.expired():
        plain_hit = caption_sources.resolve_stage3_plain_lyrics(
            title=title,
            artist=artist,
            track_length=duration,
            position=0.0,
            asr_cue="",
            deadline=deadline,
            http_get=fetcher,
        )
        if plain_hit and plain_hit.get("lines"):
            return _json_payload(
                "ok",
                source=str(plain_hit.get("source") or "plain_lyrics"),
                synced=bool(plain_hit.get("synced")),
                is_loop_or_amv=bool(plain_hit.get("isLoopOrAmv")),
                matched_duration=float(plain_hit.get("matchedDuration") or duration or 0.0),
                lines=plain_hit["lines"],
            )

    # 5. Fuzzy/loose search (AMV/remix/edit/loop cleanup, Artist - Title, strict anti-wrong-lyrics guards)
    if title and not deadline.expired():
        fuzzy_hit = caption_sources.resolve_stage4_fuzzy_lyrics(
            title=title,
            artist=artist,
            track_length=duration,
            position=0.0,
            asr_cue="",
            deadline=deadline,
            http_get=fetcher,
        )
        if fuzzy_hit and fuzzy_hit.get("lines"):
            return _json_payload(
                "ok",
                source="fuzzy_lyrics",
                synced=bool(fuzzy_hit.get("synced")),
                is_loop_or_amv=bool(fuzzy_hit.get("isLoopOrAmv")),
                matched_duration=float(fuzzy_hit.get("matchedDuration") or duration or 0.0),
                lines=fuzzy_hit["lines"],
            )

    return _json_payload("not_found")


def _main_json(argv: List[str]) -> int:
    parser = argparse.ArgumentParser(description="Unified non-ASR lyrics resolver (--json mode)")
    parser.add_argument("--json", action="store_true", required=True)
    parser.add_argument("--title", default="")
    parser.add_argument("--artist", default="")
    parser.add_argument("--duration", type=float, default=0.0)
    parser.add_argument("--url", default="")
    parser.add_argument("--art-url", default="")
    parser.add_argument("--track-id", default="")
    parser.add_argument("--dbus-name", default="")
    parser.add_argument("--embedded-lyrics", default="")
    parser.add_argument("--timeout", type=float, default=8.0)
    args = parser.parse_args(argv)

    result = resolve_unified_lyrics(
        title=args.title,
        artist=args.artist,
        duration=args.duration,
        url=args.url,
        art_url=args.art_url,
        track_id=args.track_id,
        dbus_name=args.dbus_name,
        embedded_lyrics=args.embedded_lyrics,
        timeout=args.timeout,
    )
    print(json.dumps(result, ensure_ascii=False), flush=True)
    return 0


def _main_legacy(argv: List[str]) -> int:
    if len(argv) < 3:
        print("no_info", flush=True)
        return 0
    title = argv[0]
    artist = argv[1]
    try:
        duration = float(argv[2])
    except ValueError:
        duration = 0.0
    if not title or not artist:
        print("no_info", flush=True)
        return 0
    lines = fetch_lrclib(title, artist, duration) or fetch_boidu(title, artist, duration)
    if not lines:
        print("not_found", flush=True)
        return 0
    parts: List[str] = []
    for line in lines:
        parts.append(str(line["time"]))
        parts.append(str(line["text"]).replace("§", ""))
    parts.append("ok")
    print("§".join(parts), flush=True)
    return 0


def main(argv: Optional[List[str]] = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    if "--json" in args:
        return _main_json(args)
    return _main_legacy(args)


if __name__ == "__main__":
    sys.exit(main())
