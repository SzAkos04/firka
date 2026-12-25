#!/bin/zsh
# Tests for renew-on-iphone.sh with stub commands in a temporary home: no real profiles, phone or build.
# Run: scripts/renew-on-iphone.test.sh
set -u
SCRIPT=${0:A:h}/renew-on-iphone.sh
fails=0
[[ -n ${TEST_FORCE_FAIL:-} ]] && fails=1   # test-sh.test.sh's cleanup checks: a failing run
# this run's own folder under TMPDIR, one case folder per setup; removed on exit with the background processes this run
# started (the lock holder below), and nothing else is
BG=() n=0
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/firka-renew-test.XXXXXX" 2>/dev/null) && [[ -n $ROOT && -d $ROOT ]] \
  || { print "Can't create a temporary folder in ${TMPDIR:-/tmp}: set TMPDIR to a writable folder."; exit 2; }
trap '(( $#BG )) && kill $BG 2>/dev/null; rm -rf -- "$ROOT"' EXIT
trap 'exit 130' INT TERM

setup() {
  n=$((n + 1))
  T=$ROOT/case$n
  mkdir -p "$T"
  export HOME=$T/home
  P="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
  mkdir -p "$P" "$T/proj/scripts" "$T/bin" "$HOME/Library/Logs"
  cp "$SCRIPT" "$T/proj/scripts/"
  print 'DEVICE=TESTDEV' > "$T/proj/scripts/renew.local.sh"
  cat > "$T/bin/xcodebuild" <<'STUB'
#!/bin/zsh
if [[ "$*" == *-showBuildSettings* ]]; then print "    PRODUCT_BUNDLE_IDENTIFIER = app.id\n    DEVELOPMENT_TEAM = TEAM"; exit 0; fi
# a build: Xcode requests fresh 7-day profiles
d=$(date -u -v+7d '+%Y-%m-%dT%H:%M:%SZ')
P="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
for id in app.id app.id.widget; do
  print "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Entitlements</key><dict><key>application-identifier</key><string>TEAM.$id</string></dict><key>ExpirationDate</key><date>$d</date></dict></plist>" > "$P/new-$id.mobileprovision"
done
exit ${BUILD_RC:-0}
STUB
  cat > "$T/bin/xcrun" <<'STUB'
#!/bin/zsh
[[ "$*" == *"list devices"* ]] && { print -r -- "${DEVICE_LINE:-iPhone  TESTDEV  available (paired)}"; exit 0; }
[[ "$*" == *"install app"* ]] && exit ${INSTALL_RC:-0}
exit 0
STUB
  print '#!/bin/zsh\n[[ $1 == cms ]] && cat "$4"' > "$T/bin/security"
  print '#!/bin/zsh\nexit 0' > "$T/bin/osascript"
  chmod +x "$T/bin/"*
  export FIRKA_RENEW_PATH="$T/bin:/usr/bin:/bin:/usr/sbin:/sbin"
}
profile() {  # profile <name> <app id> <days left>
  local d=$(date -u -v+${3}d '+%Y-%m-%dT%H:%M:%SZ')
  print "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Entitlements</key><dict><key>application-identifier</key><string>TEAM.$2</string></dict><key>ExpirationDate</key><date>$d</date></dict></plist>" > "$P/$1.mobileprovision"
}
run() { "$T/proj/scripts/renew-on-iphone.sh" "$@" >/dev/null 2>&1; rc=$? }
logged() { grep -qs -- "$1" "$HOME/Library/Logs/firka-renew.log" }
check() { if eval "$2"; then print "ok   $1"; else print "FAIL $1"; fails=$((fails + 1)); fi }

setup; profile a app.id 1; profile w app.id.widget 1
DEVICE_LINE='iPhone  TESTDEV  disconnected' run
check '"disconnected" is not reachable' 'logged "not reachable" && ! logged "renewing"'

setup; profile a app.id 1; profile w app.id.widget 1
INSTALL_RC=1 run
check 'a failed install is logged' 'logged "install failed"'
run
check 'built but not installed: the next run renews again, not "ok"' '! logged "nothing to do" && [[ $(grep -c renewing "$HOME/Library/Logs/firka-renew.log") == 2 ]]'

setup; profile w app.id.widget 6
run
check 'the main app profile missing: renews' 'logged "renewing"'

setup; profile a app.id 6
run
check 'the widget profile missing: renews' 'logged "renewing"'

setup; profile a app.id 6; profile w app.id.widget 6
run
check 'both far from expiry: nothing to do' 'logged "nothing to do"'

setup; profile a app.id 1; profile w app.id.widget 1
mkdir -p "$HOME/Library/Caches/firka-renew"; sleep 30 & BG+=($!); print $! > "$HOME/Library/Caches/firka-renew/lock"
# test-sh.test.sh: stopped mid-run, while this background process holds the lock (its pid in the marker)
[[ -n ${TEST_HANG:-} ]] && { print $BG[-1] > "$ROOT/hanging"; /bin/sleep 30 & BG+=($!); wait $! }
run
check 'another run going: this one waits it out' 'logged "already running" && ! logged "renewing"'
kill %1 2>/dev/null

setup; profile a app.id 1; profile w app.id.widget 1
mkdir -p "$HOME/Library/Caches/firka-renew"; print 999999 > "$HOME/Library/Caches/firka-renew/lock"
run
check 'a lock left by a run that died is taken over' 'logged "done"'

setup; profile a app.id 1; profile w app.id.widget 1
BUILD_RC=1 run
check 'a failed build puts the old profiles back' '[[ -f "$P/a.mobileprovision" && -f "$P/w.mobileprovision" ]]'

setup; profile a app.id 1; profile w app.id.widget 1
mkdir -p "$HOME/Library/Caches/firka-renew"; sleep 30 & BG+=($!); print $! > "$HOME/Library/Caches/firka-renew/lock"
run --force
check 'a manual --force while another run is going fails: nothing was installed' '(( rc != 0 )) && ! logged "renewing"'

setup; profile a app.id 1; profile w app.id.widget 1
print 'gitdir: /main/.git/worktrees/x' > "$T/proj/.git"
run --force
check 'a git worktree never installs on the phone' '(( rc != 0 )) && ! logged "renewing"'
cp "${SCRIPT:h}/install-renew-schedule.sh" "$T/proj/scripts/"
print '#!/bin/zsh\nprint "$@" >> "$HOME/launchctl"' > "$T/bin/launchctl"; chmod +x "$T/bin/launchctl"
PATH="$T/bin:$PATH" "$T/proj/scripts/install-renew-schedule.sh" >/dev/null 2>&1; rc=$?
check 'a git worktree never becomes the renewal job' '(( rc != 0 )) && [[ ! -e $HOME/launchctl ]]'

print "\n$fails failed"
exit $(( fails > 0 ))
