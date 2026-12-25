# Shared by scripts/test.sh, ui.sh and with-simulator.sh (sourced, from the project folder): settings, the simulator,
# heat, results.
#   SIM="<name>"   the simulator; SIM_UDID="<udid>" pins it: a name that resolves to another device stops the run.
#                  On a Mac with scripts/simulator.local.sh (not in git) that file decides both, e.g.
#                    SIM="iPhone 11 Pro Max test"
#                    SIM_UDID=18D3389C-1476-4503-8E1D-C28FB78B6D96
#                  and an environment naming anything else is refused. Without the file, SIM and SIM_UDID come from
#                  the environment (other developers' Macs).
#   JOBS=2         parallel build jobs (1 = the coolest, slowest); every build uses it
#   THERMAL_WAIT=600  seconds to wait at most, before booting, each build, each test pass and the Release build, while
#                  macOS says the Mac is hot; still hot after that, the run stops (exit 3) and can be retried
#   KEEP_SIM=1     leave a simulator this run booted running for the batch's next run, which takes it over (and shuts
#                  it down at its end, unless it has KEEP_SIM=1 too). A simulator already running is never shut down.
#   SIM_WAIT=0     seconds to wait for another agent's run to end; still busy then: exit 5 (nothing ran, no test failure)
# Builds and tests run under nice -n 15, so the rest of the Mac stays responsive (it doesn't promise a temperature).
OUT=build

# A git worktree lacks this Mac's settings (not in git): without them another app id gets installed and no simulator is
# pinned. Take the missing ones from the main checkout.
main=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || main=""   # <main checkout>/.git
for f in Config/Local.xcconfig scripts/simulator.local.sh; do
  [[ -e $f || ! -f ${main:h}/$f ]] || { cp "${main:h}/$f" $f && echo "== copied $f from ${main:h}"; }
done

if [[ -f scripts/simulator.local.sh ]]; then
  env_sim=${SIM-} env_udid=${SIM_UDID-}
  unset SIM SIM_UDID
  source scripts/simulator.local.sh
  if [[ -n $env_sim && $env_sim != ${SIM:-} ]] || [[ -n $env_udid && $env_udid != ${SIM_UDID:-} ]]; then
    echo "SIM/SIM_UDID from the environment ('$env_sim' $env_udid) conflict with this Mac's test simulator in"
    echo "scripts/simulator.local.sh ('${SIM:-}' ${SIM_UDID:-}): stopped, nothing booted."
    exit 2
  fi
fi
# exported: scripts/simulator.sh, a child process, falls back to the first iPhone without SIM
[[ -n ${SIM:-} ]] && export SIM
[[ -n ${SIM_UDID:-} ]] && export SIM_UDID

JOBS=${JOBS-2}
[[ $JOBS == <1-> ]] || { echo "JOBS is a whole number from 1 (got '$JOBS')"; exit 2; }
THERMAL_WAIT=${THERMAL_WAIT-600}
[[ $THERMAL_WAIT == <0-> ]] || { echo "THERMAL_WAIT is a whole number of seconds from 0 (got '$THERMAL_WAIT')"; exit 2; }
SIM_WAIT=${SIM_WAIT-0}
[[ $SIM_WAIT == <0-> ]] || { echo "SIM_WAIT is a whole number of seconds from 0 (got '$SIM_WAIT')"; exit 2; }
[[ -z ${KEEP_SIM+x} || $KEEP_SIM == 1 ]] || { echo "KEEP_SIM is 1 or unset (got '$KEEP_SIM')"; exit 2; }
RUN=(nice -n 15)
# whatever the calling shell exported for the test runner (a time zone, demo settings) stays out: a pass says its own
unset -m 'TEST_RUNNER_*' || true   # nothing to clear is fine

# Before an expensive step: while macOS reports the Mac as hot (ProcessInfo.thermalState serious or critical,
# scripts/thermal.sh), wait in steps of at most 30 s, THERMAL_WAIT seconds in all; still hot then, stop (exit 3)
# rather than start the step. A running step is never interrupted. An unreadable state is said and doesn't block.
cool_down() {  # <the step about to start>
  local waited=0 state nap
  while true; do
    state=$(scripts/thermal.sh 2>/dev/null) || state=""
    case $state in
      nominal|fair) return 0 ;;
      serious|critical) ;;
      *) echo "== thermal state unavailable ('$state'): starting $1 without a heat check"; return 0 ;;
    esac
    if (( waited >= THERMAL_WAIT )); then
      echo "THERMAL TIMEOUT: the Mac is still $state after $waited s (THERMAL_WAIT=$THERMAL_WAIT): stopped before $1."
      echo "Nothing was skipped; retry the same command once the Mac has cooled down."
      exit 3
    fi
    nap=$(( THERMAL_WAIT - waited < 30 ? THERMAL_WAIT - waited : 30 ))
    echo "== the Mac is $state: waiting $nap s before $1 ($waited/$THERMAL_WAIT s waited)"
    sleep $nap
    waited=$((waited + nap))
  done
}

