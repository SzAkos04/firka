#!/bin/zsh
# Tests for scripts/test.sh with stub commands: every pass/fail mix of the Node, renew and simulator tests; the unit
# tests run a second time in another time zone.
# Run: scripts/test-sh.test.sh
set -u
SCRIPT=${0:A:h}/test.sh
fails=0
check() { if eval "$2"; then print "ok   $1"; else print "FAIL $1"; fails=$((fails + 1)); fi }

for node in 0 1; do for renew in 0 1; do for sim in 0 1; do
  T=$(mktemp -d)
  mkdir -p "$T/proj/scripts" "$T/bin"
  cp "$SCRIPT" "$T/proj/scripts/test.sh"
  CALLS="$T/calls"
  for name in renew-on-iphone.test.sh simulator.test.sh; do
    rc=$([[ $name == renew* ]] && print $renew || print $sim)
    print "#!/bin/zsh\nprint $name >> $CALLS\nexit $rc" > "$T/proj/scripts/$name"
  done
  print "#!/bin/zsh\nprint SIMID" > "$T/proj/scripts/simulator.sh"
  print "#!/bin/zsh\nexit 0" > "$T/proj/scripts/test-sh.test.sh"   # this test itself, not again
  print "#!/bin/zsh\nprint node >> $CALLS\nexit $node" > "$T/bin/node"
  print "#!/bin/zsh\nprint xcodebuild\${TEST_RUNNER_TZ:+@\$TEST_RUNNER_TZ} >> $CALLS\nexit 0" > "$T/bin/xcodebuild"
  print "#!/bin/zsh\nexit 0" > "$T/bin/xcrun"
  chmod +x "$T/proj/scripts/"*.sh "$T/bin/"*
  PATH="$T/bin:/usr/bin:/bin" "$T/proj/scripts/test.sh" >/dev/null 2>&1
  rc=$?
  calls=$(tr '\n' ' ' < "$CALLS")
  name="node=$node renew=$renew sim=$sim → exit $rc, ran: $calls"
  if (( node + renew + sim == 0 )); then
    check "$name" '(( rc == 0 )) && [[ $calls == "node renew-on-iphone.test.sh simulator.test.sh xcodebuild xcodebuild@America/Los_Angeles xcodebuild " ]]'
  else
    check "$name" '(( rc != 0 )) && [[ $calls != *xcodebuild* ]]'
  fi
done; done; done
print "\n$fails failed"
exit $(( fails > 0 ))
