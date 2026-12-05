#!/bin/zsh
# Everything that should pass before a release: the unit and UI tests in the simulator, the push server's and
# the scripts' own tests, then a Release build for a real iPhone (unsigned, so it needs no phone or account).
#   scripts/test.sh                      # first available iPhone simulator
#   SIM="iPhone 17" scripts/test.sh
#   FAST=1 scripts/test.sh               # unit tests only (seconds instead of minutes; no UI tests)
# Build products stay in build/ (gitignored) between runs, so only what changed is recompiled.
set -euo pipefail
cd ${0:A:h:h}
OUT=build

echo "== push server and scripts"
# files, not folders: Node 22 (the server's) takes no folders. Each check stops the release on its own.
node --test 'server/push/*.test.mjs' 'scripts/*.test.mjs' || { echo "SERVER/SCRIPT TESTS FAILED"; exit 1; }
scripts/renew-on-iphone.test.sh >/dev/null || { echo "RENEW SCRIPT TESTS FAILED"; exit 1; }
scripts/simulator.test.sh >/dev/null || { echo "SIMULATOR SCRIPT TESTS FAILED"; exit 1; }
scripts/test-sh.test.sh >/dev/null || { echo "TEST.SH TESTS FAILED"; exit 1; }

SIM_ID=$(scripts/simulator.sh)   # by id: one name can be in several runtimes
echo "== tests on ${SIM:-the first iPhone} ($SIM_ID)"
xcrun simctl boot "$SIM_ID" 2>/dev/null || true   # an already-booted simulator is fine
ONLY=(); [[ -n ${FAST:-} ]] && ONLY=(-only-testing:FirkaTests)
xcodebuild test -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath "$OUT/test" "${ONLY[@]}" -quiet \
  || { echo "TESTS FAILED"; exit 1; }
# school days are Budapest's whatever the phone's zone: the unit tests again on a phone in Los Angeles
TEST_RUNNER_TZ=America/Los_Angeles xcodebuild test -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" \
  -derivedDataPath "$OUT/test" -only-testing:FirkaTests -quiet || { echo "TESTS FAILED (time zone America/Los_Angeles)"; exit 1; }

echo "== Release build for iPhone"
xcodebuild build -scheme Firka -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$OUT/release" \
  CODE_SIGNING_ALLOWED=NO -quiet || { echo "RELEASE BUILD FAILED"; exit 1; }

echo "OK"
