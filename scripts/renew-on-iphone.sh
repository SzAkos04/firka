#!/bin/zsh
# Re-signs and reinstalls Firka on the iPhone before the free Apple ID's 7-day signature runs out.
# launchd runs it twice a day (scripts/install-renew-schedule.sh); it does nothing until < 3 days are left.
# Manual run: scripts/renew-on-iphone.sh [other] [--force]
#   other: a second app set up in scripts/renew.local.sh, renewed with its own install command
# Personal settings live in scripts/renew.local.sh (not in git), see scripts/renew.local.example.sh.
set -uo pipefail

PROJECT_DIR=${0:A:h:h}
# a git worktree (its .git is a file) holds one agent's unmerged work: the phone gets the main checkout's ios only
[[ -f $PROJECT_DIR/.git ]] && { print -u2 "Not from a git worktree: install from the main checkout."; exit 1; }
DEVICE=""                                # the iPhone's id, from `xcrun devicectl list devices`
OTHER_NAME="" OTHER_APP_ID="" OTHER_INSTALL=""
[[ -f ${0:A:h}/renew.local.sh ]] && source ${0:A:h}/renew.local.sh
[[ -n $DEVICE ]] || { print "Set DEVICE in scripts/renew.local.sh (see renew.local.example.sh)"; exit 1; }

export PATH=${FIRKA_RENEW_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}   # the tests put their stub commands first

# The app id and team come from the Xcode project (Config/Local.xcconfig).
settings=$(xcodebuild -project "$PROJECT_DIR/Firka.xcodeproj" -target Firka -showBuildSettings 2>/dev/null)
APP=Firka
APP_ID=$(print -r -- "$settings" | awk -F' = ' '/ PRODUCT_BUNDLE_IDENTIFIER = /{print $2; exit}')
TEAM=$(print -r -- "$settings" | awk -F' = ' '/ DEVELOPMENT_TEAM = /{print $2; exit}')
if [[ ${1:-} == other ]]; then
  [[ -n $OTHER_INSTALL ]] || exit 0      # no second app configured
  APP=$OTHER_NAME APP_ID=$OTHER_APP_ID; shift
fi
RENEW_BEFORE=$((3 * 24 * 3600))          # renew when less than this is left
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
WORK="$HOME/Library/Caches/firka-renew"
LOG="$HOME/Library/Logs/firka-renew.log"
INSTALLED="$WORK/installed-$APP"         # when the build on the phone expires (the local profiles may be newer)

mkdir -p "$WORK"
log() { print -r -- "$(date '+%F %T') [$APP] $*" >> "$LOG" }

# One run at a time (launchd and a manual run, or the two apps): they share the profiles folder.
lock="$WORK/lock"
if ! ( set -o noclobber; print $$ > "$lock" ) 2>/dev/null; then
  if kill -0 "$(<"$lock")" 2>/dev/null; then
    log "already running, skipped"
    [[ ${1:-} == --force ]] && { print -u2 "Another renewal is running: nothing was installed by this one."; exit 1; }
    exit 0
  fi
  print $$ > "$lock"                     # left by a run that died
fi
trap 'rm -f "$lock"' EXIT
notify() { osascript -e "display notification \"$1\" with title \"$APP\"" >/dev/null 2>&1 || true }

