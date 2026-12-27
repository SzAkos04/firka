#!/bin/zsh
# Firka's tests. AGENTS.md › Testing says which to run for a change.
#   scripts/test.sh                       the complete release verification, before every commit, release and phone
#                                         install: Node and script tests, the unit and UI tests (the EventKit adapter
#                                         must have run), the unit tests again on a phone in America/Los_Angeles (but
#                                         those in scripts/los-angeles-skip.txt), an unsigned Release build for a real iPhone
#   FAST=1 scripts/test.sh                development: every unit test, one pass, nothing else
#   ONLY="ScreenLogicTests,Global.Sync" scripts/test.sh
#                                         development: these unit suites or tests (Suite/test), checked against the
#                                         suites' own @Test declarations before anything starts, and against what ran
#   LA=1 (with FAST or ONLY)              the same tests once more in America/Los_Angeles, without rebuilding
# Only an unset FAST/ONLY/LA means "not given": an empty one is an error, never the complete run.
# The complete run's script tests and Release build go beside the rest (their output: build/<name>.log), and end with it.
# Settings (scripts/common.sh): SIM, SIM_UDID, JOBS (default 2), THERMAL_WAIT, KEEP_SIM, SIM_WAIT. Products stay in build/
# between runs, so only what changed is compiled; the tests are built once per run and every pass reuses that build.
# Development runs say so at the end: they never stand in for the complete run.
set -euo pipefail
cd ${0:A:h:h}

