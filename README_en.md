# Firka for iOS

| <sub>HU</sub> [Magyar](README.md) | <sub>EN</sub> [English](README_en.md) |
|-----------------------------------|---------------------------------------|

A native SwiftUI rewrite of [Firka](https://github.com/QwIT-Development/firka), the unofficial KRÉTA school-diary client by QwIT Development, built for iPhone.

> **Unofficial, personal port.** This iOS version is not made, maintained or endorsed by QwIT Development or the Firka team, and isn't distributed through the App Store. Please don't report its problems to the Firka project. Credit for the original app, its design and its KRÉTA research goes to QwIT Development.

**License:** CC BY-NC-SA 4.0, the same as the original (see `LICENSE.txt`). You can't sell it, and you have to share changes under the same license with credit to QwIT Development. This project is not affiliated with eKRÉTA Informatikai Zrt.

## Screenshots

Demo data (debug builds: Demó mód on the login screen, or `FIRKA_DEMO=1`), iPhone 11 Pro Max.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Kezdőlap: surprise grades, the next lesson, today's lessons">
  <img src="docs/screenshots/timetable.png" width="200" alt="Órarend: a week's day">
  <img src="docs/screenshots/grades.png" width="200" alt="Jegyek: overall average, class average, distribution, chart">
  <img src="docs/screenshots/subject.png" width="200" alt="A subject: average, expected grade, chart, what-if calculator">
</p>
<p>
  <img src="docs/screenshots/absences.png" width="200" alt="Hiányzások: counters, filter, absences by day">
  <img src="docs/screenshots/messages.png" width="200" alt="Üzenetek: notice board, teacher messages (unread marked), notes">
  <img src="docs/screenshots/home-dark.png" width="200" alt="Kezdőlap in dark mode">
</p>

### University (Neptun)

Not yet tried with a real university account; the table at the top of `NEPTUN_PLAN.md` shows what is verified and how. Exams and messages' full text don't come from Neptun yet, and the app says so. The pictures below use demo data (`FIRKA_DEMO=neptun`): exams appear only in the demo.

<p>
  <img src="docs/screenshots/neptun-login.png" width="200" alt="Login: KRÉTA (középiskola) or Egyetem (Neptun)">
  <img src="docs/screenshots/neptun-picker.png" width="200" alt="Choosing a university: a checked list with search, or a typed Neptun address">
  <img src="docs/screenshots/neptun-grades.png" width="200" alt="Jegyek: súlyozott átlag, kreditindex, korrigált kreditindex, credits, term picker, courses">
</p>
<p>
  <img src="docs/screenshots/neptun-exams.png" width="200" alt="Vizsgák: upcoming and earlier exams with results">
  <img src="docs/screenshots/neptun-timetable.png" width="200" alt="Órarend: a university day's classes">
</p>

## What's in it

- KRÉTA login (official OAuth page, with automatic token refresh)
- Home: current or next lesson with a countdown, today's lessons, upcoming tests, homework and recent grades
- Timetable: by week and day, swipe between days; cancelled lessons in red, substitutions in orange
- Grades: overall and per-subject averages, average-over-time chart, grade distribution, "what if" calculator
- Absences: excused, unexcused and pending absences, plus lateness minutes
- Homework, tests, notice board, teacher notes, and teacher messages (KRÉTA postaláda) with attachments you can open and share
- Month view of the timetable with dots for lessons, tests, changes and school events
- Rename subjects and teachers (Egyebek › Tantárgyak, tanárok átnevezése); the new names show everywhere, widget and notifications included
- Hide lessons that KRÉTA lists but aren't held (swipe a lesson left): just that one, every week, or the whole subject. A hidden lesson disappears everywhere; Egyebek › Elrejtett órák lists them
- Report card view (once a half-year or year-end grade exists): half-year and year-end grades per subject, with the expected grade where none is given yet
- Adjustable rounding thresholds, expected subject grades and expected report-card average
- Class averages per subject and overall, also shown as a dashed line on the charts
- Surprise grades: new grades sit as "?" on the home screen; a tap reveals one and shows what it did to the subject average
- Notifications for new grades, cancelled lessons, substitutions, homework, tests, absences and messages (background refresh, so iOS picks the timing; or, for a KRÉTA account, within minutes from your own server: [`server/README.md`](server/README.md))
- Universities on Neptun Web (from the list or by address): credits and credit indexes, a term picker, timetable and messages; not yet tested on real data (see University (Neptun) above)
- Home-screen and lock-screen widget showing the next lesson
- Live Activity on school days: the current or next lesson with a countdown on the lock screen, and a bar per lesson that fills itself (on/off in Settings)
- Works offline using the last data it downloaded

## Install on your iPhone with a free Apple ID

Needs a Mac with Xcode, a USB cable, and an iPhone on iOS 18 or later.

1. Open `Firka.xcodeproj` in Xcode.
2. Go to **Xcode → Settings → Accounts**, click **+** and add your Apple ID.
3. Create `Config/Local.xcconfig` (it stays out of git) with your own bundle id and team:
   ```
   APP_ID = hu.yourname.firka
   DEVELOPMENT_TEAM = ABCDE12345
   ```
   The team id is in Xcode under **Settings → Accounts → your Apple ID** (Personal Team). `APP_ID` must be unique; it also sets the widget's bundle id and the App Group. Don't pick the team in Xcode's Signing tab instead: that writes it into the project file, which is shared.
4. Close and reopen the project so Xcode picks up the file.
5. Connect the iPhone with a cable, unlock it and tap **Trust** on it. Pick the iPhone at the top of the Xcode window as the run destination.
6. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode**. It appears there after step 5. The phone restarts; confirm with **Turn On**.
7. Press **Run** (⌘R) in Xcode. The first install may stop with an "untrusted developer" message: on the iPhone go to **Settings → General → VPN & Device Management**, tap your Apple ID and then **Trust**. Press Run again.
8. Open Firka, log in, and allow notifications. Add the widget from the home screen: long-press an empty spot → **Edit** → **Add Widget** → Firka.

**Free Apple ID limits:** the app stops opening after **7 days**. Connect the phone and press Run again to renew it; your login and data are kept. A free account can have at most 3 of your own apps on the phone at a time. App Groups (needed by the widget) and background refresh both work with a free account.

### Automatic weekly renewal

`scripts/renew-on-iphone.sh` re-signs and reinstalls the app before the 7 days run out. It runs at 9:00 and 19:00 and does nothing until less than 3 days are left. Copy `scripts/renew.local.example.sh` to `scripts/renew.local.sh` and put your iPhone's id in it (it can also keep a second app alive). Then install the schedule once:

```bash
scripts/install-renew-schedule.sh
```

What it needs: the Mac awake and logged in, the iPhone on the same Wi-Fi (or on the cable) and preferably unlocked. If a scheduled time is missed because the Mac was asleep, it runs on wake. It shows a notification when it renews, or when the phone wasn't reachable with less than a day left. Log: `~/Library/Logs/firka-renew.log`. Renew right now: `scripts/renew-on-iphone.sh --force`. Turn it off: `scripts/install-renew-schedule.sh --remove`.

## Development

- **Tests:** press ⌘U in Xcode, or run everything that should pass before a release (the push server's and the scripts' tests, unit and UI tests in the simulator, then a Release build for iPhone):
  ```bash
  scripts/test.sh
  ```
  While working, run only what a change can break (which tests for which change: AGENTS.md › Testing). These never
  stand in for the complete `scripts/test.sh`, and they say so at the end:
  ```bash
  ONLY="ScreenLogicTests,TimetableNavTests" scripts/test.sh
  ```
  ```bash
  FAST=1 scripts/test.sh
  ```
  ```bash
  scripts/ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList
  ```
  ```bash
  scripts/ui.sh smoke
  ```
  `ONLY` takes suite type names (the ones nested in `Global` as `Global.Sync` or just `Sync`) and single tests as
  `Suite/test`, each checked against that suite's own `@Test` functions; an unknown one is refused, and afterwards
  every requested one must have run (not only been skipped). An empty `ONLY` is an error, never the complete run. `LA=1` runs the same tests once more in
  Los Angeles time, without rebuilding. `smoke` is `scripts/ui-smoke.txt`: one test per tab, a route and both logins;
  `scripts/ui.sh all` is the whole UI suite. Results go to `build/results/` and `build/ui/`.

  Easy on the Mac: `nice -n 15`, 2 parallel build jobs by default (`JOBS=1` is the coolest), one build per run, and a
  wait before each step while macOS reports the Mac as hot (`THERMAL_WAIT`, at most 600 seconds), after which the run
  stops (exit 3) to be retried later. A shut-down simulator is booted by the run and shut down at its end (several runs
  in a row: `KEEP_SIM=1` on all but the last; only a passing run hands it on, a failing one shuts it down); one already
  running is left alone. Settings go before the command: `scripts/test.sh` takes no arguments (`--help`). The simulator must be
  named (`SIM="…"`, or in `scripts/simulator.local.sh`, not in git, with `SIM_UDID`, which stops a run whose name
  resolves to another device). One simulator and one run at a time: if another simulator is running, or another
  `test.sh`/`ui.sh` is still going, the script stops and says why.

  Two Swift layers, both run by `scripts/test.sh`:
  - `FirkaTests/` (Swift Testing): the logic behind the screens, the widget and the Live Activity, and the KRÉTA client against a fake server (`Stub.swift`), offline. Tests touching the keychain, the cache or UserDefaults sit in the serialized `Global` suite.
  - `FirkaUITests/` (XCUITest): the real app in demo mode (`FIRKA_DEMO=1`), tapping through the tabs, the week strip, surprise grades, hiding a lesson, messages and logout.

  **CI** (`.github/workflows/ios.yml`, GitHub-hosted runners, no secrets): every push runs the Node tests, the script tests and an unsigned Release build on Xcode 27.2. The simulator tests (unit tests, again in Los Angeles time, and optionally the UI tests on an iPhone 17 with iOS 27.2) run from Actions › iOS › Run workflow; their `.xcresult` bundles are kept as the `xcresults` artifact for 14 days. A fresh checkout builds without `Config/Local.xcconfig`: bundle id `hu.firkaios.app`, no server address.

  Test-driven: a change starts with a failing test, a bug with a test that reproduces it (see AGENTS.md).
- Debug builds have a **Demo mode** button on the login screen with fake data, so you can try the app without a KRÉTA account.
- Watch the app's log (errors, refresh summaries, class-average fetch) while it runs in the simulator:
  ```bash
  xcrun simctl spawn booted log stream --level info --predicate 'subsystem == "firka"' --style compact
  ```
- Debug-only launch switches, for testing without waiting on real events:
  ```bash
  SIMCTL_CHILD_FIRKA_FORCE_REFRESH=1 xcrun simctl launch booted <APP_ID>
  ```
  ```bash
  SIMCTL_CHILD_FIRKA_HIDE_NEWEST=3 xcrun simctl launch booted <APP_ID>
  ```
  `FIRKA_ACTIVITY_DEMO=1` (or `=break`) shows the Live Activity with a made-up day around now, during a lesson (or a break). `FIRKA_FORCE_REFRESH` treats the access token as expired, so the next sync has to renew it. `FIRKA_HIDE_NEWEST=N` hides the N newest grades again as surprise grades. `FIRKA_DEMO=1` starts over in demo mode (the UI tests use it). None of these exist in Release builds.
- Files in `Firka/`, `FirkaWidget/`, `Shared/`, `FirkaTests/` and `FirkaUITests/` are picked up by Xcode automatically. `Shared/` is compiled into both the app and the widget.
- Settings keys are all in `Firka/Prefs.swift`.

## Release checklist

- `scripts/test.sh` passes.
- Bump `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION` for TestFlight) in the project's build settings.
- What an App Store release still needs, and what blocks it: [`APP_STORE_PLAN.md`](APP_STORE_PLAN.md).

