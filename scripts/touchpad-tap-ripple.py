#!/usr/bin/env python3
"""Observe touchpad multitouch taps (3/4/5 fingers) for the click ripple.

This daemon only *watches* evdev events: it never grabs the device and never
consumes input, so Hyprland and applications keep receiving every event as
before. A completed contact sequence that looks like a tap (3-5 fingers,
quick, almost no movement) dispatches the existing
``quickshell:mouseClickRipple:fingerN`` global shortcuts, which the shell
gates on the Mouse click ripple setting.
"""

import argparse
import logging
import math
import select
import subprocess
import time

from evdev import InputDevice, ecodes, list_devices

DEFAULT_MAX_MS = 300.0
DEFAULT_MAX_MM = 6.0
FALLBACK_RESOLUTION = 12.0  # units per mm (reference touchpad)

log = logging.getLogger("touchpad-tap-ripple")


def move_units_for_mm(mm: float, resolution: float) -> float:
    """Convert a movement budget in mm to raw axis units."""
    if resolution and resolution > 0:
        return mm * resolution
    return mm * FALLBACK_RESOLUTION


class TapTracker:
    """Classify completed multitouch contact sequences as taps.

    Feed slot activations/moves/releases via :meth:`feed`; when the last
    contact of a sequence releases, returns the peak finger count (3-5) for
    a tap, else ``None``.
    """

    def __init__(self, max_ms: float = DEFAULT_MAX_MS,
                 max_move_units: float = 72.0) -> None:
        self.max_ms = max_ms
        self.max_move_units = max_move_units
        self.reset()

    def reset(self) -> None:
        self._slots = {}  # slot -> [start_x, start_y, max_displacement]
        self._displacements = []  # max displacement per released slot
        self._first_down_t = None
        self._peak = 0

    def feed(self, slot: int, active: bool, x: int, y: int,
             t_ms: float) -> int | None:
        if active:
            entry = self._slots.get(slot)
            if entry is None:
                self._slots[slot] = [x, y, 0.0]
                if self._first_down_t is None:
                    self._first_down_t = t_ms
                self._peak = max(self._peak, len(self._slots))
            else:
                entry[2] = max(entry[2], math.hypot(x - entry[0], y - entry[1]))
            return None

        entry = self._slots.pop(slot, None)
        if entry is None:
            return None
        entry[2] = max(entry[2], math.hypot(x - entry[0], y - entry[1]))
        self._displacements.append(entry[2])
        if self._slots:
            return None

        result = None
        duration = t_ms - self._first_down_t if self._first_down_t is not None else math.inf
        if (3 <= self._peak <= 5 and duration <= self.max_ms
                and all(d <= self.max_move_units for d in self._displacements)):
            result = self._peak
        self.reset()
        return result


def find_touchpads() -> list:
    """Devices that look like multitouch touchpads, matched by capability."""
    devices = []
    for path in list_devices():
        try:
            dev = InputDevice(path)
        except OSError:
            continue
        abs_codes = {code for code, _info in dev.capabilities().get(ecodes.EV_ABS, [])}
        if ecodes.ABS_MT_TRACKING_ID not in abs_codes:
            dev.close()
            continue
        if "touchpad" not in dev.name.lower():
            dev.close()
            continue
        devices.append(dev)
    return devices


def dispatch_ripple(fingers: int) -> bool:
    """Fire the existing per-finger-count ripple shortcut; never raises.

    Hyprland 0.57's CLI dispatch takes a Lua dispatcher expression, so the
    call is shaped like the Lua gesture hooks: hl.dsp.global("<name>").
    """
    try:
        result = subprocess.run(
            ["hyprctl", "dispatch",
             f'hl.dsp.global("quickshell:mouseClickRipple:finger{fingers}")'],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=5, check=False)
        return result.returncode == 0
    except Exception:
        return False


