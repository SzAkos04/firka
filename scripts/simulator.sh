#!/bin/zsh
# The simulator to test on, by its id (one name can be in several runtimes): $SIM if set, else the first iPhone.
# A name in several runtimes: the newest one's (simctl lists runtimes oldest first). None: a message and exit 1.
set -uo pipefail
found=()
for line in ${(f)"$(xcrun simctl list devices available)"}; do
  [[ $line =~ '^ +(.+) \(([0-9A-F-]{36})\)' ]] || continue
  name=$match[1] id=$match[2]
  [[ $name == iPhone* ]] || continue
  if [[ -z ${SIM:-} ]]; then print -r -- $id; exit 0; fi
  [[ $name == "$SIM" ]] && found+=($id)
done
(( $#found )) && { print -r -- ${found[-1]}; exit 0 }
print -r -- "No available iPhone simulator${SIM:+ named \"$SIM\"} (an iOS runtime: Xcode › Settings › Components)" >&2
exit 1
