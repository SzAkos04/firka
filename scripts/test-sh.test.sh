#!/bin/zsh
# Tests for scripts/test.sh and scripts/ui.sh with stub commands (no simulator, no build):
# - the complete release run: Node and script tests (every pass/fail mix), one build, unit + UI tests, the unit tests
#   again in America/Los_Angeles without rebuilding, the Release build; the EventKit adapter must have run;
#   development settings can't weaken it, and an empty one can't start it
# - FAST=1, ONLY=… (checked against the suites' own @Test declarations, then against what xcresult says ran), LA=1
# - JOBS, nice, the simulator's pin and boot ownership, waiting for (and stopping on) a hot Mac, one run at a time
# - several agents: one lock whatever TMPDIR says, who holds it, waiting for it, scripts/with-simulator.sh, a worktree's
#   missing local settings; builds never hold the simulator, go one at a time, and one run at a time per worktree
# - scripts/ui.sh: exact journey names, the smoke list, what ran
# - this file leaves no temporary folders behind
# Run: scripts/test-sh.test.sh
set -u
DIR=${0:A:h}
fails=0 n=0
[[ -n ${TEST_FORCE_FAIL:-} ]] && fails=1   # the cleanup checks: a failing run
# this run's own folder, under TMPDIR (an explicit template: macOS `mktemp -d` alone ignores TMPDIR); removed on exit
# with the background processes this run started, and nothing else is
BG=()
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/firka-test-sh.XXXXXX" 2>/dev/null) && [[ -n $ROOT && -d $ROOT ]] \
  || { print "Can't create a temporary folder in ${TMPDIR:-/tmp}: set TMPDIR to a writable folder."; exit 2; }
trap '(( $#BG )) && kill $BG 2>/dev/null; rm -rf -- "$ROOT"' EXIT
trap 'exit 130' INT TERM
check() { if eval "$2"; then print "ok   $1"; else print "FAIL $1"; print "     ran: $calls"; print "     said: ${out//$'\n'/ | }"; fails=$((fails + 1)); fi }