usage() {
  cat <<'USAGE'
Settings go before the command; scripts/test.sh takes no arguments:
  scripts/test.sh                                         the complete release verification
  FAST=1 scripts/test.sh                                  every unit test, once
  ONLY="ScreenLogicTests,Global.Sync" scripts/test.sh     these unit suites or tests (Suite/test)
  ONLY="ScreenLogicTests" LA=1 scripts/test.sh            ...and again in America/Los_Angeles
  UI tests: scripts/ui.sh <testName...> | smoke | all     AGENTS.md › Testing says which to run
USAGE
}
# an argument is never a setting: `scripts/test.sh ONLY=X` must not become the complete run
if (( $# )); then
  [[ $# == 1 && ( $1 == --help || $1 == -h ) ]] && { usage; exit 0 }
  echo "scripts/test.sh takes no arguments (got: $*)."
  usage
  exit 2
fi
source scripts/common.sh

[[ -z ${FAST+x} || $FAST == 1 ]] || { echo "FAST is 1 or unset (got '$FAST')"; exit 2; }
[[ -z ${LA+x} || $LA == 1 ]] || { echo "LA is 1 or unset (got '$LA')"; exit 2; }
if [[ -n ${ONLY+x} && -z ${ONLY//[[:space:],]/} ]]; then echo "ONLY is empty ('$ONLY'): name the tests, or leave ONLY unset for the complete run"; exit 2; fi
FAST=${FAST-} ONLY=${ONLY-} LA=${LA-}
[[ -n $FAST && -n $ONLY ]] && { echo "FAST=1 or ONLY=…, not both"; exit 2; }
[[ -n $LA && -z $FAST$ONLY ]] && { echo "LA=1 goes with FAST=1 or ONLY=… (the complete run has its Los Angeles pass anyway)"; exit 2; }

# Every Swift Testing test in FirkaTests, as "<suite path>\t<name(labels:)>": a @Test func (the attribute may span lines)
# belongs to the type declared at the file's top level, or nested in `extension Global`. Helper types have none.
inventory() {
  awk '
    function owner(line,   m) { match(line, /(struct|class|enum|actor|extension) [A-Za-z0-9_]+/); split(substr(line, RSTART, RLENGTH), m, " "); return m[2] }
    function fullname(line,   s, i, c, d, cur, n, parts, k, tok, out) {
      match(line, /func [A-Za-z0-9_]+\(/)
      s = substr(line, RSTART + RLENGTH); d = 0; cur = ""; n = 0
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "(" || c == "[" || c == "{") d++
        if (c == ")" || c == "]" || c == "}") { if (d == 0) break; d-- }
        if (c == "," && d == 0) { parts[++n] = cur; cur = "" } else cur = cur c
      }
      parts[++n] = cur; out = ""
      for (k = 1; k <= n; k++) { tok = parts[k]; sub(/^[ \t]+/, "", tok); sub(/[ :].*/, "", tok); if (tok != "") out = out tok ":" }
      return substr(line, RSTART + 5, RLENGTH - 6) "(" out ")"
    }
    FNR == 1 { top = ""; nested = ""; inglobal = 0; pending = 0 }
    /^extension Global \{/ { inglobal = 1; next }
    inglobal && /^\}/ { inglobal = 0; nested = ""; next }
    !inglobal && /^([^ \/][^\/]* )?(struct|class|enum|actor|extension) [A-Za-z0-9_]+/ { top = owner($0); pending = 0 }
    inglobal && /^    [^ ].*(struct|class|enum|actor) [A-Za-z0-9_]+/ { nested = "Global/" owner($0); pending = 0 }
    /^[ \t]*@Test/ { pending = 1 }
    /func [A-Za-z0-9_]+\(/ {
      if (pending && (inglobal ? nested : top) != "") print (inglobal ? nested : top) "\t" fullname($0)
      pending = 0
    }
  ' FirkaTests/*.swift
}

# ONLY's entries: Suite, Global.Suite (a serialized one; the bare name finds it too), Global, Suite/test or
# Suite/test(labels:). Each must name a suite with tests and, for a test, one of that suite's own @Test functions;
# -only-testing then gets FirkaTests/Global/Sync and Swift Testing's full names (finishedTestFixture(_:_:_:)).
selection() {
  local line sel name t spath matches
  local -A suites
  local tests=()
  for line in ${(f)"$(inventory)"}; do
    suites[${line%%$'\t'*}]=1
    [[ ${line%%$'\t'*} == Global/* ]] && suites[Global]=1
    tests+=("${line/$'\t'//}")
  done
  for sel in "${(@s:,:)ONLY}"; do
    sel=${sel//[[:space:]]##/ }; sel=${sel# }; sel=${sel% }
    [[ -n $sel ]] || { echo "ONLY has an empty entry: '$ONLY'" >&2; return 1; }
    [[ $sel == FirkaUITests* ]] && { echo "ONLY is for unit tests; UI tests: scripts/ui.sh ${sel:t}" >&2; return 1; }
    [[ $sel =~ '^(Global\.)?[A-Za-z_][A-Za-z0-9_]*(/[A-Za-z_][A-Za-z0-9_]*(\(([A-Za-z_][A-Za-z0-9_]*:)*\))?)?$' ]] \
      || { echo "ONLY: '$sel' isn't Suite, Global.Suite, Suite/test or Suite/test(labels:)" >&2; return 1; }
    name=${sel%%/*} t=${sel#$name}; t=${t#/}
    if [[ $name == Global.* ]]; then spath=Global/${name#Global.}
    elif (( ${+suites[$name]} )); then spath=$name
    else spath=Global/$name
    fi
    (( ${+suites[$spath]} )) || { echo "ONLY: '$sel': no test suite ${name} in FirkaTests (a helper type, a file name or a typo?)" >&2; return 1; }
    if [[ -n $t ]]; then
      if [[ $t == *\(* ]]; then matches=(${(M)tests:#$spath/$t})
      else matches=(${(M)tests:#$spath/$t\(*}); fi
      (( $#matches )) || { echo "ONLY: '$sel': no @Test $t in $spath" >&2; return 1; }
      (( $#matches == 1 )) || { echo "ONLY: '$sel': several @Test $t in $spath: give its labels, e.g. ${matches[1]#$spath/}" >&2; return 1; }
      spath=$matches[1]
    fi
    print -r -- "-only-testing:FirkaTests/$spath"
  done
}

if [[ -n $ONLY ]]; then
  picked=$(selection) || exit 2
  TESTS=(${(f)picked})
elif [[ -n $FAST ]]; then
  TESTS=(-only-testing:FirkaTests)
else
  # what the Los Angeles pass leaves out: checked like ONLY's entries, before anything starts
  SKIP=(${(f)"$(sed -E 's/#.*//; s/[[:space:]]+$//; /^$/d' scripts/los-angeles-skip.txt)"})
  if (( $#SKIP )); then
    picked=$(ONLY=${(j:,:)SKIP}; selection) || { echo "scripts/los-angeles-skip.txt names what isn't there (above)"; exit 2; }
    SKIP=(${${(f)picked}/#-only-/-skip-})
  fi
  # What needs no simulator runs beside what does, each into its own log: these checks now, the Release build once the tests
  # are built. Each stops the release on its own (`finish`), at the latest before the "OK".
  echo "== push server and scripts, beside the build"
  # files, not folders: Node 22 (the server's) takes no folders
  beside checks "SERVER/SCRIPT TESTS FAILED" node --test 'server/push/*.test.mjs' 'scripts/*.test.mjs'
  beside renew "RENEW SCRIPT TESTS FAILED" scripts/renew-on-iphone.test.sh
  beside simulator "SIMULATOR SCRIPT TESTS FAILED" scripts/simulator.test.sh
  beside test-sh "TEST.SH TESTS FAILED" scripts/test-sh.test.sh
  TESTS=()
fi

build_tests "${TESTS[@]}" || { echo "BUILD FAILED"; exit 1; }
if [[ -z $FAST$ONLY ]]; then
  echo "== Release build for iPhone, beside the tests"
  beside release "RELEASE BUILD FAILED" build "the Release build" build -scheme Firka -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath $OUT/release CODE_SIGNING_ALLOWED=NO
fi
take_simulator
if [[ -n $FAST$ONLY ]]; then
  what=${${FAST:+unit}:-only}
  run_tests $OUT/results/$what.xcresult - "${TESTS[@]}" || { echo "TESTS FAILED"; exit 1; }
  [[ -n $LA ]] && { run_tests $OUT/results/$what-la.xcresult America/Los_Angeles "${TESTS[@]}" || { echo "TESTS FAILED (time zone America/Los_Angeles)"; exit 1; } }
  echo "OK (development run: not a release verification; scripts/test.sh before a commit, release or phone install)"
  exit 0
fi

finish checks renew simulator  # done by now; the runner's own tests take a minute
# The EventKit adapter's tests need calendar access; the unit tests go first, and a UI test takes it back.
BUNDLE=$(plutil -extract CFBundleIdentifier raw -o - $OUT/test/Build/Products/Debug-iphonesimulator/Firka.app/Info.plist 2>/dev/null) || BUNDLE=""
grant_calendar() { [[ -n $BUNDLE ]] && xcrun simctl privacy "$SIM_ID" grant calendar "$BUNDLE" }
show_keyboard
grant_calendar 2>/dev/null || true   # refused: recovered below
: ${PICTURES:=0}
run_tests $OUT/results/all.xcresult - || { echo "TESTS FAILED"; exit 1; }
finish test-sh
# Both bundles must have run: judged on their own, before anything else, and never recovered here.
gaps=$(ran_check $OUT/results/all.xcresult FirkaTests FirkaUITests | grep -v '^skipped test:') || true
[[ -z $gaps ]] || { echo "INCOMPLETE release verification: ${(j:, :)${(f)gaps}}"; exit 1; }
# Every EventKit adapter test (from the sources) must have run. The suite skips itself without calendar access: then grant
# it (the app is installed by now) and run just those tests on the same build, each checked again.
ADAPTER=(${(f)"$(inventory | awk -F'\t' '$1 == "EventKitCalendarsTests" { print "FirkaTests/" $1 "/" $2 }')"})
(( $#ADAPTER )) || { echo "INCOMPLETE release verification: no EventKit adapter tests (EventKitCalendarsTests) in FirkaTests"; exit 1; }
gaps=$(ran_check $OUT/results/all.xcresult $ADAPTER | grep -v '^skipped test:') || true
if [[ -n $gaps ]]; then
  echo "== EventKit adapter tests that didn't run: ${(j:, :)${(f)gaps}}; granting calendar access and running them alone"
  grant_calendar \
    && run_tests $OUT/results/eventkit.xcresult - ${ADAPTER/#/-only-testing:} \
    || { echo "INCOMPLETE release verification: the EventKit adapter tests didn't all run (calendar access on $SIM_ID)"; exit 1; }
fi
# school days are Budapest's whatever the phone's zone: the unit tests again on a phone in Los Angeles
run_tests $OUT/results/unit-la.xcresult America/Los_Angeles -only-testing:FirkaTests $SKIP || { echo "TESTS FAILED (time zone America/Los_Angeles)"; exit 1; }
give_back_simulator

finish release
echo "OK: complete release verification"
