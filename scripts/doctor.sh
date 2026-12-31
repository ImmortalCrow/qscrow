#!/usr/bin/env bash
# Health & dependency checker for qscrow (Hyprland + Quickshell dotfiles).
# Usage: scripts/doctor.sh [--json] [--no-color] [-h|--help]
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
LIVE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/qscrow"
EXECS_LUA="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland/execs.lua"

JSON_OUT=0
USE_COLOR=1
[[ ! -t 1 ]] && USE_COLOR=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --json) JSON_OUT=1; USE_COLOR=0; shift ;;
        --no-color) USE_COLOR=0; shift ;;
        -h|--help)
            cat <<'EOF'
Usage: scripts/doctor.sh [OPTIONS]

Check required & optional dependencies, Rust accelerator, watchdog, and live
runtime health for qscrow.

Options:
  --json       Emit machine-readable JSON report
  --no-color   Disable ANSI colors
  -h, --help   Show this help message
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

if [[ "$USE_COLOR" -eq 1 ]]; then
    C_RST=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
    C_GRN=$'\033[32m'; C_YLW=$'\033[33m'; C_RED=$'\033[31m'; C_CYN=$'\033[36m'
else
    C_RST=""; C_BOLD=""; C_DIM=""; C_GRN=""; C_YLW=""; C_RED=""; C_CYN=""
fi

MISSING_CORE_PKGS=()
MISSING_OPT_PKGS=()
CORE_FAIL=0
OPT_WARN=0
JSON_ITEMS=()

add_json() {
    local section="$1" name="$2" status="$3" detail="$4"
    detail="${detail//\\/\\\\}"
    detail="${detail//\"/\\\"}"
    JSON_ITEMS+=("{\"section\":\"$section\",\"name\":\"$name\",\"status\":\"$status\",\"detail\":\"$detail\"}")
}

print_header() {
    [[ "$JSON_OUT" -eq 1 ]] && return
    printf '\n%s%s=== %s ===%s\n' "$C_BOLD" "$C_CYN" "$1" "$C_RST"
}

check_cmd() {
    local section="$1" bin="$2" pkg="$3" purpose="$4"
    if command -v "$bin" >/dev/null 2>&1; then
        local path
        path="$(command -v "$bin")"
        add_json "$section" "$bin" "ok" "$path"
        if [[ "$JSON_OUT" -eq 0 ]]; then
            printf '  %s[OK]%s   %-18s %s%s%s\n' "$C_GRN" "$C_RST" "$bin" "$C_DIM" "$purpose" "$C_RST"
        fi
    else
        if [[ "$section" == "core" ]]; then
            CORE_FAIL=$((CORE_FAIL + 1))
            MISSING_CORE_PKGS+=("$pkg")
            add_json "$section" "$bin" "missing" "install $pkg ($purpose)"
            if [[ "$JSON_OUT" -eq 0 ]]; then
                printf '  %s[MISS]%s %-18s %s (pkg: %s)\n' "$C_RED" "$C_RST" "$bin" "$purpose" "$pkg"
            fi
        else
            OPT_WARN=$((OPT_WARN + 1))
            MISSING_OPT_PKGS+=("$pkg")
            add_json "$section" "$bin" "optional_missing" "install $pkg ($purpose)"
            if [[ "$JSON_OUT" -eq 0 ]]; then
                printf '  %s[OPT]%s  %-18s %s (pkg: %s)\n' "$C_YLW" "$C_RST" "$bin" "$purpose" "$pkg"
            fi
        fi
    fi
}

print_status() {
    local section="$1" name="$2" level="$3" msg="$4"
    add_json "$section" "$name" "$level" "$msg"
    [[ "$JSON_OUT" -eq 1 ]] && return
    case "$level" in
        ok)   printf '  %s[OK]%s   %-18s %s\n' "$C_GRN" "$C_RST" "$name" "$msg" ;;
        warn) printf '  %s[WARN]%s %-18s %s\n' "$C_YLW" "$C_RST" "$name" "$msg" ;;
        fail) printf '  %s[FAIL]%s %-18s %s\n' "$C_RED" "$C_RST" "$name" "$msg" ;;
    esac
}

print_header "Core Dependencies"
check_cmd core qs          quickshell-git "Quickshell runtime"
check_cmd core hyprctl     hyprland       "Hyprland IPC"
check_cmd core python3     python         "Helper scripts & fallbacks"
check_cmd core jq          jq             "Presets & JSON utilities"
check_cmd core rsync       rsync          "Config syncing"
check_cmd core git         git            "Dotfiles updates"
check_cmd core curl        curl           "Weather, Prayer Times & APIs"
check_cmd core wl-copy     wl-clipboard   "Wayland clipboard"
check_cmd core cliphist    cliphist       "Clipboard history"
check_cmd core grim        grim           "Screenshot capture"
check_cmd core slurp       slurp          "Region selection"

