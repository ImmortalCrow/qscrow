#!/usr/bin/env bash
# Generate a private Wi-Fi QR code PNG (WIFI:T:...;S:...;P:...;;) using nmcli + qrencode.
set -euo pipefail

umask 077
target_ssid="${1:-}"

if ! command -v nmcli >/dev/null 2>&1; then
    printf '{"ok":false,"error":"nmcli not installed"}\n'
    exit 0
fi

if ! command -v qrencode >/dev/null 2>&1; then
    printf '{"ok":false,"error":"qrencode not installed"}\n'
    exit 0
fi

# Resolve active Wi-Fi connection name if none passed
conn_name="$target_ssid"
if [ -z "$conn_name" ]; then
    conn_name=$(nmcli -t -f NAME,TYPE,DEVICE connection show --active 2>/dev/null \
        | awk -F: '$2 == "802-11-wireless" { print $1; exit }')
fi

if [ -z "$conn_name" ]; then
    printf '{"ok":false,"error":"No active Wi-Fi network"}\n'
    exit 0
fi

ssid=$(nmcli -s -g 802-11-wireless.ssid connection show "$conn_name" 2>/dev/null | head -n1 || true)
[ -z "$ssid" ] && ssid="$conn_name"
key_mgmt=$(nmcli -s -g 802-11-wireless-security.key-mgmt connection show "$conn_name" 2>/dev/null | head -n1 || true)
psk=$(nmcli -s -g 802-11-wireless-security.psk connection show "$conn_name" 2>/dev/null | head -n1 || true)

sec_type="nopass"
case "$key_mgmt" in
    wpa-psk|sae|wpa-eap) sec_type="WPA" ;;
    none) sec_type="WEP" ;;
    *) [ -n "$psk" ] && sec_type="WPA" || sec_type="nopass" ;;
esac

# Escape QR special chars (\ ; , : ")
qr_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/;/\\;/g; s/,/\\,/g; s/:/\\:/g; s/"/\\"/g'
}

esc_ssid=$(qr_escape "$ssid")
esc_psk=$(qr_escape "$psk")

if [ "$sec_type" = "nopass" ]; then
    qr_payload="WIFI:T:nopass;S:${esc_ssid};;"
else
    qr_payload="WIFI:T:${sec_type};S:${esc_ssid};P:${esc_psk};;"
fi

out_dir="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}}/quickshell"
mkdir -p -m 700 -- "$out_dir"
out_file="${out_dir}/wifi-qr.png"

qrencode -s 10 -m 2 -l M -t PNG -o "$out_file" -- "$qr_payload"

python3 - "$ssid" "$psk" "$sec_type" "$out_file" <<'PY'
import json, sys
print(json.dumps({
    "ok": True,
    "ssid": sys.argv[1],
    "password": sys.argv[2],
    "security": sys.argv[3],
    "qrPath": sys.argv[4],
}))
PY