# The simulator this batch booted is shut down when the run ends, whether it failed, timed out or was interrupted. Only
# a run that passed with KEEP_SIM=1 hands it on: $OWNER, next to the lock and so shared by every worktree, records it
# with its launchd_sim's pid, so a simulator rebooted by another session is never taken for ours. A failed shutdown is
# reported, keeps that record (the next run retries) and makes a passing run exit 4; a failing run keeps its own status.
# The lock is held until then.
SIM_OWNED=0 OWNED_PID=""
sim_booted() { xcrun simctl list devices 2>/dev/null | grep -F "($SIM_ID)" | grep -q '(Booted)' }
sim_pid() { pgrep -f "launchd_sim.*$SIM_ID" 2>/dev/null | head -1 }
release_simulator() {  # <the run's exit status>
  local run_status=$1 now
  (( SIM_OWNED )) || return 0
  if (( run_status == 0 )) && [[ -n ${KEEP_SIM:-} ]]; then
    print -r -- "$SIM_ID $(sim_pid)" > "$OWNER"
    echo "== left the simulator running for the batch's next run (KEEP_SIM=1); a run without it shuts it down"
    return 0
  fi
  [[ -n ${KEEP_SIM:-} ]] && echo "== the run failed (exit $run_status): the simulator isn't handed on"
  if ! sim_booted; then
    rm -f "$OWNER"
    echo "== the simulator this batch booted is already shut down"
    return 0
  fi
  now=$(sim_pid)
  if [[ -n $OWNED_PID && -n $now && $now != "$OWNED_PID" ]]; then
    rm -f "$OWNER"
    echo "== the simulator was rebooted by another session (launchd_sim $OWNED_PID, now $now): not ours, left running"
    return 0
  fi
  if xcrun simctl shutdown "$SIM_ID" 2>/dev/null && ! sim_booted; then
    rm -f "$OWNER"
    echo "== shut down the simulator this batch booted"
    return 0
  fi
  print -r -- "$SIM_ID ${now:-$OWNED_PID}" > "$OWNER"
  echo "SIMULATOR CLEANUP FAILED: $SIM ($SIM_ID) is still running. Shut it down: xcrun simctl shutdown $SIM_ID"
  echo "($OWNER is kept, so the next run takes it over and tries again)"
  return 1
}
on_exit() {
  local run_status=$?
  release_simulator $run_status || { (( run_status == 0 )) && exit 4 }
}
trap on_exit EXIT
trap 'exit 130' INT TERM

# One user of the simulator at a time, over every worktree: the lock is held until the script exits (or dies). It is in
# this Mac user's own temporary folder whatever TMPDIR says, or two agents would hold two locks. $LOCK.holder says who has
# it; a file of its own, as writing to the lock file from this process would release the lock.
take_lock() {
  zmodload zsh/system
  LOCK=${SIM_LOCK:-$(getconf DARWIN_USER_TEMP_DIR)firka-simulator.lock}
  OWNER=$LOCK.simulator-owner
  : >> "$LOCK"
  if ! zsystem flock -t 0 "$LOCK" 2>/dev/null; then
    echo "The simulator is in use by $(cat "$LOCK.holder" 2>/dev/null || echo "another run")."
    (( SIM_WAIT )) && echo "== waiting up to $SIM_WAIT s for it (SIM_WAIT)"
    (( SIM_WAIT )) && zsystem flock -t $SIM_WAIT "$LOCK" 2>/dev/null || {
      echo "BUSY: nothing was run, and no test failed. Try again later, or wait for it: SIM_WAIT=1800. Lock: $LOCK"
      exit 5
    }
  fi
  print -r -- "$PWD: ${ZSH_ARGZERO:t}, pid $$, since $(date '+%F %T')" > "$LOCK.holder"
}

