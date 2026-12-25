#!/usr/bin/env python3
"""Non-blocking fallback caption/lyrics resolver and mpv IPC streamer.

Usage:
  caption_sources.py --check
  caption_sources.py --local-only [--title TITLE] [--artist ARTIST] [--length SEC] \\
      [--position SEC] [--dbus-name BUS] [--url URL] [--art-url URL] \\
      [--track-id ID] [--embedded-lyrics TEXT]
  caption_sources.py --resolve --title TITLE --artist ARTIST --length SEC \\
      [--position SEC] [--dbus-name BUS] [--url URL] [--art-url URL] \\
      [--track-id ID] [--embedded-lyrics TEXT] [--asr-cue TEXT] \\
      [--enable-shazam] [--shazam-cmd PATH] [--mpv-socket PATH] \\
      [--browser-bridge PATH] [--timeout SEC]
  caption_sources.py --mpv-stream --socket PATH
  caption_sources.py --align --position SEC --duration SEC --asr-cue TEXT [--is-loop]

Pure Python 3 stdlib with strict timeouts and clean SIGTERM/SIGINT/EOF teardown.
"""

from __future__ import annotations

import argparse
import ctypes
import difflib
import html
import json
import os
import re
import select
import shutil
import signal
import socket
import sqlite3
import stat
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
from pathlib import Path
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple


PR_SET_PDEATHSIG = 1
USER_AGENT = "qscrow-livecaptions/1.0 (+https://github.com/ImmortalCrow/qscrow)"

_ENGLISH_LANG_CODES = frozenset({"en", "eng", "en-us", "en-gb", "en-au", "en-ca", "english"})
_VIDEO_EXTENSIONS = frozenset({".mkv", ".mp4", ".webm", ".avi", ".mov", ".m4v", ".ts", ".ogv", ".flv", ".wmv"})
_TEXT_SUB_CODECS = frozenset({"subrip", "srt", "webvtt", "ass", "ssa", "mov_text"})
_ROX_ART_HASH_RE = re.compile(r"/rox/nowplaying/([0-9a-f]{16})\.", re.IGNORECASE)
_ARTIST_SPLIT_RE = re.compile(
    r"(?:\s*[/;,]\s*|\s+(?:feat\.?|ft\.?|featuring)\s+)",
    re.IGNORECASE,
)

# Tags indicating AMV, remix, loop, edit, or heavily modified YouTube uploads.
_LOOP_AMV_TAG_RE = re.compile(
    r"(?:\b(?:amv|gmv|mmv|loop(?:ed|s)?|1\s*(?:hr|hour)s?|10\s*(?:hr|hour)s?|"
    r"extended|remix|edit|edits|nightcore|slowed|reverb|sped\s*up|speed\s*up|"
    r"mashup|bass\s*boosted|8d\s*audio)\b)",
    re.IGNORECASE,
)

# Noisy bracketed or parenthesized suffixes commonly appended to YouTube titles.
_NOISE_BRACKET_RE = re.compile(
    r"[\(\[\{【「]\s*(?:"
    r"[^)\]}】」]*\b(?:"
    r"amv|gmv|mmv|mv|official(?:\s+(?:music|lyric|audio|visualizer))?\s*(?:video|audio|mv|visualizer)?|"
    r"lyric(?:s)?(?:\s+video)?|audio|visualizer|music\s+video|full(?:\s+version)?|"
    r"hd|4k|8k|60fps|1080p|hq|remaster(?:ed)?|explicit|clean|live|acoustic|"
    r"loop(?:ed|s)?|1\s*(?:hr|hour)s?|10\s*(?:hr|hour)s?|extended|remix|edit(?:s)?|"
    r"nightcore|slowed|reverb|sped\s*up|speed\s*up|mashup|bass\s*boosted|8d\s*audio|"
    r"feat\.?|ft\.?|featuring|prod\.?|produced\s+by|sub\s+esp|eng\s+sub|cc"
    r")\b[^)\]}】」]*"
    r")\s*[\)\]\}】」]",
    re.IGNORECASE,
)

# Unbracketed trailing noise clauses (e.g. "Song Name | AMV", "Song Name prod. X").
_TRAILING_PIPE_RE = re.compile(r"\s*(?:\||//)\s*.*$")
_FEAT_PROD_RE = re.compile(
    r"\s+(?:feat\.?|ft\.?|featuring|prod\.?|produced\s+by)\s+.*$",
    re.IGNORECASE,
)
_UNBRACKETED_NOISE_RE = re.compile(
    r"\b(?:"
    r"official\s+(?:music\s+)?video|official\s+audio|official\s+lyric\s+video|"
    r"lyric\s+video|lyrics|music\s+video|amv|gmv|mmv|mv|"
    r"1\s*(?:hr|hour)s?(?:\s+loop)?|10\s*(?:hr|hour)s?(?:\s+loop)?|"
    r"loop(?:ed)?|extended(?:\s+version)?|remix|edit|"
    r"nightcore|slowed(?:\s*\+?\s*reverb)?|reverb|sped\s*up|speed\s*up|"
    r"bass\s*boosted|8d\s*audio|hd|4k|1080p|60fps"
    r")\b",
    re.IGNORECASE,
)

_CHANNEL_ARTIST_HINT_RE = re.compile(
    r"(?:\b(?:amv|amvs|edits?|lyrics?|loops?|music|official|tv|channel|records|"
    r"entertainment|studios?|vevo|nightcore|remix(?:es)?|anime|vibes?|radio|hd|4k)\b|"
    r"\s*-\s*topic$)",
    re.IGNORECASE,
)

_SECTION_HEADER_RE = re.compile(
    r"^\[(?:verse|chorus|bridge|intro|outro|pre-chorus|post-chorus|hook|refrain|instrumental|solo|break|interlude)[^\]]*\]$",
    re.IGNORECASE,
)
_LRC_META_TAG_RE = re.compile(r"^\[(?:ar|ti|al|au|by|length|offset|re|ve):[^\]]*\]$", re.IGNORECASE)

_LRC_TIME_RE = re.compile(r"\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]")
_VTT_CUE_TIME_RE = re.compile(
    r"(?:(\d{1,2}):)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(?:(\d{1,2}):)?(\d{2}):(\d{2})[.,](\d{3})"
)
_ASS_TIME_RE = re.compile(r"^(\d+):(\d{2}):(\d{2})\.(\d{2,3})$")
_WORD_RE = re.compile(r"[^\W_']+(?:'[^\W_']+)*", re.UNICODE)
_STOPWORDS = frozenset({
    "a", "an", "and", "are", "as", "at", "be", "but", "by", "for", "from",
    "i", "in", "is", "it", "me", "my", "no", "not", "of", "oh", "on", "or",
    "so", "that", "the", "to", "up", "we", "yeah", "you", "your",
})


class Deadline:
    """Monotonic wall-clock budget tracker so no stage can ever exceed --timeout."""

    def __init__(self, total_seconds: float) -> None:
        self.total_seconds = max(0.2, float(total_seconds))
        self.end_time = time.monotonic() + self.total_seconds

    def remaining(self) -> float:
        return max(0.0, self.end_time - time.monotonic())

    def expired(self) -> bool:
        return self.remaining() <= 0.05

    def cap(self, max_seconds: float) -> float:
        rem = self.remaining()
        if rem <= 0.05:
            return 0.0
        return min(max_seconds, rem)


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
    try:
        readable, _, _ = select.select([fd], [], [], 0)
        return not bool(readable)
    except (OSError, ValueError):
        return False


def _emit(payload: Dict[str, Any]) -> bool:
    try:
        sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
        sys.stdout.flush()
        return True
    except (BrokenPipeError, OSError):
        return False


def _empty_result() -> Dict[str, Any]:
    return {
        "found": False,
        "source": "none",
        "stage": 0,
        "synced": False,
        "lines": [],
        "isLoopOrAmv": False,
        "matchedDuration": 0.0,
        "offsetSeconds": 0.0,
        "suggestedIndex": -1,
        "alignmentConfidence": 0.0,
        "matchedTitle": "",
        "matchedArtist": "",
        "socket": "",
        "sid": None,
        "lang": "",
        "currentText": "",
    }


def _normalize_words(text: str) -> List[str]:
    return _WORD_RE.findall((text or "").lower())


def _normalize_compare_text(text: str) -> str:
    return " ".join(_normalize_words(text))


# ---------------------------------------------------------------------------
# LRC / plain / json3 / VTT / SRT / ASS subtitle & lyrics parsers
# ---------------------------------------------------------------------------

def parse_lrc(lrc_text: str) -> List[Dict[str, Any]]:
    lines: List[Dict[str, Any]] = []
    for raw in (lrc_text or "").splitlines():
        raw = raw.strip()
        if not raw:
            continue
        matches = list(_LRC_TIME_RE.finditer(raw))
        if not matches:
            continue
        text = _LRC_TIME_RE.sub("", raw).strip()
        if not text:
            continue
        for match in matches:
            try:
                mins = int(match.group(1))
                secs = float(match.group(2))
                lines.append({"time": round(mins * 60.0 + secs, 3), "text": text})
            except ValueError:
                continue
    lines.sort(key=lambda item: float(item["time"]))
    return lines


def parse_plain_lyrics(plain_text: str) -> List[Dict[str, Any]]:
    lines: List[Dict[str, Any]] = []
    for raw in (plain_text or "").splitlines():
        cleaned = re.sub(r"\s+", " ", raw).strip()
        if not cleaned:
            continue
        if _SECTION_HEADER_RE.match(cleaned) or _LRC_META_TAG_RE.match(cleaned):
            continue
        lines.append({"time": -1, "text": cleaned})
    return lines


def parse_lrc_or_plain(raw_text: str) -> Tuple[bool, List[Dict[str, Any]]]:
    cleaned = (raw_text or "").strip()
    if not cleaned:
        return False, []
    # Strip ID3 USLT/unsyncedlyrics language prefixes like "eng||" or "XXX||".
    cleaned = re.sub(r"^[A-Za-z]{2,3}\|\|", "", cleaned).strip()
    synced_lines = parse_lrc(cleaned)
    if synced_lines:
        return True, synced_lines
    plain_lines = parse_plain_lyrics(cleaned)
    if plain_lines:
        return False, plain_lines
    return False, []


