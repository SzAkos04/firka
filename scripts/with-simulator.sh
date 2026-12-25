#!/bin/zsh
# The test simulator for anything but scripts/test.sh and ui.sh (which take it themselves): a demo, screenshots, simctl.
#   scripts/with-simulator.sh                  is it free? says who has it (exit 5) or "free"; starts nothing
#   scripts/with-simulator.sh <command…>       holds it while the command runs ($SIM_ID is its id): booted if it was shut
#                                              down, and then shut down again at the end
#   scripts/with-simulator.sh sleep 1800       in the background: holds it for work in several steps; stop it when done
# Settings as scripts/test.sh (SIM_WAIT, KEEP_SIM…).
set -euo pipefail
cd ${0:A:h:h}
source scripts/common.sh

(( $# )) || { SIM_WAIT=0; take_lock; echo "The simulator is free."; exit 0; }
take_simulator
export SIM_ID
"$@" &   # in the background, so that stopping this script ends the command at once
child=$!
trap 'kill $child 2>/dev/null; exit 130' INT TERM
rc=0
wait $child || rc=$?
exit $rc