print_header "Optional Feature Dependencies"
check_cmd optional mpvpaper         mpvpaper            "Live video wallpapers"
check_cmd optional mpv              mpv                 "Overlay video & radio player"
check_cmd optional cava             cava                "Audio visualizer"
check_cmd optional tesseract        tesseract           "Screenshot OCR"
check_cmd optional zbarimg          zbar                "QR code scanning"
check_cmd optional hyprsunset       hyprsunset          "Night light / blue-light filter"
check_cmd optional kdeconnect-cli   kdeconnect          "Phone integration"
check_cmd optional scrcpy           scrcpy              "Phone screen mirroring"
check_cmd optional swappy           swappy              "External screenshot annotation"
check_cmd optional brightnessctl    brightnessctl       "Laptop backlight control"
check_cmd optional powerprofilesctl power-profiles-daemon "Power profiles & auto saver"
check_cmd optional playerctl        playerctl           "Smart media key control"
check_cmd optional wpctl            wireplumber         "PipeWire audio control"
check_cmd optional notify-send      libnotify           "Desktop notifications"
check_cmd optional cargo            rust                "Optional Rust accelerator build"

print_header "Runtime & Integration Health"
if [[ -f "$LIVE_DIR/shell.qml" ]]; then
    local_ver="unknown"
    [[ -f "$LIVE_DIR/.qscrow-version" ]] && local_ver="$(cut -c1-7 "$LIVE_DIR/.qscrow-version")"
    print_status runtime "live-config" "ok" "$LIVE_DIR (version: $local_ver)"
else
    CORE_FAIL=$((CORE_FAIL + 1))
    print_status runtime "live-config" "fail" "Missing $LIVE_DIR/shell.qml (run ./install.sh or scripts/sync-quickshell.sh)"
fi

if [[ -x "$LIVE_DIR/scripts/bin/qscrow-core" ]]; then
    print_status runtime "qscrow-core" "ok" "Rust accelerator active ($LIVE_DIR/scripts/bin/qscrow-core)"
elif [[ -x "$REPO_DIR/scripts/bin/qscrow-core" ]]; then
    print_status runtime "qscrow-core" "warn" "Built in repo but not synced to live config (run scripts/sync-quickshell.sh)"
else
    print_status runtime "qscrow-core" "warn" "Not built (using Python fallbacks; run ./scripts/build-rust.sh to enable)"
fi

if [[ -f "$EXECS_LUA" ]] && grep -q "quickshell-watchdog.sh" "$EXECS_LUA" 2>/dev/null; then
    print_status runtime "autostart" "ok" "Watchdog configured in $EXECS_LUA"
elif [[ -f "$EXECS_LUA" ]]; then
    print_status runtime "autostart" "warn" "Raw qs launch in $EXECS_LUA (run ./install.sh to wire crash-recovery watchdog)"
else
    print_status runtime "autostart" "warn" "$EXECS_LUA not found"
fi

if pgrep -f "quickshell-watchdog\.sh" >/dev/null 2>&1; then
    print_status runtime "watchdog" "ok" "Running"
else
    print_status runtime "watchdog" "warn" "Not running in current session"
fi

if command -v qs >/dev/null 2>&1 && qs list --all 2>/dev/null | grep -q "/quickshell/qscrow/shell.qml"; then
    print_status runtime "quickshell" "ok" "qscrow instance active"
else
    print_status runtime "quickshell" "warn" "No active qscrow instance detected"
fi

if command -v hyprctl >/dev/null 2>&1 && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    hc_err="$(hyprctl configerrors 2>/dev/null | tr -d '\r\n' || true)"
    if [[ -z "$hc_err" ]]; then
        print_status runtime "hyprland-cfg" "ok" "0 Hyprland config errors"
    else
        print_status runtime "hyprland-cfg" "warn" "Hyprland reports config errors (run: hyprctl configerrors)"
    fi
fi

if [[ "$JSON_OUT" -eq 1 ]]; then
    printf '{"core_failures":%d,"optional_missing":%d,"checks":[' "$CORE_FAIL" "$OPT_WARN"
    local_first=1
    for item in "${JSON_ITEMS[@]}"; do
        [[ "$local_first" -eq 0 ]] && printf ','
        printf '%s' "$item"
        local_first=0
    done
    printf ']}\n'
else
    printf '\n%sSummary:%s %d core issue(s), %d optional tool(s) not installed.\n' \
        "$C_BOLD" "$C_RST" "$CORE_FAIL" "$OPT_WARN"
    if (( ${#MISSING_CORE_PKGS[@]} > 0 )); then
        uniq_core="$(printf '%s\n' "${MISSING_CORE_PKGS[@]}" | awk '!seen[$0]++' | tr '\n' ' ')"
        printf '  %sInstall core (Arch):%s     yay -S --needed %s\n' "$C_RED" "$C_RST" "$uniq_core"
    fi
    if (( ${#MISSING_OPT_PKGS[@]} > 0 )); then
        uniq_opt="$(printf '%s\n' "${MISSING_OPT_PKGS[@]}" | awk '!seen[$0]++' | tr '\n' ' ')"
        printf '  %sInstall optional (Arch):%s yay -S --needed %s\n' "$C_YLW" "$C_RST" "$uniq_opt"
    fi
fi

[[ "$CORE_FAIL" -eq 0 ]]
