#!/usr/bin/env bash
# Supervised auto-recovery watchdog for Quickshell (qscrow).
# - Runs `qs -c <config>` in foreground under a single-instance flock.
# - Logs crashes with exit code, uptime, and recent Quickshell log lines to
#   ~/.cache/quickshell/qscrow-watchdog.log (auto-rotated at ~512 KB).
# - Loop-guard: if >5 crashes occur within 60 seconds, cools down for 30s and
#   notifies the user instead of thrashing CPU/RAM.
# - Exits cleanly on SIGTERM/SIGINT (e.g. session logout).
set -uo pipefail

QS_CONFIG="${1:-${qsConfig:-qscrow}}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell"
LOG_FILE="$CACHE_DIR/${QS_CONFIG}-watchdog.log"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/${QS_CONFIG}-watchdog.lock"
MAX_CRASHES_WINDOW=5
WINDOW_SEC=60
COOLDOWN_SEC=30

mkdir -p "$CACHE_DIR"

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    echo "Watchdog already running for $QS_CONFIG" >&2
    exit 0
fi

log_msg() {
    # Rotate log if > 512 KB
    if [[ -f "$LOG_FILE" ]]; then
        local sz
        sz=$(stat -c %s "$LOG_FILE" 2>/dev/null || echo 0)
        if [[ "$sz" -gt 524288 ]]; then
            mv -f "$LOG_FILE" "${LOG_FILE}.old" 2>/dev/null || true
        fi
    fi
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE"
}

CHILD_PID=""
STOPPING=0
cleanup() {
    STOPPING=1
    if [[ -n "$CHILD_PID" ]] && kill -0 "$CHILD_PID" 2>/dev/null; then
        kill -TERM "$CHILD_PID" 2>/dev/null || true
        wait "$CHILD_PID" 2>/dev/null || true
    fi
    log_msg "Watchdog stopping cleanly (signal received)."
    exit 0
}
trap cleanup SIGTERM SIGINT SIGHUP

CRASH_TIMESTAMPS=()
log_msg "Watchdog started for config=$QS_CONFIG (pid=$$)"

while [[ "$STOPPING" -eq 0 ]]; do
    # Avoid spawning a duplicate if another qs instance is already alive
    if pgrep -f "quickshell.*-c ${QS_CONFIG}" >/dev/null 2>&1 || pgrep -f "qs.*-c ${QS_CONFIG}" >/dev/null 2>&1; then
        sleep 2
        continue
    fi

    START_TS=$(date +%s)
    log_msg "Launching qs -c $QS_CONFIG"
    qs -c "$QS_CONFIG" >>"$LOG_FILE" 2>&1 &
    CHILD_PID=$!
    wait "$CHILD_PID"
    EXIT_CODE=$?
    CHILD_PID=""

    [[ "$STOPPING" -eq 1 ]] && break

    NOW_TS=$(date +%s)
    UPTIME=$((NOW_TS - START_TS))
    log_msg "qs exited with code=$EXIT_CODE after ${UPTIME}s"

    # Capture tail of quickshell log for crash diagnosis
    if command -v quickshell >/dev/null 2>&1; then
        {
            echo "--- recent quickshell log ---"
            timeout 2 quickshell log --no-color --any-display -c "$QS_CONFIG" 2>/dev/null | tail -n 40 || true
            echo "--- end crash snapshot ---"
        } >> "$LOG_FILE"
    fi

    # Prune crash timestamps outside the rolling window
    FRESH=()
    for ts in "${CRASH_TIMESTAMPS[@]}"; do
        if (( NOW_TS - ts <= WINDOW_SEC )); then
            FRESH+=("$ts")
        fi
    done
    FRESH+=("$NOW_TS")
    CRASH_TIMESTAMPS=("${FRESH[@]}")

    if (( ${#CRASH_TIMESTAMPS[@]} >= MAX_CRASHES_WINDOW )); then
        log_msg "Loop-guard triggered (${#CRASH_TIMESTAMPS[@]} exits in ${WINDOW_SEC}s); cooling down ${COOLDOWN_SEC}s"
        command -v notify-send >/dev/null 2>&1 && \
            notify-send -u critical -a "Quickshell Watchdog" \
                "Shell restarted repeatedly" \
                "Pausing auto-restart for ${COOLDOWN_SEC}s. See $LOG_FILE" || true
        sleep "$COOLDOWN_SEC"
        CRASH_TIMESTAMPS=()
    else
        # Short backoff (1s on normal crash, 3s if very fast exit)
        if (( UPTIME < 5 )); then
            sleep 3
        else
            sleep 1
        fi
    fi
done
