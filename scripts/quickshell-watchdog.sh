#!/usr/bin/env bash
# Supervised auto-recovery watchdog for Quickshell (qscrow).
# - Runs `qs -c <config>` in foreground under a single-instance flock.
# - Waits briefly on cold boot for the Wayland display socket to appear.
# - Logs crashes with exit code, uptime, and recent Quickshell log lines to
#   ~/.cache/quickshell/qscrow-watchdog.log (auto-rotated at ~512 KB).
# - Loop-guard: if >=5 crashes occur within 60 seconds, cools down for 30s and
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

# Check whether an actual Quickshell shell instance (not `qs ipc`, `qs log`,
# `wl-paste ... qs -c ...`, etc.) is currently alive for $QS_CONFIG.
is_qs_running() {
    local pid cmdline arg prev=""
    local -a args=()
    for pid in $(pgrep -x "quickshell|qs" 2>/dev/null); do
        [[ "$pid" == "$$" ]] && continue
        [[ -r "/proc/$pid/cmdline" ]] || continue
        mapfile -d '' -t args < "/proc/$pid/cmdline" 2>/dev/null || continue
        (( ${#args[@]} == 0 )) && continue

        local matched_cfg=0 is_subcmd=0
        prev=""
        for arg in "${args[@]:1}"; do
            case "$arg" in
                ipc|log|kill|list|msg|pid)
                    is_subcmd=1
                    break
                    ;;
            esac
            if [[ "$prev" == "-c" || "$prev" == "--config" ]]; then
                if [[ "$arg" == "$QS_CONFIG" ]]; then
                    matched_cfg=1
                fi
            elif [[ "$arg" == "--config=$QS_CONFIG" || "$arg" == "-c$QS_CONFIG" ]]; then
                matched_cfg=1
            fi
            prev="$arg"
        done

        if (( matched_cfg == 1 && is_subcmd == 0 )); then
            return 0
        fi
    done
    return 1
}

wait_for_wayland() {
    local runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    local tries=0
    while (( tries < 50 )); do
        if [[ -n "${WAYLAND_DISPLAY:-}" && -S "$runtime_dir/$WAYLAND_DISPLAY" ]]; then
            return 0
        fi
        # Fallback: detect first wayland-* socket if WAYLAND_DISPLAY wasn't exported yet
        if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
            local sock
            for sock in "$runtime_dir"/wayland-[0-9]*; do
                if [[ -S "$sock" && "$sock" != *.lock ]]; then
                    export WAYLAND_DISPLAY="${sock##*/}"
                    return 0
                fi
            done
        fi
        sleep 0.1
        ((tries++))
    done
    return 0
}

CHILD_PID=""
MON_PID=""
STOPPING=0
cleanup() {
    STOPPING=1
    if [[ -n "$MON_PID" ]] && kill -0 "$MON_PID" 2>/dev/null; then
        kill "$MON_PID" 2>/dev/null || true
        wait "$MON_PID" 2>/dev/null || true
    fi
    if [[ -n "$CHILD_PID" ]] && kill -0 "$CHILD_PID" 2>/dev/null; then
        kill -TERM "$CHILD_PID" 2>/dev/null || true
        wait "$CHILD_PID" 2>/dev/null || true
    fi
    log_msg "Watchdog stopping cleanly (signal received)."
    exit 0
}
trap cleanup SIGTERM SIGINT SIGHUP

# Background main-thread freeze detector:
# Only triggers if `qs -c $QS_CONFIG` stays alive as a process yet fails 3 consecutive
# 5-second IPC pings (~45s of total main-thread deadlock). Zero impact during normal operation.
monitor_freeze() {
    local target_pid="$1"
    local missed=0
    local runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    sleep 25
    while kill -0 "$target_pid" 2>/dev/null; do
        sleep 15
        kill -0 "$target_pid" 2>/dev/null || break
        if [[ -n "${WAYLAND_DISPLAY:-}" && ! -S "$runtime_dir/$WAYLAND_DISPLAY" ]]; then
            break
        fi
        if timeout 5 qs -c "$QS_CONFIG" ipc call TEST_ALIVE ping >/dev/null 2>&1; then
            missed=0
        else
            kill -0 "$target_pid" 2>/dev/null || break
            ((missed++))
            log_msg "IPC heartbeat missed ($missed/3) for pid=$target_pid"
            if (( missed >= 3 )); then
                log_msg "Main-thread freeze detected for pid=$target_pid (3 consecutive IPC timeouts); restarting."
                {
                    echo "--- freeze snapshot ---"
                    ps -o pid,pcpu,pmem,rss,nlwp,stat,wchan:24 -p "$target_pid" 2>/dev/null || true
                    echo "--- end freeze snapshot ---"
                } >> "$LOG_FILE"
                kill -TERM "$target_pid" 2>/dev/null || true
                sleep 3
                if kill -0 "$target_pid" 2>/dev/null; then
                    kill -KILL "$target_pid" 2>/dev/null || true
                fi
                command -v notify-send >/dev/null 2>&1 && \
                    notify-send -u normal -a "Quickshell Watchdog" \
                        "Quickshell froze — auto-restarted" \
                        "Main thread stopped responding; recovered automatically." || true
                break
            fi
        fi
    done
}

CRASH_TIMESTAMPS=()
log_msg "Watchdog started for config=$QS_CONFIG (pid=$$, WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-unset})"
wait_for_wayland

while [[ "$STOPPING" -eq 0 ]]; do
    # Avoid spawning a duplicate if another qs instance is already alive
    if is_qs_running; then
        sleep 2
        continue
    fi

    START_TS=$(date +%s)
    log_msg "Launching qs -c $QS_CONFIG"
    qs -c "$QS_CONFIG" 9>&- >>"$LOG_FILE" 2>&1 &
    CHILD_PID=$!
    monitor_freeze "$CHILD_PID" 9>&- &
    MON_PID=$!
    wait "$CHILD_PID"
    EXIT_CODE=$?
    CHILD_PID=""
    if [[ -n "$MON_PID" ]]; then
        kill "$MON_PID" 2>/dev/null || true
        wait "$MON_PID" 2>/dev/null || true
        MON_PID=""
    fi

    [[ "$STOPPING" -eq 1 ]] && break

    # Stop supervising if the Wayland compositor itself exited (logout/shutdown)
    if [[ -n "${WAYLAND_DISPLAY:-}" && ! -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/$WAYLAND_DISPLAY" ]]; then
        log_msg "Wayland display socket gone ($WAYLAND_DISPLAY); exiting watchdog."
        break
    fi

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
