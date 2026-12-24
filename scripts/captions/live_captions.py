#!/usr/bin/env python3
"""Headless Live Captions streaming helper powered by livecaptions' libaprilasr.

Usage:
  live_captions.py --check
  live_captions.py --source desktop|mic [--model PATH] [--uppercase] [--filter-profanity]

Emits newline-delimited JSON events to stdout and tears down cleanly on SIGTERM/SIGINT
or EOF on stdin so zero audio/ASR processes linger when the overlay is unpinned.
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.util
import json
import math
import os
import re
import select
import shutil
import signal
import stat
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Callable, Dict, List, Optional, Tuple


APRIL_VERSION = 1
APRIL_RESULT_UNKNOWN = 0
APRIL_RESULT_RECOGNITION_PARTIAL = 1
APRIL_RESULT_RECOGNITION_FINAL = 2
APRIL_RESULT_ERROR_CANT_KEEP_UP = 3
APRIL_RESULT_SILENCE = 4
APRIL_TOKEN_FLAG_WORD_BOUNDARY_BIT = 0x00000001
APRIL_TOKEN_FLAG_SENTENCE_END_BIT = 0x00000002
APRIL_CONFIG_FLAG_ASYNC_RT_BIT = 0x00000001

PR_SET_PDEATHSIG = 1

DEFAULT_MODEL_DIRS = (
    Path("/usr/share/LiveCaptions/models"),
    Path("/usr/local/share/LiveCaptions/models"),
)

DEFAULT_LIBRARY_CANDIDATES = (
    "/usr/lib/libaprilasr.so",
    "/usr/lib/libaprilasr.so.2023",
    "/usr/lib64/libaprilasr.so",
    "/usr/local/lib/libaprilasr.so",
)

# Light built-in word mask when filter-profanity is enabled.
_PROFANITY_RE = re.compile(
    r"\b(fuck(?:ing|ed|er|ers|s)?|shit(?:ty|ting|s)?|bitch(?:es|ing)?|asshole(?:s)?|bastard(?:s)?|cunt(?:s)?|dick(?:s)?|piss(?:ed|ing)?)\b",
    re.IGNORECASE,
)

# Sentence-casing patterns (April English models emit ALL-CAPS tokens natively).
_SENTENCE_START_RE = re.compile(r"^([^\w]*)(\w)")
_SENTENCE_END_NEXT_RE = re.compile(r"([.!?]+[\"'”’)\]]*\s+[\"'“‘(\[\-—]*)(\w)")
_ENDS_WITH_SENTENCE_PUNCT_RE = re.compile(r"[.!?]+[\"'”’)\]]*$")
_PRONOUN_I_RE = re.compile(
    r"(?<!\w)(?<!\w')(?<!\w’)i(?=(?:['’](?:m|ve|ll|d))?(?!\w)(?!['’]\w))"
)


def _emit(
    payload: Dict[str, object],
    lock: Optional[threading.Lock] = None,
    on_broken_pipe: Optional[Callable[[], None]] = None,
) -> bool:
    line = json.dumps(payload, ensure_ascii=False)
    try:
        if lock is not None:
            with lock:
                sys.stdout.write(line + "\n")
                sys.stdout.flush()
        else:
            sys.stdout.write(line + "\n")
            sys.stdout.flush()
        return True
    except (BrokenPipeError, OSError):
        if on_broken_pipe is not None:
            on_broken_pipe()
        return False


def _set_parent_death_signal(sig: int = signal.SIGTERM) -> bool:
    """Ask the Linux kernel to deliver `sig` if our parent process dies."""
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
    """Return True if fd is an open pipe/socket we can watch for parent EOF."""
    try:
        mode = os.fstat(fd).st_mode
    except OSError:
        return False
    if not (stat.S_ISFIFO(mode) or stat.S_ISSOCK(mode)):
        return False
    try:
        # Ignore pipes that are already closed/readable at startup (e.g. non-interactive launchers).
        readable, _, _ = select.select([fd], [], [], 0)
        return not bool(readable)
    except (OSError, ValueError):
        return False


def get_model_search_dirs(home: Optional[Path] = None, xdg_data_home: Optional[str] = None) -> List[Path]:
    dirs: List[Path] = []
    data_dir = Path(xdg_data_home) if xdg_data_home else ((home or Path.home()) / ".local" / "share")
    dirs.append(data_dir / "LiveCaptions" / "models")
    dirs.extend(DEFAULT_MODEL_DIRS)
    return dirs


def find_models(search_dirs: Optional[List[Path]] = None, gsettings_active: Optional[str] = None) -> List[Dict[str, str]]:
    dirs = search_dirs if search_dirs is not None else get_model_search_dirs(
        xdg_data_home=os.environ.get("XDG_DATA_HOME")
    )
    seen = set()
    models: List[Dict[str, str]] = []

    def add_model(p: Path) -> None:
        try:
            resolved = str(p.resolve())
        except OSError:
            resolved = str(p)
        if resolved in seen or not p.is_file():
            return
        seen.add(resolved)
        models.append({"path": resolved, "name": p.stem})

    if gsettings_active:
        candidate = Path(gsettings_active)
        if candidate.is_file():
            add_model(candidate)

    for directory in dirs:
        if not directory.is_dir():
            continue
        try:
            for item in sorted(directory.glob("*.april")):
                add_model(item)
        except OSError:
            continue

    return models


def find_april_library(candidates: Tuple[str, ...] = DEFAULT_LIBRARY_CANDIDATES) -> str:
    env_override = os.environ.get("QSCROW_LIVECAPTIONS_LIB", "").strip()
    if env_override:
        return env_override if Path(env_override).is_file() else ""
    for candidate in candidates:
        if Path(candidate).is_file():
            return candidate
    found = ctypes.util.find_library("aprilasr")
    return found or ""


def find_livecaptions_binary() -> str:
    env_override = os.environ.get("QSCROW_LIVECAPTIONS_BIN", "").strip()
    if env_override:
        return env_override if os.access(env_override, os.X_OK) else ""
    return shutil.which("livecaptions") or ""


def find_capture_tool() -> str:
    return shutil.which("parec") or ""


def check_dependencies(
    binary: Optional[str] = None,
    library: Optional[str] = None,
    capture_tool: Optional[str] = None,
    models: Optional[List[Dict[str, str]]] = None,
) -> Dict[str, object]:
    if os.environ.get("QSCROW_LIVECAPTIONS_SIMULATE_MISSING") == "1":
        return {
            "installed": False,
            "binary": "",
            "library": "",
            "captureTool": find_capture_tool(),
            "models": [],
            "missing": ["livecaptions", "libaprilasr", "model"],
        }

    bin_path = find_livecaptions_binary() if binary is None else binary
    lib_path = find_april_library() if library is None else library
    cap_path = find_capture_tool() if capture_tool is None else capture_tool
    found_models = find_models() if models is None else models

    missing: List[str] = []
    if not bin_path:
        missing.append("livecaptions")
    if not lib_path:
        missing.append("libaprilasr")
    if not found_models:
        missing.append("model")
    if not cap_path:
        missing.append("parec")

    return {
        "installed": len(missing) == 0,
        "binary": bin_path,
        "library": lib_path,
        "captureTool": cap_path,
        "models": found_models,
        "missing": missing,
    }


def apply_sentence_case(
    text: str,
    capitalize_start: bool = True,
    is_english: bool = True,
) -> str:
    """Convert raw ASR text (often ALL CAPS from April models) into clean sentence case."""
    lowered = text.lower()
    if capitalize_start:
        lowered = _SENTENCE_START_RE.sub(lambda m: m.group(1) + m.group(2).upper(), lowered, count=1)
    lowered = _SENTENCE_END_NEXT_RE.sub(lambda m: m.group(1) + m.group(2).upper(), lowered)
    if is_english:
        lowered = _PRONOUN_I_RE.sub("I", lowered)
    return lowered


def format_caption_text(
    text: str,
    uppercase: bool = False,
    filter_profanity: bool = False,
    capitalize_start: bool = True,
    is_english: bool = True,
) -> str:
    cleaned = re.sub(r"\s+", " ", text or "").strip()
    if not cleaned:
        return ""
    if uppercase:
        cleaned = cleaned.upper()
    else:
        cleaned = apply_sentence_case(
            cleaned,
            capitalize_start=capitalize_start,
            is_english=is_english,
        )
    if filter_profanity:
        cleaned = _PROFANITY_RE.sub(lambda m: m.group(0)[0] + "*" * max(1, len(m.group(0)) - 1), cleaned)
    return cleaned


class CaptionFormatter:
    """Tracks sentence boundaries across streaming partial, final, and silence events."""

    def __init__(
        self,
        uppercase: bool = False,
        filter_profanity: bool = False,
        is_english: bool = True,
    ) -> None:
        self.uppercase = uppercase
        self.filter_profanity = filter_profanity
        self.is_english = is_english
        self.next_starts_sentence = True
        self._lock = threading.Lock()

    def format_partial(self, text: str) -> str:
        with self._lock:
            cap_start = self.next_starts_sentence
        return format_caption_text(
            text,
            uppercase=self.uppercase,
            filter_profanity=self.filter_profanity,
            capitalize_start=cap_start,
            is_english=self.is_english,
        )

    def format_final(self, text: str, ended_sentence: Optional[bool] = None) -> str:
        with self._lock:
            formatted = format_caption_text(
                text,
                uppercase=self.uppercase,
                filter_profanity=self.filter_profanity,
                capitalize_start=self.next_starts_sentence,
                is_english=self.is_english,
            )
            if formatted:
                punct_ended = bool(_ENDS_WITH_SENTENCE_PUNCT_RE.search(formatted))
                if ended_sentence is None:
                    self.next_starts_sentence = punct_ended
                else:
                    self.next_starts_sentence = bool(ended_sentence) or punct_ended
            return formatted

    def on_silence(self) -> None:
        with self._lock:
            self.next_starts_sentence = True


def compute_pcm16_level(raw: bytes) -> Tuple[float, bool]:
    """Return (normalized_level_0_to_1, has_signal) for a PCM16LE buffer."""
    sample_count = len(raw) // 2
    if sample_count <= 0:
        return 0.0, False
    samples = struct.unpack(f"<{sample_count}h", raw[: sample_count * 2])
    sum_sq = 0.0
    has_signal = False
    for s in samples:
        if s > 16 or s < -16:
            has_signal = True
        sum_sq += s * s
    rms = math.sqrt(sum_sq / sample_count) / 32768.0
    # Logarithmic scaling so normal speech maps nicely into 0.15..0.95
    level = min(1.0, max(0.0, math.log1p(rms * 28.0) / math.log1p(28.0)))
    return level, has_signal


class AprilToken(ctypes.Structure):
    _fields_ = [
        ("token", ctypes.c_char_p),
        ("logprob", ctypes.c_float),
        ("flags", ctypes.c_int),
        ("time_ms", ctypes.c_size_t),
        ("reserved", ctypes.c_void_p),
    ]


class AprilSpeakerID(ctypes.Structure):
    _fields_ = [("data", ctypes.c_uint8 * 16)]


APRIL_HANDLER = ctypes.CFUNCTYPE(
    None,
    ctypes.c_void_p,
    ctypes.c_int,
    ctypes.c_size_t,
    ctypes.POINTER(AprilToken),
)


class AprilConfig(ctypes.Structure):
    _fields_ = [
        ("speaker", AprilSpeakerID),
        ("handler", APRIL_HANDLER),
        ("userdata", ctypes.c_void_p),
        ("flags", ctypes.c_int),
    ]


def _load_april_lib(lib_path: str) -> ctypes.CDLL:
    lib = ctypes.CDLL(lib_path)
    lib.aam_api_init.argtypes = [ctypes.c_int]
    lib.aam_api_init.restype = None
    lib.aam_create_model.argtypes = [ctypes.c_char_p]
    lib.aam_create_model.restype = ctypes.c_void_p
    lib.aam_get_name.argtypes = [ctypes.c_void_p]
    lib.aam_get_name.restype = ctypes.c_char_p
    lib.aam_get_description.argtypes = [ctypes.c_void_p]
    lib.aam_get_description.restype = ctypes.c_char_p
    lib.aam_get_language.argtypes = [ctypes.c_void_p]
    lib.aam_get_language.restype = ctypes.c_char_p
    lib.aam_get_sample_rate.argtypes = [ctypes.c_void_p]
    lib.aam_get_sample_rate.restype = ctypes.c_size_t
    lib.aam_free.argtypes = [ctypes.c_void_p]
    lib.aam_free.restype = None
    lib.aas_create_session.argtypes = [ctypes.c_void_p, AprilConfig]
    lib.aas_create_session.restype = ctypes.c_void_p
    lib.aas_feed_pcm16.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int16), ctypes.c_size_t]
    lib.aas_feed_pcm16.restype = None
    lib.aas_flush.argtypes = [ctypes.c_void_p]
    lib.aas_flush.restype = None
    lib.aas_free.argtypes = [ctypes.c_void_p]
    lib.aas_free.restype = None
    return lib


def run_stream(args: argparse.Namespace) -> int:
    diag = check_dependencies()
    if not diag["installed"]:
        _emit({"type": "missing", "missing": diag["missing"]})
        return 2

    models = diag["models"]
    assert isinstance(models, list)
    model_path = args.model.strip() if args.model else ""
    if model_path:
        if not Path(model_path).is_file():
            model_path = models[0]["path"]
    else:
        model_path = models[0]["path"]

    lib_path = str(diag["library"])
    cap_tool = str(diag["captureTool"])

    emit_lock = threading.Lock()
    stop_event = threading.Event()
    wake_r, wake_w = os.pipe()
    os.set_blocking(wake_r, False)
    os.set_blocking(wake_w, False)

    def request_stop() -> None:
        if stop_event.is_set():
            return
        stop_event.set()
        try:
            os.write(wake_w, b"\x01")
        except OSError:
            pass

    def handle_signal(signum: int, _frame: object) -> None:
        request_stop()

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)
    _set_parent_death_signal(signal.SIGTERM)

    lib = _load_april_lib(lib_path)
    lib.aam_api_init(APRIL_VERSION)
    model = lib.aam_create_model(model_path.encode("utf-8"))
    if not model:
        _emit({"type": "error", "message": f"Failed to load ASR model: {model_path}"}, emit_lock, request_stop)
        for fd in (wake_r, wake_w):
            try:
                os.close(fd)
            except OSError:
                pass
        return 1

    session = None
    parec_proc: Optional[subprocess.Popen] = None

    try:
        model_name = (lib.aam_get_name(model) or b"April ASR").decode("utf-8", errors="replace")
        model_lang = (lib.aam_get_language(model) or b"en").decode("utf-8", errors="replace")
        sample_rate = int(lib.aam_get_sample_rate(model) or 16000)
        formatter = CaptionFormatter(
            uppercase=args.uppercase,
            filter_profanity=args.filter_profanity,
            is_english=model_lang.lower().startswith("en"),
        )

        @APRIL_HANDLER
        def on_result(_userdata: object, result_type: int, count: int, tokens: object) -> None:
            if stop_event.is_set():
                return
            if result_type in (APRIL_RESULT_RECOGNITION_PARTIAL, APRIL_RESULT_RECOGNITION_FINAL):
                parts: List[str] = []
                last_flags = 0
                if count and tokens:
                    for idx in range(count):
                        tok = tokens[idx].token
                        if tok:
                            decoded = tok.decode("utf-8", errors="replace")
                            parts.append(decoded)
                            if decoded.strip():
                                last_flags = int(tokens[idx].flags)
                raw_text = "".join(parts)
                if result_type == APRIL_RESULT_RECOGNITION_FINAL:
                    ended_sentence = bool(last_flags & APRIL_TOKEN_FLAG_SENTENCE_END_BIT)
                    text = formatter.format_final(raw_text, ended_sentence=ended_sentence)
                    if text:
                        _emit({"type": "final", "text": text}, emit_lock, request_stop)
                else:
                    text = formatter.format_partial(raw_text)
                    _emit({"type": "partial", "text": text}, emit_lock, request_stop)
            elif result_type == APRIL_RESULT_ERROR_CANT_KEEP_UP:
                _emit({"type": "slow"}, emit_lock, request_stop)
            elif result_type == APRIL_RESULT_SILENCE:
                formatter.on_silence()
                _emit({"type": "silence"}, emit_lock, request_stop)

        cfg = AprilConfig()
        cfg.handler = on_result
        cfg.userdata = None
        cfg.flags = APRIL_CONFIG_FLAG_ASYNC_RT_BIT

        session = lib.aas_create_session(model, cfg)
        if not session:
            _emit({"type": "error", "message": "Failed to create April ASR session"}, emit_lock, request_stop)
            return 1

        device = "@DEFAULT_SOURCE@" if args.source == "mic" else "@DEFAULT_MONITOR@"
        parec_cmd = [
            cap_tool,
            "-d",
            device,
            "--format=s16le",
            f"--rate={sample_rate}",
            "--channels=1",
            "--latency-msec=80",
            "--process-time-msec=40",
        ]
        parec_proc = subprocess.Popen(
            parec_cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            bufsize=0,
        )

        if not _emit(
            {
                "type": "ready",
                "modelName": model_name,
                "modelPath": model_path,
                "language": model_lang,
                "sampleRate": sample_rate,
                "source": args.source,
            },
            emit_lock,
            request_stop,
        ):
            return 0

        # ~80ms per chunk (sample_rate * 0.08 samples * 2 bytes)
        chunk_samples = max(320, int(sample_rate * 0.08))
        chunk_bytes = chunk_samples * 2
        silence_samples = 0
        flushed_silence = False
        last_level_emit = 0.0
        remainder = b""

        assert parec_proc.stdout is not None
        stdout_fd = parec_proc.stdout.fileno()
        watch_fds = [stdout_fd, wake_r]
        stdin_fd: Optional[int] = None
        try:
            cand_stdin_fd = sys.stdin.fileno()
            if _should_watch_stdin(cand_stdin_fd):
                stdin_fd = cand_stdin_fd
                watch_fds.append(stdin_fd)
        except (OSError, ValueError, AttributeError):
            stdin_fd = None

        while not stop_event.is_set():
            try:
                readable, _, _ = select.select(watch_fds, [], [])
            except InterruptedError:
                continue
            except (OSError, ValueError):
                break

            if stop_event.is_set() or wake_r in readable:
                break

            if stdin_fd is not None and stdin_fd in readable:
                try:
                    stdin_chunk = os.read(stdin_fd, 64)
                except InterruptedError:
                    continue
                except OSError:
                    request_stop()
                    break
                if not stdin_chunk:
                    request_stop()
                    break

            if stdout_fd not in readable:
                continue

            try:
                data = os.read(stdout_fd, chunk_bytes)
            except InterruptedError:
                continue
            except OSError:
                break

            if not data:
                break

            buf = remainder + data
            usable = (len(buf) // 2) * 2
            remainder = buf[usable:]
            if usable <= 0:
                continue

            pcm_bytes = buf[:usable]
            num_shorts = usable // 2
            level, has_signal = compute_pcm16_level(pcm_bytes)

            now = time.monotonic()
            if now - last_level_emit >= 0.12:
                last_level_emit = now
                if not _emit({"type": "level", "value": round(level, 3)}, emit_lock, request_stop):
                    break

            if has_signal:
                if flushed_silence:
                    formatter.on_silence()
                silence_samples = 0
                flushed_silence = False
                arr = (ctypes.c_int16 * num_shorts).from_buffer_copy(pcm_bytes)
                lib.aas_feed_pcm16(session, arr, num_shorts)
            else:
                silence_samples += num_shorts
                if silence_samples >= int(sample_rate * 1.5):
                    if not flushed_silence:
                        lib.aas_flush(session)
                        flushed_silence = True
                else:
                    arr = (ctypes.c_int16 * num_shorts).from_buffer_copy(pcm_bytes)
                    lib.aas_feed_pcm16(session, arr, num_shorts)

        if not stop_event.is_set() and parec_proc.poll() not in (None, 0):
            err_msg = ""
            if parec_proc.stderr is not None:
                try:
                    err_msg = parec_proc.stderr.read().decode("utf-8", errors="replace").strip()
                except OSError:
                    err_msg = ""
            _emit(
                {
                    "type": "error",
                    "message": err_msg or "Audio capture stream stopped unexpectedly",
                },
                emit_lock,
                request_stop,
            )
            return 1

        return 0
    finally:
        request_stop()
        if parec_proc is not None:
            try:
                if parec_proc.poll() is None:
                    parec_proc.terminate()
                    try:
                        parec_proc.wait(timeout=1.5)
                    except subprocess.TimeoutExpired:
                        parec_proc.kill()
                        parec_proc.wait(timeout=1.0)
            except OSError:
                pass
            for pipe in (parec_proc.stdout, parec_proc.stderr):
                if pipe is not None:
                    try:
                        pipe.close()
                    except OSError:
                        pass
        if session is not None:
            try:
                lib.aas_free(session)
            except Exception:
                pass
        if model:
            try:
                lib.aam_free(model)
            except Exception:
                pass
        for fd in (wake_r, wake_w):
            try:
                os.close(fd)
            except OSError:
                pass


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Headless Live Captions ASR helper")
    parser.add_argument("--check", action="store_true", help="Check livecaptions dependencies and exit")
    parser.add_argument("--source", choices=("desktop", "mic"), default="desktop", help="Audio input source")
    parser.add_argument("--model", default="", help="Optional path to .april model file")
    parser.add_argument("--uppercase", action="store_true", help="Display captions in uppercase")
    parser.add_argument("--filter-profanity", action="store_true", help="Mask profanity")
    args = parser.parse_args(argv)

    if args.check:
        _emit(check_dependencies())
        return 0

    return run_stream(args)


if __name__ == "__main__":
    sys.exit(main())
