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
#   SIM_WAIT=0     seconds to wait for another agent to be done with the simulator; still busy then: exit 5 (no test ran,
#                  none failed; the build is ready, so the next try goes straight to the tests)
#   PICTURES       the UI tests' screenshots, 1 or 0. Unset: of the journeys named to ui.sh, for whoever named them; not in a run
#                  of every test (the complete one, ui.sh all and smoke), where nobody looks and they take three minutes.
#                  A failing test always leaves one
# Only the test passes hold the simulator. Builds don't: they go one at a time over every worktree (heat), next to
# another agent's tests, and always wait for their turn.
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
[[ -z ${PICTURES+x} || $PICTURES == [01] ]] || { echo "PICTURES is 1, 0 or unset (got '$PICTURES')"; exit 2; }
PICTURES=${PICTURES-}
[[ -z ${KEEP_SIM+x} || $KEEP_SIM == 1 ]] || { echo "KEEP_SIM is 1 or unset (got '$KEEP_SIM')"; exit 2; }
RUN=(nice -n 15)
zmodload zsh/system
LOCK=${SIM_LOCK:-$(getconf DARWIN_USER_TEMP_DIR)firka-simulator.lock}   # see take_lock
OWNER=$LOCK.simulator-owner
# whatever the calling shell exported for the test runner (a time zone, demo settings) stays out: a pass says its own
unset -m 'TEST_RUNNER_*' || true   # nothing to clear is fine