def _dedupe_timed_lines(lines: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    if not lines:
        return []
    lines.sort(key=lambda item: float(item["time"]))
    out: List[Dict[str, Any]] = []
    for item in lines:
        t = round(float(item["time"]), 3)
        text = re.sub(r"\s+", " ", str(item["text"])).strip()
        if not text:
            continue
        if out:
            prev_text = str(out[-1]["text"])
            prev_t = float(out[-1]["time"])
            if text.lower() == prev_text.lower():
                continue
            # Collapse rolling auto-caption updates emitted within ~0.2s where text extends prev.
            if (t - prev_t) <= 0.2 and text.lower().startswith(prev_text.lower()):
                out[-1]["text"] = text
                continue
        out.append({"time": t, "text": text})
    return out


def parse_json3(raw_text: str) -> List[Dict[str, Any]]:
    """Parse YouTube json3 timedtext captions into deduplicated synced [{time, text}] lines."""
    try:
        data = json.loads(raw_text or "")
    except json.JSONDecodeError:
        return []
    if not isinstance(data, dict):
        return []
    events = data.get("events")
    if not isinstance(events, list):
        return []

    raw_lines: List[Dict[str, Any]] = []
    for ev in events:
        if not isinstance(ev, dict):
            continue
        t_ms = ev.get("tStartMs")
        segs = ev.get("segs")
        if not isinstance(t_ms, (int, float)) or not isinstance(segs, list):
            continue
        text = "".join(str(seg.get("utf8") or "") for seg in segs if isinstance(seg, dict))
        text = html.unescape(text)
        text = re.sub(r"\s+", " ", text).strip()
        if not text:
            continue
        raw_lines.append({"time": max(0.0, float(t_ms) / 1000.0), "text": text})
    return _dedupe_timed_lines(raw_lines)


def _hms_to_seconds(hours: Optional[str], mins: str, secs: str, millis: str) -> float:
    h = int(hours) if hours else 0
    return h * 3600.0 + int(mins) * 60.0 + int(secs) + int(millis) / 1000.0


def parse_vtt_or_srt(raw_text: str) -> List[Dict[str, Any]]:
    """Parse WebVTT or SRT subtitles into clean deduplicated synced [{time, text}] lines."""
    if not raw_text:
        return []
    raw_lines: List[Dict[str, Any]] = []
    block_lines = raw_text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    idx = 0
    total = len(block_lines)
    last_visual_line = ""

    while idx < total:
        line = block_lines[idx].strip()
        match = _VTT_CUE_TIME_RE.search(line)
        if not match:
            idx += 1
            continue

        start_sec = _hms_to_seconds(match.group(1), match.group(2), match.group(3), match.group(4))
        idx += 1
        cue_parts: List[str] = []
        while idx < total:
            content = block_lines[idx].strip()
            if not content:
                idx += 1
                break
            if _VTT_CUE_TIME_RE.search(content):
                break
            cleaned = re.sub(r"<[^>]+>", "", content)
            cleaned = re.sub(r"\{[^}]*\}", "", cleaned)
            cleaned = html.unescape(cleaned)
            cleaned = re.sub(r"\s+", " ", cleaned).strip()
            if cleaned:
                cue_parts.append(cleaned)
            idx += 1

        if not cue_parts:
            continue

        # Deduplicate rolling 2-line YouTube VTT cues where line 1 repeats previous cue's last line.
        if len(cue_parts) >= 2 and last_visual_line and cue_parts[0].lower() == last_visual_line.lower():
            cue_parts = cue_parts[1:]
        last_visual_line = cue_parts[-1]

        joined = re.sub(r"\s+", " ", " ".join(cue_parts)).strip()
        if joined:
            raw_lines.append({"time": start_sec, "text": joined})

    return _dedupe_timed_lines(raw_lines)


def parse_ass(raw_text: str) -> List[Dict[str, Any]]:
    """Parse ASS/SSA Dialogue events into clean synced [{time, text}] lines."""
    if not raw_text:
        return []
    raw_lines: List[Dict[str, Any]] = []
    for line in raw_text.splitlines():
        if not line.startswith("Dialogue:"):
            continue
        body = line[len("Dialogue:"):].strip()
        fields = body.split(",", 9)
        if len(fields) < 10:
            continue
        t_match = _ASS_TIME_RE.match(fields[1].strip())
        if not t_match:
            continue
        hours, mins, secs, frac = t_match.groups()
        denom = 100.0 if len(frac) == 2 else 1000.0
        start_sec = int(hours) * 3600.0 + int(mins) * 60.0 + int(secs) + int(frac) / denom
        text = fields[9]
        text = re.sub(r"\\[Nn]", " ", text)
        text = re.sub(r"\{[^}]*\}", "", text)
        text = re.sub(r"\s+", " ", text).strip()
        if text:
            raw_lines.append({"time": start_sec, "text": text})
    return _dedupe_timed_lines(raw_lines)


def parse_subtitle_file(path: Path) -> List[Dict[str, Any]]:
    try:
        raw = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    ext = path.suffix.lower()
    if ext == ".json3":
        return parse_json3(raw)
    if ext in (".vtt", ".srt"):
        return parse_vtt_or_srt(raw)
    if ext in (".ass", ".ssa"):
        return parse_ass(raw)
    return parse_vtt_or_srt(raw)


# ---------------------------------------------------------------------------
# Metadata cleaning, multi-artist splitting, Artist - Title, Loop/AMV detection
# ---------------------------------------------------------------------------

def detect_loop_or_amv_tags(title: str, artist: str = "") -> bool:
    combined = f"{title or ''} {artist or ''}"
    return bool(_LOOP_AMV_TAG_RE.search(combined))


def detect_loop_or_amv(
    title: str,
    artist: str = "",
    track_length: float = 0.0,
    matched_duration: float = 0.0,
) -> bool:
    if detect_loop_or_amv_tags(title, artist):
        return True
    if track_length > 0.0 and matched_duration > 0.0 and track_length > matched_duration * 1.6:
        return True
    return False


def _strip_noise_from_segment(text: str) -> str:
    cleaned = (text or "").strip()
    if not cleaned:
        return ""
    cleaned = _NOISE_BRACKET_RE.sub(" ", cleaned)
    cleaned = _TRAILING_PIPE_RE.sub("", cleaned)
    cleaned = _FEAT_PROD_RE.sub("", cleaned)
    cleaned = _UNBRACKETED_NOISE_RE.sub(" ", cleaned)
    cleaned = re.sub(r"[\(\[\{【「]\s*[\)\]\}】」]", " ", cleaned)
    cleaned = re.sub(r"\s*[-–—:+/]+\s*$", "", cleaned)
    cleaned = re.sub(r"^\s*[-–—:+/]+\s*", "", cleaned)
    cleaned = re.sub(r"\s+", " ", cleaned).strip(" \t\r\n-–—:|")
    return cleaned


def clean_artist_name(artist: str) -> str:
    cleaned = re.sub(r"\s*-\s*topic\s*$", "", (artist or "").strip(), flags=re.IGNORECASE)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned


def split_artists(artist: str) -> List[str]:
    """Return [full_cleaned_artist, primary_artist, ...] splitting /, ;, ,, feat./ft."""
    cleaned = clean_artist_name(artist)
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


def is_channel_artist_hint(artist: str) -> bool:
    raw = (artist or "").strip()
    if not raw:
        return True
    # "Artist - Topic" becomes a real artist after stripping "- Topic".
    if re.search(r"\s*-\s*topic\s*$", raw, re.IGNORECASE):
        base = clean_artist_name(raw)
        return not bool(base) or bool(_CHANNEL_ARTIST_HINT_RE.search(base))
    return bool(_CHANNEL_ARTIST_HINT_RE.search(raw))


def extract_artist_title_candidates(title: str, artist: str = "") -> List[Tuple[str, str]]:
    """Return prioritized (clean_title, clean_artist) pairs for fuzzy lyrics search."""
    raw_title = (title or "").strip()
    artist_parts = split_artists(artist)
    raw_artist = artist_parts[0] if artist_parts else ""
    primary_artist = artist_parts[1] if len(artist_parts) > 1 else ""
    candidates: List[Tuple[str, str]] = []
    seen = set()

    def add(cand_title: str, cand_artist: str) -> None:
        t = re.sub(r"\s+", " ", cand_title).strip()
        a = re.sub(r"\s+", " ", cand_artist).strip()
        if not t:
            return
        key = (t.lower(), a.lower())
        if key not in seen:
            seen.add(key)
            candidates.append((t, a))

    pre_split = _NOISE_BRACKET_RE.sub(" ", raw_title)
    pre_split = _TRAILING_PIPE_RE.sub("", pre_split).strip()

    split_match = re.split(r"\s+[-–—]\s+", pre_split, maxsplit=1)
    if len(split_match) == 2:
        left = _strip_noise_from_segment(split_match[0])
        right = _strip_noise_from_segment(split_match[1])
        artist_is_channel = is_channel_artist_hint(artist)
        if left and right:
            if artist_is_channel or left.lower() != raw_artist.lower():
                add(right, left)
                add(left, right)

    cleaned_title = _strip_noise_from_segment(raw_title)
    if cleaned_title:
        if raw_artist:
            add(cleaned_title, raw_artist)
        if primary_artist:
            add(cleaned_title, primary_artist)
        # Only fall back to title-only search when artist is empty or looks like a channel name;
        # never discard a real known artist and risk returning wrong-artist lyrics.
        if is_channel_artist_hint(artist):
            add(cleaned_title, "")

    return candidates


def clean_youtube_url(url: str) -> str:
    """Return canonical single-video YouTube URL (playlist params stripped), or '' if not YouTube."""
    raw = (url or "").strip()
    if not raw:
        return ""
    try:
        parsed = urllib.parse.urlparse(raw)
    except ValueError:
        return ""
    if parsed.scheme not in ("http", "https"):
        return ""
    host = (parsed.hostname or "").lower()
    video_id = ""
    if host in ("youtu.be", "www.youtu.be"):
        seg = parsed.path.strip("/").split("/")[0]
        if seg:
            video_id = seg
    elif host in ("youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"):
        if parsed.path == "/watch":
            qs = urllib.parse.parse_qs(parsed.query)
            vals = qs.get("v") or []
            if vals:
                video_id = vals[0].strip()
        else:
            parts = [p for p in parsed.path.strip("/").split("/") if p]
            if len(parts) >= 2 and parts[0] in ("shorts", "live", "embed"):
                video_id = parts[1].strip()
    else:
        return ""

    if not video_id or not re.match(r"^[A-Za-z0-9_-]{6,20}$", video_id):
        return ""
    return f"https://www.youtube.com/watch?v={video_id}"


def is_music_youtube_url(url: str) -> bool:
    if not clean_youtube_url(url):
        return False
    try:
        return (urllib.parse.urlparse((url or "").strip()).hostname or "").lower() == "music.youtube.com"
    except ValueError:
        return False


def is_regular_youtube_url(url: str) -> bool:
    return bool(clean_youtube_url(url)) and not is_music_youtube_url(url)


def file_url_to_path(url: str) -> Optional[Path]:
    raw = (url or "").strip()
    if not raw.startswith("file://"):
        return None
    try:
        parsed = urllib.parse.urlparse(raw)
        path_str = urllib.parse.unquote(parsed.path)
        return Path(path_str) if path_str else None
    except ValueError:
        return None


# ---------------------------------------------------------------------------
# Auto-offset / ASR cue alignment helper
# ---------------------------------------------------------------------------

def _score_cue_against_line(cue_words: Sequence[str], line_words: Sequence[str]) -> float:
    if not cue_words or not line_words:
        return 0.0
    cue_set = set(cue_words)
    line_set = set(line_words)
    overlap = cue_set & line_set
    if not overlap:
        return 0.0

    content_overlap = [w for w in overlap if w not in _STOPWORDS]
    if len(overlap) < 2 and not (len(content_overlap) >= 1 and len(line_set) <= 2):
        return 0.0

    def weight(words: Iterable[str]) -> float:
        return sum(1.0 if w not in _STOPWORDS else 0.35 for w in words)

    line_recall = weight(overlap) / max(0.35, weight(line_set))
    cue_recall = weight(overlap) / max(0.35, weight(cue_set))
    seq_ratio = difflib.SequenceMatcher(None, list(cue_words), list(line_words)).ratio()
    return 0.45 * line_recall + 0.35 * cue_recall + 0.20 * seq_ratio


def align_lines_with_cue(
    lines: Sequence[Dict[str, Any]],
    current_pos: float,
    duration: float,
    asr_cue: str,
    is_loop: bool = False,
    synced: Optional[bool] = None,
) -> Dict[str, Any]:
    """Match recent ASR text cue against lyric lines and compute an offset correction."""
    if not lines or not asr_cue:
        return {"matched": False, "suggestedIndex": -1, "offsetSeconds": 0.0, "confidence": 0.0}

    all_cue_words = _normalize_words(asr_cue)
    if len(all_cue_words) < 2:
        return {"matched": False, "suggestedIndex": -1, "offsetSeconds": 0.0, "confidence": 0.0}

    cue_slices = [all_cue_words[-10:]]
    if len(all_cue_words) > 6:
        cue_slices.append(all_cue_words[-6:])

    if synced is None:
        synced = any(
            isinstance(item.get("time"), (int, float)) and float(item["time"]) >= 0.0
            for item in lines
        )

    line_count = len(lines)
    if synced:
        valid_times = [
            float(item["time"])
            for item in lines
            if isinstance(item.get("time"), (int, float)) and float(item["time"]) >= 0.0
        ]
        effective_duration = duration if duration > 0.0 else (max(valid_times) + 4.0 if valid_times else 1.0)
    else:
        effective_duration = duration if duration > 0.0 else max(line_count * 3.5, 1.0)

    effective_pos = max(0.0, float(current_pos))
    if is_loop and effective_duration > 0.0:
        effective_pos = effective_pos % effective_duration

    def line_expected_time(idx: int) -> float:
        if synced:
            raw_t = lines[idx].get("time")
            if isinstance(raw_t, (int, float)) and float(raw_t) >= 0.0:
                return float(raw_t)
        return (idx / max(1, line_count)) * effective_duration

    def time_distance(t_a: float, t_b: float) -> float:
        diff = abs(t_a - t_b)
        if is_loop and effective_duration > 0.0:
            return min(diff, abs(effective_duration - diff))
        return diff

    tokenized_lines = [_normalize_words(str(item.get("text", ""))) for item in lines]

    best_idx = -1
    best_score = 0.0
    best_dist = float("inf")

    for idx, words in enumerate(tokenized_lines):
        if not words:
            continue
        score = max(_score_cue_against_line(sl, words) for sl in cue_slices)
        if idx + 1 < line_count and tokenized_lines[idx + 1]:
            pair_words = words + tokenized_lines[idx + 1]
            pair_score = max(_score_cue_against_line(sl, pair_words) for sl in cue_slices) * 0.96
            if pair_score > score:
                score = pair_score

        if score <= 0.0:
            continue

        dist = time_distance(line_expected_time(idx), effective_pos)
        if score > best_score + 0.04 or (abs(score - best_score) <= 0.04 and dist < best_dist):
            best_score = score
            best_idx = idx
            best_dist = dist

    if best_idx < 0 or best_score < 0.45:
        return {
            "matched": False,
            "suggestedIndex": -1,
            "offsetSeconds": 0.0,
            "confidence": round(best_score, 3),
        }

    target_time = line_expected_time(best_idx)
    offset = target_time - effective_pos
    if is_loop and effective_duration > 0.0:
        half = effective_duration / 2.0
        while offset > half:
            offset -= effective_duration
        while offset < -half:
            offset += effective_duration

    return {
        "matched": True,
        "suggestedIndex": best_idx,
        "offsetSeconds": round(offset, 3),
        "confidence": round(min(1.0, best_score), 3),
    }


# ---------------------------------------------------------------------------
# Stage 1a: Instant local player & local file lyrics (<50ms offline)
# ---------------------------------------------------------------------------

def _get_rox_data_dir(rox_data_dir: Optional[Path] = None) -> Path:
    if rox_data_dir is not None:
        return rox_data_dir
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    base = Path(xdg_data) if xdg_data else (Path.home() / ".local" / "share")
    return base / "rox"


def _extract_rox_hash(art_url: str) -> str:
    match = _ROX_ART_HASH_RE.search(art_url or "")
    return match.group(1).lower() if match else ""


def _lookup_rox_audio_path(
    rox_dir: Path,
    title: str,
    artist: str,
) -> Optional[Path]:
    db_path = rox_dir / "library.db"
    if not db_path.is_file():
        return None
    conn: Optional[sqlite3.Connection] = None
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=0.4)
        cur = conn.cursor()

        clean_title = (title or "").strip()
        clean_artist = (artist or "").strip()

        if clean_title and clean_artist:
            row = cur.execute(
                "SELECT path FROM tracks WHERE title = ? COLLATE NOCASE AND artist = ? COLLATE NOCASE LIMIT 1",
                (clean_title, clean_artist),
            ).fetchone()
            if row and row[0]:
                cand = Path(str(row[0]))
                if cand.is_file():
                    return cand

        if clean_title:
            rows = cur.execute(
                "SELECT path, artist FROM tracks WHERE title = ? COLLATE NOCASE LIMIT 8",
                (clean_title,),
            ).fetchall()
            if rows:
                artist_parts = split_artists(clean_artist)
                for path_str, db_artist in rows:
                    if not path_str:
                        continue
                    cand = Path(str(path_str))
                    if not cand.is_file():
                        continue
                    if not artist_parts:
                        return cand
                    if any(_token_overlap_ratio(p, str(db_artist or "")) >= 0.45 for p in artist_parts):
                        return cand

        # Fallback: rox session.json last_track.id
        session_path = rox_dir / "session.json"
        if session_path.is_file():
            try:
                sess = json.loads(session_path.read_text(encoding="utf-8", errors="replace"))
                last_id = sess.get("last_track", {}).get("id") if isinstance(sess, dict) else None
                if isinstance(last_id, int):
                    row = cur.execute(
                        "SELECT path, title FROM tracks WHERE id = ? LIMIT 1",
                        (last_id,),
                    ).fetchone()
                    if row and row[0]:
                        db_title = str(row[1] or "").strip()
                        if not clean_title or db_title.lower() == clean_title.lower():
                            cand = Path(str(row[0]))
                            if cand.is_file():
                                return cand
            except (OSError, json.JSONDecodeError):
                pass
    except sqlite3.Error:
        return None
    finally:
        if conn is not None:
            try:
                conn.close()
            except sqlite3.Error:
                pass
    return None


