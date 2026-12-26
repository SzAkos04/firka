#!/bin/zsh
# Switches off, on the test simulator, what iOS starts and no Firka test uses: wallpapers, the stock widgets, Siri,
# Spotlight, News, Health, mail, iCloud… Booting it cost 570 CPU seconds, a third of the whole UI suite, before any test.
# And XCTest's own log: six lines for every element a test looks at, a third of the CPU time while tests run.
#   scripts/quiet-simulator.sh          once per simulator (and iOS version): it keeps the setting over boots
#   scripts/quiet-simulator.sh enable   all of it on again
# It also keeps the on-screen keyboard, which two UI tests measure, from staying away.
# Never add these, something waits for them: sleepd (SpringBoard asks for it without a pause), nanoregistryd (the boot
# is never reported as finished), gamed (xcodebuild waits 10 s for it at every launch).
set -euo pipefail
cd ${0:A:h:h}
what=${1:-disable}
[[ $# -le 1 && ( $what == disable || $what == enable ) ]] || { echo "scripts/quiet-simulator.sh [enable]"; exit 2 }
source scripts/common.sh

JOBS_OFF=(
  PosterBoard chronod
  healthd healthappd healthrecordsd healtheventsd healthcontentd finhealthd fitnesscoachingd fitnessintelligenced
  activityawardsd activitysharingd
  newsd weatherd tipsd homed homeeventsd navd financed bookdatastored musicd medialibraryd itunescloudd itunesstored
  searchd spotlightknowledged spotlightknowledged.updater corespotlightservice hybridsearchd searchtoold parsecd parsec-fbf
  suggestd fileindexerd
  assistantd assistant_service assistant_cdmd siriactionsd siriinferenced siriknowledged sirittsd siri.context.service
  corespeechd voicebankingd voiced
  intelligenceflowd intelligencecontextd intelligenceplatformd intelligencetasksd generativeexperiencesd modelcatalogd
  modelmanagerd knowledgeconstructiond textunderstandingd triald biomed biomesyncd proactiveeventtrackerd peopled
  photoanalysisd mediaanalysisd mediaanalysisd.service assetsd.nebulad cloudphotod mediastream.mstreamd photosface
  email.maild icloudmailagent exchangesyncd SafariBookmarksSyncAgent WebBookmarks.webbookmarksd Safari.passwordbreachd
  Safari.SafeBrowsing.Service Safari.History
  bird cloudd syncdefaultsd cdpd followupd familycircled amsengagementd merchantd passd ap.adprivacyd
  ap.promotedcontentd appstored
  nanoprefsyncd.2 NPKCompanionAgent companionappd appconduitd brook.brookcompaniond eventkitsyncd addressbooksyncd wcd
  ScreenTimeAgent ScreenTimeSettingsAgent UsageTrackingAgent FamilyControlsAgent ManagedSettingsAgent
  findmy.findmylocated rapportd sharingd carkitd routined telephonyutilities.callservicesd sociallayerd
  communicationtrustd remindd avatarsd
)

take_simulator
xcrun simctl bootstatus "$SIM_ID" >/dev/null
for job in $JOBS_OFF; do xcrun simctl spawn "$SIM_ID" launchctl $what system/com.apple.$job 2>/dev/null; done
xcrun simctl spawn "$SIM_ID" log config --subsystem com.apple.dt.xctest --mode "level:${${what/disable/off}/enable/default}"
# The on-screen keyboard always comes up, as on a phone: iOS keeps it away for good once anything typed on a real one here
[[ $what == enable ]] && minimize=YES || minimize=NO
xcrun simctl spawn "$SIM_ID" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool $minimize
off=$(xcrun simctl spawn "$SIM_ID" launchctl print-disabled system | grep -c '=> disabled') || true
echo "== $off services off, from the next boot on; $(xcrun simctl spawn "$SIM_ID" log config --subsystem com.apple.dt.xctest --status)"
