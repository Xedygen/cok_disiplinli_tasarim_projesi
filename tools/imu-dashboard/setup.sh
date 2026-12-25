#!/bin/sh
# One-time PC setup: NetworkManager profile for the robot's Wi-Fi, from firmware/robot/include/secrets.h.
# Linux with nmcli. Then: python3 dashboard.py (or --join). Re-running updates the profile.
set -eu
cd "$(dirname "$0")"
SECRETS=../../firmware/robot/include/secrets.h
SSID=$(sed -n 's/^#define AP_SSID "\(.*\)".*/\1/p' "$SECRETS")
PASS=$(sed -n 's/^#define AP_PASSWORD "\(.*\)".*/\1/p' "$SECRETS")
[ -n "$SSID" ] && [ -n "$PASS" ] || { echo "AP_SSID/AP_PASSWORD not found in $SECRETS" >&2; exit 1; }
command -v python3 >/dev/null || { echo "python3 missing" >&2; exit 1; }
mkdir -p "$HOME/cdtp-logs"
nmcli con delete id "$SSID" >/dev/null 2>&1 || true
# no default route: the PC keeps internet on its other link while on the robot AP
nmcli con add type wifi con-name "$SSID" ssid "$SSID" wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$PASS" \
  ipv4.never-default yes ipv6.method ignore >/dev/null
echo "Wi-Fi profile '$SSID' saved. Connect: nmcli -w 20 con up id $SSID"
echo "Then: python3 dashboard.py   and open http://localhost:8000"
