#!/bin/sh
# Run ReleaseShapeUITests against a Release build of the app.
#   Scripts/release-shape.sh <simulator udid> [debug derived data] [release derived data]
#
# The unit tests do not build in Release, so the test bundle comes from a Debug
# `build-for-testing` and the app under test from a Release `build`. This copies the Debug
# run's .xctestrun and points EVERY path to the Debug Pantessa.app at the Release one
# (`UITargetAppPath`, `DependentProductPaths`, `TestHostPath`): with only the first changed,
# the Debug app is installed and the test fails on the debug switch.
# It leaves the RELEASE app installed on that simulator. Install the Debug app again before
# taking screenshots there.
set -e
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
UDID="${1:?a simulator udid (never \"booted\": other simulators may be running)}"
DD="${2:-build/dd}"
REL="${3:-build/rel}"
APP="$(cd "$REL/Build/Products/Release-iphonesimulator" && pwd)/Pantessa.app"
[ -d "$APP" ] || { echo "No Release app at $APP. Build it first." >&2; exit 2; }
RUN="$(ls "$DD"/Build/Products/*.xctestrun | grep -v release-shape | head -1)"
[ -f "$RUN" ] || { echo "No .xctestrun in $DD. Run build-for-testing first." >&2; exit 2; }
OUT="$DD/Build/Products/release-shape.xctestrun"
sed "s|__TESTROOT__/Debug-iphonesimulator/Pantessa.app|$APP|g" "$RUN" > "$OUT"
TEST_RUNNER_RELEASE_CHECK=1 xcodebuild test-without-building -xctestrun "$OUT" \
  -destination "platform=iOS Simulator,id=$UDID" \
  -only-testing:PantessaUITests/ReleaseShapeUITests
