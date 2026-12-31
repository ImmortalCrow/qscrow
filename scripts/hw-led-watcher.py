#!/usr/bin/env python3
"""Ultra-lightweight Caps Lock LED watcher (multi-keyboard safe).
Ignores Num Lock completely (multi-keyboard setups frequently flip Num Lock LEDs
while typing). Debounces Caps Lock so it only fires on an intentional toggle.
"""

import glob
import json
import os
import sys
import time


def read_capslock_states():
    states = {}
    for path in sorted(glob.glob("/sys/class/leds/*::capslock/brightness")):
        try:
            with open(path, "r") as fh:
                states[path] = (fh.read(2).strip() == "1")
        except OSError:
            continue
    return states


def main():
    parent_pid = os.getppid()
    prev_states = read_capslock_states()
    last_emit = 0.0
    last_emitted_val = any(prev_states.values()) if prev_states else False

    while True:
        time.sleep(0.35)
        if os.getppid() != parent_pid:
            break
        cur_states = read_capslock_states()
        if not cur_states:
            continue

        # Detect which keyboard(s) actually changed since last sample
        changed_vals = [
            val for path, val in cur_states.items()
            if path in prev_states and prev_states[path] != val
        ]
        prev_states = cur_states

        if not changed_vals:
            continue

        # Wait briefly and re-verify so transient dual-keyboard LED flickers are ignored
        time.sleep(0.18)
        settled = read_capslock_states()
        prev_states = settled
        if not settled:
            continue

        target = changed_vals[-1]
        # Require at least one keyboard to remain at target AND state to differ from last toast
        now = time.monotonic()
        if target != last_emitted_val and any(v == target for v in settled.values()):
            if (now - last_emit) >= 0.8:
                last_emitted_val = target
                last_emit = now
                print(json.dumps({"kind": "capslock", "on": target}), flush=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
