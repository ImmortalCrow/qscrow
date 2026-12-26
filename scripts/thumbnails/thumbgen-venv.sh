#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

VENV_DIR="${ILLOGICAL_IMPULSE_VIRTUAL_ENV:-}"
VENV_DIR="${VENV_DIR/#\~/$HOME}"
if [[ -n "$VENV_DIR" && -f "$VENV_DIR/bin/activate" ]]; then
    # shellcheck disable=SC1091
    source "$VENV_DIR/bin/activate"
    GIO_USE_VFS=local python3 "$SCRIPT_DIR/thumbgen.py" "$@"
    THUMBGEN_EXIT_CODE=$?
    deactivate
else
    GIO_USE_VFS=local python3 "$SCRIPT_DIR/thumbgen.py" "$@"
    THUMBGEN_EXIT_CODE=$?
fi

exit "$THUMBGEN_EXIT_CODE"
