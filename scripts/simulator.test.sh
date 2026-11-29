#!/bin/zsh
# Tests for scripts/simulator.sh with a stub xcrun. Run: scripts/simulator.test.sh
set -u
fails=0
DIR=${0:A:h}
T=$(mktemp -d)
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
check 'no name: the first iPhone, by its id' "$(pick "$two")" AAAAAAAA-0000-0000-0000-000000000001
check 'a name: that one, by its id' "$(pick "$two" 'iPhone 11 Pro Max test')" CCCCCCCC-0000-0000-0000-000000000003
check 'a name in two runtimes: the newest runtime' "$(pick "$two" 'iPhone 17')" BBBBBBBB-0000-0000-0000-000000000002
check 'a name that is a prefix of another is not that one' "$(pick "$two" 'iPhone 11')" ''
pick '-- iOS 27.0 --' >/dev/null; check 'no iPhone runtime: fails' $? 1
print "\n$fails failed"
exit $(( fails > 0 ))
