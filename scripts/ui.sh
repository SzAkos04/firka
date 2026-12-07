#!/bin/zsh
# UI tests without the rest of scripts/test.sh, for quick feedback while working on a screen.
#   scripts/ui.sh                     # the whole UI suite (contrast, Dynamic Type, dates, every journey)
#   scripts/ui.sh smoke               # scripts/ui-smoke.txt: one test per tab and route, a couple of minutes
#   scripts/ui.sh testChartReadoutReadable testReportCard   # just these
# Builds what changed first (xcodebuild test), so a source or fixture edit can't run stale products.
# Results: build/ui/<what>.xcresult. Before a release: scripts/test.sh (unit tests, other time zone, Release build too).
set -euo pipefail
cd ${0:A:h:h}
SIM_ID=$(scripts/simulator.sh)
xcrun simctl boot "$SIM_ID" 2>/dev/null || true
ONLY=()
case ${1:-all} in
  all) ONLY=(-only-testing:FirkaUITests); what=all ;;
  smoke) ONLY=(-only-testing @scripts/ui-smoke.txt); what=smoke ;;
  *) for t in "$@"; do ONLY+=(-only-testing:FirkaUITests/FirkaUITests/$t); done; what=${1} ;;
esac
rm -rf "build/ui/$what.xcresult"
xcodebuild test -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath build/test \
  -parallel-testing-enabled NO "${ONLY[@]}" -resultBundlePath "build/ui/$what.xcresult" -quiet
echo "OK: build/ui/$what.xcresult"