# The lock, then the device: the simulator must be named (never a silent pick), with SIM_UDID be that device, unused by
# an xcodebuild outside the lock, and boot (or already run) before anything is built.
take_simulator() {
  local id pid
  take_lock
  [[ -n ${SIM:-} ]] || { echo "Name the simulator: SIM=\"<name>\" (or in scripts/simulator.local.sh)"; exit 1; }
  SIM_ID=$(scripts/simulator.sh) || exit 1
  if [[ -n ${SIM_UDID:-} && $SIM_ID != "$SIM_UDID" ]]; then
    echo "\"$SIM\" is $SIM_ID, not the pinned test simulator $SIM_UDID (SIM_UDID): stopped, nothing booted."
    exit 1
  fi
  pid=$(pgrep -f "^[^ ]*xcodebuild .*$SIM_ID" 2>/dev/null) || pid=""
  if [[ -n $pid ]]; then
    echo "BUSY: xcodebuild (pid ${pid//$'\n'/ }) is using $SIM without the lock: started by hand, or left by a killed run."
    echo "Nothing was run, and no test failed. Wait for it to end; stop it only if it is yours."
    exit 5
  fi
  echo "== simulator: $SIM ($SIM_ID)"
  if sim_booted; then
    if [[ -f $OWNER ]]; then
      read id pid < "$OWNER"
      if [[ $id == "$SIM_ID" && -n $pid && $pid == "$(sim_pid)" ]]; then SIM_OWNED=1 OWNED_PID=$pid; echo "== taking over the simulator an earlier run of this batch booted"
      else rm -f "$OWNER"; fi
    fi
  else
    rm -f "$OWNER"
    cool_down "booting the simulator"
    if xcrun simctl boot "$SIM_ID" 2>/dev/null; then SIM_OWNED=1 OWNED_PID=$(sim_pid)
    elif ! sim_booted; then echo "The simulator $SIM ($SIM_ID) could not boot: stopped before building."; exit 1
    fi
  fi
}

# Builds the app and the tests once (incremental, in build/test); the test passes after it reuse those products.
build_tests() {
  cool_down "the build"
  $RUN xcodebuild build-for-testing -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath $OUT/test \
    -parallel-testing-enabled NO -jobs $JOBS "$@" -quiet
}

# What a result bundle says ran: each <selector> (FirkaTests/Suite, FirkaTests/Global/Suite/test(), FirkaUITests/…)
# must have at least one test case that ran (passed or failed) at or under it; prints "missing <selector>" or "skipped
# <selector>" for each one that didn't, and "skipped test: <id>" for every skipped test. Status 1 if any is missing.
ran_check() {  # <xcresult> <selector…>
  local result=$1; shift
  xcrun xcresulttool get test-results tests --path "$result" 2>/dev/null | /usr/bin/python3 -I -c '
import json, sys
prefix = "test://com.apple.xcode/Firka/"
try: nodes = json.load(sys.stdin).get("testNodes", [])
except ValueError: nodes = []
ran = {}
def walk(n):
    url = n.get("nodeIdentifierURL", "")
    if n.get("nodeType") == "Test Case" and url.startswith(prefix):
        ran.setdefault(url[len(prefix):].split("?")[0], set()).add(n.get("result", ""))
    for c in n.get("children", []): walk(c)
for n in nodes: walk(n)
for p in sorted(p for p, r in ran.items() if r == {"Skipped"}): print("skipped test: " + p)
bad = 0
for s in sys.argv[1:]:
    hits = [r for p, r in ran.items() if p == s or p.startswith(s + "/")]
    if not hits: print("missing " + s); bad = 1
    elif not any(r & {"Passed", "Failed", "Expected Failure"} for r in hits): print("skipped " + s); bad = 1
sys.exit(bad)' "$@"
}

# One test pass of what build_tests just built: run_tests <xcresult> <time zone or -> <selection…>. Says its counts;
# fails when no test ran, and when any -only-testing selection didn't run (each by name): zero is never a success.
run_tests() {
  local result=$1 tz=$2 rc=0 json p f s check
  shift 2
  local wanted=(${${(M)@:#-only-testing:*}#-only-testing:})
  rm -rf "$result"
  mkdir -p "${result:h}"
  cool_down "the test pass ${result:t:r}"
  local zone=(); [[ $tz != - ]] && zone=(env TEST_RUNNER_TZ=$tz)
  $RUN "${zone[@]}" xcodebuild test-without-building -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" \
    -derivedDataPath $OUT/test -parallel-testing-enabled NO -collect-test-diagnostics never -resultBundlePath "$result" "$@" -quiet || rc=$?
  json=$(xcrun xcresulttool get test-results summary --path "$result" 2>/dev/null) || json=""
  p=$(print -r -- "$json" | plutil -extract passedTests raw -o - - 2>/dev/null) || p=0
  f=$(print -r -- "$json" | plutil -extract failedTests raw -o - - 2>/dev/null) || f=0
  s=$(print -r -- "$json" | plutil -extract skippedTests raw -o - - 2>/dev/null) || s=0
  echo "== ${result:t:r}: $p passed, $f failed, $s skipped ($result)"
  (( p + f > 0 )) || { echo "no test ran: check the selection"; return 1; }
  if ! check=$(ran_check "$result" "${wanted[@]}"); then
    print -r -- "$check" | sed 's/^/== /'
    echo "requested tests didn't run (missing or only skipped: named above)"
    return 1
  fi
  [[ -z $check ]] || print -r -- "$check" | sed 's/^/== /'
  return $rc
}
