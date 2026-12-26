#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=recording_path.sh
source "$SCRIPT_DIR/recording_path.sh"

CONFIG_FILE="$HOME/.config/illogical-impulse/config.json"
JSON_PATH=".screenRecord.savePath"
CUSTOM_PATH=$(jq -r "$JSON_PATH" "$CONFIG_FILE" 2>/dev/null)
RECORDING_DIR="$(resolve_recording_dir "$CUSTOM_PATH")"

set_recording_state() {
    local state=$1
    local start="${2:-0}"
    local STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
    local STATE_FILE="$STATE_DIR/states.json"
    [[ -f "$STATE_FILE" ]] || return 0
    local tmp
    tmp=$(mktemp "$STATE_DIR/.states.json.XXXXXX") || return 0
    if jq ".record.enable = $state | .record.start = $start" "$STATE_FILE" > "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$STATE_FILE"
    else
        rm -f "$tmp"
    fi
}

getdate() {
    date '+%Y-%m-%d_%H.%M.%S'
}

recording_file_uri() {
    local path=$1 encoded
    encoded="${path//%/\%25}"
    encoded="${encoded// /%20}"
    encoded="${encoded//\#/%23}"
    encoded="${encoded//\?/%3F}"
    encoded="${encoded//$'\n'/%0A}"
    encoded="${encoded//$'\r'/%0D}"
    printf 'file://%s\n' "$encoded"
}

copy_recording_to_clipboard() {
    # Copy the finished recording as a file URI (text/uri-list) — the same
    # type file managers copy and chat apps/browsers accept as a file
    # paste. Copying the MP4 bytes as video/mp4 looks like a screenshot's
    # image/png, but wl-copy can only offer one type and almost no paste
    # target requests video/mp4, so the recording could not be pasted
    # anywhere. The URI is also stored in clipboard history as a clean text
    # entry, and the clipboard UI previews video file entries with a poster
    # frame and a play button.
    local file=$1
    [[ -f "$file" && -s "$file" ]] || return 1
    command -v wl-copy >/dev/null 2>&1 || return 1

    local uri
    uri=$(recording_file_uri "$file")
    if command -v cliphist >/dev/null 2>&1; then
        printf '%s' "$uri" | cliphist store >/dev/null 2>&1 || true
        qs -c qscrow ipc call cliphistService update >/dev/null 2>&1 || true
    fi

    printf '%s' "$uri" | wl-copy --type text/uri-list
}

default_sink_monitor() {
    local sink
    sink="$(pactl get-default-sink 2>/dev/null)"
    [[ -n "$sink" ]] && echo "${sink}.monitor"
}

default_microphone() {
    local source
    source="$(pactl get-default-source 2>/dev/null)"
    if [[ -n "$source" && "$source" != *.monitor ]]; then
        echo "$source"
    fi
}

MIX_MODULES=()
cleanup_audio() {
    for module in "${MIX_MODULES[@]}"; do
        pactl unload-module "$module" >/dev/null 2>&1
    done
    MIX_MODULES=()
}

AUDIO_SOURCE=""
build_audio_source() {
    local want_system=$1 want_mic=$2 system_source mic_source
    AUDIO_SOURCE=""
    system_source=""
    mic_source=""
    [[ $want_system -eq 1 ]] && system_source="$(default_sink_monitor)"
    if [[ $want_mic -eq 1 ]]; then
        mic_source="$(default_microphone)"
        if [[ -z "$mic_source" ]]; then
            notify-send "No microphone found" "Recording without microphone" -a 'Recorder' & disown
        fi
    fi

    if [[ -n "$system_source" && -n "$mic_source" ]]; then
        local mix="qs_record_mix" module
        module=$(pactl load-module module-null-sink sink_name="$mix" sink_properties=device.description=QuickshellRecordMix) || return
        MIX_MODULES+=("$module")
        module=$(pactl load-module module-loopback source="$system_source" sink="$mix" latency_msec=30) && MIX_MODULES+=("$module")
        module=$(pactl load-module module-loopback source="$mic_source" sink="$mix" latency_msec=30) && MIX_MODULES+=("$module")
        AUDIO_SOURCE="${mix}.monitor"
    elif [[ -n "$system_source" ]]; then
        AUDIO_SOURCE="$system_source"
    elif [[ -n "$mic_source" ]]; then
        AUDIO_SOURCE="$mic_source"
    fi
}

toggle_microphone() {
    local mic
    mic="$(default_microphone)"
    if [[ -z "$mic" ]]; then
        notify-send "No microphone found" "Nothing to mute" -a 'Recorder' & disown
        exit 1
    fi
    pactl set-source-mute "$mic" toggle
    if pactl get-source-mute "$mic" | grep -q yes; then
        notify-send "Microphone muted" -a 'Recorder' & disown
    else
        notify-send "Microphone on" -a 'Recorder' & disown
    fi
}