# The scripts under test and the stub commands
make_stubs() {
  local S=$ROOT/stubs name
  mkdir -p "$S/scripts" "$S/bin"
  cp "$DIR/test.sh" "$DIR/ui.sh" "$DIR/common.sh" "$DIR/with-simulator.sh" "$S/scripts/"
  for name in renew-on-iphone simulator; do
    print "#!/bin/zsh\nprint $name.test.sh >> \$STUB_DIR/calls\nexit \${${(U)name//-/_}_RC:-0}" > "$S/scripts/$name.test.sh"
  done
  print '#!/bin/zsh\nexit ${TEST_SH_RC:-0}' > "$S/scripts/test-sh.test.sh"   # this test itself, not again
  # like the real one: without SIM in its environment it falls back to the first iPhone
  print '#!/bin/zsh\nprint simulator.sh >> $STUB_DIR/calls\n[[ -n ${SIM:-} ]] || { print FIRST-IPHONE; exit 0 }\nprint ${PICK:-SIMID}' > "$S/scripts/simulator.sh"
  # the Mac's thermal state: one line of $T/thermal per call, then nominal; critical before the steps named HOT_FOR
  print '#!/bin/zsh\n[[ -n ${HOT_FOR:-} && $1 == *$HOT_FOR* ]] && { print critical; exit 0 }\nf=$STUB_DIR/thermal\nif [[ -s $f ]]; then head -1 $f; tail -n +2 $f > $f.n; mv $f.n $f; else print nominal; fi' > "$S/scripts/thermal.sh"
  print '#!/bin/zsh\nprint node >> $STUB_DIR/calls\nexit ${NODE_RC:-0}' > "$S/bin/node"
  print '#!/bin/zsh\nprint sleep $1 >> $STUB_DIR/calls' > "$S/bin/sleep"
  # an xcodebuild left on the simulator (XCODEBUILD_PID); the booted simulator's launchd_sim: one line of $T/pids per call (the last one stays), else SIM_PID
  print '#!/bin/zsh\n[[ "$*" == *xcodebuild* ]] && { print -rn -- "${XCODEBUILD_PID:-}"; exit 0 }\nf=$STUB_DIR/pids\nif [[ -s $f ]]; then head -1 $f; (( $(wc -l < $f) > 1 )) && { tail -n +2 $f > $f.n; mv $f.n $f }\nelif [[ -n ${SIM_PID:-} ]]; then print $SIM_PID; fi' > "$S/bin/pgrep"
  cat > "$S/bin/xcodebuild" <<'STUB'
#!/bin/zsh
act="" cfg="" jobs=- serial=n only=() skip=()
while (( $# )); do
  case $1 in
    build|build-for-testing|test-without-building|test) act=$1 ;;
    -jobs) jobs=$2; shift ;;
    -configuration) cfg=" $2"; shift ;;
    -parallel-testing-enabled) [[ $2 == NO ]] && serial=y; shift ;;
    -only-testing:*) only+=(${1#-only-testing:}) ;;
    -only-testing) only+=($2); shift ;;
    -skip-testing:*) skip+=(${1#-skip-testing:}) ;;
  esac
  shift
done
zmodload zsh/system; : >> $STUB_DIR/lock
sim=held; zsystem flock -t 0 -f simfd $STUB_DIR/lock 2>/dev/null && { sim=free; zsystem flock -u $simfd }
print -r -- "xcodebuild $act$cfg jobs=$jobs serial=$serial tz=${TEST_RUNNER_TZ:--} nice=$(ps -o nice= -p $$ | tr -d ' ') sim=$sim only=${(j:,:)only}${skip:+ skip=${(j:,:)skip}}" >> $STUB_DIR/calls
[[ $act == test-without-building ]] && print ${TEST_RUNNER_FIRKA_NO_PICTURES:-0} >> $STUB_DIR/no-pictures
[[ $act == test-without-building ]] && print -rl -- $only > $STUB_DIR/last-only
[[ -n ${INTERRUPT:-} && $act == test-without-building ]] && { kill -INT $PPID; /bin/sleep 1 }
[[ -n ${EXTERNAL_SHUTDOWN:-} && $act == test-without-building ]] && print Shutdown > $STUB_DIR/state
[[ $act == test-without-building ]] && exit ${TEST_RC:-0}   # failing tests
if [[ $cfg == " Release" ]]; then
  [[ -n ${RELEASE_HANGS:-} ]] && { print $$ > $STUB_DIR/release-pid; exec /bin/sleep 30 }
  # a Release build longer than the tests: over once the simulator is shut down and its lock free
  [[ -n ${RELEASE_LONG:-} ]] && { for i in {1..100}; do
      grep -q "simctl shutdown" $STUB_DIR/calls && zsystem flock -t 0 -f simfd $STUB_DIR/lock 2>/dev/null && { print "release after it" >> $STUB_DIR/calls; exit 0 }
      /bin/sleep 0.1
    done; exit 65 }
  [[ -n ${RELEASE_RC:-} ]] && exit $RELEASE_RC
fi
exit ${XCODEBUILD_RC:-0}                                    # a failing build
STUB
  cat > "$S/bin/xcrun" <<'STUB'
#!/bin/zsh
if [[ $1 == xcresulttool && $4 == summary ]]; then
  print "{\"passedTests\":${PASSED:-5},\"failedTests\":${FAILED:-0},\"skippedTests\":${SKIPPED:-0}}"; exit 0
fi
if [[ $1 == xcresulttool && $4 == tests ]]; then
  entries=()
  if [[ -n ${RAN+x} ]]; then
    entries=(${=RAN})
  else
    sel=(${(f)"$(<$STUB_DIR/last-only)"})
    E=FirkaTests/EventKitCalendarsTests
    ek() { case $1 in
      passed) entries+=("Passed:$E/roundTrip()" "Passed:$E/ownershipAtTheWrite()") ;;
      skipped) entries+=("Skipped:$E/roundTrip()" "Skipped:$E/ownershipAtTheWrite()") ;;
      partial) entries+=("Passed:$E/roundTrip()" "Skipped:$E/ownershipAtTheWrite()") ;;
    esac }
    if (( ! $#sel )); then
      [[ ${UNIT_ALL:-present} == present ]] && { entries+=("Passed:FirkaTests/ScreenLogicTests/a()"); ek ${EVENTKIT_ALL:-passed} }
      [[ ${UI_ALL:-present} == present ]] && entries+=("Passed:FirkaUITests/FirkaUITests/testA")
    else
      adapter=0
      for s in $sel; do
        if [[ $s == $E* ]]; then adapter=1
        elif [[ $s == *\) || $s == FirkaUITests/FirkaUITests/* ]]; then entries+=("Passed:$s")
        else entries+=("Passed:$s/x()"); fi
      done
      (( adapter )) && ek ${EVENTKIT_RERUN:-passed}
    fi
  fi
  print -n '{"testNodes":[{"nodeType":"Test Plan","children":['
  first=1
  for e in $entries; do
    (( first )) || print -n ,; first=0
    print -rn -- "{\"nodeType\":\"Test Case\",\"result\":\"${e%%:*}\",\"nodeIdentifierURL\":\"test://com.apple.xcode/Firka/${e#*:}\"}"
  done
  print ']}]}'
  exit 0
fi
if [[ $1 == simctl ]]; then
  case $2 in
    list) print "    test (SIMID) ($(cat $STUB_DIR/state 2>/dev/null || print ${SIM_STATE:-Booted}))" ;;
    boot) print "simctl boot" >> $STUB_DIR/calls; (( ${BOOT_RC:-0} )) && exit $BOOT_RC; print Booted > $STUB_DIR/state ;;
    shutdown) print "simctl shutdown $3" >> $STUB_DIR/calls; (( ${SHUTDOWN_RC:-0} )) && exit $SHUTDOWN_RC; print Shutdown > $STUB_DIR/state ;;
    *) print -r -- "simctl ${@:2}" >> $STUB_DIR/calls ;;
  esac
fi
exit 0
STUB
  chmod +x "$S/scripts/"* "$S/bin/"*
}

# A project copy with stub commands, under $ROOT. Stubs log one line each to $T/calls; xcodebuild logs its action and
# what matters:  xcodebuild <action> [Release] jobs=<-jobs or -> serial=<y|n> tz=<TEST_RUNNER_TZ or -> nice=<n> sim=<held|free> only=<…>
# xcresulttool answers with synthetic results: every selection of the last test pass ran and passed (RAN overrides:
# "Passed:FirkaTests/A/b() Skipped:…"); the complete pass has a unit test, a UI test and the EventKit adapter
# (EVENTKIT_ALL, EVENTKIT_RERUN: passed, skipped or missing).
setup() {
  n=$((n + 1))
  (( n > ${TEST_SH_STOP_AFTER:-1000000} )) && exit $(( fails > 0 ))   # the cleanup checks at the end of this file
  T=$ROOT/case$n
  mkdir -p "$T/proj/scripts" "$T/proj/FirkaTests" "$T/proj/FirkaUITests" "$T/bin"
  [[ -n ${TEST_HANG:-} ]] && { : > "$ROOT/hanging"; /bin/sleep 30 & BG+=($!); wait $! }   # the cleanup checks: stopped mid-run
  # the scripts and stubs are the same in every case: made once, then hard links. macOS scans each new executable at its
  # first start (~60 ms, a hard link isn't new): with new ones in every case this suite took 87 s
  [[ -d $ROOT/stubs ]] || make_stubs
  ln "$ROOT/stubs/scripts/"* "$T/proj/scripts/"
  ln "$ROOT/stubs/bin/"* "$T/bin/"
  print -l FirkaUITests/FirkaUITests/testFinishedTestLeavesHome FirkaUITests/FirkaUITests/testAnnouncedTestInTheDayList > "$T/proj/scripts/ui-smoke.txt"
  print -l "# why" "Global.Reinstall   # why this one" "" "ScreenLogicTests/finishedTestFixture(_:_:at:)" > "$T/proj/scripts/los-angeles-skip.txt"
  : > "$T/calls"
  # the built app, whose bundle id the EventKit grant needs
  local app="$T/proj/build/test/Build/Products/Debug-iphonesimulator/Firka.app"
  mkdir -p "$app"
  plutil -create xml1 "$app/Info.plist" && plutil -insert CFBundleIdentifier -string hu.test.firka "$app/Info.plist"
  # sources the selectors are checked against: suites, a helper type, a multi-line @Test, an extension, a helper func
  cat > "$T/proj/FirkaTests/Fake.swift" <<'SWIFT'
@Suite("Screens")
struct ScreenLogicTests {
    @Test func testDuplicateLink() {}
    @Test("the fixture", arguments: [
        (0, 0, 0),
    ])
    func finishedTestFixture(_ h: Int, _ m: Int, at s: Int) {}
    func helper(_ x: Int) {}
}
extension ScreenLogicTests {
    @Test func fromExtension() {}
}
struct GradesTests {
    @Test func averages() {}
}
struct TimetableNavTests {
    @Test func entry() {}
}
@MainActor @Suite("EventKit adapter", .enabled(if: true))
struct EventKitCalendarsTests {
    @Test("round trip")
    func roundTrip() throws {}
    @Test("ownership")
    func ownershipAtTheWrite() throws {}
}
final class FakeKreta {
    func respond() {}
}
@Suite(.serialized) enum Global {}
extension Global {
    @Suite final class Sync {
        @Test func overlap() async {}
    }
    @Suite final class Reinstall {
        @Test func freshInstall() {}
    }
}
SWIFT
  print "final class FirkaUITests: XCTestCase {\n    func testFinishedTestLeavesHome() {}\n    func testAnnouncedTestInTheDayList() {}\n    private func openMath() {}\n    func helperJourney() {}\n}" > "$T/proj/FirkaUITests/FirkaUITests.swift"
}

# runs a script of the copy: run <script> [VAR=value…] [args…]; sets rc, out, calls. NOSIM=1: no SIM in the
# environment at all; the simulator is booted unless SIM_STATE says otherwise.
run() {
  local script=$1; shift
  local vars=(SIM=test) args=()
  for a in "$@"; do
    if [[ $a == NOSIM=1 ]]; then vars=(${vars:#SIM=test})
    elif [[ $a == ARG:* ]]; then args+=("${a#ARG:}")   # a positional argument, even one that looks like VAR=value
    elif [[ $a =~ '^[A-Z_]+=' ]]; then vars+=("$a"); else args+=("$a"); fi
  done
  out=$(cd "$T/proj" && env -u FAST -u ONLY -u LA -u JOBS -u SIM -u SIM_UDID -u THERMAL_WAIT -u TEST_RUNNER_TZ -u KEEP_SIM -u SIM_WAIT \
    STUB_DIR="$T" SIM_LOCK="$T/lock" PATH="$T/bin:/usr/bin:/bin" "${vars[@]}" "scripts/$script" "${args[@]}" 2>&1)
  rc=$?
  calls=$(tr '\n' '|' < "$T/calls")
}
# #114 `nice -n 15` is relative: the runs under test start from this shell's own niceness (not always 0: GitHub's macOS
# runners recorded 5), and the system caps it at 20. Exactly that, nothing else, is expected.
N=$(( $(ps -o nice= -p $$) + 15 )); (( N > 20 )) && N=20
B="xcodebuild build-for-testing jobs=2 serial=y tz=- nice=$N sim=free"   # building never holds the simulator
EKT="xcodebuild test-without-building jobs=- serial=y tz=- nice=$N sim=held only=FirkaTests/EventKitCalendarsTests/roundTrip(),FirkaTests/EventKitCalendarsTests/ownershipAtTheWrite()"
TW="xcodebuild test-without-building jobs=- serial=y tz=- nice=$N sim=held"
LA_="xcodebuild test-without-building jobs=- serial=y tz=America/Los_Angeles nice=$N sim=held"
LAU="$LA_ only=FirkaTests skip=FirkaTests/Global/Reinstall,FirkaTests/ScreenLogicTests/finishedTestFixture(_:_:at:)"   # the complete run's
# The Release build and the script tests run beside the rest: at no fixed place among the calls, and next to a test pass
# (which holds the simulator) or not. `inline` has the calls without them, in order; beside <line> counts one of them.
REL="xcodebuild build Release jobs=2 serial=n tz=- nice=$N sim=(free|held) only="
KEYS="simctl spawn SIMID defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO"
READY="simctl bootstatus SIMID|$KEYS|simctl privacy SIMID grant calendar hu.test.firka"
inline() { print -rn -- "$calls" | tr '|' '\n' | grep -vE "^(node|renew-on-iphone\.test\.sh|simulator\.test\.sh|$REL)$" | tr '\n' '|' }
beside() { print -rn -- "$calls" | tr '|' '\n' | grep -cE "^$1$" }

# --- the complete release run
for node in 0 1; do for renew in 0 1; do for sim in 0 1; do
  setup
  run test.sh NODE_RC=$node RENEW_ON_IPHONE_RC=$renew SIMULATOR_RC=$sim
  name="release: node=$node renew=$renew sim=$sim → exit $rc"
  if (( node + renew + sim == 0 )); then
    check "$name, all of it, built once" '(( rc == 0 )) && [[ $(inline) == "simulator.sh|$B only=|simulator.sh|$READY|$TW only=|$LAU|" ]] \
      && (( $(beside node) == 1 && $(beside renew-on-iphone.test.sh) == 1 && $(beside simulator.test.sh) == 1 && $(beside $REL) == 1 ))'
    check "release: says it is the complete verification" '[[ $out == *"complete release verification"* ]]'
  else
    check "$name, said, no simulator and no test" '(( rc == 1 )) && [[ $calls != *test-without-building* && $calls != *simctl* && $out == *"TESTS FAILED"* && $out != *OK* ]]'
  fi
done; done; done
setup; run test.sh TEST_RUNNER_TZ=Asia/Tokyo
check "release: an inherited TEST_RUNNER_TZ can't move the main pass" '(( rc == 0 )) && [[ $(inline) == *"|$TW only=|$LAU|"* ]]'
for bad in FAST=0 FAST=yes LA=1 LA=0 JOBS=0 JOBS=two "FAST=1 ONLY=ScreenLogicTests"; do
  setup; run test.sh ${=bad}
  check "refused: $bad → exit $rc, nothing built" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
done
setup; run test.sh TEST_RC=65
check "release: failing tests stop it, whatever the Release build does" '(( rc == 1 )) && [[ $calls != *"$LA_"* && $out != *OK* ]]'
setup; run test.sh RELEASE_RC=65
check "release: a failing Release build beside passing tests → exit $rc, said" '(( rc == 1 )) && [[ $(inline) == *"$LAU|"* && $out == *"RELEASE BUILD FAILED"* && $out != *OK* ]]'
setup; run test.sh TEST_SH_RC=1
check "release: the runner's own tests failing → exit $rc, said" '(( rc == 1 )) && [[ $out == *"TEST.SH TESTS FAILED"* && $out != *OK* ]]'
setup; SECONDS=0; run test.sh RELEASE_HANGS=1 TEST_RC=65
check "release: a run that ends takes the Release build beside it along" '(( rc == 1 && SECONDS < 15 )) && [[ -s $T/release-pid ]] && ! kill -0 $(<"$T/release-pid") 2>/dev/null'
setup; run test.sh XCODEBUILD_RC=65
check "release: a failing build stops it before any test" '(( rc != 0 )) && [[ $calls != *test-without-building* && $out == *"BUILD FAILED"* ]]'

# what the Los Angeles pass leaves out must be there: a renamed suite or a typo is said before anything starts
for bad in NoSuchTests ScreenLogicTests/noSuchTest "ScreenLogicTests helper"; do
  setup; print -r -- "$bad" > "$T/proj/scripts/los-angeles-skip.txt"; run test.sh
  check "los-angeles-skip.txt: '$bad' → exit $rc, said, nothing run" '(( rc == 2 )) && [[ $calls != *node* && $calls != *xcodebuild* && $out == *los-angeles-skip.txt* ]]'
done
setup; print "# nothing" > "$T/proj/scripts/los-angeles-skip.txt"; run test.sh
check "los-angeles-skip.txt empty: every unit test in Los Angeles" '(( rc == 0 )) && [[ $(inline) == *"|$LA_ only=FirkaTests|" ]]'

# #77: an empty setting is not an unset one: it never starts the complete run
for bad in ONLY= "ONLY=  " FAST= LA= "LA= ONLY=ScreenLogicTests"; do
  setup; run test.sh ${=bad}
  check "#77 refused: '$bad' → exit $rc, nothing run" '(( rc != 0 )) && [[ $calls != *node* && $calls != *simulator.sh* && $calls != *xcodebuild* ]]'
done
setup; run test.sh "ONLY=  "
check "#77 a whitespace-only ONLY is refused too" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'

# #78: the release run's EventKit adapter must have run, not been skipped
setup; run test.sh EVENTKIT_ALL=skipped
check "#78 skipped EventKit: granted, only that suite again on the same build, then on" '(( rc == 0 )) && [[ $(inline) == "simulator.sh|$B only=|simulator.sh|$READY|$TW only=|simctl privacy SIMID grant calendar hu.test.firka|$EKT|$LAU|" ]]'
for ek in skipped missing; do
  setup; run test.sh EVENTKIT_ALL=$ek EVENTKIT_RERUN=$ek
  check "#78 EventKit still $ek after the grant → exit $rc, incomplete, never OK" '(( rc != 0 )) && [[ $out == *"INCOMPLETE"* && $out == *EventKitCalendarsTests* && $calls != *"$LA_"* && $out != *"OK: complete"* ]]'
done
setup; run test.sh "RAN=Passed:FirkaTests/ScreenLogicTests/a() Passed:FirkaTests/EventKitCalendarsTests/roundTrip()"
check "#78 a release pass where no UI test ran is incomplete" '(( rc != 0 )) && [[ $out == *FirkaUITests* && $out != *"OK: complete"* ]]'
setup; run test.sh FAST=1 EVENTKIT_ALL=skipped
check "#78 development runs don't ask for EventKit" '(( rc == 0 )) && [[ $calls != *privacy* ]]'

# #83: missing bundles are judged on their own, before (and never hidden by) the EventKit recovery
for unit in present missing; do for ui in present missing; do for ek in passed skipped partial missing; do
  [[ $unit == missing && $ek != passed ]] && continue   # without FirkaTests there is no adapter result either
  setup; run test.sh UNIT_ALL=$unit UI_ALL=$ui EVENTKIT_ALL=$ek
  name="#83 unit=$unit ui=$ui eventkit=$ek → exit $rc"
  if [[ $unit == missing || $ui == missing ]]; then
    want=${${unit:#present}:+FirkaTests}; [[ $ui == missing ]] && want=FirkaUITests
    check "$name: INCOMPLETE, names $want, no EventKit recovery, never OK" '(( rc != 0 )) && [[ $out == *INCOMPLETE*$want* && $calls != *"$EKT"* && $out != *"OK: complete"* ]]'
  elif [[ $ek == passed ]]; then
    check "$name: complete, no recovery" '(( rc == 0 )) && [[ $calls != *"$EKT"* && $out == *"OK: complete"* ]]'
  else
    check "$name: recovered on the same build, every adapter test, then complete" '(( rc == 0 )) && [[ $(inline) == *"privacy SIMID grant calendar hu.test.firka|$EKT|$LA_"* && $calls != *build-for-testing*build-for-testing* ]]'
  fi
done; done; done
# #84: every adapter test must have passed, in the main pass or the recovery
setup; run test.sh EVENTKIT_ALL=partial EVENTKIT_RERUN=partial
check "#84 one adapter test still skipped after the recovery → INCOMPLETE, named" '(( rc != 0 )) && [[ $out == *INCOMPLETE* && $out == *"ownershipAtTheWrite()"* && $out != *"OK: complete"* ]]'
setup; run test.sh EVENTKIT_ALL=partial EVENTKIT_RERUN=missing
check "#84 the recovery ran none of them → INCOMPLETE" '(( rc != 0 )) && [[ $out == *INCOMPLETE* && $out != *"OK: complete"* ]]'
setup; sed -i "" "/struct EventKitCalendarsTests/,/^}/d" "$T/proj/FirkaTests/Fake.swift"; run test.sh
check "#84 no adapter tests found in the sources → INCOMPLETE, not a pass" '(( rc != 0 )) && [[ $out == *INCOMPLETE* && $out == *EventKit* ]]'
setup; run test.sh ONLY=EventKitCalendarsTests "RAN=Passed:FirkaTests/EventKitCalendarsTests/roundTrip() Skipped:FirkaTests/EventKitCalendarsTests/ownershipAtTheWrite()"
check "#84 a targeted run keeps its suite semantics (one adapter test ran)" '(( rc == 0 ))'

# #85: arguments are no settings; only no argument at all means the complete run
for bad in ARG:ONLY=ScreenLogicTests ARG:FAST=1 ARG:ScreenLogicTests "ARG:LA=1 ARG:extra"; do
  setup; run test.sh ${=bad}
  check "#85 scripts/test.sh ${${bad//ARG:/}} → exit $rc, nothing run, usage shown" '(( rc == 2 )) && [[ $calls == "" && $out == *"FAST=1 scripts/test.sh"* ]]'
done
for help in --help -h; do
  setup; run test.sh ARG:$help
  check "#85 scripts/test.sh $help → usage, exit 0, nothing run" '(( rc == 0 )) && [[ $calls == "" && $out == *"ONLY="*"scripts/test.sh"* ]]'
done
setup; run test.sh ARG:--help ARG:extra
check "#85 --help with more after it is refused too" '(( rc == 2 )) && [[ $calls == "" ]]'

# --- development runs
setup; run test.sh FAST=1
check "FAST=1: one unit pass, nothing else" '(( rc == 0 )) && [[ $calls == "simulator.sh|$B only=FirkaTests|simulator.sh|$TW only=FirkaTests|" ]]'
check "FAST=1: says it is not the release verification" '[[ $out == *"not a release verification"* ]]'
setup; run test.sh FAST=1 LA=1
check "FAST=1 LA=1: the same again in Los Angeles, not rebuilt" '(( rc == 0 )) && [[ $calls == "simulator.sh|$B only=FirkaTests|simulator.sh|$TW only=FirkaTests|$LA_ only=FirkaTests|" ]]'
setup; run test.sh FAST=1 JOBS=1
check "JOBS=1: one build job" '(( rc == 0 )) && [[ $calls == *"build-for-testing jobs=1 "* ]]'
setup; run test.sh "ONLY=ScreenLogicTests, TimetableNavTests"
check "ONLY: two suites in one invocation" '(( rc == 0 )) && [[ $calls == "simulator.sh|$B only=FirkaTests/ScreenLogicTests,FirkaTests/TimetableNavTests|simulator.sh|$TW only=FirkaTests/ScreenLogicTests,FirkaTests/TimetableNavTests|" ]]'
for sel in Sync Global.Sync; do
  setup; run test.sh ONLY=$sel
  check "ONLY=$sel: the serialized Global suite" '(( rc == 0 )) && [[ $calls == *"$TW only=FirkaTests/Global/Sync|"* ]]'
done
setup; run test.sh ONLY=ScreenLogicTests/testDuplicateLink,ScreenLogicTests/finishedTestFixture,Global.Sync/overlap,ScreenLogicTests/fromExtension LA=1
check "ONLY: single tests, as Swift Testing names them (multi-line @Test, extension), also in Los Angeles" '(( rc == 0 )) && [[ $calls == *"$TW only=FirkaTests/ScreenLogicTests/testDuplicateLink(),FirkaTests/ScreenLogicTests/finishedTestFixture(_:_:at:),FirkaTests/Global/Sync/overlap(),FirkaTests/ScreenLogicTests/fromExtension()|$LA_ only=FirkaTests/ScreenLogicTests/testDuplicateLink(),"* ]]'
setup; run test.sh "ONLY=ScreenLogicTests/finishedTestFixture(_:_:at:),Global"
check "ONLY: full names with labels, and the whole Global suite" '(( rc == 0 )) && [[ $calls == *"$TW only=FirkaTests/ScreenLogicTests/finishedTestFixture(_:_:at:),FirkaTests/Global|"* ]]'
for bad in NoSuchSuite ScreenLogicTests/noSuchTest Global.ScreenLogicTests FirkaUITests/FirkaUITests/testFinishedTestLeavesHome "ScreenLogicTests,,TimetableNavTests" " , "; do
  setup; run test.sh "ONLY=$bad"
  check "ONLY='$bad' refused → exit $rc, no simulator, no build" '(( rc != 0 )) && [[ $calls != *xcodebuild* && $calls != *simulator.sh* ]]'
done
# #75: each selector on its own, against its suite's own @Test declarations, named in the refusal
for pair in "GradesTests/testDuplicateLink,ScreenLogicTests/testDuplicateLink:GradesTests/testDuplicateLink" \
            "GradesTests/,Global.Reinstall:GradesTests/" "FakeKreta,ScreenLogicTests:FakeKreta" \
            "ScreenLogicTests/finishedTestFixture(wrong:):finishedTestFixture(wrong:)" "ScreenLogicTests/helper:ScreenLogicTests/helper" \
            "ScreenLogicTests/testDuplicateLink/:ScreenLogicTests/testDuplicateLink/" "Screen Logic:Screen Logic" "ScreenLogicTests/x.y:ScreenLogicTests/x.y"; do
  sel=${pair%:*} bad=${pair##*:}
  [[ $pair == *"(wrong:)"* ]] && sel="ScreenLogicTests/finishedTestFixture(wrong:)" bad="finishedTestFixture(wrong:)"
  setup; run test.sh "ONLY=$sel"
  check "#75 ONLY='$sel' refused, naming '$bad' → exit $rc, nothing run" '(( rc != 0 )) && [[ $out == *"$bad"* && $calls != *simulator.sh* && $calls != *xcodebuild* ]]'
done
setup; run test.sh ONLY=ScreenLogicTests/testDuplicateLink,TimetableNavTests "RAN=Passed:FirkaTests/ScreenLogicTests/testDuplicateLink()"
check "#75 a requested suite that didn't run fails by name, though its neighbour did" '(( rc != 0 )) && [[ $out == *"TimetableNavTests"* && $out != *"OK ("* ]]'
setup; run test.sh ONLY=ScreenLogicTests/testDuplicateLink,TimetableNavTests/entry "RAN=Passed:FirkaTests/ScreenLogicTests/testDuplicateLink() Skipped:FirkaTests/TimetableNavTests/entry()"
check "#75 a requested test that was only skipped fails by name" '(( rc != 0 )) && [[ $out == *"TimetableNavTests/entry()"* && $out == *skipped* ]]'
setup; run test.sh ONLY=ScreenLogicTests/finishedTestFixture,Global.Reinstall "RAN=Passed:FirkaTests/ScreenLogicTests/finishedTestFixture(_:_:at:) Passed:FirkaTests/Global/Reinstall/freshInstall()"
check "#75 parameterized and nested tests count by their identifiers" '(( rc == 0 ))'
for counts in "PASSED=0 FAILED=0 SKIPPED=0" "PASSED=0 FAILED=0 SKIPPED=3"; do
  setup; run test.sh ONLY=ScreenLogicTests ${=counts}
  check "no test ran ($counts) → exit $rc" '(( rc != 0 )) && [[ $out == *"no test ran"* ]]'
done
setup; run test.sh ONLY=ScreenLogicTests PASSED=40 SKIPPED=1
check "the counts are said" '(( rc == 0 )) && [[ $out == *"40 passed, 0 failed, 1 skipped"* ]]'
setup; run test.sh ONLY=ScreenLogicTests TEST_RC=65 PASSED=39 FAILED=2
check "failing tests → exit $rc, with their counts" '(( rc != 0 )) && [[ $out == *"39 passed, 2 failed"* ]]'

# --- the simulator: named, and the one this Mac pins
setup; run test.sh FAST=1 SIM=
check "no simulator named → exit $rc, none picked" '(( rc != 0 )) && [[ $calls != *xcodebuild* && $calls != *simulator.sh* ]]'
setup; run test.sh FAST=1 SIM_UDID=OTHER-UDID
check "SIM resolves to another UDID than SIM_UDID → exit $rc, nothing booted or built" '(( rc != 0 )) && [[ $calls != *xcodebuild* && $calls != *simctl* ]]'
setup; run test.sh FAST=1 SIM_UDID=SIMID
check "SIM_UDID matches → runs, and says which device" '(( rc == 0 )) && [[ $out == *SIMID* && $calls == *test-without-building* ]]'
setup; print ': ${SIM:="Local Phone"}\n: ${SIM_UDID:=SIMID}' > "$T/proj/scripts/simulator.local.sh"; run test.sh FAST=1 NOSIM=1
check "SIM from scripts/simulator.local.sh reaches the device picker (not the first iPhone)" '(( rc == 0 )) && [[ $out == *"Local Phone (SIMID)"* ]]'
setup; print "SIM=test\nSIM_UDID=OTHER-UDID" > "$T/proj/scripts/simulator.local.sh"; run test.sh FAST=1
check "SIM_UDID from scripts/simulator.local.sh is checked too" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
# #80: the local pin wins; an environment naming another device (even with its matching UDID) is refused
setup; print ': ${SIM:="Local Phone"}\n: ${SIM_UDID:=SIMID}' > "$T/proj/scripts/simulator.local.sh"
run test.sh FAST=1 "SIM=Other Phone" SIM_UDID=OTHER-UDID PICK=OTHER-UDID SIM_STATE=Shutdown
check "#80 environment SIM+SIM_UDID can't replace the local pin → exit $rc, nothing booted" '(( rc != 0 )) && [[ $calls != *simctl* && $calls != *xcodebuild* && $out == *"Local Phone"* ]]'
setup; print ': ${SIM:="Local Phone"}\n: ${SIM_UDID:=SIMID}' > "$T/proj/scripts/simulator.local.sh"
run test.sh FAST=1 SIM_UDID=OTHER-UDID NOSIM=1
check "#80 an environment SIM_UDID alone can't move the pin either" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
setup; print 'SIM="Local Phone"\nSIM_UDID=SIMID' > "$T/proj/scripts/simulator.local.sh"
run test.sh FAST=1 "SIM=Local Phone" SIM_UDID=SIMID
check "#80 the same values in the environment are fine" '(( rc == 0 ))'

# #81: boot only a shut-down simulator, stop if it can't boot, and shut down only what this batch booted
setup; run test.sh FAST=1 SIM_STATE=Shutdown
check "#81 a shut-down simulator: booted, then shut down at the end" '(( rc == 0 )) && [[ $calls == "simulator.sh|$B only=FirkaTests|simulator.sh|simctl boot|$TW only=FirkaTests|simctl shutdown SIMID|" ]]'
setup; run test.sh FAST=1
check "#81 an already-running simulator: neither booted nor shut down" '(( rc == 0 )) && [[ $calls != *"simctl boot"* && $calls != *shutdown* ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown BOOT_RC=149
check "#81 a boot that fails stops the run before any test → exit $rc" '(( rc != 0 )) && [[ $calls != *test-without-building* && $calls != *shutdown* && $out == *"could not boot"* ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown TEST_RC=65
check "#81 failing tests still shut down the simulator this run booted" '(( rc != 0 )) && [[ $calls == *"|simctl shutdown SIMID|" ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown INTERRUPT=1
check "#81 an interrupted run shuts it down too → exit $rc" '(( rc != 0 )) && [[ $calls == *"$TW only=FirkaTests|simctl shutdown SIMID|" ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown KEEP_SIM=1 SIM_PID=4242
check "#81 KEEP_SIM=1: left booted for the batch's next run" '(( rc == 0 )) && [[ $calls != *shutdown* && -f $T/lock.simulator-owner ]]'
: > "$T/calls"; run test.sh FAST=1 SIM_PID=4242
check "#81 the batch's last run (no KEEP_SIM) shuts down the simulator an earlier run booted" '(( rc == 0 )) && [[ $calls == *"|simctl shutdown SIMID|" && ! -f $T/lock.simulator-owner ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown KEEP_SIM=1 SIM_PID=4242
: > "$T/calls"; run test.sh FAST=1 SIM_PID=999
check "#81 rebooted by someone else since (another launchd_sim): not ours, left running" '(( rc == 0 )) && [[ $calls != *shutdown* ]]'
setup; run test.sh FAST=1 KEEP_SIM=yes
check "#81 KEEP_SIM is 1 or unset" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'

# #86: a KEEP_SIM handover only after a run that passed; a failing, timed-out or interrupted run shuts down what it booted
for fail in TEST_RC=65 INTERRUPT=1 THERMAL; do
  setup
  if [[ $fail == THERMAL ]]; then print -l nominal nominal critical > "$T/thermal"; run test.sh FAST=1 SIM_STATE=Shutdown KEEP_SIM=1 SIM_PID=4242 THERMAL_WAIT=0; want=3
  else run test.sh FAST=1 SIM_STATE=Shutdown KEEP_SIM=1 SIM_PID=4242 $fail; want=${${fail:#INTERRUPT=1}:+1}; want=${want:-130}; fi
  check "#86 KEEP_SIM=1 but $fail: shut down, no handover, exit $rc kept (want $want)" '(( rc == want )) && [[ $calls == *"|simctl shutdown SIMID|" && ! -f $T/lock.simulator-owner ]]'
done
setup; run test.sh FAST=1 KEEP_SIM=1 TEST_RC=65
check "#86 a failing run never shuts down a simulator it didn't boot" '(( rc == 1 )) && [[ $calls != *shutdown* ]]'

# #87: shutdown is checked, not assumed
setup; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242 SHUTDOWN_RC=164
check "#87 a failed shutdown is reported, the record kept for a retry, exit 4 → $rc" '(( rc == 4 )) && [[ $out == *"CLEANUP FAILED"* && $out != *"shut down the simulator this batch booted"* && -f $T/lock.simulator-owner ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242 SHUTDOWN_RC=164 TEST_RC=65
check "#87 a failed shutdown doesn't mask failing tests (exit 1 → $rc)" '(( rc == 1 )) && [[ $out == *"CLEANUP FAILED"* ]]'
setup; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242 EXTERNAL_SHUTDOWN=1
check "#87 already shut down by someone else: said so, no shutdown, exit $rc" '(( rc == 0 )) && [[ $calls != *"simctl shutdown"* && $out == *"already shut down"* ]]'
setup; print -l 4242 5555 > "$T/pids"; run test.sh FAST=1 SIM_STATE=Shutdown
check "#87 rebooted by another session during the run (other launchd_sim): left running, exit $rc" '(( rc == 0 )) && [[ $calls != *"simctl shutdown"* && $out == *"rebooted"* ]]'

# --- heat (#76): wait while macOS says serious or critical, at most THERMAL_WAIT seconds, then stop: never go on hot
setup; print -l serious critical nominal > "$T/thermal"; run test.sh FAST=1
check "hot Mac: waits before building, until it cools" '(( rc == 0 )) && [[ $calls == "simulator.sh|sleep 30|sleep 30|$B only=FirkaTests|"* ]]'
setup; print -l critical critical critical critical critical > "$T/thermal"; run test.sh FAST=1 THERMAL_WAIT=30
check "#76 still critical after THERMAL_WAIT: stops, retryable, builds nothing → exit $rc" '(( rc != 0 )) && [[ $calls == "simulator.sh|sleep 30|" && $out == *"retry"* ]]'
setup; print -l serious serious serious serious > "$T/thermal"; run test.sh FAST=1 THERMAL_WAIT=45
check "#76 waits only the time left (30 s, then 15 s), then stops" '(( rc != 0 )) && [[ $calls == "simulator.sh|sleep 30|sleep 15|" ]]'
setup; print -l serious > "$T/thermal"; run test.sh FAST=1 THERMAL_WAIT=0
check "#76 THERMAL_WAIT=0: stops at once when hot" '(( rc != 0 )) && [[ $calls == "simulator.sh|" ]]'
setup; print -l nominal critical > "$T/thermal"; run test.sh FAST=1 THERMAL_WAIT=0 SIM_STATE=Shutdown
check "#76 checked before booting the simulator too" '(( rc == 3 )) && [[ $calls != *"simctl boot"* ]]'
setup; run test.sh THERMAL_WAIT=0 "HOT_FOR=the Release build"
check "#76 checked before the Release build too" '(( rc == 3 )) && [[ $calls == *"$LAU|"* && $calls != *"build Release"* && $out == *"THERMAL TIMEOUT"* ]]'
for bad in THERMAL_WAIT=-5 THERMAL_WAIT=abc THERMAL_WAIT= "THERMAL_WAIT=1.5"; do
  setup; run test.sh FAST=1 $bad
  check "#76 refused: $bad → exit $rc" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
done
setup; print -l unknown > "$T/thermal"; run test.sh FAST=1
check "#76 an unreadable thermal state is said, not hidden" '(( rc == 0 )) && [[ $out == *"thermal state unavailable"* ]]'

# --- scripts/ui.sh
setup; run ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList
U="FirkaUITests/FirkaUITests/testFinishedTestLeavesHome,FirkaUITests/FirkaUITests/testAnnouncedTestInTheDayList"
check "ui.sh <names>: built once, just these" '(( rc == 0 )) && [[ $calls == "simulator.sh|$B only=$U|simulator.sh|simctl bootstatus SIMID|$KEYS|$TW only=$U|" ]]'
setup; run ui.sh smoke
check "ui.sh smoke: the list in scripts/ui-smoke.txt" '(( rc == 0 )) && [[ $calls == *"$TW only=$U|" ]]'
# screenshots: of the journeys someone names, in a run of every test only when asked for
for run in "ui.sh testFinishedTestLeavesHome=0" "ui.sh all=1" "ui.sh smoke=1" "ui.sh all PICTURES=1=0" "ui.sh testFinishedTestLeavesHome PICTURES=0=1" "test.sh=1" "test.sh PICTURES=1=0"; do
  setup; run ${=run%=*}
  check "${run%=*}: screenshots left out: ${run##*=}" '(( rc == 0 )) && [[ $(head -1 "$T/no-pictures") == ${run##*=} ]]'
done
for bad in "" 2 yes; do
  setup; run ui.sh all PICTURES=$bad
  check "refused: PICTURES='$bad' → exit $rc" '(( rc == 2 )) && [[ $calls != *xcodebuild* ]]'
done
setup; run ui.sh all
check "ui.sh all: every UI test" '(( rc == 0 )) && [[ $calls == *"$TW only=FirkaUITests|" ]]'
for bad in "" testNoSuchJourney openMath helperJourney "test.*" "testFinished.*" "testFinishedTestLeavesHome testNoSuchJourney" "smoke extra" "all extra"; do
  setup; run ui.sh ${=bad}
  check "#79 ui.sh '${bad}' refused → exit $rc, no simulator, nothing built" '(( rc != 0 )) && [[ $calls != *xcodebuild* && $calls != *simulator.sh* ]]'
done
setup; print -l FirkaUITests/FirkaUITests/testFinishedTestLeavesHome FirkaUITests/FirkaUITests/testNoSuchJourney > "$T/proj/scripts/ui-smoke.txt"; run ui.sh smoke
check "#79 a smoke entry that doesn't exist is refused by name" '(( rc != 0 )) && [[ $out == *testNoSuchJourney* && $calls != *simulator.sh* ]]'
setup; : > "$T/proj/scripts/ui-smoke.txt"; run ui.sh smoke
check "#79 an empty smoke list is refused, never an unfiltered run" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
setup; run ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList "RAN=Passed:FirkaUITests/FirkaUITests/testFinishedTestLeavesHome"
check "#79 a requested journey that didn't run fails by name" '(( rc != 0 )) && [[ $out == *testAnnouncedTestInTheDayList* ]]'
setup; run ui.sh testFinishedTestLeavesHome PASSED=0 SKIPPED=0
check "ui.sh: no test ran → exit $rc" '(( rc != 0 )) && [[ $out == *"no test ran"* ]]'
setup; run ui.sh testFinishedTestLeavesHome SIM_UDID=OTHER-UDID
check "ui.sh: another UDID than SIM_UDID → exit $rc" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'

# --- overlapping starts: while another run holds the simulator lock, test.sh and ui.sh pick no device and run nothing
zmodload zsh/system
for script in test.sh ui.sh; do for held in 0 1; do
  setup
  : > "$T/lock"
  if (( held )); then zsystem flock -f lockfd "$T/lock"; fi  # this process holds it: the script is another one
  if [[ $script == ui.sh ]]; then run ui.sh smoke; else run test.sh FAST=1; fi
  (( held )) && zsystem flock -u $lockfd
  if (( held )); then
    check "$script while another run holds the lock → exit $rc" '(( rc == 5 )) && [[ $calls == "simulator.sh|"*build-for-testing*"|" && $calls != *test-without-building* ]]'
  else
    check "$script with the lock free → exit $rc" '(( rc == 0 )) && [[ $calls == "simulator.sh|"*xcodebuild* ]]'
  fi
done; done

# --- several agents at once
hold() { : > "$T/lock"; zsystem flock -f lockfd "$T/lock"; print "/other/worktree: ui.sh, pid 77" > "$T/lock.holder" }
for script in "with-simulator.sh true" "with-simulator.sh"; do
  setup; hold; run ${=script}; zsystem flock -u $lockfd
  check "$script while another agent holds the simulator → exit $rc (5: busy, no test failure), says who" '(( rc == 5 )) && [[ $calls == "" && $out == *"/other/worktree: ui.sh, pid 77"* ]]'
done
for script in "test.sh FAST=1" "ui.sh smoke" "test.sh FAST=1 SIM_WAIT=1"; do
  setup; hold; run ${=script} SIM_STATE=Shutdown; zsystem flock -u $lockfd
  check "$script while another agent holds the simulator → exit $rc: built meanwhile, nothing booted or tested, says who" '(( rc == 5 )) && [[ $calls == "simulator.sh|"*build-for-testing*"|" && $calls != *test-without-building* && $calls != *simctl* && $out == *"== built"*"/other/worktree: ui.sh, pid 77"* ]]'
done
setup; zsh -c 'zmodload zsh/system; : > $1; zsystem flock $1; : > $1.held; /bin/sleep 2' - "$T/lock" & BG+=($!)
until [[ -e $T/lock.held ]]; do /bin/sleep 0.1; done
run test.sh FAST=1 SIM_WAIT=20
check "SIM_WAIT=20: waits for the other run to end, then goes" '(( rc == 0 )) && [[ $calls == "simulator.sh|"*test-without-building* ]]'
setup; run test.sh FAST=1 SIM_WAIT=soon
check "refused: SIM_WAIT=soon → exit $rc" '(( rc == 2 )) && [[ $calls == "" ]]'
setup; run test.sh FAST=1
check "the holder record names the worktree and script" '[[ $(<"$T/lock.holder") == *"${T:A}/proj: test.sh"* ]]'
setup; print "#!/bin/zsh\nprint $T/" > "$T/bin/getconf"; chmod +x "$T/bin/getconf"; mkdir "$T/other"
run test.sh FAST=1 SIM_LOCK= TMPDIR=$T/other
check "another TMPDIR still means the same lock" '(( rc == 0 )) && [[ -e $T/firka-simulator.lock && -z $(ls "$T/other") ]]'
setup; run test.sh FAST=1 XCODEBUILD_PID=4711 SIM_STATE=Shutdown
check "an xcodebuild outside the lock (or left by a killed run) uses the simulator → exit $rc, nothing touched" '(( rc == 5 )) && [[ $out == *4711* && $calls != *simctl* && $calls != *test-without-building* ]]'
for act in build build-for-testing; do
  setup; run test.sh FAST=1 "XCODEBUILD_PID=4711 xcodebuild $act -scheme Firka -destination id=SIMID"
  check "another worktree's build names the simulator but doesn't use it → exit $rc" '(( rc == 0 ))'
done
setup; out=$(cd "$T/proj" && env -u SIM_UDID -u KEEP_SIM -u SIM_WAIT STUB_DIR="$T" SIM=test SIM_LOCK="$T/lock" PATH="$T/bin:/usr/bin:/bin" zsh -c 'set -euo pipefail; source scripts/common.sh; true' 2>&1); rc=$? calls=""
check "the exit handler leaves a passing status alone → exit $rc" '(( rc == 0 ))'
# builds: one at a time over the worktrees; the complete run's Release build no longer keeps the simulator
locked() { zsh -c 'zmodload zsh/system; : >> $1; zsystem flock $1; : > $1.held; /bin/sleep $2' - "$1" $2 & BG+=($!); until [[ -e $1.held ]]; do /bin/sleep 0.05; done }
setup; locked "$T/lock.build" 2; run test.sh FAST=1
check "another worktree is building: waits for it without SIM_WAIT, then goes" '(( rc == 0 )) && [[ $out == *"another build"* && $calls == *test-without-building* ]]'
setup; mkdir -p "$T/proj/build"; locked "$T/proj/build/run.lock" 2; run test.sh FAST=1
check "a second run in the same worktree → exit $rc: it would swap the products under the first" '(( rc == 5 )) && [[ $calls != *xcodebuild* && $out == *"this worktree"* ]]'
setup; run test.sh SIM_STATE=Shutdown RELEASE_LONG=1
check "release: the simulator is shut down and free after the last test pass, not once the Release build ends" '(( rc == 0 )) && [[ $calls == *"$LAU|simctl shutdown SIMID|release after it|" ]]'
setup; run test.sh SIM_STATE=Shutdown SIM_PID=4242 SHUTDOWN_RC=164
check "release: a failed shutdown still ends in exit 4 → $rc, the Release build done" '(( rc == 4 && $(beside $REL) == 1 )) && [[ $out == *"CLEANUP FAILED"* && $out == *"OK: complete"* ]]'
# a run handed on by one worktree is shut down by the next run, in whichever worktree
setup; run test.sh FAST=1 SIM_STATE=Shutdown KEEP_SIM=1 SIM_PID=4242
mv "$T/proj" "$T/first"; cp -R "$T/first" "$T/proj"; rm -rf "$T/proj/build"; : > "$T/calls"; run ui.sh smoke SIM_PID=4242
check "KEEP_SIM=1 in one worktree: another worktree's run takes the simulator over and shuts it down" '(( rc == 0 )) && [[ $calls == *"|simctl shutdown SIMID|" ]]'
# another agent queues for the simulator (its pid in $LOCK.waiting.<pid>): a passing run hands it over running
setup; : > "$T/lock.waiting.$$"; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242
check "an agent is queued: a passing run leaves the simulator running for it" '(( rc == 0 )) && [[ $calls != *shutdown* && -f $T/lock.simulator-owner ]]'
setup; : > "$T/lock.waiting.$$"; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242 TEST_RC=65
check "an agent is queued, but the run failed: shut down as ever" '(( rc == 1 )) && [[ $calls == *"|simctl shutdown SIMID|" && ! -f $T/lock.simulator-owner ]]'
setup; /usr/bin/true & dead=$!; wait $dead; : > "$T/lock.waiting.$dead"; run test.sh FAST=1 SIM_STATE=Shutdown SIM_PID=4242
check "a queued agent that is gone doesn't count: shut down" '(( rc == 0 )) && [[ $calls == *"|simctl shutdown SIMID|" ]]'
setup; locked "$T/lock" 3; ( cd "$T/proj" && exec env -u SIM_UDID -u KEEP_SIM STUB_DIR="$T" SIM=test SIM_LOCK="$T/lock" SIM_WAIT=20 PATH="$T/bin:/usr/bin:/bin" scripts/test.sh >/dev/null 2>&1 ) & BG+=($!)
SECONDS=0; until [[ -n $(print "$T"/lock.waiting.*(N)) ]] || (( SECONDS > 5 )); do /bin/sleep 0.05; done
seen=$(print "$T"/lock.waiting.*(N)); wait $BG[-1]; calls=$(tr '\n' '|' < "$T/calls") out="seen: $seen"
check "a run that queues says so while it waits, and no longer after" '[[ -n $seen && -z $(print "$T"/lock.waiting.*(N)) ]]'
setup; hold; SECONDS=0; run with-simulator.sh SIM_WAIT=20; zsystem flock -u $lockfd
check "with-simulator.sh alone only asks: it never queues, whatever SIM_WAIT says → exit $rc" '(( rc == 5 && SECONDS < 5 ))'
# scripts/with-simulator.sh
setup; run with-simulator.sh SIM_STATE=Shutdown
check "with-simulator.sh alone: says it is free, boots nothing" '(( rc == 0 )) && [[ $out == *free* && $calls != *simctl* ]]'
setup; run with-simulator.sh SIM_STATE=Shutdown zsh -c 'print "in $SIM_ID" >> $STUB_DIR/calls'
check "with-simulator.sh <command>: boots, runs it, shuts down" '(( rc == 0 )) && [[ $calls == "simulator.sh|simctl boot|in SIMID|simctl shutdown SIMID|" ]]'
setup; run with-simulator.sh SIM_STATE=Shutdown zsh -c 'exit 7'
check "with-simulator.sh keeps the command's status ($rc) and still shuts down" '(( rc == 7 )) && [[ $calls == *"simctl shutdown SIMID|" ]]'
setup; ( cd "$T/proj" && exec env -u SIM_UDID -u KEEP_SIM -u SIM_WAIT STUB_DIR="$T" SIM=test SIM_LOCK="$T/lock" SIM_STATE=Shutdown PATH="$T/bin:/usr/bin:/bin" scripts/with-simulator.sh zsh -c 'print $$ > $STUB_DIR/child; exec /bin/sleep 30' >/dev/null 2>&1 ) & holder=$!; BG+=($holder)
for i in {1..100}; do [[ -s $T/child ]] && break; /bin/sleep 0.1; done
SECONDS=0; kill -TERM $holder; wait $holder; rc=$?; calls=$(tr '\n' '|' < "$T/calls") out="after $SECONDS s"
check "with-simulator.sh stopped: at once, its command ended, simulator shut down → exit $rc" '(( rc == 130 && SECONDS < 10 )) && ! kill -0 $(<"$T/child") 2>/dev/null && [[ $calls == *"simctl shutdown SIMID|" ]]'
# a worktree without this Mac's settings gets them from the main checkout; what it has is left alone
for has in 0 1; do
  setup; mv "$T/proj" "$T/copy"
  git init -q "$T/main"; git -C "$T/main" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
  mkdir -p "$T/main/Config" "$T/main/scripts"; print "APP_ID = main" > "$T/main/Config/Local.xcconfig"; print 'SIM="Main Phone"' > "$T/main/scripts/simulator.local.sh"
  git -C "$T/main" worktree add -q "$T/proj" 2>/dev/null; cp -R "$T/copy/" "$T/proj/"; mkdir -p "$T/proj/Config"
  (( has )) && print "APP_ID = own" > "$T/proj/Config/Local.xcconfig"
  run test.sh FAST=1 NOSIM=1
  want=$( (( has )) && print own || print main)
  check "worktree settings (own Local.xcconfig: $has): the pinned simulator, APP_ID $want" '(( rc == 0 )) && [[ $out == *"Main Phone (SIMID)"* && $(<"$T/proj/Config/Local.xcconfig") == "APP_ID = $want" ]]'
done

# --- #82, #88-#90: the script test suites leave no temporary folders (passed, failed or stopped), stop their own
# background processes, touch nothing outside their folder, and stop at once when no temporary folder can be made
if [[ -z ${TEST_SH_NESTED:-} ]]; then
  for suite in test-sh.test.sh simulator.test.sh renew-on-iphone.test.sh; do
    for how in pass fail stop; do
      X=$(mktemp -d "$ROOT/tmpdir.XXXXXX")
      mkdir "$X/unrelated"
      envs=(TMPDIR=$X TEST_SH_NESTED=1)
      [[ $suite == test-sh.test.sh ]] && envs+=(TEST_SH_STOP_AFTER=$([[ $how == fail ]] && print 2 || print 1))
      seen="" bgpid="" want=0
      case $how in
        pass) env $envs zsh "$DIR/$suite" >/dev/null 2>&1; nested=$? ;;
        fail) env $envs TEST_FORCE_FAIL=1 zsh "$DIR/$suite" >/dev/null 2>&1; nested=$?; want=1 ;;
        stop) env $envs TEST_HANG=1 zsh "$DIR/$suite" >/dev/null 2>&1 &
              pid=$! want=130
              # the suite says where it waits: $its_root/hanging (with the pid of a background process it started, if any)
              for i in {1..100}; do seen=$(print -l $X/firka-*/hanging(N)); [[ -n $seen ]] && break; /bin/sleep 0.1; done
              [[ -n $seen ]] && bgpid=$(<$seen)
              kill -TERM $pid; wait $pid; nested=$? ;;
      esac
      left=(${(f)"$(ls -A "$X")"})
      calls="" out="exit $nested, left: $left, hang marker: ${seen:-none}"
      check "#82/#88 $suite, $how run → exit $nested: only the unrelated folder is left" '[[ $left == unrelated ]] && (( nested == want ))'
      [[ $how == stop ]] && check "#88 $suite stopped mid-run: its folder was under TMPDIR" '[[ -n $seen ]]'
      [[ $how == stop && -n $bgpid ]] && check "#88 $suite stopped mid-run: its background process $bgpid ended with it" '! kill -0 $bgpid 2>/dev/null'
    done
    # #90: no temporary folder: an actionable stop before any check, nothing written anywhere
    for broken in mktemp unwritable; do
      X=$(mktemp -d "$ROOT/tmpdir.XXXXXX")
      mkdir "$X/unrelated" "$X/bin"
      print '#!/bin/zsh\nexit 1' > "$X/bin/mktemp"; chmod +x "$X/bin/mktemp"
      if [[ $broken == mktemp ]]; then out=$(TMPDIR=$X PATH="$X/bin:/usr/bin:/bin" TEST_SH_NESTED=1 zsh "$DIR/$suite" 2>&1)
      else out=$(TMPDIR=$X/missing/nowhere TEST_SH_NESTED=1 zsh "$DIR/$suite" 2>&1); fi
      nested=$?
      left=(${(f)"$(ls -A "$X")"})
      calls="left: $left"
      check "#90 $suite with a failing $broken temporary folder → exit $nested: says so, runs nothing" '(( nested != 0 )) && [[ $out == *"temporary folder"* && $out != *"ok   "* && ${left:#bin} == unrelated && ! -e /case1 ]]'
    done
  done
  # #89: simulator.test.sh's injection check writes only in its own folder: a file at its old fixed path survives
  if [[ ! -e /tmp/firka-sim-test ]]; then
    print sentinel > /tmp/firka-sim-test
    zsh "$DIR/simulator.test.sh" >/dev/null 2>&1
    calls="" out=""
    check "#89 an unrelated /tmp/firka-sim-test survives simulator.test.sh" '[[ $(cat /tmp/firka-sim-test 2>/dev/null) == sentinel ]]'
    rm -f /tmp/firka-sim-test   # created just above by this check
  else
    print "skip #89: /tmp/firka-sim-test exists already (not this test's: left alone)"
  fi
fi

print "\n$fails failed"
exit $(( fails > 0 ))
