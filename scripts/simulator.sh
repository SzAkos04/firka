#!/bin/zsh
# The simulator to test on, by its id (one name can be in several runtimes). One simulator at a time: a device already
# running is the one used, and when another one runs than the one asked for, it stops and says which.
#   SIM unset: the running iPhone, else the first iPhone.
#   SIM="<name>": that device; in several runtimes the running one, else the newest runtime's (simctl lists oldest first).
# Exit 1 with a message: no such iPhone, or another simulator already running.
set -uo pipefail
typeset -A label
first="" running=() found=() pick=""
for line in ${(f)"$(xcrun simctl list devices available)"}; do
  [[ $line =~ '^ +(.+) \(([0-9A-F-]{36})\)' ]] || continue
  name=$match[1] id=$match[2]
  label[$id]=$name
  [[ $line == *'(Booted)'* ]] && running+=("$id")
  [[ $name == iPhone* ]] || continue
  : ${first:=$id}
  [[ -n ${SIM:-} && $name == "$SIM" ]] && found+=("$id")
done
if [[ -n ${SIM:-} ]]; then
  (( $#found )) && pick=${found[-1]}
  for id in $found; do (( ${running[(Ie)$id]} )) && pick=$id; done
elif (( $#running == 1 )) && [[ ${label[$running[1]]} == iPhone* ]]; then
  pick=$running[1]
elif (( $#running == 0 )); then
  pick=$first
fi
others=(${running:#$pick})
if (( $#others )); then
  for id in $others; do print -r -- "Another simulator is already running: ${label[$id]} ($id)." >&2; done
  print -r -- "Tests run on one simulator at a time. Shut it down (xcrun simctl shutdown <id>), or use it: SIM=\"<name>\"." >&2
  exit 1
fi
[[ -n $pick ]] && { print -r -- $pick; exit 0 }
print -r -- "No available iPhone simulator${SIM:+ named \"$SIM\"} (an iOS runtime: Xcode › Settings › Components)" >&2
exit 1