class _DeviceSession:
    """Translate one device's MT frames into TapTracker feeds."""

    def __init__(self, dev, tracker, on_tap):
        self.dev = dev
        self.tracker = tracker
        self.on_tap = on_tap
        self._slot = 0
        self._positions = {}  # slot -> [x, y]
        self._palm_slots = set()
        self._pending = {}  # slot -> "down" | "move" | "up" (position read at flush)

    def _pos(self, slot):
        return self._positions.setdefault(slot, [0, 0])

    def handle(self, event) -> None:
        if event.type != ecodes.EV_ABS:
            return
        if event.code == ecodes.ABS_MT_SLOT:
            self._slot = event.value
        elif event.code == ecodes.ABS_MT_POSITION_X:
            self._pos(self._slot)[0] = event.value
            self._pending.setdefault(self._slot, "move")
        elif event.code == ecodes.ABS_MT_POSITION_Y:
            self._pos(self._slot)[1] = event.value
            self._pending.setdefault(self._slot, "move")
        elif event.code == ecodes.ABS_MT_TOOL_TYPE:
            if event.value != getattr(ecodes, "MT_TOOL_FINGER", 0):
                self._palm_slots.add(self._slot)
            else:
                self._palm_slots.discard(self._slot)
        elif event.code == ecodes.ABS_MT_TRACKING_ID:
            self._pending[self._slot] = "down" if event.value >= 0 else "up"

    def flush(self, t_ms: float) -> None:
        """Feed all changes accumulated since the last SYN_REPORT frame."""
        pending, self._pending = self._pending, {}
        for slot, kind in pending.items():
            x, y = self._pos(slot)
            if slot in self._palm_slots and kind != "up":
                continue
            fingers = self.tracker.feed(slot, kind != "up", x, y, t_ms)
            if fingers is not None:
                self.on_tap(fingers)
            if kind == "up":
                self._positions.pop(slot, None)
                self._palm_slots.discard(slot)


def _resolution(dev) -> float:
    try:
        return dev.absinfo(ecodes.ABS_MT_POSITION_X).resolution or FALLBACK_RESOLUTION
    except Exception:
        return FALLBACK_RESOLUTION


def _open_override(selector: str):
    if selector.startswith("/"):
        return [InputDevice(selector)]
    matched = []
    for path in list_devices():
        try:
            dev = InputDevice(path)
        except OSError:
            continue
        if selector.lower() in dev.name.lower():
            matched.append(dev)
        else:
            dev.close()
    return matched


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", help="touchpad name substring or /dev/input/eventN path")
    parser.add_argument("--max-ms", type=float, default=DEFAULT_MAX_MS,
                        help="max tap duration in ms (default: %(default)s)")
    parser.add_argument("--max-mm", type=float, default=DEFAULT_MAX_MM,
                        help="max per-finger movement in mm (default: %(default)s)")
    parser.add_argument("--dry-run", action="store_true",
                        help="log tap classifications without dispatching")
    parser.add_argument("--verbose", action="store_true", help="log device discovery")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.DEBUG if (args.verbose or args.dry_run) else logging.INFO,
                        format="%(name)s: %(message)s")

    def on_tap(fingers: int) -> None:
        if args.dry_run:
            log.info("tap classified: finger%d (dry-run, not dispatching)", fingers)
        elif not dispatch_ripple(fingers):
            log.warning("dispatch failed for finger%d tap", fingers)

    while True:
        try:
            devices = _open_override(args.device) if args.device else find_touchpads()
        except Exception:
            log.exception("device discovery failed")
            devices = []
        if not devices:
            log.info("no touchpad found; retrying in 2s")
            time.sleep(2)
            continue

        sessions = {}
        for dev in devices:
            tracker = TapTracker(max_ms=args.max_ms,
                                 max_move_units=move_units_for_mm(args.max_mm, _resolution(dev)))
            sessions[dev.fd] = _DeviceSession(dev, tracker, on_tap)
            log.info("watching touchpad %s (%s)", dev.path, dev.name)

        try:
            while sessions:
                ready, _, _ = select.select(list(sessions), [], [], 1.0)
                for fd in ready:
                    session = sessions.get(fd)
                    if session is None:
                        continue
                    try:
                        # select() said the fd is readable, so read() returns
                        # the queued events without blocking (python-evdev
                        # InputDevice.read(); there is no read_events()).
                        for event in session.dev.read():
                            session.handle(event)
                            if event.type == ecodes.EV_SYN and event.code == ecodes.SYN_REPORT:
                                session.flush(event.timestamp() * 1000.0)
                    except Exception:
                        log.exception("touchpad %s read failed; will rescan",
                                      session.dev.path)
                        session.tracker.reset()
                        try:
                            session.dev.close()
                        except Exception:
                            pass
                        sessions.pop(fd, None)
        except KeyboardInterrupt:
            break
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
