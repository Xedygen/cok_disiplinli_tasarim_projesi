#!/usr/bin/env bash
# Build + flash the robot, then put this PC back on the robot's SoftAP (the reset drops it).
set -euo pipefail
cd "$(dirname "$0")"
PORT=${1:-/dev/ttyACM0}
PLATFORMIO_BUILD_DIR=$HOME/.cache/cdtp-robot-build ~/.local/share/uv/tools/platformio/bin/pio run -t upload --upload-port "$PORT"
# Boot takes ~8 s (gyro calibration runs before Wi-Fi), up to ~25 s if it retries.
for _ in $(seq 1 20); do
    sleep 3
    nmcli dev wifi rescan 2>/dev/null || true
    if timeout 15 nmcli --wait 10 con up CDTP-Robot >/dev/null 2>&1; then echo "wifi: on CDTP-Robot"; exit 0; fi
done
echo "wifi: CDTP-Robot not found after 60 s (robot crashed or not booted?)" >&2
exit 1
