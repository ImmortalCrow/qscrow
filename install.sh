#!/usr/bin/env bash
# Safe, idempotent installer for qscrow (Hyprland + Quickshell dotfiles).
# Preserves user settings (~/.config/illogical-impulse/config.json),
# persistent state (~/.local/state/quickshell/), and Hyprland custom configs.
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
QS_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell"
TARGET_DIR="$QS_DIR/qscrow"
BACKUP_DIR="$QS_DIR/qscrow-backups"
EXECS_LUA="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland/execs.lua"

AUTO_YES=0
DRY_RUN=0
BUILD_RUST=1
WIRE_EXECS=1

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Install or update qscrow into ~/.config/quickshell/qscrow without overwriting
your saved settings, presets, or custom Hyprland configs.

Options:
  -y, --yes        Skip confirmation prompts
  -n, --dry-run    Preview actions without modifying files
      --no-rust    Skip building the optional Rust accelerator (qscrow-core)
      --no-execs   Do not update ~/.config/hypr/hyprland/execs.lua for the watchdog
  -h, --help       Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -y|--yes)      AUTO_YES=1; shift ;;
        -n|--dry-run)  DRY_RUN=1; shift ;;
        --no-rust)     BUILD_RUST=0; shift ;;
        --no-execs)    WIRE_EXECS=0; shift ;;
        -h|--help)     usage; exit 0 ;;
        *)
            echo "Error: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

confirm() {
    local prompt="$1"
    if [[ "$AUTO_YES" -eq 1 ]]; then
        return 0
    fi
    local reply=""
    read -r -p "$prompt [y/N]: " reply
    [[ "$reply" =~ ^[yY]([eE][sS])?$ ]]
}

echo "=== qscrow Installer ==="
echo "Repo   : $REPO_DIR"
echo "Target : $TARGET_DIR"
[[ "$DRY_RUN" -eq 1 ]] && echo "Mode   : DRY RUN (no files will be modified)"
echo ""

if [[ ! -f "$REPO_DIR/shell.qml" ]]; then
    echo "Error: run install.sh from the qscrow repository root." >&2
    exit 1
fi

if [[ -L "$TARGET_DIR" ]]; then
    echo "Note: $TARGET_DIR is a symlink -> $(readlink -f "$TARGET_DIR" 2>/dev/null || echo symlink)."
    echo "Skipping file copy so your symlink is untouched."
else
    if [[ -d "$TARGET_DIR" && ! -f "$TARGET_DIR/.qscrow-version" ]]; then
        TS="$(date +%Y%m%d-%H%M%S)"
        BACKUP_PATH="$BACKUP_DIR/qscrow-$TS"
        echo "Existing config found at $TARGET_DIR."
        if [[ "$DRY_RUN" -eq 1 ]]; then
            echo "[dry-run] Would back up $TARGET_DIR -> $BACKUP_PATH"
        else
            mkdir -p -- "$BACKUP_DIR"
            cp -a -- "$TARGET_DIR" "$BACKUP_PATH"
            echo "Backed up previous config to $BACKUP_PATH"
        fi
    fi

    if [[ "$BUILD_RUST" -eq 1 && -x "$REPO_DIR/scripts/build-rust.sh" ]]; then
        if command -v cargo >/dev/null 2>&1; then
            if [[ "$DRY_RUN" -eq 1 ]]; then
                echo "[dry-run] Would build optional Rust accelerator via scripts/build-rust.sh"
            elif confirm "Build optional Rust accelerator (qscrow-core, offline, ~1 MB)?"; then
                "$REPO_DIR/scripts/build-rust.sh"
            fi
        else
            echo "Note: cargo not found; skipping optional Rust accelerator (Python fallbacks active)."
        fi
    fi

    if [[ "$DRY_RUN" -eq 1 ]]; then
        "$REPO_DIR/scripts/sync-quickshell.sh" --dry-run
    else
        "$REPO_DIR/scripts/sync-quickshell.sh"
    fi
fi

# Optionally wire quickshell-watchdog.sh into ~/.config/hypr/hyprland/execs.lua
if [[ "$WIRE_EXECS" -eq 1 && -f "$EXECS_LUA" ]]; then
    if grep -q "quickshell-watchdog.sh" "$EXECS_LUA" 2>/dev/null; then
        echo "Watchdog already configured in $EXECS_LUA."
    elif grep -q 'hl\.exec_cmd("qs -c \$qsConfig")' "$EXECS_LUA" 2>/dev/null; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
            echo "[dry-run] Would update $EXECS_LUA to launch quickshell-watchdog.sh (with backup)"
        elif confirm "Update $EXECS_LUA to launch qscrow via crash-recovery watchdog?"; then
            cp -a -- "$EXECS_LUA" "${EXECS_LUA}.bak.$(date +%Y%m%d-%H%M%S)"
            python3 - "$EXECS_LUA" <<'PYEOF'
import sys
path = sys.argv[1]
with open(path, "r") as f:
    src = f.read()
old = 'hl.exec_cmd("qs -c $qsConfig")'
new = 'hl.exec_cmd("if [ -x \\"$HOME/.config/quickshell/${qsConfig:-qscrow}/scripts/quickshell-watchdog.sh\\" ]; then \\"$HOME/.config/quickshell/${qsConfig:-qscrow}/scripts/quickshell-watchdog.sh\\" \\"${qsConfig:-qscrow}\\"; else qs -c \\"${qsConfig:-qscrow}\\"; fi")'
assert old in src
with open(path, "w") as f:
    f.write(src.replace(old, new, 1))
PYEOF
            echo "Updated $EXECS_LUA (backup saved alongside it)."
        fi
    fi
fi

echo ""
if [[ -x "$REPO_DIR/scripts/doctor.sh" ]]; then
    "$REPO_DIR/scripts/doctor.sh" || true
fi

echo ""
echo "Done! To reload qscrow now:"
echo "  qs kill -c qscrow 2>/dev/null || true; sleep 1; qs -d -c qscrow >/dev/null 2>&1 < /dev/null"