# Before an expensive step: while macOS reports the Mac as hot (ProcessInfo.thermalState serious or critical,
# scripts/thermal.sh), wait in steps of at most 30 s, THERMAL_WAIT seconds in all; still hot then, stop (exit 3)
# rather than start the step. A running step is never interrupted. An unreadable state is said and doesn't block.
cool_down() {  # <the step about to start>
  local waited=0 state nap
  while true; do
    state=$(scripts/thermal.sh "$1" 2>/dev/null) || state=""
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
# Is another agent queued for the lock (take_lock)? Shutting down and booting again would cost it 15 s.
queued() {
  local f
  for f in "$LOCK".waiting.*(N); do kill -0 ${f##*.} 2>/dev/null && return 0; done
  return 1
}
release_simulator() {  # <the run's exit status>
  local run_status=$1 now
  (( SIM_OWNED )) || return 0
  if (( run_status == 0 )) && { [[ -n ${KEEP_SIM:-} ]] || queued }; then
    print -r -- "$SIM_ID $(sim_pid)" > "$OWNER"
    echo "== left the simulator running for the next run (${${KEEP_SIM:+KEEP_SIM=1}:-another agent is queued}); a run without it shuts it down"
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
# Steps next to the run's own, so that they cost no time of their own: beside <name> <what to say when it fails> <command…>
# starts one, its output in build/<name>.log; finish <name…> waits for it, and stops the run when it failed (said, with its
# output). A run that ends before that ends them too.
typeset -A BESIDE BESIDE_FAILED
unsetopt bg_nice   # RUN's niceness is enough
beside() {
  local name=$1
  BESIDE_FAILED[$name]=$2
  shift 2
  mkdir -p $OUT
  { trap - EXIT INT TERM; "$@" } > $OUT/$name.log 2>&1 &
  BESIDE+=($name $!)
}
finish() {
  local name rc
  for name in "$@"; do
    rc=0
    wait $BESIDE[$name] || rc=$?
    unset "BESIDE[$name]"
    (( rc )) || continue
    cat $OUT/$name.log
    echo "$BESIDE_FAILED[$name]"
    (( rc == 3 )) && exit 3   # too hot, for too long (cool_down)
    exit 1
  done
}
stop_beside() {
  local pid
  for pid in $BESIDE; do pkill -TERM -P $pid; kill $pid; done 2>/dev/null
  return 0
}

CLEANUP_FAILED=0
on_exit() {
  local run_status=$?
  stop_beside
  rm -f "$LOCK.waiting.$$"
  release_simulator $run_status || CLEANUP_FAILED=1
  if (( run_status == 0 && CLEANUP_FAILED )); then exit 4; fi
}
# The tests passed and what's left needs no simulator: the next agent gets it now, not when this run ends.
give_back_simulator() {
  release_simulator 0 || CLEANUP_FAILED=1
  SIM_OWNED=0
  zsystem flock -u $SIM_FD
}
trap on_exit EXIT
trap 'exit 130' INT TERM

# One user of the simulator at a time, over every worktree: the lock is held until the script exits (or dies). It is in
# this Mac user's own temporary folder whatever TMPDIR says, or two agents would hold two locks. $LOCK.holder says who has
# it; a file of its own, as writing to the lock file from this process would release the lock.
take_lock() {
  : >> "$LOCK"
  if ! zsystem flock -t 0 -f SIM_FD "$LOCK" 2>/dev/null; then
    echo "The simulator is in use by $(cat "$LOCK.holder" 2>/dev/null || echo "another run")."
    (( SIM_WAIT )) && echo "== waiting up to $SIM_WAIT s for it (SIM_WAIT)" && : > "$LOCK.waiting.$$"
    (( SIM_WAIT )) && zsystem flock -t $SIM_WAIT -f SIM_FD "$LOCK" 2>/dev/null || {
      echo "BUSY: no test was run, and none failed. Try again later, or queue for it: SIM_WAIT=3600. Lock: $LOCK"
      exit 5
    }
    rm -f "$LOCK.waiting.$$"
  fi
  print -r -- "$PWD: ${ZSH_ARGZERO:t}, pid $$, since $(date '+%F %T')" > "$LOCK.holder"
}

# The device, as SIM_ID: the simulator must be named (never a silent pick), and with SIM_UDID be that device.
pick_simulator() {
  [[ -n ${SIM:-} ]] || { echo "Name the simulator: SIM=\"<name>\" (or in scripts/simulator.local.sh)"; exit 1; }
  SIM_ID=$(scripts/simulator.sh) || exit 1
  if [[ -n ${SIM_UDID:-} && $SIM_ID != "$SIM_UDID" ]]; then
    echo "\"$SIM\" is $SIM_ID, not the pinned test simulator $SIM_UDID (SIM_UDID): stopped, nothing booted."
    exit 1
  fi
}

# The lock, then the device: unused by an xcodebuild outside the lock (another worktree's build, of the app or the tests, only names it), and booted
# (or already running) before any test.
take_simulator() {
  local id pid
  take_lock
  pick_simulator
  pid=$(pgrep -lf "^[^ ]*xcodebuild .*$SIM_ID" 2>/dev/null | grep -vE ' build(-for-testing)? ' | cut -d' ' -f1) || pid=""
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
    elif ! sim_booted; then echo "The simulator $SIM ($SIM_ID) could not boot: stopped before any test."; exit 1
    fi
  fi
}

# One xcodebuild build at a time over every worktree: build <what> <xcodebuild arguments…>. A build takes a minute at
# most, so it always waits its turn.
build() {
  local what=$1 fd rc=0
  shift
  : >> "$LOCK.build"
  if ! zsystem flock -t 0 -f fd "$LOCK.build" 2>/dev/null; then
    echo "== another build is running: $what goes after it"
    zsystem flock -t 3600 -f fd "$LOCK.build" 2>/dev/null || { echo "BUSY: another build has held $LOCK.build for an hour. Nothing failed."; exit 5; }
  fi
  cool_down "$what"
  $RUN xcodebuild "$@" -jobs $JOBS -quiet || rc=$?
  zsystem flock -u $fd
  return $rc
}

# Builds the app and the tests once (incremental, in build/test); the test passes after it reuse those products. So this
# worktree is taken until the script exits: a second run in it would swap them while this one waits for the simulator.
build_tests() {
  mkdir -p $OUT
  : >> $OUT/run.lock
  zsystem flock -t $SIM_WAIT $OUT/run.lock 2>/dev/null || {
    echo "BUSY: another run is going in this worktree ($PWD). Nothing was run, and no test failed."
    exit 5
  }
  pick_simulator
  build "the build" build-for-testing -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" -derivedDataPath $OUT/test \
    -parallel-testing-enabled NO "$@" || return 1
  echo "== built: the tests run from this build, whatever changes in the sources now"
}

# iOS keeps the on-screen keyboard away for good once anything was typed on a real one in the simulator, and the UI tests that
# look at it fail: before every run of UI tests it is told to show it.
show_keyboard() {
  xcrun simctl bootstatus "$SIM_ID" >/dev/null \
    && xcrun simctl spawn "$SIM_ID" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO \
    || echo "== couldn't tell the simulator to show its keyboard"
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
  local vars=()
  [[ $tz != - ]] && vars+=(TEST_RUNNER_TZ=$tz)
  [[ $PICTURES == 0 ]] && vars+=(TEST_RUNNER_FIRKA_NO_PICTURES=1)
  $RUN env "${vars[@]}" xcodebuild test-without-building -scheme Firka -destination "platform=iOS Simulator,id=$SIM_ID" \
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
