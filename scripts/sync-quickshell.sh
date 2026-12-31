#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
TARGET_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/qscrow"

DRY_RUN=0
PULL_MODE=0

usage() {
    cat <<'EOF'
Usage: sync-quickshell.sh [OPTIONS]

Sync this qscrow repository with the live Quickshell config directory
(${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/qscrow).

Options:
  -n, --dry-run   Preview rsync changes without modifying files
      --pull      Sync live Quickshell config back into this repository
  -h, --help      Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -n|--dry-run)
            DRY_RUN=1
            shift
            ;;
        --pull)
            PULL_MODE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! command -v rsync >/dev/null 2>&1; then
    echo "Error: rsync is required but not found in PATH." >&2
    exit 1
fi

if [[ ! -f "$REPO_DIR/shell.qml" ]]; then
    echo "Error: repository root '$REPO_DIR' does not contain shell.qml." >&2
    exit 1
fi

canonicalize_path() {
    local path="$1"
    if command -v realpath >/dev/null 2>&1; then
        realpath -m -- "$path"
    elif command -v readlink >/dev/null 2>&1; then
        readlink -f -- "$path" 2>/dev/null || printf '%s\n' "$path"
    else
        printf '%s\n' "$path"
    fi
}

RESOLVED_REPO="$(canonicalize_path "$REPO_DIR")"
RESOLVED_TARGET="$(canonicalize_path "$TARGET_DIR")"
RESOLVED_HOME="$(canonicalize_path "$HOME")"

if [[ -z "$TARGET_DIR" || -z "$RESOLVED_TARGET" || "$TARGET_DIR" == "/" || "$RESOLVED_TARGET" == "/" || "$TARGET_DIR" == "$HOME" || "$RESOLVED_TARGET" == "$RESOLVED_HOME" || "$TARGET_DIR" == "$REPO_DIR" || "$RESOLVED_TARGET" == "$RESOLVED_REPO" ]]; then
    echo "Error: refusing unsafe target directory: '$TARGET_DIR' (resolves to '$RESOLVED_TARGET')" >&2
    exit 1
fi

RSYNC_EXCLUDES=(
    --exclude='.git/'
    --exclude='__pycache__/'
    --exclude='*.pyc'
    --exclude='*.pyo'
    --exclude='.pytest_cache/'
    --exclude='.DS_Store'
    --exclude='.env'
    --exclude='.env.*'
    --exclude='*.local'
    --exclude='.cache/'
    --exclude='rust/qscrow-core/target/'
    --filter='P .qscrow-version'
    --exclude='.qscrow-version'
)

RSYNC_EXTRA=()
if [[ "$DRY_RUN" -eq 1 ]]; then
    RSYNC_EXTRA+=(--dry-run --itemize-changes)
fi

if [[ "$PULL_MODE" -eq 1 ]]; then
    if [[ ! -d "$TARGET_DIR" || ! -f "$TARGET_DIR/shell.qml" ]]; then
        echo "Error: live Quickshell directory '$TARGET_DIR' does not exist or lacks shell.qml." >&2
        exit 1
    fi
    echo "Syncing live config -> repo: $TARGET_DIR -> $REPO_DIR"
    # Never pass --delete-excluded on --pull so $REPO_DIR/.git is always preserved.
    rsync -a --delete "${RSYNC_EXCLUDES[@]}" "${RSYNC_EXTRA[@]}" "$TARGET_DIR/" "$REPO_DIR/"
else
    echo "Syncing repo -> live config: $REPO_DIR -> $TARGET_DIR"
    if [[ "$DRY_RUN" -eq 0 ]]; then
        mkdir -p "$TARGET_DIR"
    elif [[ ! -d "$(dirname -- "$TARGET_DIR")" ]]; then
        echo "[dry-run] Would create directory: $TARGET_DIR"
        exit 0
    fi
    rsync -a --delete --delete-excluded "${RSYNC_EXCLUDES[@]}" "${RSYNC_EXTRA[@]}" "$REPO_DIR/" "$TARGET_DIR/"
    if [[ "$DRY_RUN" -eq 0 ]] && command -v git >/dev/null 2>&1 && [[ -d "$REPO_DIR/.git" ]]; then
        git -C "$REPO_DIR" rev-parse HEAD > "$TARGET_DIR/.qscrow-version" 2>/dev/null || true
    fi
fi