detect_compositor() {
    local combined
    combined="$(echo "${XDG_CURRENT_DESKTOP:-} ${XDG_SESSION_DESKTOP:-}" | tr '[:upper:]' '[:lower:]')"
    if [[ "$combined" == *"niri"* ]]; then
        echo "niri"
    elif [[ "$combined" == *"hyprland"* ]]; then
        echo "hyprland"
    else
        echo "unknown"
    fi
}

getactivemonitor() {
    if [[ "$(detect_compositor)" == "niri" ]]; then
        niri msg -j workspaces | jq -r '.[] | select(.is_focused == true) | .output'
    else
        hyprctl monitors -j | jq -r '.[] | select(.focused == true) | .name'
    fi
}

if ! mkdir -p "$RECORDING_DIR"; then
    notify-send "Recording cancelled" "Cannot create $RECORDING_DIR" -a 'Recorder' & disown
    exit 1
fi

ARGS=("$@")
MANUAL_REGION=""
SOUND_FLAG=0
MIC_FLAG=0
FULLSCREEN_FLAG=0
for ((i=0;i<${#ARGS[@]};i++)); do
    if [[ "${ARGS[i]}" == "--region" ]]; then
        if (( i+1 < ${#ARGS[@]} )); then
            MANUAL_REGION="${ARGS[i+1]}"
        else
            notify-send "Recording cancelled" "No region specified for --region" -a 'Recorder' & disown
            exit 1
        fi
    elif [[ "${ARGS[i]}" == "--sound" ]]; then
        SOUND_FLAG=1
    elif [[ "${ARGS[i]}" == "--mic" ]]; then
        MIC_FLAG=1
    elif [[ "${ARGS[i]}" == "--fullscreen" ]]; then
        FULLSCREEN_FLAG=1
    elif [[ "${ARGS[i]}" == "--toggle-mic" ]]; then
        toggle_microphone
        exit 0
    elif [[ "${ARGS[i]}" == "--print-dir" ]]; then
        # Diagnostics and tests: show where the next recording will land.
        printf '%s\n' "$RECORDING_DIR"
        exit 0
    elif [[ "${ARGS[i]}" == "--copy-recording" ]]; then
        # Diagnostics and tests: copy one finished recording to clipboard.
        if (( i+1 >= ${#ARGS[@]} )); then
            notify-send "Recording cancelled" "No file specified for --copy-recording" -a 'Recorder' & disown
            exit 1
        fi
        copy_recording_to_clipboard "${ARGS[i+1]}"
        exit $?
    fi
done

if pgrep -x wf-recorder > /dev/null; then
    pkill -INT -x wf-recorder || pkill -x wf-recorder || true
    # Wait briefly for primary record.sh to finalize state; only clear if it died without clearing.
    sleep 0.4
    if ! pgrep -x wf-recorder > /dev/null; then
        set_recording_state false 0
    fi
else
    if [[ $FULLSCREEN_FLAG -eq 0 ]]; then
        if [[ -n "$MANUAL_REGION" ]]; then
            region="$MANUAL_REGION"
        else
            if ! region="$(slurp 2>&1)"; then
                notify-send "Recording cancelled" "Selection was cancelled" -a 'Recorder' & disown
                exit 1
            fi
        fi
    fi

    trap cleanup_audio EXIT
    build_audio_source "$SOUND_FLAG" "$MIC_FLAG"
    OUTPUT_FILE="$RECORDING_DIR/recording_$(getdate).mp4"
    RECORDER_ARGS=(--pixel-format yuv420p -f "$OUTPUT_FILE")
    if [[ $FULLSCREEN_FLAG -eq 1 ]]; then
        RECORDER_ARGS+=(-o "$(getactivemonitor)")
    else
        RECORDER_ARGS+=(--geometry "$region")
    fi
    if [[ -n "$AUDIO_SOURCE" ]]; then
        RECORDER_ARGS+=("--audio=$AUDIO_SOURCE")
    fi

    set_recording_state true "$(date +%s%3N)"
    wf-recorder "${RECORDER_ARGS[@]}"
    set_recording_state false 0
    # wf-recorder has finalized the file by now (however it was stopped),
    # so copy it to the clipboard like a screenshot. The file stays in
    # $RECORDING_DIR; a failed copy (no wl-copy/Wayland) keeps the old
    # silent behaviour and never fails an otherwise good recording.
    if copy_recording_to_clipboard "$OUTPUT_FILE"; then
        notify-send "Recording copied to clipboard" "$(basename "$OUTPUT_FILE")" -a 'Recorder' & disown
    fi
fi
