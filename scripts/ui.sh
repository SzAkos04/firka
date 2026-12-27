#!/bin/zsh
# UI tests alone, for a screen being worked on (development; scripts/test.sh is the release verification).
#   scripts/ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList   # just these, one build, one run
#   scripts/ui.sh smoke    # scripts/ui-smoke.txt: one journey per tab and route, a couple of minutes
#   scripts/ui.sh all      # every UI test: slow and hot, rarely the right choice
# Names are exact XCTest journeys (`func test…()` of FirkaUITests), checked before anything starts, and each must
# have run. Their screenshots are in the result, not those of all and smoke (PICTURES=1 or 0 decides). Builds what changed first, so a source or fixture edit can't run stale products. Settings as
# scripts/test.sh (SIM, SIM_UDID, JOBS, THERMAL_WAIT, KEEP_SIM, SIM_WAIT, PICTURES). Results: build/ui/<what>.xcresult.
set -euo pipefail
cd ${0:A:h:h}
source scripts/common.sh

# a journey: test…, letters and digits only, declared as `    func <name>()` in FirkaUITests (not private, no arguments)
journey() { [[ $1 =~ '^test[A-Za-z0-9_]+$' ]] && grep -qE "^    func $1\(\)( async)?( throws)? \{" FirkaUITests/*.swift }

TESTS=()
case ${1:-} in
  "") echo "Which UI tests? scripts/ui.sh <testName…> | smoke | all"; exit 2 ;;
  all|smoke) (( $# == 1 )) || { echo "scripts/ui.sh $1 takes nothing after it (got: ${@:2})"; exit 2; }; : ${PICTURES:=0} ;|
  all) TESTS=(-only-testing:FirkaUITests); what=all ;;
  smoke)
    for t in ${(f)"$(<scripts/ui-smoke.txt)"}; do
      [[ $t == FirkaUITests/FirkaUITests/* ]] && journey ${t:t} || { echo "scripts/ui-smoke.txt: '$t' is no UI journey in FirkaUITests"; exit 2; }
      TESTS+=(-only-testing:$t)
    done
    (( $#TESTS )) || { echo "scripts/ui-smoke.txt lists no tests"; exit 2; }
    what=smoke ;;
  *) for t in "$@"; do
       journey $t || { echo "No UI journey '$t' in FirkaUITests (exact name of a func test…())"; exit 2; }
       TESTS+=(-only-testing:FirkaUITests/FirkaUITests/$t)
     done
     what=$1 ;;
esac

build_tests "${TESTS[@]}" || { echo "BUILD FAILED"; exit 1; }
take_simulator
show_keyboard
run_tests build/ui/$what.xcresult - "${TESTS[@]}" || { echo "UI TESTS FAILED"; exit 1; }
echo "OK: build/ui/$what.xcresult (development run: not a release verification)"
