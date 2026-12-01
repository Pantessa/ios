#!/bin/sh
# Build nothing; relaunch the installed debug app with launch arguments and save a screenshot.
#   Scripts/shot.sh <output.png> [launch args...]
# DEVICE=<udid> picks the simulator. The launch mosaic is skipped unless LAUNCH=1.
set -e
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DEVICE="${DEVICE:-iPhone 18 Pro}"
OUT="$1"; shift
xcrun simctl terminate "$DEVICE" com.pantessa.app >/dev/null 2>&1 || true
if [ "${LAUNCH:-0}" = 1 ]; then
  xcrun simctl launch "$DEVICE" com.pantessa.app "$@" >/dev/null
else
  xcrun simctl launch "$DEVICE" com.pantessa.app -skipLaunch YES "$@" >/dev/null
fi
sleep "${WAIT:-5}"
xcrun simctl io "$DEVICE" screenshot "$OUT" >/dev/null 2>&1
echo "$OUT"