| File | What it does |
|---|---|
| `Firka/Domain.swift` | The app's own models, whichever school system they come from |
| `Firka/Kreta.swift`, `KretaModels.swift`, `KretaMapping.swift`, `KretaProvider.swift` | KRÉTA: OAuth + PKCE, token, API client; the API's JSON shapes; mapping them onto the app's models; the sync |
| `Firka/Neptun.swift`, `NeptunProvider.swift`, `School.swift` | Neptun: session, client, login takeover; the university sync and its (unverified) response shapes; the `SchoolProvider` protocol and the university list |
| `Firka/Keychain.swift` | Where both logins are kept |
| `Firka/Store.swift` | `AppStore`: login, refresh, week downloads, surprise grades, message state |
| `Firka/Snapshot.swift` | The cached data on disk, and what the widget gets from it |
| `Firka/Notifier.swift` | Notification rules (`Notifier.changes`) and delivery |
| `Firka/Background.swift` | The background refresh task |
| `Firka/AppTab.swift` | The tabs and the `firka://` links (the server's: `server/push/links.json`) |
| `Firka/ScreenLogic.swift`, `Messages.swift`, `TermLoads.swift` | Screen logic without SwiftUI: home, grades, absences; messages; a university's other terms |
| `Firka/Grades.swift` | Averages, rounding thresholds, report card, reveal notes (same rules as firka) |
| `Firka/HiddenLessons.swift` | Rules for hiding lessons that aren't held (UI in `HiddenLessonsUI.swift`) |
| `Firka/Renames.swift` | Own names for subjects and teachers |
| `Firka/SurpriseGrades.swift` | Surprise grades section on the home and grades screens |
| `Firka/LiveActivity.swift` | Starts/updates/ends the Live Activity (views in `FirkaWidget/LessonLiveActivity.swift`) |
| `Firka/ServerPush.swift` | Notifications from the own server (`server/push`): settings sync, status, test button |
| `Firka/*View.swift`, `Rows.swift`, `DetailViews.swift` | The screens, one file each; rows and detail pages used on several |
| `Firka/Badges.swift`, `HTMLText.swift`, `Helpers.swift` | Grade and average badges; KRÉTA's HTML as text; small shared helpers |
| `FirkaWidget/FirkaWidget.swift` | The widget |
| `Shared/` | Code used by both the app and the widget (lesson data for the widget, colors, dates) |
| `server/` | The push server ([`server/README.md`](server/README.md)) |
