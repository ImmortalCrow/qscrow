#!/usr/bin/env python3
import ctypes
import select
import signal
import subprocess
import sys

PR_SET_PDEATHSIG = 1


def _die_with_parent(sig: int = signal.SIGTERM) -> None:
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


def _cleanup(procs) -> None:
    for p in procs:
        if p is None or p.poll() is not None:
            continue
        try:
            p.terminate()
        except Exception:
            pass
    for p in procs:
        if p is None or p.poll() is not None:
            continue
        try:
            p.wait(timeout=0.4)
        except Exception:
            try:
                p.kill()
            except Exception:
                pass


def main() -> int:
    _die_with_parent(signal.SIGTERM)
    stop_requested = False

    def _on_signal(_signum, _frame):
        nonlocal stop_requested
        stop_requested = True

    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGINT, _on_signal)

    cmds = [
        ["stdbuf", "-oL", "dbus-monitor", "--system", "type='signal',sender='org.bluez'"],
        ["stdbuf", "-oL", "dbus-monitor", "--system", "type='signal',sender='org.freedesktop.UPower'"],
        ["stdbuf", "-oL", "dbus-monitor", "--session", "type='signal',sender='org.kde.kdeconnect'"],
        ["stdbuf", "-oL", "udevadm", "monitor", "--subsystem-match=usb"],
    ]

    procs = []
    for cmd in cmds:
        try:
            procs.append(
                subprocess.Popen(
                    cmd,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.DEVNULL,
                    preexec_fn=lambda: _die_with_parent(signal.SIGKILL),
                )
            )
        except Exception:
            pass

    inputs = [p.stdout for p in procs if p and p.stdout]
    if not inputs:
        _cleanup(procs)
        return 0

    try:
        while inputs and not stop_requested:
            try:
                readable, _, _ = select.select(inputs, [], [], 1.0)
            except (InterruptedError, OSError):
                if stop_requested:
                    break
                continue
            for stream in readable:
                line = stream.readline().decode("utf-8", errors="ignore")
                if not line:
                    if stream in inputs:
                        inputs.remove(stream)
                    continue

                line_strip = line.strip()
                is_udev = line_strip.startswith("KERNEL[") or line_strip.startswith("UDEV[")
                is_dbus = (
                    "sender=" in line_strip
                    and "org.freedesktop.DBus" not in line_strip
                    and "NameAcquired" not in line_strip
                    and "NameLost" not in line_strip
                )
                if is_udev or is_dbus:
                    return 0
    except KeyboardInterrupt:
        pass
    finally:
        _cleanup(procs)
    return 0


if __name__ == "__main__":
    sys.exit(main())