def _probe_embedded_audio_lyrics(
    audio_path: Path,
    timeout: float = 1.0,
    run_cmd_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> str:
    ffprobe_bin = shutil.which("ffprobe") or ""
    if run_cmd_fn is None and not ffprobe_bin:
        return ""
    argv = [
        ffprobe_bin or "ffprobe",
        "-v", "quiet",
        "-print_format", "json",
        "-show_format",
        "-show_streams",
        str(audio_path),
    ]
    if run_cmd_fn is not None:
        raw_out = run_cmd_fn(argv, timeout)
    else:
        try:
            proc = subprocess.run(
                argv,
                capture_output=True,
                text=True,
                timeout=max(0.1, min(float(timeout), 1.5)),
                check=False,
            )
            raw_out = proc.stdout if proc.returncode == 0 else ""
        except (subprocess.TimeoutExpired, OSError):
            raw_out = ""

    if not raw_out:
        return ""
    try:
        meta = json.loads(raw_out)
    except json.JSONDecodeError:
        return ""
    if not isinstance(meta, dict):
        return ""

    tag_dicts: List[Dict[str, Any]] = []
    fmt = meta.get("format")
    if isinstance(fmt, dict) and isinstance(fmt.get("tags"), dict):
        tag_dicts.append(fmt["tags"])
    streams = meta.get("streams")
    if isinstance(streams, list):
        for stream in streams:
            if isinstance(stream, dict) and isinstance(stream.get("tags"), dict):
                tag_dicts.append(stream["tags"])

    exact_keys = {"lyrics", "lyrics-eng", "lyrics_eng", "unsyncedlyrics", "unsynced lyrics", "uslt", "sylt", "©lyr"}
    for tags in tag_dicts:
        for k, v in tags.items():
            kl = str(k).strip().lower()
            val = str(v or "").strip()
            if not val:
                continue
            if kl in exact_keys or kl.startswith("lyrics-") or kl.startswith("lyrics_") or kl.startswith("uslt"):
                return val
    return ""


def _resolve_local_audio_file_lyrics(
    audio_path: Path,
    title: str,
    artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
    ffprobe_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    if not audio_path.is_file():
        return None

    # 1. Sidecar .lrc next to audio file (<stem>.lrc, <stem>.en.lrc, <stem>.eng.lrc)
    parent = audio_path.parent
    stem = audio_path.stem
    for suffix in (".lrc", ".en.lrc", ".eng.lrc"):
        sidecar = parent / f"{stem}{suffix}"
        if sidecar.is_file():
            try:
                raw = sidecar.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            synced, lines = parse_lrc_or_plain(raw)
            if lines:
                return _build_lyrics_result(
                    source="local_lyrics",
                    stage=1,
                    synced=synced,
                    lines=lines,
                    matched_title=title or stem,
                    matched_artist=artist,
                    matched_duration=track_length,
                    raw_title=title,
                    raw_artist=artist,
                    track_length=track_length,
                    position=position,
                    asr_cue=asr_cue,
                )

    # 2. Embedded lyrics tags via ffprobe (short 1.0s cap)
    tag_text = _probe_embedded_audio_lyrics(audio_path, timeout=1.0, run_cmd_fn=ffprobe_run_fn)
    if tag_text:
        synced, lines = parse_lrc_or_plain(tag_text)
        if lines:
            return _build_lyrics_result(
                source="local_lyrics",
                stage=1,
                synced=synced,
                lines=lines,
                matched_title=title or stem,
                matched_artist=artist,
                matched_duration=track_length,
                raw_title=title,
                raw_artist=artist,
                track_length=track_length,
                position=position,
                asr_cue=asr_cue,
            )
    return None


def resolve_stage1a_local_lyrics(
    title: str = "",
    artist: str = "",
    length: float = 0.0,
    position: float = 0.0,
    dbus_name: str = "",
    url: str = "",
    art_url: str = "",
    track_id: str = "",
    embedded_lyrics: str = "",
    asr_cue: str = "",
    rox_data_dir: Optional[Path] = None,
    ffprobe_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    """Stage 1a: Instant offline local lyrics (MPRIS asText, rox .lrc/DB, file:// sidecar/tags)."""
    _ = track_id  # Reserved for player-specific track ID matching if needed.

    # (a) MPRIS xesam:asText / xesam:lyrics
    if (embedded_lyrics or "").strip():
        synced, lines = parse_lrc_or_plain(embedded_lyrics)
        if lines:
            return _build_lyrics_result(
                source="local_lyrics",
                stage=1,
                synced=synced,
                lines=lines,
                matched_title=title,
                matched_artist=artist,
                matched_duration=length,
                raw_title=title,
                raw_artist=artist,
                track_length=length,
                position=position,
                asr_cue=asr_cue,
            )

    # (b) rox local player (.lrc hash file, then library.db -> audio path)
    rox_hash = _extract_rox_hash(art_url)
    is_rox = ("rox" in (dbus_name or "").lower()) or bool(rox_hash)
    rox_audio_path: Optional[Path] = None
    if is_rox:
        rox_dir = _get_rox_data_dir(rox_data_dir)
        if rox_hash:
            lrc_file = rox_dir / "lyrics" / f"{rox_hash}.lrc"
            if lrc_file.is_file():
                try:
                    raw = lrc_file.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    raw = ""
                synced, lines = parse_lrc_or_plain(raw)
                if lines:
                    return _build_lyrics_result(
                        source="local_lyrics",
                        stage=1,
                        synced=synced,
                        lines=lines,
                        matched_title=title,
                        matched_artist=artist,
                        matched_duration=length,
                        raw_title=title,
                        raw_artist=artist,
                        track_length=length,
                        position=position,
                        asr_cue=asr_cue,
                    )
        rox_audio_path = _lookup_rox_audio_path(rox_dir, title=title, artist=artist)

    # (c) Generic local file:// audio file (or path resolved from rox library.db)
    local_path = file_url_to_path(url) or rox_audio_path
    if local_path is not None and local_path.suffix.lower() not in _VIDEO_EXTENSIONS:
        hit = _resolve_local_audio_file_lyrics(
            local_path,
            title=title,
            artist=artist,
            track_length=length,
            position=position,
            asr_cue=asr_cue,
            ffprobe_run_fn=ffprobe_run_fn,
        )
        if hit:
            return hit

    return None


# ---------------------------------------------------------------------------
# Stage 2: mpv IPC + local video subs + YouTube captions via yt-dlp + browser bridge
# ---------------------------------------------------------------------------

def is_mpvpaper_socket(path: Path) -> bool:
    name = path.name.lower()
    return "mpvpaper" in name


def is_excluded_mpv_socket(path: Path) -> bool:
    """Exclude mpvpaper wallpaper sockets and qscrow's own overlay mpv socket from auto-discovery."""
    name = path.name.lower()
    return "mpvpaper" in name or "qscrow-overlay-mpv" in name


def discover_mpv_sockets_from_proc(proc_dir: Path = Path("/proc")) -> List[Path]:
    """Inspect /proc/<pid>/cmdline for media mpv --input-ipc-server sockets (excluding mpvpaper/overlay)."""
    found: List[Path] = []
    seen = set()
    if not proc_dir.is_dir():
        return found
    try:
        entries = list(proc_dir.iterdir())
    except OSError:
        return found

    for entry in entries:
        if not entry.name.isdigit():
            continue
        try:
            raw = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        if not raw:
            continue
        parts = [p.decode("utf-8", errors="replace") for p in raw.split(b"\x00") if p]
        if not parts:
            continue
        exe_name = Path(parts[0]).name.lower()
        if exe_name != "mpv":
            continue
        for i, arg in enumerate(parts[1:], start=1):
            sock_str = ""
            if arg.startswith("--input-ipc-server="):
                sock_str = arg.split("=", 1)[1].strip()
            elif arg == "--input-ipc-server" and i + 1 < len(parts):
                sock_str = parts[i + 1].strip()
            if not sock_str:
                continue
            cand = Path(sock_str)
            if is_excluded_mpv_socket(cand):
                continue
            try:
                if stat.S_ISSOCK(os.stat(cand).st_mode):
                    key = str(cand)
                    if key not in seen:
                        seen.add(key)
                        found.append(cand)
            except OSError:
                continue
    return found


def discover_mpv_sockets(
    explicit_socket: str = "",
    search_dirs: Optional[Sequence[Path]] = None,
    proc_dir: Optional[Path] = Path("/proc"),
) -> List[Path]:
    """Find candidate media mpv IPC Unix sockets while excluding mpvpaper & qscrow-overlay-mpv."""
    found: List[Path] = []
    seen = set()

    def try_add(p: Path, allow_any_name: bool = False) -> None:
        if is_mpvpaper_socket(p):
            return
        if not allow_any_name and is_excluded_mpv_socket(p):
            return
        try:
            st = os.stat(p)
        except OSError:
            return
        if not stat.S_ISSOCK(st.st_mode):
            return
        if not allow_any_name:
            lname = p.name.lower()
            if not (lname.startswith("mpv") or "mpvsocket" in lname):
                return
        key = str(p)
        if key not in seen:
            seen.add(key)
            found.append(p)

    if explicit_socket:
        try_add(Path(explicit_socket), allow_any_name=True)
        return found

    if proc_dir is not None:
        for sock_path in discover_mpv_sockets_from_proc(proc_dir):
            try_add(sock_path, allow_any_name=True)
            if len(found) >= 4:
                return found

    if search_dirs is None:
        dirs: List[Path] = []
        xdg_runtime = os.environ.get("XDG_RUNTIME_DIR", "").strip()
        if xdg_runtime:
            dirs.append(Path(xdg_runtime))
        dirs.append(Path("/tmp"))
    else:
        dirs = list(search_dirs)

    for directory in dirs:
        if not directory.is_dir():
            continue
        try:
            entries = sorted(directory.iterdir(), key=lambda p: p.name)
        except OSError:
            continue
        for entry in entries:
            try_add(entry, allow_any_name=False)
            if len(found) >= 4:
                return found

    return found


def _select_best_mpv_sub_track(track_list: Any, current_sid: Any) -> Tuple[Optional[int], str]:
    if not isinstance(track_list, list):
        return None, ""

    sub_tracks = [t for t in track_list if isinstance(t, dict) and t.get("type") == "sub"]
    if not sub_tracks:
        return None, ""

    def track_lang(track: Dict[str, Any]) -> str:
        return str(track.get("lang") or "").strip().lower()

    def is_english(track: Dict[str, Any]) -> bool:
        lang = track_lang(track)
        return lang in _ENGLISH_LANG_CODES or lang.startswith("en-") or lang.startswith("en_")

    def track_id(track: Dict[str, Any]) -> Optional[int]:
        raw_id = track.get("id")
        return int(raw_id) if isinstance(raw_id, int) else None

    for track in sub_tracks:
        if track.get("selected") and is_english(track):
            return track_id(track), track_lang(track)

    for track in sub_tracks:
        if track.get("selected"):
            return track_id(track), track_lang(track)

    for track in sub_tracks:
        if is_english(track):
            return track_id(track), track_lang(track)

    if isinstance(current_sid, int) and current_sid > 0:
        for track in sub_tracks:
            if track_id(track) == current_sid:
                return current_sid, track_lang(track)
        return current_sid, ""

    return None, ""


def probe_mpv_socket(socket_path: Path, timeout: float = 0.4) -> Optional[Dict[str, Any]]:
    """Probe an mpv IPC Unix socket for active or English subtitle tracks."""
    if is_mpvpaper_socket(socket_path):
        return None
    timeout = max(0.05, min(float(timeout), 1.0))
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        sock.settimeout(timeout)
        sock.connect(str(socket_path))

        requests = [
            {"command": ["get_property", "track-list"], "request_id": 1},
            {"command": ["get_property", "sid"], "request_id": 2},
            {"command": ["get_property", "sub-text"], "request_id": 3},
        ]
        payload = "".join(json.dumps(req) + "\n" for req in requests).encode("utf-8")
        sock.sendall(payload)

        responses: Dict[int, Dict[str, Any]] = {}
        buf = b""
        deadline = time.monotonic() + timeout
        while len(responses) < len(requests):
            rem = deadline - time.monotonic()
            if rem <= 0:
                break
            sock.settimeout(rem)
            try:
                chunk = sock.recv(4096)
            except socket.timeout:
                break
            if not chunk:
                break
            buf += chunk
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                if not line.strip():
                    continue
                try:
                    msg = json.loads(line.decode("utf-8", errors="replace"))
                except json.JSONDecodeError:
                    continue
                req_id = msg.get("request_id")
                if isinstance(req_id, int) and req_id in (1, 2, 3):
                    responses[req_id] = msg

        track_list = responses.get(1, {}).get("data")
        current_sid = responses.get(2, {}).get("data")
        sub_text_raw = responses.get(3, {}).get("data")
        sub_text = re.sub(r"\s+", " ", str(sub_text_raw)).strip() if isinstance(sub_text_raw, str) else ""

        sid, lang = _select_best_mpv_sub_track(track_list, current_sid)
        if sid is None and not sub_text:
            return None

        result = _empty_result()
        result.update(
            {
                "found": True,
                "source": "mpv_subs",
                "stage": 2,
                "synced": True,
                "socket": str(socket_path),
                "sid": sid if sid is not None else (current_sid if isinstance(current_sid, int) else None),
                "lang": lang,
                "currentText": sub_text,
            }
        )
        return result
    except OSError:
        return None
    finally:
        try:
            sock.close()
        except OSError:
            pass


def _resolve_local_video_subtitles(
    video_path: Path,
    title: str,
    artist: str,
    track_length: float,
    deadline: Deadline,
    run_cmd_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    """Check sidecar .srt/.vtt/.ass or extract embedded English text subs from a local video."""
    if not video_path.is_file():
        return None

    parent = video_path.parent
    stem = video_path.stem
    sidecar_candidates = [
        (".en.srt", "en"), (".eng.srt", "eng"), (".srt", ""),
        (".en.vtt", "en"), (".eng.vtt", "eng"), (".vtt", ""),
        (".en.ass", "en"), (".eng.ass", "eng"), (".ass", ""),
    ]
    for suffix, lang in sidecar_candidates:
        cand = parent / f"{stem}{suffix}"
        if cand.is_file():
            lines = parse_subtitle_file(cand)
            if lines:
                result = _empty_result()
                result.update(
                    {
                        "found": True,
                        "source": "mpv_subs",
                        "stage": 2,
                        "synced": True,
                        "lines": lines,
                        "socket": "",
                        "lang": lang,
                        "matchedTitle": title or stem,
                        "matchedArtist": artist,
                        "matchedDuration": round(float(track_length or 0.0), 3),
                    }
                )
                return result

    # Embedded text subtitle track via ffprobe + ffmpeg (strict <=1.5s cap)
    cap = deadline.cap(1.5)
    if cap < 0.3:
        return None
    ffprobe_bin = shutil.which("ffprobe") or ""
    ffmpeg_bin = shutil.which("ffmpeg") or ""
    if run_cmd_fn is None and (not ffprobe_bin or not ffmpeg_bin):
        return None

    probe_argv = [
        ffprobe_bin or "ffprobe",
        "-v", "quiet",
        "-print_format", "json",
        "-show_streams",
        "-select_streams", "s",
        str(video_path),
    ]
    if run_cmd_fn is not None:
        probe_out = run_cmd_fn(probe_argv, min(0.6, cap * 0.45))
    else:
        try:
            proc = subprocess.run(
                probe_argv,
                capture_output=True,
                text=True,
                timeout=min(0.6, cap * 0.45),
                check=False,
            )
            probe_out = proc.stdout if proc.returncode == 0 else ""
        except (subprocess.TimeoutExpired, OSError):
            probe_out = ""

    if not probe_out:
        return None
    try:
        streams = json.loads(probe_out).get("streams") or []
    except (json.JSONDecodeError, AttributeError):
        return None

    chosen_idx: Optional[int] = None
    chosen_lang = ""
    fallback_idx: Optional[int] = None
    fallback_lang = ""

    for stream in streams:
        if not isinstance(stream, dict):
            continue
        codec = str(stream.get("codec_name") or "").lower()
        if codec not in _TEXT_SUB_CODECS:
            continue
        idx_val = stream.get("index")
        if not isinstance(idx_val, int):
            continue
        tags = stream.get("tags") if isinstance(stream.get("tags"), dict) else {}
        lang = str(tags.get("language") or tags.get("LANGUAGE") or "").strip().lower()
        if lang in _ENGLISH_LANG_CODES or lang.startswith("en-") or lang.startswith("en_"):
            chosen_idx = idx_val
            chosen_lang = lang
            break
        if fallback_idx is None:
            fallback_idx = idx_val
            fallback_lang = lang

    if chosen_idx is None:
        chosen_idx = fallback_idx
        chosen_lang = fallback_lang
    if chosen_idx is None:
        return None

    extract_cap = deadline.cap(1.0)
    if extract_cap < 0.2:
        return None

    extract_argv = [
        ffmpeg_bin or "ffmpeg",
        "-v", "quiet",
        "-i", str(video_path),
        "-map", f"0:{chosen_idx}",
        "-f", "webvtt",
        "-",
    ]
    if run_cmd_fn is not None:
        vtt_out = run_cmd_fn(extract_argv, extract_cap)
    else:
        try:
            proc = subprocess.run(
                extract_argv,
                capture_output=True,
                text=True,
                timeout=extract_cap,
                check=False,
            )
            vtt_out = proc.stdout if proc.returncode == 0 else ""
        except (subprocess.TimeoutExpired, OSError):
            vtt_out = ""

    lines = parse_vtt_or_srt(vtt_out or "")
    if not lines:
        return None

    result = _empty_result()
    result.update(
        {
            "found": True,
            "source": "mpv_subs",
            "stage": 2,
            "synced": True,
            "lines": lines,
            "socket": "",
            "sid": chosen_idx,
            "lang": chosen_lang,
            "matchedTitle": title or stem,
            "matchedArtist": artist,
            "matchedDuration": round(float(track_length or 0.0), 3),
        }
    )
    return result


def resolve_local_video_subtitles(
    video_path: Path,
    title: str,
    artist: str,
    track_length: float,
    deadline: Deadline,
    run_cmd_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    """Public non-IPC helper: sidecar .srt/.vtt/.ass or embedded English text subs from a local video."""
    return _resolve_local_video_subtitles(
        video_path=video_path,
        title=title,
        artist=artist,
        track_length=track_length,
        deadline=deadline,
        run_cmd_fn=run_cmd_fn,
    )


def _rank_downloaded_sub_file(path: Path) -> Tuple[int, int, str]:
    """Lower tuple sorts first: prefer manual en/en-US over auto/orig, and json3 > vtt > srt."""
    name = path.name.lower()
    ext = path.suffix.lower()
    ext_rank = {".json3": 0, ".vtt": 1, ".srt": 2}.get(ext, 3)
    # Extract lang tag between "sub." and extension.
    parts = name.split(".")
    lang_tag = parts[1] if len(parts) >= 3 else ""
    if lang_tag in ("en", "en-us", "en-gb"):
        lang_rank = 0
    elif lang_tag.startswith("en") and "orig" not in lang_tag and "auto" not in lang_tag:
        lang_rank = 1
    elif "orig" in lang_tag:
        lang_rank = 2
    else:
        lang_rank = 3
    return (lang_rank, ext_rank, name)


def resolve_youtube_subtitles(
    url: str,
    title: str,
    artist: str,
    track_length: float,
    deadline: Deadline,
    ytdlp_run_fn: Optional[Callable[[List[str], float, Path], None]] = None,
) -> Optional[Dict[str, Any]]:
    """Fetch English (manual or auto-translated) YouTube captions via yt-dlp."""
    clean_url = clean_youtube_url(url)
    if not clean_url:
        return None
    ytdlp_bin = shutil.which("yt-dlp") or ""
    if ytdlp_run_fn is None and not ytdlp_bin:
        return None

    cap = deadline.cap(6.0)
    if cap < 0.4:
        return None

    with tempfile.TemporaryDirectory(prefix="qscrow_ytsub_") as tmp_str:
        tmp_dir = Path(tmp_str)
        argv = [
            ytdlp_bin or "yt-dlp",
            "--skip-download",
            "--no-playlist",
            "--no-warnings",
            "--socket-timeout", "2.5",
            "--write-subs",
            "--write-auto-subs",
            "--sub-langs", "en,en-orig,en-US,en-GB",
            "--sub-format", "json3/vtt/srt",
            "-o", str(tmp_dir / "sub.%(ext)s"),
            clean_url,
        ]
        if ytdlp_run_fn is not None:
            ytdlp_run_fn(argv, cap, tmp_dir)
        else:
            try:
                subprocess.run(
                    argv,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    timeout=cap,
                    check=False,
                )
            except (subprocess.TimeoutExpired, OSError):
                # Even on timeout, inspect tmp_dir in case a usable sub file already landed.
                pass

        sub_files = [
            p for p in tmp_dir.iterdir()
            if p.is_file() and p.suffix.lower() in (".json3", ".vtt", ".srt")
        ]
        if not sub_files:
            return None

        sub_files.sort(key=_rank_downloaded_sub_file)
        for sub_file in sub_files:
            lines = parse_subtitle_file(sub_file)
            if lines:
                parts = sub_file.name.split(".")
                lang = parts[1] if len(parts) >= 3 else "en"
                result = _empty_result()
                result.update(
                    {
                        "found": True,
                        "source": "youtube_subs",
                        "stage": 2,
                        "synced": True,
                        "lines": lines,
                        "lang": lang,
                        "matchedTitle": title,
                        "matchedArtist": artist,
                        "matchedDuration": round(float(track_length or 0.0), 3),
                    }
                )
                return result
    return None


def probe_browser_bridge(bridge_path: str, timeout: float = 0.4) -> Optional[Dict[str, Any]]:
    """Probe an explicit local browser caption bridge only if it genuinely exists."""
    cleaned = (bridge_path or "").strip()
    if not cleaned:
        return None
    path = Path(cleaned)
    try:
        st = os.stat(path)
    except OSError:
        return None

    if stat.S_ISSOCK(st.st_mode):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        try:
            sock.settimeout(max(0.05, min(float(timeout), 1.0)))
            sock.connect(str(path))
            data = sock.recv(4096)
            if not data:
                return None
            msg = json.loads(data.decode("utf-8", errors="replace").splitlines()[0])
            text = str(msg.get("text") or "").strip()
            if not text:
                return None
            result = _empty_result()
            result.update(
                {
                    "found": True,
                    "source": "browser_subs",
                    "stage": 2,
                    "synced": True,
                    "socket": str(path),
                    "currentText": text,
                }
            )
            return result
        except (OSError, json.JSONDecodeError, IndexError):
            return None
        finally:
            try:
                sock.close()
            except OSError:
                pass

    if stat.S_ISREG(st.st_mode):
        try:
            raw = path.read_text(encoding="utf-8", errors="replace").strip()
            if not raw:
                return None
            data = json.loads(raw)
            if isinstance(data, dict):
                text = str(data.get("text") or "").strip()
                if text:
                    result = _empty_result()
                    result.update(
                        {
                            "found": True,
                            "source": "browser_subs",
                            "stage": 2,
                            "synced": True,
                            "currentText": text,
                        }
                    )
                    return result
        except (OSError, json.JSONDecodeError):
            return None

    return None


def resolve_stage2_video_captions(
    dbus_name: str,
    mpv_socket: str,
    browser_bridge: str,
    deadline: Deadline,
    url: str = "",
    title: str = "",
    artist: str = "",
    track_length: float = 0.0,
    mpv_search_dirs: Optional[Sequence[Path]] = None,
    proc_dir: Optional[Path] = Path("/proc"),
    ytdlp_run_fn: Optional[Callable[[List[str], float, Path], None]] = None,
    ffmpeg_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    """Stage 2: mpv IPC / local video subs -> YouTube yt-dlp subs -> explicit browser bridge."""
    bus_lower = (dbus_name or "").lower()
    is_mpv_bus = "mpv" in bus_lower
    is_browser_bus = any(name in bus_lower for name in ("firefox", "zen", "chromium", "chrome", "brave"))

    # 2a. mpv IPC sockets (explicit, /proc cmdline, or runtime/tmp discovery excluding mpvpaper)
    if mpv_socket or is_mpv_bus or not bus_lower:
        sockets = discover_mpv_sockets(
            explicit_socket=mpv_socket,
            search_dirs=mpv_search_dirs,
            proc_dir=proc_dir,
        )
        for sock_path in sockets:
            cap = deadline.cap(0.4)
            if cap <= 0:
                break
            hit = probe_mpv_socket(sock_path, timeout=cap)
            if hit:
                return hit

    # 2b. Local video file sidecar .srt/.vtt/.ass or embedded text subtitle track
    local_file = file_url_to_path(url)
    if local_file is not None and (local_file.suffix.lower() in _VIDEO_EXTENSIONS or is_mpv_bus):
        hit = _resolve_local_video_subtitles(
            local_file,
            title=title,
            artist=artist,
            track_length=track_length,
            deadline=deadline,
            run_cmd_fn=ffmpeg_run_fn,
        )
        if hit:
            return hit

    # 2c. YouTube / music.youtube.com / youtu.be English & auto-translated captions via yt-dlp
    if url and clean_youtube_url(url) and not deadline.expired():
        yt_hit = resolve_youtube_subtitles(
            url=url,
            title=title,
            artist=artist,
            track_length=track_length,
            deadline=deadline,
            ytdlp_run_fn=ytdlp_run_fn,
        )
        if yt_hit:
            return yt_hit

    # 2d. Non-YouTube browser: ONLY check if an explicit real local bridge was provided.
    if browser_bridge and (is_browser_bus or not is_mpv_bus):
        cap = deadline.cap(0.4)
        if cap > 0:
            hit = probe_browser_bridge(browser_bridge, timeout=cap)
            if hit:
                return hit

    return None


def run_mpv_stream(socket_path: str, select_sid: Optional[int] = None) -> int:
    """Stream live sub-text updates from an mpv IPC Unix socket until closed/SIGTERM/EOF."""
    path = Path(socket_path)
    if not socket_path or is_mpvpaper_socket(path):
        _emit({"type": "error", "message": "Invalid or disallowed mpv IPC socket"})
        return 1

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

    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        sock.settimeout(1.0)
        sock.connect(str(path))
        sock.setblocking(False)

        init_cmds: List[Dict[str, Any]] = []
        if select_sid is not None and select_sid > 0:
            init_cmds.append({"command": ["set_property", "sid", select_sid], "request_id": 99})
        init_cmds.extend(
            [
                {"command": ["observe_property", 1, "sub-text"], "request_id": 100},
                {"command": ["get_property", "sub-text"], "request_id": 101},
            ]
        )
        sock.sendall(("".join(json.dumps(c) + "\n" for c in init_cmds)).encode("utf-8"))

        if not _emit({"type": "ready", "socket": str(path)}):
            return 0

        sock_fd = sock.fileno()
        watch_fds = [sock_fd, wake_r]
        stdin_fd: Optional[int] = None
        try:
            cand = sys.stdin.fileno()
            if _should_watch_stdin(cand):
                stdin_fd = cand
                watch_fds.append(stdin_fd)
        except (OSError, ValueError, AttributeError):
            stdin_fd = None

        buf = b""
        last_text: Optional[str] = None

        while not stop_requested:
            try:
                readable, _, _ = select.select(watch_fds, [], [])
            except InterruptedError:
                continue
            except (OSError, ValueError):
                break

            if stop_requested or wake_r in readable:
                break

            if stdin_fd is not None and stdin_fd in readable:
                try:
                    if not os.read(stdin_fd, 64):
                        request_stop()
                        break
                except OSError:
                    request_stop()
                    break

            if sock_fd not in readable:
                continue

            try:
                chunk = sock.recv(4096)
            except BlockingIOError:
                continue
            except OSError:
                break

            if not chunk:
                break

            buf += chunk
            while b"\n" in buf:
                raw_line, buf = buf.split(b"\n", 1)
                if not raw_line.strip():
                    continue
                try:
                    msg = json.loads(raw_line.decode("utf-8", errors="replace"))
                except json.JSONDecodeError:
                    continue

                text_val: Optional[str] = None
                if msg.get("event") == "property-change" and msg.get("name") == "sub-text":
                    raw_data = msg.get("data")
                    text_val = re.sub(r"\s+", " ", raw_data).strip() if isinstance(raw_data, str) else ""
                elif msg.get("request_id") == 101 and msg.get("error") == "success":
                    raw_data = msg.get("data")
                    text_val = re.sub(r"\s+", " ", raw_data).strip() if isinstance(raw_data, str) else ""

                if text_val is not None and text_val != last_text:
                    last_text = text_val
                    if not _emit({"type": "sub", "text": text_val}):
                        request_stop()
                        break

        return 0
    except OSError as exc:
        _emit({"type": "error", "message": f"mpv IPC error: {exc}"})
        return 1
    finally:
        try:
            sock.close()
        except OSError:
            pass
        for fd in (wake_r, wake_w):
            try:
                os.close(fd)
            except OSError:
                pass


# ---------------------------------------------------------------------------
# HTTP helpers (injectable for offline unit tests)
# ---------------------------------------------------------------------------

HttpGetFn = Callable[[str, float], Optional[Any]]


def default_http_get_json(url: str, timeout: float) -> Optional[Any]:
    if timeout <= 0.05:
        return None
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw)
    except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError, ValueError):
        return None


# ---------------------------------------------------------------------------
# LRCLIB + lyrics.ovh strict scoring and Stage 3 / Stage 4 resolution
# ---------------------------------------------------------------------------

def _token_overlap_ratio(query: str, target: str) -> float:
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


def score_lrclib_candidate(
    item: Dict[str, Any],
    query_title: str,
    query_artist: str,
    track_length: float = 0.0,
    is_loop_tagged: bool = False,
) -> float:
    """Strictly score an LRCLIB candidate; returns -1.0 to reject wrong-artist or wrong-duration hits."""
    if not isinstance(item, dict):
        return -1.0
    if item.get("instrumental"):
        return -1.0
    has_synced = bool((item.get("syncedLyrics") or "").strip())
    has_plain = bool((item.get("plainLyrics") or "").strip())
    if not has_synced and not has_plain:
        return -1.0

    cand_title = str(item.get("trackName") or "")
    cand_artist = str(item.get("artistName") or "")
    title_score = _token_overlap_ratio(query_title, cand_title)

    artist_parts = split_artists(query_artist)
    artist_known = bool(artist_parts) and not is_channel_artist_hint(query_artist)

    if artist_known:
        if title_score < 0.45:
            return -1.0
        artist_score = max(_token_overlap_ratio(part, cand_artist) for part in artist_parts)
        if artist_score < 0.45:
            return -1.0
    else:
        # Title-only or channel-artist search requires high title match; caller also enforces
        # duration <= 8s OR positive ASR cue validation before accepting.
        if title_score < 0.80:
            return -1.0
        artist_score = 0.0
        if artist_parts:
            artist_score = max(_token_overlap_ratio(part, cand_artist) for part in artist_parts)

    cand_dur = float(item.get("duration") or 0.0)
    is_loop_duration = track_length > 0.0 and cand_dur > 0.0 and track_length > cand_dur * 1.6
    if track_length > 0.0 and cand_dur > 0.0 and not is_loop_tagged and not is_loop_duration:
        if abs(track_length - cand_dur) > 25.0:
            return -1.0

    score = title_score * 2.0 + artist_score * 1.1
    if has_synced:
        score += 0.35

    if track_length > 0.0 and cand_dur > 0.0:
        if is_loop_tagged or is_loop_duration:
            score += 0.05
        else:
            diff = abs(track_length - cand_dur)
            if diff <= 5.0:
                score += 0.25
            elif diff <= 15.0:
                score += 0.10

    return score


def _build_lyrics_result(
    source: str,
    stage: int,
    synced: bool,
    lines: List[Dict[str, Any]],
    matched_title: str,
    matched_artist: str,
    matched_duration: float,
    raw_title: str,
    raw_artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
) -> Dict[str, Any]:
    is_loop = detect_loop_or_amv(
        raw_title,
        raw_artist,
        track_length=track_length,
        matched_duration=matched_duration,
    )
    align_duration = matched_duration if matched_duration > 0.0 else track_length
    alignment = align_lines_with_cue(
        lines,
        current_pos=position,
        duration=align_duration,
        asr_cue=asr_cue,
        is_loop=is_loop,
        synced=synced,
    )

    result = _empty_result()
    result.update(
        {
            "found": True,
            "source": source,
            "stage": stage,
            "synced": synced,
            "lines": lines,
            "isLoopOrAmv": is_loop,
            "matchedDuration": round(float(matched_duration or 0.0), 3),
            "offsetSeconds": alignment["offsetSeconds"],
            "suggestedIndex": alignment["suggestedIndex"],
            "alignmentConfidence": alignment["confidence"],
            "matchedTitle": matched_title,
            "matchedArtist": matched_artist,
        }
    )
    return result


def _extract_lines_from_lrclib_item(item: Dict[str, Any]) -> Tuple[bool, List[Dict[str, Any]]]:
    synced_raw = str(item.get("syncedLyrics") or "").strip()
    if synced_raw:
        parsed = parse_lrc(synced_raw)
        if parsed:
            return True, parsed
    plain_raw = str(item.get("plainLyrics") or "").strip()
    if plain_raw:
        parsed_plain = parse_plain_lyrics(plain_raw)
        if parsed_plain:
            return False, parsed_plain
    return False, []


def resolve_stage3_plain_lyrics(
    title: str,
    artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
    deadline: Deadline,
    http_get: HttpGetFn = default_http_get_json,
) -> Optional[Dict[str, Any]]:
    """Stage 3: Strict artist+title LRCLIB (/api/get, /api/search) + optional lyrics.ovh."""
    clean_title = (title or "").strip()
    artist_parts = split_artists(artist)
    if not clean_title or not artist_parts or is_channel_artist_hint(artist):
        return None

    is_loop_tagged = detect_loop_or_amv_tags(title, artist)
    urls: List[str] = []
    seen_urls = set()
    for a_query in artist_parts[:2]:
        get_url = (
            "https://lrclib.net/api/get"
            f"?track_name={urllib.parse.quote(clean_title)}"
            f"&artist_name={urllib.parse.quote(a_query)}"
        )
        if track_length > 0.0:
            get_url += f"&duration={int(round(track_length))}"
        search_url = (
            "https://lrclib.net/api/search"
            f"?track_name={urllib.parse.quote(clean_title)}"
            f"&artist_name={urllib.parse.quote(a_query)}"
        )
        for u in (get_url, search_url):
            if u not in seen_urls:
                seen_urls.add(u)
                urls.append(u)

    best_item: Optional[Dict[str, Any]] = None
    best_score = -1.0

    for url in urls:
        cap = deadline.cap(2.2)
        if cap <= 0:
            break
        data = http_get(url, cap)
        if isinstance(data, dict):
            candidates = [data]
        elif isinstance(data, list):
            candidates = data
        else:
            continue

        for cand in candidates:
            sc = score_lrclib_candidate(
                cand,
                query_title=clean_title,
                query_artist=artist,
                track_length=track_length,
                is_loop_tagged=is_loop_tagged,
            )
            if sc > best_score:
                best_score = sc
                best_item = cand
        if best_item is not None:
            break

    if best_item is not None:
        synced, lines = _extract_lines_from_lrclib_item(best_item)
        if lines:
            return _build_lyrics_result(
                source="synced_lyrics" if synced else "plain_lyrics",
                stage=3,
                synced=synced,
                lines=lines,
                matched_title=str(best_item.get("trackName") or clean_title),
                matched_artist=str(best_item.get("artistName") or artist_parts[0]),
                matched_duration=float(best_item.get("duration") or 0.0),
                raw_title=title,
                raw_artist=artist,
                track_length=track_length,
                position=position,
                asr_cue=asr_cue,
            )

    # Lightweight secondary plain-lyrics fallback: lyrics.ovh (short timeout, primary artist).
    if not deadline.expired():
        cap = deadline.cap(2.0)
        if cap > 0:
            primary_artist = artist_parts[1] if len(artist_parts) > 1 else artist_parts[0]
            ovh_url = (
                "https://api.lyrics.ovh/v1/"
                f"{urllib.parse.quote(primary_artist)}/{urllib.parse.quote(clean_title)}"
            )
            ovh_data = http_get(ovh_url, cap)
            if isinstance(ovh_data, dict):
                ovh_lines = parse_plain_lyrics(str(ovh_data.get("lyrics") or ""))
                if len(ovh_lines) >= 2:
                    return _build_lyrics_result(
                        source="plain_lyrics",
                        stage=3,
                        synced=False,
                        lines=ovh_lines,
                        matched_title=clean_title,
                        matched_artist=primary_artist,
                        matched_duration=track_length,
                        raw_title=title,
                        raw_artist=artist,
                        track_length=track_length,
                        position=position,
                        asr_cue=asr_cue,
                    )

    return None


def _passes_unverified_artist_guard(
    item: Dict[str, Any],
    lines: List[Dict[str, Any]],
    synced: bool,
    raw_title: str,
    raw_artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
) -> bool:
    """When artist is empty or a channel hint, require duration +-8s (non-loop) OR ASR cue match."""
    cand_dur = float(item.get("duration") or 0.0)
    is_loop = detect_loop_or_amv(raw_title, raw_artist, track_length=track_length, matched_duration=cand_dur)
    if not is_loop and track_length > 0.0 and cand_dur > 0.0 and abs(track_length - cand_dur) <= 8.0:
        return True
    align_dur = cand_dur if cand_dur > 0.0 else track_length
    alignment = align_lines_with_cue(
        lines,
        current_pos=position,
        duration=align_dur,
        asr_cue=asr_cue,
        is_loop=is_loop,
        synced=synced,
    )
    return bool(alignment["matched"]) and float(alignment["confidence"]) >= 0.45


def resolve_stage4_fuzzy_lyrics(
    title: str,
    artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
    deadline: Deadline,
    http_get: HttpGetFn = default_http_get_json,
) -> Optional[Dict[str, Any]]:
    """Stage 4: Strip AMV/remix/loop/YouTube tags, parse Artist - Title, fuzzy search LRCLIB."""
    candidates = extract_artist_title_candidates(title, artist)
    if not candidates:
        return None

    is_loop_tagged = detect_loop_or_amv_tags(title, artist)
    best_item: Optional[Dict[str, Any]] = None
    best_score = -1.0
    tried_urls = set()

    for cand_title, cand_artist in candidates[:3]:
        if deadline.expired():
            break
        q = f"{cand_artist} {cand_title}".strip() if cand_artist else cand_title
        url = f"https://lrclib.net/api/search?q={urllib.parse.quote(q)}"
        if url in tried_urls:
            continue
        tried_urls.add(url)

        cap = deadline.cap(2.2)
        if cap <= 0:
            break
        data = http_get(url, cap)
        if not isinstance(data, list):
            continue

        artist_verified = bool(cand_artist) and not is_channel_artist_hint(cand_artist)

        for item in data:
            sc = score_lrclib_candidate(
                item,
                query_title=cand_title,
                query_artist=cand_artist,
                track_length=track_length,
                is_loop_tagged=is_loop_tagged,
            )
            if sc <= best_score or sc < 0.0:
                continue

            if not artist_verified:
                synced_cand, lines_cand = _extract_lines_from_lrclib_item(item)
                if not lines_cand:
                    continue
                if not _passes_unverified_artist_guard(
                    item,
                    lines=lines_cand,
                    synced=synced_cand,
                    raw_title=title,
                    raw_artist=artist,
                    track_length=track_length,
                    position=position,
                    asr_cue=asr_cue,
                ):
                    continue

            best_score = sc
            best_item = item

        if best_item is not None and best_score >= 2.2 and (best_item.get("syncedLyrics") or "").strip():
            break

    if best_item is None:
        return None

    synced, lines = _extract_lines_from_lrclib_item(best_item)
    if not lines:
        return None

    return _build_lyrics_result(
        source="fuzzy_lyrics",
        stage=4,
        synced=synced,
        lines=lines,
        matched_title=str(best_item.get("trackName") or title),
        matched_artist=str(best_item.get("artistName") or artist),
        matched_duration=float(best_item.get("duration") or 0.0),
        raw_title=title,
        raw_artist=artist,
        track_length=track_length,
        position=position,
        asr_cue=asr_cue,
    )


# ---------------------------------------------------------------------------
# Stage 5: Optional short Shazam-style lookup (songrec)
# ---------------------------------------------------------------------------

def find_shazam_cmd(explicit_cmd: str = "") -> str:
    cand = (explicit_cmd or "").strip()
    if cand:
        if os.path.sep in cand:
            return cand if os.access(cand, os.X_OK) else ""
        return shutil.which(cand) or ""
    return shutil.which("songrec") or ""


def _pcm16_has_signal(raw: bytes) -> bool:
    sample_count = len(raw) // 2
    if sample_count <= 0:
        return False
    samples = struct.unpack(f"<{sample_count}h", raw[: sample_count * 2])
    return any(s > 24 or s < -24 for s in samples)


def _capture_monitor_wav(
    wav_path: str,
    parec_bin: str,
    capture_seconds: float = 2.0,
    sample_rate: int = 16000,
) -> bool:
    """Capture a short PCM16LE audio clip from @DEFAULT_MONITOR@ into wav_path."""
    target_bytes = max(3200, int(sample_rate * 2 * max(0.5, capture_seconds)))
    proc = subprocess.Popen(
        [
            parec_bin,
            "-d",
            "@DEFAULT_MONITOR@",
            "--format=s16le",
            f"--rate={sample_rate}",
            "--channels=1",
            "--latency-msec=80",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        bufsize=0,
    )
    chunks: List[bytes] = []
    collected = 0
    end_at = time.monotonic() + capture_seconds + 0.6
    try:
        assert proc.stdout is not None
        fd = proc.stdout.fileno()
        while collected < target_bytes:
            rem = end_at - time.monotonic()
            if rem <= 0:
                break
            readable, _, _ = select.select([fd], [], [], min(0.25, rem))
            if not readable:
                continue
            chunk = os.read(fd, min(8192, target_bytes - collected))
            if not chunk:
                break
            chunks.append(chunk)
            collected += len(chunk)
    except OSError:
        return False
    finally:
        try:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=0.8)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait(timeout=0.5)
        except OSError:
            pass
        if proc.stdout is not None:
            try:
                proc.stdout.close()
            except OSError:
                pass

    raw = b"".join(chunks)
    usable = (len(raw) // 2) * 2
    if usable < int(sample_rate * 2 * 0.4) or not _pcm16_has_signal(raw[:usable]):
        return False

    try:
        with wave.open(wav_path, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(sample_rate)
            wf.writeframes(raw[:usable])
        return True
    except OSError:
        return False


def _parse_shazam_json(raw_stdout: str) -> Tuple[str, str]:
    text = (raw_stdout or "").strip()
    if not text:
        return "", ""
    try:
        obj = json.loads(text)
    except json.JSONDecodeError:
        return "", ""
    if not isinstance(obj, dict):
        return "", ""

    track = obj.get("track")
    if isinstance(track, dict):
        title = str(track.get("title") or "").strip()
        artist = str(track.get("subtitle") or track.get("artist") or "").strip()
        if title:
            return title, artist

    title = str(obj.get("title") or "").strip()
    artist = str(obj.get("artist") or obj.get("subtitle") or "").strip()
    return title, artist


def resolve_stage5_shazam(
    enable_shazam: bool,
    shazam_cmd: str,
    raw_title: str,
    raw_artist: str,
    track_length: float,
    position: float,
    asr_cue: str,
    deadline: Deadline,
    http_get: HttpGetFn = default_http_get_json,
    capture_fn: Optional[Callable[[str, str, float], bool]] = None,
    run_cmd_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Optional[Dict[str, Any]]:
    """Stage 5: Optional short-timeout audio fingerprint recognition + 1 quick LRCLIB lookup."""
    if not enable_shazam:
        return None
    cmd_bin = find_shazam_cmd(shazam_cmd)
    if not cmd_bin:
        return None
    parec_bin = shutil.which("parec") or ""
    if capture_fn is None and not parec_bin:
        return None

    stage_deadline = Deadline(min(4.0, deadline.remaining()))
    if stage_deadline.remaining() < 0.8:
        return None

    tmp_wav = ""
    try:
        with tempfile.NamedTemporaryFile(prefix="qscrow_shazam_", suffix=".wav", delete=False) as tf:
            tmp_wav = tf.name

        cap_secs = min(1.8, stage_deadline.remaining() * 0.45)
        if capture_fn is not None:
            ok = capture_fn(tmp_wav, parec_bin, cap_secs)
        else:
            ok = _capture_monitor_wav(tmp_wav, parec_bin, capture_seconds=cap_secs)
        if not ok or stage_deadline.expired():
            return None

        cmd_name = Path(cmd_bin).name.lower()
        if "songrec" in cmd_name:
            argv = [cmd_bin, "audio-file-to-recognized-song", tmp_wav]
        else:
            argv = [cmd_bin, tmp_wav]

        rec_timeout = stage_deadline.cap(2.0)
        if rec_timeout <= 0.1:
            return None

        if run_cmd_fn is not None:
            out_text = run_cmd_fn(argv, rec_timeout)
        else:
            try:
                proc = subprocess.run(
                    argv,
                    capture_output=True,
                    text=True,
                    timeout=rec_timeout,
                    check=False,
                )
                out_text = proc.stdout if proc.returncode == 0 else ""
            except (subprocess.TimeoutExpired, OSError):
                out_text = ""

        rec_title, rec_artist = _parse_shazam_json(out_text or "")
        if not rec_title:
            return None

        lookup_timeout = min(2.0, max(stage_deadline.remaining(), deadline.cap(2.0)))
        if lookup_timeout <= 0.1:
            return None

        q = f"{rec_artist} {rec_title}".strip() if rec_artist else rec_title
        url = f"https://lrclib.net/api/search?q={urllib.parse.quote(q)}"
        data = http_get(url, lookup_timeout)
        if not isinstance(data, list):
            return None

        best_item: Optional[Dict[str, Any]] = None
        best_score = -1.0
        for item in data:
            sc = score_lrclib_candidate(
                item,
                query_title=rec_title,
                query_artist=rec_artist,
                track_length=track_length,
                is_loop_tagged=detect_loop_or_amv_tags(raw_title, raw_artist),
            )
            if sc > best_score:
                best_score = sc
                best_item = item

        if best_item is None:
            return None

        synced, lines = _extract_lines_from_lrclib_item(best_item)
        if not lines:
            return None

        return _build_lyrics_result(
            source="shazam_lyrics",
            stage=5,
            synced=synced,
            lines=lines,
            matched_title=str(best_item.get("trackName") or rec_title),
            matched_artist=str(best_item.get("artistName") or rec_artist),
            matched_duration=float(best_item.get("duration") or 0.0),
            raw_title=raw_title or rec_title,
            raw_artist=raw_artist or rec_artist,
            track_length=track_length,
            position=position,
            asr_cue=asr_cue,
        )
    finally:
        if tmp_wav:
            try:
                os.unlink(tmp_wav)
            except OSError:
                pass


# ---------------------------------------------------------------------------
# Master ordered Stages 1a / 2 -> 5 resolver
# ---------------------------------------------------------------------------

def resolve_fallback(
    title: str = "",
    artist: str = "",
    length: float = 0.0,
    position: float = 0.0,
    dbus_name: str = "",
    url: str = "",
    art_url: str = "",
    track_id: str = "",
    embedded_lyrics: str = "",
    asr_cue: str = "",
    enable_shazam: bool = False,
    shazam_cmd: str = "",
    mpv_socket: str = "",
    browser_bridge: str = "",
    timeout: float = 8.0,
    http_get: HttpGetFn = default_http_get_json,
    mpv_search_dirs: Optional[Sequence[Path]] = None,
    proc_dir: Optional[Path] = Path("/proc"),
    rox_data_dir: Optional[Path] = None,
    ffprobe_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
    ytdlp_run_fn: Optional[Callable[[List[str], float, Path], None]] = None,
    shazam_capture_fn: Optional[Callable[[str, str, float], bool]] = None,
    shazam_run_fn: Optional[Callable[[List[str], float], Optional[str]]] = None,
) -> Dict[str, Any]:
    """Run Stage 1a (local) -> Stage 2 -> Stage 3 -> Stage 4 -> Stage 5, stopping at first hit."""
    deadline = Deadline(timeout)

    # Stage 1a: Instant offline local lyrics (MPRIS embedded, rox .lrc/DB, local file://)
    stage1a = resolve_stage1a_local_lyrics(
        title=title,
        artist=artist,
        length=length,
        position=position,
        dbus_name=dbus_name,
        url=url,
        art_url=art_url,
        track_id=track_id,
        embedded_lyrics=embedded_lyrics,
        asr_cue=asr_cue,
        rox_data_dir=rox_data_dir,
        ffprobe_run_fn=ffprobe_run_fn,
    )
    if stage1a:
        return stage1a

    # Stage 2: Video captions (mpv IPC/local subs, YouTube yt-dlp subs, explicit browser bridge)
    stage2 = resolve_stage2_video_captions(
        dbus_name=dbus_name,
        mpv_socket=mpv_socket,
        browser_bridge=browser_bridge,
        deadline=deadline,
        url=url,
        title=title,
        artist=artist,
        track_length=length,
        mpv_search_dirs=mpv_search_dirs,
        proc_dir=proc_dir,
        ytdlp_run_fn=ytdlp_run_fn,
        ffmpeg_run_fn=ffprobe_run_fn,
    )
    if stage2:
        return stage2

    # Stage 3: Strict artist+title unsynced/plain lyrics (LRCLIB + lyrics.ovh)
    if not deadline.expired():
        stage3 = resolve_stage3_plain_lyrics(
            title=title,
            artist=artist,
            track_length=length,
            position=position,
            asr_cue=asr_cue,
            deadline=deadline,
            http_get=http_get,
        )
        if stage3:
            return stage3

    # Stage 4: Fuzzy/loose search stripping AMV/remix/edit/loop tags & extracting Artist - Title
    if not deadline.expired():
        stage4 = resolve_stage4_fuzzy_lyrics(
            title=title,
            artist=artist,
            track_length=length,
            position=position,
            asr_cue=asr_cue,
            deadline=deadline,
            http_get=http_get,
        )
        if stage4:
            return stage4

    # Stage 5: Optional short Shazam-style audio fingerprint lookup
    if enable_shazam and not deadline.expired():
        stage5 = resolve_stage5_shazam(
            enable_shazam=enable_shazam,
            shazam_cmd=shazam_cmd,
            raw_title=title,
            raw_artist=artist,
            track_length=length,
            position=position,
            asr_cue=asr_cue,
            deadline=deadline,
            http_get=http_get,
            capture_fn=shazam_capture_fn,
            run_cmd_fn=shazam_run_fn,
        )
        if stage5:
            return stage5

    return _empty_result()


def check_capabilities(shazam_cmd: str = "") -> Dict[str, Any]:
    resolved_shazam = find_shazam_cmd(shazam_cmd)
    return {
        "shazamAvailable": bool(resolved_shazam),
        "shazamCmd": resolved_shazam,
        "mpvInstalled": bool(shutil.which("mpv")),
        "parecInstalled": bool(shutil.which("parec")),
        "ytdlpInstalled": bool(shutil.which("yt-dlp")),
        "ffprobeInstalled": bool(shutil.which("ffprobe")),
    }


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Live Captions multi-stage fallback resolver")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="Report available local fallback tools as JSON")
    mode.add_argument("--local-only", action="store_true", help="Run Stage 1a offline local lyrics check (<50ms)")
    mode.add_argument("--resolve", action="store_true", help="Run ordered Stage 1a / 2-5 fallback lookup")
    mode.add_argument("--mpv-stream", action="store_true", help="Stream live sub-text events from mpv IPC")
    mode.add_argument("--align", action="store_true", help="Align lines JSON against an ASR cue")

    parser.add_argument("--title", default="", help="Track title")
    parser.add_argument("--artist", default="", help="Track artist")
    parser.add_argument("--length", type=float, default=0.0, help="Track duration in seconds")
    parser.add_argument("--position", type=float, default=0.0, help="Current playback position in seconds")
    parser.add_argument("--dbus-name", default="", help="MPRIS D-Bus name")
    parser.add_argument("--url", default="", help="MPRIS xesam:url (file:// or https://...)")
    parser.add_argument("--art-url", default="", help="MPRIS mpris:artUrl")
    parser.add_argument("--track-id", default="", help="MPRIS mpris:trackid")
    parser.add_argument("--embedded-lyrics", default="", help="MPRIS xesam:asText / xesam:lyrics")
    parser.add_argument("--asr-cue", default="", help="Recent ASR text cue for timing auto-offset")
    parser.add_argument("--enable-shazam", action="store_true", help="Enable Stage 5 audio fingerprint lookup")
    parser.add_argument("--shazam-cmd", default="", help="Optional Shazam-compatible CLI path (default: songrec)")
    parser.add_argument("--mpv-socket", default="", help="Explicit mpv IPC socket path")
    parser.add_argument("--browser-bridge", default="", help="Explicit local browser caption bridge path")
    parser.add_argument("--timeout", type=float, default=8.0, help="Overall resolver timeout in seconds")

    # --mpv-stream options
    parser.add_argument("--socket", default="", help="mpv IPC Unix socket path for --mpv-stream")
    parser.add_argument("--select-sid", type=int, default=0, help="Optional subtitle track id to select")

    # --align options
    parser.add_argument("--duration", type=float, default=0.0, help="Duration in seconds for --align")
    parser.add_argument("--lines-json", default="", help="JSON array of {time, text} objects (or stdin)")
    parser.add_argument("--is-loop", action="store_true", help="Treat track as looped for --align")

    args = parser.parse_args(argv)

    if args.check:
        _emit(check_capabilities(shazam_cmd=args.shazam_cmd))
        return 0

    if args.local_only:
        hit = resolve_stage1a_local_lyrics(
            title=args.title,
            artist=args.artist,
            length=args.length,
            position=args.position,
            dbus_name=args.dbus_name,
            url=args.url,
            art_url=args.art_url,
            track_id=args.track_id,
            embedded_lyrics=args.embedded_lyrics,
            asr_cue=args.asr_cue,
        )
        _emit(hit or _empty_result())
        return 0

    if args.mpv_stream:
        return run_mpv_stream(args.socket, select_sid=args.select_sid or None)

    if args.align:
        raw_lines = args.lines_json.strip()
        if not raw_lines:
            try:
                raw_lines = sys.stdin.read().strip()
            except OSError:
                raw_lines = "[]"
        try:
            parsed_lines = json.loads(raw_lines) if raw_lines else []
        except json.JSONDecodeError:
            parsed_lines = []
        if not isinstance(parsed_lines, list):
            parsed_lines = []
        res = align_lines_with_cue(
            parsed_lines,
            current_pos=args.position,
            duration=args.duration or args.length,
            asr_cue=args.asr_cue,
            is_loop=args.is_loop,
        )
        _emit(res)
        return 0

    result = resolve_fallback(
        title=args.title,
        artist=args.artist,
        length=args.length,
        position=args.position,
        dbus_name=args.dbus_name,
        url=args.url,
        art_url=args.art_url,
        track_id=args.track_id,
        embedded_lyrics=args.embedded_lyrics,
        asr_cue=args.asr_cue,
        enable_shazam=args.enable_shazam,
        shazam_cmd=args.shazam_cmd,
        mpv_socket=args.mpv_socket,
        browser_bridge=args.browser_bridge,
        timeout=args.timeout,
    )
    _emit(result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
