#!/usr/bin/env python3
"""Rootless battery discharge & per-process CPU power report (inspired by pocket-dots battery-report).

Samples /sys/class/power_supply/BAT* and /proc/[0-9]*/stat over N seconds (default 2.0)
and prints a JSON report with real wattage discharge, estimated remaining hours, and top
power-hungry processes. Requires no root privileges and stops no processes.
"""

from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path


def _read_int(path: Path) -> int | None:
    try:
        return int(path.read_text().strip())
    except Exception:
        return None


def _read_str(path: Path) -> str:
    try:
        return path.read_text().strip()
    except Exception:
        return ""


def _find_battery() -> Path | None:
    ps = Path("/sys/class/power_supply")
    if not ps.is_dir():
        return None
    for d in sorted(ps.iterdir()):
        if d.name.startswith("BAT") or _read_str(d / "type") == "Battery":
            return d
    return None


def _sample_battery(bat: Path | None) -> dict:
    if not bat:
        return {"available": False}
    status = _read_str(bat / "status") or "Unknown"
    capacity = _read_int(bat / "capacity") or 0
    power_uw = _read_int(bat / "power_now")
    voltage_uv = _read_int(bat / "voltage_now")
    current_ua = _read_int(bat / "current_now")
    energy_uwh = _read_int(bat / "energy_now")
    charge_uah = _read_int(bat / "charge_now")

    watts = 0.0
    if power_uw is not None and power_uw > 0:
        watts = power_uw / 1_000_000.0
    elif current_ua is not None and voltage_uv is not None and current_ua > 0 and voltage_uv > 0:
        watts = (current_ua * voltage_uv) / 1e12

    energy_wh = 0.0
    if energy_uwh is not None and energy_uwh > 0:
        energy_wh = energy_uwh / 1_000_000.0
    elif charge_uah is not None and voltage_uv is not None and charge_uah > 0 and voltage_uv > 0:
        energy_wh = (charge_uah * voltage_uv) / 1e12

    hours_left = (energy_wh / watts) if (status == "Discharging" and watts > 0.2 and energy_wh > 0) else None
    return {
        "available": True,
        "name": bat.name,
        "status": status,
        "capacity": capacity,
        "watts": round(watts, 2),
        "energyWh": round(energy_wh, 2),
        "hoursLeft": round(hours_left, 2) if hours_left is not None else None,
    }


def _snap_procs() -> dict[int, tuple[str, int]]:
    snap: dict[int, tuple[str, int]] = {}
    my_pid = os.getpid()
    for p in Path("/proc").iterdir():
        if not p.name.isdigit():
            continue
        pid = int(p.name)
        if pid == my_pid:
            continue
        try:
            st = (p / "stat").read_text()
            lpar = st.find("(")
            rpar = st.rfind(")")
            if lpar < 0 or rpar <= lpar:
                continue
            comm = st[lpar + 1 : rpar]
            fields = st[rpar + 2 :].split()
            ticks = int(fields[11]) + int(fields[12])
            snap[pid] = (comm, ticks)
        except Exception:
            continue
    return snap


def main() -> int:
    duration = 2.0
    if len(sys.argv) > 1:
        try:
            duration = max(0.5, min(10.0, float(sys.argv[1])))
        except ValueError:
            duration = 2.0

    hz = os.sysconf(os.sysconf_names["SC_CLK_TCK"]) if hasattr(os, "sysconf") else 100
    bat = _find_battery()

    s1 = _snap_procs()
    b1 = _sample_battery(bat)
    t0 = time.monotonic()
    time.sleep(duration)
    elapsed = max(0.1, time.monotonic() - t0)
    s2 = _snap_procs()
    b2 = _sample_battery(bat)

    # Aggregate CPU% by process name so multi-process apps (firefox/electron) group cleanly
    by_name: dict[str, float] = {}
    for pid, (comm, t2) in s2.items():
        if pid in s1:
            dt = t2 - s1[pid][1]
            if dt > 0:
                pct = (dt / hz) / elapsed * 100.0
                by_name[comm] = by_name.get(comm, 0.0) + pct

    top = sorted(by_name.items(), key=lambda kv: kv[1], reverse=True)[:6]
    top_list = [{"name": name, "cpu": round(pct, 1)} for name, pct in top if pct >= 0.2]

    watts = b2.get("watts", 0.0)
    if b1.get("watts", 0.0) > 0 and watts > 0:
        watts = round((b1["watts"] + watts) / 2.0, 2)
    b2["watts"] = watts
    if b2.get("status") == "Discharging" and watts > 0.2 and b2.get("energyWh", 0) > 0:
        b2["hoursLeft"] = round(b2["energyWh"] / watts, 2)

    print(json.dumps({"battery": b2, "elapsedSec": round(elapsed, 1), "topProcesses": top_list}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
