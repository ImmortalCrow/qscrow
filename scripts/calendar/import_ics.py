#!/usr/bin/env python3
"""Import VEVENT entries from an .ics file into qscrow's calendar.json."""
import json
import os
import re
import sys
import tempfile
from datetime import datetime

DAY_MAP = {
    "SU": "Sun",
    "MO": "Mon",
    "TU": "Tue",
    "WE": "Wed",
    "TH": "Thu",
    "FR": "Fri",
    "SA": "Sat",
}
PY_WEEKDAY_TO_KEY = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]


def unfold_ics(text: str) -> list[str]:
    lines: list[str] = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw.startswith((" ", "\t")) and lines:
            lines[-1] += raw[1:]
        else:
            lines.append(raw)
    return lines


def unescape_ics(value: str) -> str:
    return (
        value.replace("\\n", "\n")
        .replace("\\N", "\n")
        .replace("\\,", ",")
        .replace("\\;", ";")
        .replace("\\\\", "\\")
        .strip()
    )


def parse_dt(raw: str):
    # Returns (iso_date, hhmm_or_none, weekday_key)
    val = raw.strip()
    m_dt = re.match(r"^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})", val)
    if m_dt:
        y, mo, d, h, mi = map(int, m_dt.groups())
        dt = datetime(y, mo, d, h, mi)
        return f"{y:04d}-{mo:02d}-{d:02d}", f"{h:02d}:{mi:02d}", PY_WEEKDAY_TO_KEY[dt.weekday()]
    m_d = re.match(r"^(\d{4})(\d{2})(\d{2})$", val)
    if m_d:
        y, mo, d = map(int, m_d.groups())
        dt = datetime(y, mo, d)
        return f"{y:04d}-{mo:02d}-{d:02d}", None, PY_WEEKDAY_TO_KEY[dt.weekday()]
    return None, None, None


def parse_ics(path: str):
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        lines = unfold_ics(f.read())

    events = []
    cur = None
    for line in lines:
        if line == "BEGIN:VEVENT":
            cur = {}
            continue
        if line == "END:VEVENT":
            if cur is not None:
                events.append(cur)
                cur = None
            continue
        if cur is None or ":" not in line:
            continue
        left, val = line.split(":", 1)
        key = left.split(";", 1)[0].upper()
        cur[key] = val

    dated: dict[str, list[dict]] = {}
    weekly: dict[str, list[dict]] = {}
    imported = 0

    for ev in events:
        title = unescape_ics(ev.get("SUMMARY", "")).strip()
        if not title:
            continue
        desc = unescape_ics(ev.get("DESCRIPTION", "") or ev.get("LOCATION", "")).strip()
        start_date, start_hm, start_wd = parse_dt(ev.get("DTSTART", ""))
        if not start_date:
            continue
        _, end_hm, _ = parse_dt(ev.get("DTEND", ""))

        if start_hm is None:
            start_str, end_str = "00:00", "23:59"
        else:
            start_str = start_hm
            if end_hm and end_hm != start_hm:
                end_str = end_hm
            else:
                sh, sm = map(int, start_hm.split(":"))
                eh = min(23, sh + 1)
                end_str = f"{eh:02d}:{sm:02d}"

        entry = {
            "title": title,
            "description": desc,
            "start": start_str,
            "end": end_str,
        }

        rrule = ev.get("RRULE", "").upper()
        if "FREQ=WEEKLY" in rrule:
            byday_m = re.search(r"BYDAY=([A-Z,]+)", rrule)
            days = []
            if byday_m:
                for token in byday_m.group(1).split(","):
                    code = token[-2:]
                    if code in DAY_MAP:
                        days.append(DAY_MAP[code])
            if not days and start_wd:
                days = [start_wd]
            for dkey in days:
                weekly.setdefault(dkey, []).append(dict(entry))
                imported += 1
        else:
            dated.setdefault(start_date, []).append(entry)
            imported += 1

    return dated, weekly, imported


def merge_into_calendar(ics_path: str, cal_path: str) -> int:
    dated, weekly, imported = parse_ics(ics_path)
    existing = {}
    if os.path.exists(cal_path):
        try:
            with open(cal_path, "r", encoding="utf-8") as f:
                loaded = json.load(f)
                if isinstance(loaded, dict):
                    existing = loaded
        except Exception:
            existing = {}

    def _sig(ev: dict):
        return (ev.get("title", ""), ev.get("start", ""), ev.get("end", ""))

    for dkey, evs in dated.items():
        bucket = existing.get(dkey)
        if not isinstance(bucket, list):
            bucket = []
        seen = {_sig(e) for e in bucket if isinstance(e, dict)}
        for ev in evs:
            if _sig(ev) not in seen:
                bucket.append(ev)
                seen.add(_sig(ev))
        existing[dkey] = bucket

    if weekly:
        w_existing = existing.get("weekly")
        if not isinstance(w_existing, dict):
            w_existing = {}
        for dkey, evs in weekly.items():
            bucket = w_existing.get(dkey)
            if not isinstance(bucket, list):
                bucket = []
            seen = {_sig(e) for e in bucket if isinstance(e, dict)}
            for ev in evs:
                if _sig(ev) not in seen:
                    bucket.append(ev)
                    seen.add(_sig(ev))
            w_existing[dkey] = bucket
        existing["weekly"] = w_existing

    os.makedirs(os.path.dirname(os.path.abspath(cal_path)), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(cal_path)), suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(existing, f, indent=2, ensure_ascii=False)
            f.write("\n")
        os.replace(tmp, cal_path)
    except Exception:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise

    return imported


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: import_ics.py <ics_path> <calendar_json_path>", file=sys.stderr)
        sys.exit(2)
    count = merge_into_calendar(sys.argv[1], sys.argv[2])
    print(json.dumps({"imported": count}))
