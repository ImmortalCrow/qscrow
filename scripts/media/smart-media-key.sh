#!/usr/bin/env bash
# Smart media key controller (fallback when Quickshell IPC is unavailable):
# - Never resumes a paused background video when another player is currently playing.
# - "pause" / "stop": only pauses currently Playing player(s).
# - "play-pause": if ANY player is Playing, pauses all Playing player(s) and remembers the last paused player;
#   only if ZERO players are Playing does it resume the remembered (or active) player.
set -euo pipefail

ACTION="${1:-play-pause}"
STATE_FILE="${XDG_RUNTIME_DIR:-/tmp}/qscrow-last-media-player"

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
            TARGET=""
            if [[ -r "$STATE_FILE" ]]; then
                SAVED="$(cat "$STATE_FILE" 2>/dev/null || true)"
                for p in "${PLAYERS[@]}"; do
                    if [[ "$p" == "$SAVED" ]]; then
                        TARGET="$SAVED"
                        break
                    fi
                done
            fi
            if [[ -n "$TARGET" ]]; then
                playerctl -p "$TARGET" play 2>/dev/null || true
            else
                playerctl play 2>/dev/null || true
            fi
        fi
        ;;
esac
