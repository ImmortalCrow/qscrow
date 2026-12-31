#!/usr/bin/env bash
# Smart media key controller (fallback when Quickshell IPC is unavailable):
# - Always targets a currently Playing player first (never hijacks a paused background browser video).
# - "pause" / "stop": only pauses currently Playing player(s).
# - "play-pause": if ANY player is Playing, pauses all Playing player(s) and remembers the last paused player;
#   only if ZERO players are Playing does it resume the remembered (or active) player.
# - "next": switches Repeat-One (Track) -> Playlist if needed and advances on the active player.
# - "previous": Spotify-style timing (>3s restarts from 0:00; <=3s or 2nd press within 3s goes to previous track).
set -euo pipefail

ACTION="${1:-play-pause}"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
STATE_FILE="$RUNTIME_DIR/qscrow-last-media-player"
PREV_TS_FILE="$RUNTIME_DIR/qscrow-last-prev-ts"

command -v playerctl >/dev/null 2>&1 || exit 0

mapfile -t PLAYERS < <(playerctl -l 2>/dev/null || true)
[[ ${#PLAYERS[@]} -eq 0 ]] && exit 0

PLAYING=()
for p in "${PLAYERS[@]}"; do
    [[ -z "$p" ]] && continue
    st="$(playerctl -p "$p" status 2>/dev/null || true)"
    if [[ "$st" == "Playing" ]]; then
        PLAYING+=("$p")
    fi
done

pick_target() {
    if [[ ${#PLAYING[@]} -gt 0 ]]; then
        printf '%s' "${PLAYING[0]}"
        return 0
    fi
    if [[ -r "$STATE_FILE" ]]; then
        local saved p
        saved="$(cat "$STATE_FILE" 2>/dev/null || true)"
        for p in "${PLAYERS[@]}"; do
            if [[ "$p" == "$saved" ]]; then
                printf '%s' "$saved"
                return 0
            fi
        done
    fi
    printf '%s' "${PLAYERS[0]}"
}

ensure_not_track_loop() {
    local p="$1"
    local loop
    loop="$(playerctl -p "$p" loop 2>/dev/null || true)"
    if [[ "$loop" == "Track" ]]; then
        playerctl -p "$p" loop Playlist 2>/dev/null || true
    fi
}

case "$ACTION" in
    pause|stop)
        if [[ ${#PLAYING[@]} -gt 0 ]]; then
            printf '%s\n' "${PLAYING[0]}" > "$STATE_FILE" 2>/dev/null || true
            for p in "${PLAYING[@]}"; do
                playerctl -p "$p" pause 2>/dev/null || true
            done
        fi
        ;;
    play-pause|toggle)
        if [[ ${#PLAYING[@]} -gt 0 ]]; then
            printf '%s\n' "${PLAYING[0]}" > "$STATE_FILE" 2>/dev/null || true
            for p in "${PLAYING[@]}"; do
                playerctl -p "$p" pause 2>/dev/null || true
            done
        else
            TARGET="$(pick_target)"
            [[ -n "$TARGET" ]] && playerctl -p "$TARGET" play 2>/dev/null || true
        fi
        ;;
    next)
        TARGET="$(pick_target)"
        if [[ -n "$TARGET" ]]; then
            rm -f "$PREV_TS_FILE" 2>/dev/null || true
            ensure_not_track_loop "$TARGET"
            playerctl -p "$TARGET" next 2>/dev/null || true
        fi
        ;;
    previous|prev)
        TARGET="$(pick_target)"
        if [[ -n "$TARGET" ]]; then
            NOW_MS=$(( $(date +%s%3N 2>/dev/null || echo 0) ))
            LAST_MS=0
            [[ -r "$PREV_TS_FILE" ]] && LAST_MS="$(cat "$PREV_TS_FILE" 2>/dev/null || echo 0)"
            POS_INT="$(playerctl -p "$TARGET" position 2>/dev/null | awk '{printf "%d", ($1 + 0)}' || echo 0)"
            if (( NOW_MS - LAST_MS > 3000 && POS_INT > 3 )); then
                printf '%s\n' "$NOW_MS" > "$PREV_TS_FILE" 2>/dev/null || true
                playerctl -p "$TARGET" position 0 2>/dev/null || true
            else
                rm -f "$PREV_TS_FILE" 2>/dev/null || true
                ensure_not_track_loop "$TARGET"
                playerctl -p "$TARGET" previous 2>/dev/null || true
            fi
        fi
        ;;
esac
