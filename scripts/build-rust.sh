#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
CRATE_DIR="$REPO_DIR/rust/qscrow-core"
OUT_DIR="$REPO_DIR/scripts/bin"
OUT_BIN="$OUT_DIR/qscrow-core"

if ! command -v cargo >/dev/null 2>&1; then
    echo "Error: cargo not found in PATH. Install rust (e.g. sudo pacman -S rust)." >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
cargo build --release --manifest-path "$CRATE_DIR/Cargo.toml"
cp -f "$CRATE_DIR/target/release/qscrow-core" "${OUT_BIN}.tmp.$$"
chmod +x "${OUT_BIN}.tmp.$$"
mv -f "${OUT_BIN}.tmp.$$" "$OUT_BIN"
echo "Built $OUT_BIN ($(du -h "$OUT_BIN" | cut -f1))"
