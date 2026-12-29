#!/usr/bin/env python3
import ctypes
import datetime
import fcntl
import json
import os
import signal
import subprocess
import sys
import time

PR_SET_PDEATHSIG = 1
MAX_TICK_DELTA_SECS = 6.0


def _set_parent_death_signal(sig: int = signal.SIGTERM) -> None:
    if not sys.platform.startswith("linux"):
        return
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
        libc.prctl(PR_SET_PDEATHSIG, sig, 0, 0, 0)
    except Exception:
        pass


def get_btime():
    try:
        with open("/proc/stat", "r") as f:
            for line in f:
                if line.startswith("btime"):
                    return int(line.split()[1])
    except Exception:
        pass
    return int(time.time())


def is_locked():
    lock_comms = {"hyprlock", "gtklock", "swaylock"}
    try:
        for pid in os.listdir("/proc"):
            if pid.isdigit():
                try:
                    with open(f"/proc/{pid}/comm", "r") as f:
                        comm = f.read().strip()
                        if comm in lock_comms:
                            return True
                except Exception:
                    pass
    except Exception:
        pass
    return False


def get_active_window_class():
    try:
        out = subprocess.check_output(
            ["hyprctl", "activewindow", "-j"],
            stderr=subprocess.DEVNULL,
            timeout=1.5,
        ).decode("utf-8")
        data = json.loads(out)
        return data.get("class", "").strip()
    except Exception:
        return ""


def _fresh_state(btime: int, today: str) -> dict:
    return {
        "btime": btime,
        "date": today,
        "total_screentime": 0,
        "total_uptime": 0,
        "apps": {},
        "hourly_usage": {str(i): 0 for i in range(24)},
    }


def _atomic_write(cache_path: str, data: dict) -> None:
    temp_path = f"{cache_path}.{os.getpid()}.tmp"
    try:
        with open(temp_path, "w") as f:
            json.dump(data, f, indent=2)
        os.replace(temp_path, cache_path)
    except Exception:
        try:
            if os.path.exists(temp_path):
                os.unlink(temp_path)
        except OSError:
            pass


def main():
    _set_parent_death_signal(signal.SIGTERM)
    stop_requested = False

    def _handle_stop(_signum, _frame):
        nonlocal stop_requested
        stop_requested = True

    signal.signal(signal.SIGTERM, _handle_stop)
    signal.signal(signal.SIGINT, _handle_stop)

    cache_dir = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    os.makedirs(cache_dir, exist_ok=True)
    cache_path = os.path.join(cache_dir, "screentime.json")
    lock_path = os.path.join(cache_dir, "screentime.lock")

    # Single-instance guard with brief retry for rapid lock -> unlock restarts.
    lock_fd = open(lock_path, "w")
    acquired = False
    for _ in range(15):
        try:
            fcntl.flock(lock_fd.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            acquired = True
            break
        except OSError:
            if stop_requested:
                break
            time.sleep(0.1)
    if not acquired:
        lock_fd.close()
        sys.exit(0)

    btime = get_btime()
    today = datetime.date.today().isoformat()
    data = _fresh_state(btime, today)

    # Persist strictly by calendar date (NOT /proc/stat btime, which drifts on suspend/NTP).
    if os.path.exists(cache_path):
        try:
            with open(cache_path, "r") as f:
                loaded = json.load(f)
                if loaded.get("date") == today:
                    data = loaded
                    data["btime"] = btime
                    data["date"] = today
                    if "hourly_usage" not in data or not isinstance(data["hourly_usage"], dict):
                        data["hourly_usage"] = {str(i): 0 for i in range(24)}
                    else:
                        for i in range(24):
                            if str(i) not in data["hourly_usage"]:
                                data["hourly_usage"][str(i)] = 0
        except Exception:
            pass

    _atomic_write(cache_path, data)
    last_tick = time.monotonic()
    frac_secs = 0.0

    try:
        while not stop_requested:
            for _ in range(20):
                if stop_requested:
                    break
                time.sleep(0.1)

            now_mono = time.monotonic()
            dt = max(0.0, min(MAX_TICK_DELTA_SECS, now_mono - last_tick))
            last_tick = now_mono

            now_date = datetime.date.today().isoformat()
            if data.get("date") != now_date:
                data = _fresh_state(get_btime(), now_date)
                frac_secs = 0.0

            try:
                with open("/proc/uptime", "r") as f:
                    data["total_uptime"] = int(float(f.read().split()[0]))
            except Exception:
                pass

            if not is_locked() and dt > 0.0:
                frac_secs += dt
                whole = int(frac_secs)
                if whole > 0:
                    frac_secs -= whole
                    active_class = get_active_window_class()
                    data["total_screentime"] = int(data.get("total_screentime", 0)) + whole

                    curr_hour = str(datetime.datetime.now().hour)
                    data["hourly_usage"][curr_hour] = min(
                        3600, int(data["hourly_usage"].get(curr_hour, 0)) + whole
                    )

                    if active_class:
                        data["apps"][active_class] = int(data["apps"].get(active_class, 0)) + whole

            _atomic_write(cache_path, data)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            fcntl.flock(lock_fd.fileno(), fcntl.LOCK_UN)
            lock_fd.close()
        except Exception:
            pass


if __name__ == "__main__":
    main()