# Profiles Xcode made for the app and its widget: "<file>\t<expiry epoch>" per line
profiles() {
  local f id exp
  for f in "$PROFILES"/*.mobileprovision(N); do
    security cms -D -i "$f" 2>/dev/null > "$WORK/$APP.plist" || continue
    id=$(plutil -extract Entitlements.application-identifier raw "$WORK/$APP.plist" 2>/dev/null) || continue
    [[ $id == "$TEAM.$APP_ID" || $id == "$TEAM.$APP_ID.widget" ]] || continue
    exp=$(plutil -extract ExpirationDate raw "$WORK/$APP.plist")
    print -r -- "$f"$'\t'"$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$exp" +%s)"$'\t'"$id"
  done
}

# Earliest expiry of the profiles (0 if there are none, or Firka's widget one is missing)
expiry() {
  local all=$(profiles)
  if ! print -r -- "$all" | cut -f3 | grep -Fxq "$TEAM.$APP_ID"; then print 0; return; fi
  if [[ $APP == Firka ]] && ! print -r -- "$all" | grep -q $'\t'"$TEAM.$APP_ID.widget"'$'; then print 0; return; fi
  print -r -- "$all" | cut -f2 | sort -n | head -1 | grep . || print 0
}

now=$(date +%s)
exp=$(expiry)
# the phone may still have an older build than the local profiles (built, then the install failed)
[[ -f $INSTALLED ]] && (( $(<"$INSTALLED") < exp )) && exp=$(<"$INSTALLED")
left=$(( exp - now ))
if [[ ${1:-} != --force ]] && (( left > RENEW_BEFORE )); then
  log "ok: $(( left / 3600 )) hours left, nothing to do"
  exit 0
fi

if ! xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qwE 'connected|available'; then   # not "disconnected"
  log "iPhone not reachable ($(( left / 3600 )) hours left)"
  (( left < 24 * 3600 )) && notify "Nem éri el a telefont, a(z) $APP $(( left / 3600 )) óra múlva lejár. Legyen a telefon a Mac-kel egy Wi-Fi-n, feloldva."
  exit 1
fi

log "renewing ($(( left / 3600 )) hours left)"
[[ -f $INSTALLED ]] || print $exp > "$INSTALLED"   # what the phone has until an install succeeds
if [[ $APP != Firka ]]; then
  # the other app's own install command (it requests fresh profiles itself)
  if DEVICE=$DEVICE eval "$OTHER_INSTALL" >> "$LOG" 2>&1; then
    expiry > "$INSTALLED"
    log "done"; notify "$APP megújítva a telefonon, érvényes: $(LC_TIME=hu_HU.UTF-8 date -r "$(expiry)" '+%b %-d. %H:%M')"; exit 0
  fi
  log "failed"; notify "A(z) $APP megújítása nem sikerült. Részletek: ~/Library/Logs/firka-renew.log"; exit 1
fi
# Set the old profiles aside so Xcode has to request fresh 7-day ones; put them back if anything fails.
stash="$WORK/old-profiles-$APP"; rm -rf "$stash"; mkdir -p "$stash"
profiles | cut -f1 | while read -r f; do mv "$f" "$stash/"; done
restore() { mv "$stash"/*.mobileprovision(N) "$PROFILES/" 2>/dev/null; }
trap 'restore; log "interrupted"; exit 1' INT TERM   # stopped mid-build: the old profiles back

if ! xcodebuild -project "$PROJECT_DIR/Firka.xcodeproj" -scheme Firka -configuration Release \
     -destination "id=$DEVICE" -derivedDataPath "$WORK/build" -allowProvisioningUpdates \
     CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" build >> "$LOG" 2>&1; then
  restore
  log "build failed"
  notify "A Firka megújítása nem sikerült (fordítás). Részletek: ~/Library/Logs/firka-renew.log"
  exit 1
fi

if ! xcrun devicectl device install app --device "$DEVICE" "$WORK/build/Build/Products/Release-iphoneos/Firka.app" >> "$LOG" 2>&1; then
  log "install failed"
  notify "A Firka megújítása nem sikerült (telepítés). Legyen a telefon feloldva. Részletek: ~/Library/Logs/firka-renew.log"
  exit 1
fi

trap - INT TERM
rm -rf "$stash"
expiry > "$INSTALLED"
until_date=$(LC_TIME=hu_HU.UTF-8 date -r "$(expiry)" '+%b %-d. %H:%M')
log "done, valid until $until_date"
notify "Firka megújítva a telefonon, érvényes: $until_date"
