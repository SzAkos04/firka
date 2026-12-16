#!/bin/zsh
# Prints macOS's thermal state as apps see it (ProcessInfo.thermalState): nominal, fair, serious or critical; unknown when
# it can't tell. A few lines of Swift, compiled once into build/thermal-state (again when this file changes).
set -uo pipefail
cd ${0:A:h:h}
BIN=build/thermal-state
if [[ ! -x $BIN || ${0:A} -nt $BIN ]]; then
  mkdir -p build
  xcrun swiftc -O -o "$BIN" - 2>/dev/null <<'SWIFT' || { print unknown; exit 0; }
import Foundation
switch ProcessInfo.processInfo.thermalState {
case .nominal: print("nominal")
case .fair: print("fair")
case .serious: print("serious")
case .critical: print("critical")
@unknown default: print("unknown")
}
SWIFT
fi
"$BIN" 2>/dev/null || print unknown
