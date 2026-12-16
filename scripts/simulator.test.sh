#!/bin/zsh
# Tests for scripts/simulator.sh with a stub xcrun. Run: scripts/simulator.test.sh
set -u
fails=0
[[ -n ${TEST_FORCE_FAIL:-} ]] && fails=1   # test-sh.test.sh's cleanup checks: a failing run
DIR=${0:A:h}
# this run's own folder under TMPDIR, removed on exit (with the one background process it may start); nothing else is
BG=()
T=$(mktemp -d "${TMPDIR:-/tmp}/firka-sim-test.XXXXXX" 2>/dev/null) && [[ -n $T && -d $T ]] \
  || { print "Can't create a temporary folder in ${TMPDIR:-/tmp}: set TMPDIR to a writable folder."; exit 2; }
trap '(( $#BG )) && kill $BG 2>/dev/null; rm -rf -- "$T"' EXIT
trap 'exit 130' INT TERM
[[ -n ${TEST_HANG:-} ]] && { : > "$T/hanging"; /bin/sleep 30 & BG+=($!); wait $! }   # test-sh.test.sh: stopped mid-run
mkdir -p "$T/bin"
cat > "$T/bin/xcrun" <<'STUB'
#!/bin/zsh
print -r -- "$SIMS"
STUB
chmod +x "$T/bin/xcrun"
pick() { PATH="$T/bin:/usr/bin:/bin" SIMS=$1 SIM=${2:-} $DIR/simulator.sh 2>/dev/null }
check() { if [[ $2 == "$3" ]]; then print "ok   $1"; else print "FAIL $1: got '$2', want '$3'"; fails=$((fails + 1)); fi }

two='-- iOS 26.1 --
    iPhone 17 (AAAAAAAA-0000-0000-0000-000000000001) (Shutdown)
-- iOS 27.0 --
    iPhone 17 (BBBBBBBB-0000-0000-0000-000000000002) (Shutdown)
    iPhone 11 Pro Max test (CCCCCCCC-0000-0000-0000-000000000003) (Booted)'
check 'no name: the booted iPhone, so no second one starts' "$(pick "$two")" CCCCCCCC-0000-0000-0000-000000000003
check 'no name, none booted: the first iPhone, by its id' "$(pick "${two/(Booted)/(Shutdown)}")" AAAAAAAA-0000-0000-0000-000000000001
check 'a name: that one, by its id' "$(pick "$two" 'iPhone 11 Pro Max test')" CCCCCCCC-0000-0000-0000-000000000003
check 'a name in two runtimes, none running: the newest runtime' "$(pick "${two/(Booted)/(Shutdown)}" 'iPhone 17')" BBBBBBBB-0000-0000-0000-000000000002
check 'a name that is a prefix of another is not that one' "$(pick "$two" 'iPhone 11')" ''
# one simulator at a time: a device already running is used, or the script stops and says which one to shut down
check 'a name while another device runs: none, so a second one never starts' "$(pick "$two" 'iPhone 17')" ''
said=$(PATH="$T/bin:/usr/bin:/bin" SIMS=$two SIM='iPhone 17' $DIR/simulator.sh 2>&1 >/dev/null)
check 'and it says which one runs and how to go on' "${${(M)said:#*iPhone 11 Pro Max test*CCCCCCCC-0000-0000-0000-000000000003*xcrun simctl shutdown*}:+yes}" yes
booted_old='-- iOS 26.1 --
    iPhone 17 (AAAAAAAA-0000-0000-0000-000000000001) (Booted)
-- iOS 27.0 --
    iPhone 17 (BBBBBBBB-0000-0000-0000-000000000002) (Shutdown)'
check 'a name in two runtimes, the older one running: that one' "$(pick "$booted_old" 'iPhone 17')" AAAAAAAA-0000-0000-0000-000000000001
two_booted="${two/(Shutdown)/(Booted)}"
check 'no name, two running: none' "$(pick "$two_booted")" ''
ipad='-- iOS 27.0 --
    iPhone 17 (BBBBBBBB-0000-0000-0000-000000000002) (Shutdown)
    iPad Air (DDDDDDDD-0000-0000-0000-000000000004) (Booted)'
check 'no name, an iPad running: none (it is a simulator in use)' "$(pick "$ipad")" ''
# the name would create a file in this run's own folder if it were ever run as code
name="iPhone \"x\" \$(touch $T/injected)"
odd="-- iOS 27.0 --
    $name (EEEEEEEE-0000-0000-0000-000000000005) (Shutdown)"
check 'a name with quotes and $(…) matches as text, runs nothing' "$(pick "$odd" "$name")$([[ -e $T/injected ]] && print ran)" EEEEEEEE-0000-0000-0000-000000000005
pick '-- iOS 27.0 --' >/dev/null; check 'no iPhone runtime: fails' $? 1
print "\n$fails failed"
exit $(( fails > 0 ))
