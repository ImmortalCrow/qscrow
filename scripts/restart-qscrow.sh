#!/usr/bin/env bash
# Safely restart qscrow without spawning duplicate instances when quickshell-watchdog.sh is active.
cfg="${qsConfig:-qscrow}"
qs kill -c "$cfg" 2>/dev/null || true
sleep 1.4
if ! pgrep -f "[q]s.*-c ${cfg}" >/dev/null 2>&1; then
    qs -d -c "$cfg" >/dev/null 2>&1 </dev/null &
fi
