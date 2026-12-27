# Firka for iOS

| <sub>HU</sub> [Magyar](README.md) | <sub>EN</sub> [English](README_en.md) |
|-----------------------------------|---------------------------------------|

[Firka](https://github.com/QwIT-Development/firka), QwIT Development's unofficial client for the Hungarian KRÉTA
school system, rewritten in native SwiftUI for iPhone, with Neptun support for university students.

> [!IMPORTANT]
> **An unofficial personal port.** This iOS version is not made, maintained or supported by QwIT Development or the
> Firka team, and it is not distributed through the App Store. Please don't report its bugs to the Firka project. All
> credit for the original app, its design and the KRÉTA research goes to QwIT Development. The project is not
> affiliated with eKRÉTA Informatikai Zrt.

**License:** CC BY-NC-SA 4.0, the same as the original ([`LICENSE.txt`](LICENSE.txt)). You may not sell it, and you
must share your changes under the same license, crediting QwIT Development.

## Contents

- [Screenshots](#screenshots)
- [Features](#features)
- [KRÉTA and Neptun](#kréta-and-neptun)
- [Installation](#installation)
- [Automatic renewal](#automatic-renewal)
- [Notifications from your own server](#notifications-from-your-own-server)
- [Development and testing](#development-and-testing)
- [Project structure](#project-structure)
- [Before a release](#before-a-release)

## Screenshots

The real app with fictional demo data (Nagy László, Demó Gimnázium) in the iPhone 11 Pro Max simulator. The interface
is Hungarian.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Home: the current lesson and what comes next, today's lessons with how many are left">
  <img src="docs/screenshots/timetable.png" width="200" alt="Timetable: the week strip and the selected day's lessons">
  <img src="docs/screenshots/grades.png" width="200" alt="Grades: overall average, class average, the statistics button, subjects">
  <img src="docs/screenshots/subject.png" width="200" alt="A subject: average, expected grade, a chart in its grades' colours, short statistics">
</p>

<details>
<summary>More screens</summary>

<p>
  <img src="docs/screenshots/absences.png" width="200" alt="Absences: a summary card, the absences by day below; the filter is one of the buttons at the top right">
  <img src="docs/screenshots/messages.png" width="200" alt="Messages: teacher messages, notices and notes in one list">
  <img src="docs/screenshots/month.png" width="200" alt="Monthly timetable: dots with their legend, the winter break as one band, the selected day below">
  <img src="docs/screenshots/home-dark.png" width="200" alt="Home in dark mode">
</p>
<p>
  <img src="docs/screenshots/stats.png" width="200" alt="Statistics: period, the average over time and its change, the monthly summary">
  <img src="docs/screenshots/absence-stats.png" width="200" alt="Absence statistics: missed lessons by month and by subject">
  <img src="docs/screenshots/search.png" width="200" alt="Search from Home: subjects, lessons, tests, grades">
  <img src="docs/screenshots/widgets.png" width="200" alt="Widgets in a free period: the room and the countdown; below, the Live Activity as the phone shows it: the day's bars">
</p>
<p>
  <img src="docs/screenshots/landscape.png" width="420" alt="Landscape: the whole week on a time grid">
</p>
</details>

### Personalization and school breaks

<p>
  <img src="docs/screenshots/personalization.png" width="200" alt="Personalization: Home, appearance and accent colour">
  <img src="docs/screenshots/home-sections.png" width="200" alt="Home sections: switches and handles to reorder">
  <img src="docs/screenshots/break-timetable.png" width="200" alt="Timetable on the weekend before a break: 'It's the weekend' and the next school day">
  <img src="docs/screenshots/break-home.png" width="200" alt="Home during a break: the next school day">
</p>

### University (Neptun)

With demo data (`FIRKA_DEMO=neptun`). Exams only appear in the demo; with a real account the app says they are
available in Neptun for now.

<p>
  <img src="docs/screenshots/neptun-login.png" width="200" alt="Sign-in: KRÉTA or university (Neptun)">
  <img src="docs/screenshots/neptun-picker.png" width="200" alt="Choosing a university: a verified list with search, or entering the Neptun address">
  <img src="docs/screenshots/neptun-grades.png" width="200" alt="Grades: weighted average, credit indexes, credits, term picker, courses">
</p>
<p>
  <img src="docs/screenshots/neptun-timetable.png" width="200" alt="Timetable: a university day">
  <img src="docs/screenshots/neptun-exams.png" width="200" alt="Exams in the demo: upcoming and past">
</p>

## Features

**Home**
- The current lesson (room, time left) and where you go next; in a break the next lesson, "Lyukasóra" for a free period
  (only when a cancelled lesson or a missing lesson number shows it), "utolsó óra" for the last lesson. After school, the
  next school day's first lesson.
- Today's lessons (in the evening, the next school day's), the header saying how many are left and until when. Finished
  lessons fold into one row you can open. The day's changes (a later start, an earlier end, a cancelled lesson, a
  substitute) at the top, only from today's up-to-date timetable.
- Upcoming tests, homework and recent grades; optionally recent messages (title, sender, day) and an absence summary.
- A test shows its day and, when certain, its lesson: "Holnap, 2. óra · 8:55–9:40"; when not, the day alone. Homework
  deadlines are relative ("Holnap"), the exact date on its page. An announced test leaves the list once its lesson has
  ended.
- Search from the button at the top right: subjects (renamed and by students' words: "matek", "töri"), teachers,
  rooms, lessons, tests, homework, grades, messages and absences, by their kind too ("jegy", "elmarad"), from the
  downloaded data only. Unrevealed grades and hidden lessons are left out; searches aren't remembered.
- When something didn't refresh, one line under the greeting says so and the affected section is marked "korábbi
  adat"; a tap shows what is current, what is from before and what never downloaded, with a retry. When the sign-in has
  expired, "Később" keeps the downloaded data readable; that line then leads to the sign-in.
- During a break it says the next school day. When the downloaded timetable has no lesson left, it downloads up to four
  more weeks, one at a time, until it finds one; if it still doesn't, it only says how far the timetable is known. The
  end of the downloaded timetable is never presented as the end of the break.
- An outdated or incomplete timetable is pointed out, with a retry.

**Timetable**
- A week view with a day strip and swipeable days, a month view with dots, and a landscape view of the whole week on a
  time grid. The whole week also opens upright (the top-left button): short subject, room, a tap opens the lesson.
- Today's list shows the break running now between two lessons: "Szünet · még 6 perc" (6 minutes left); it's called a
  free period only when Home says so.
- The month view has a legend and shows a school break as one continuous band; tapping one of its days gives its name
  and, when the downloaded timetable settles it, its first and last day.
- Cancelled lessons in red, substitutions in orange, tests as red dots on the day strip.
- Working Saturdays appear; a free weekend takes no column. The teacher and the room always show when known.
- During a break: "Hétvége van" (it's the weekend) or "Ezen a héten nincs órád" (no lessons this week), and the next
  school day, the same as on Home (when it isn't known, how far the timetable is known). A week that failed to download
  is never shown as free, and nothing is inferred past it.
- Lessons that don't take place can be hidden (swipe left): just that one, every week, or the whole subject. Restore
  them under Egyebek › Elrejtett órák, or at the bottom of the day.
- Export to Apple Calendar (Beállítások › Órarend az Apple Naptárban): the current week and the three after it go into
  a calendar named "Firka – Órarend". You start the first refresh with the button; after that Firka refreshes it itself
  when it finds the timetable changed while you use the app (at most hourly, not in the background). It needs full
  calendar access and stays after you sign out until you remove it in the app. The calendar itself is deleted in the
  Calendar app.

**Grades**
- Overall and per-subject averages, class averages, grade distribution, an average chart, a what-if calculator.
- A goal per subject (KRÉTA): a grade 2–5 or an average; it shows how many of which grade reach it at the "what if"
  weight and your own rounding thresholds (at most 20 grades, unrevealed ones left out).
- Every point of the chart in the colour of the grade its average reaches at your own rounding thresholds (between data
  points too), with a soft transition in the fill at the thresholds.
- Statistics (the button at the top right of Grades): the overall average over the last 30 days, 3 months or the school
  year and its change, a monthly summary (the month's own average as bars, the overall average at its end kept apart),
  a subject comparison, the distribution of grades and weights. Every number opens the grades
  behind it. A change shows only with enough earlier grades; unrevealed grades are left out.
- A short Statistics section on a subject's page: the change over the last 3 months, the difference from the current
  class average, and the next grade's boundary at your own rounding thresholds.
- The class average is the value of the last refresh; the charts' dashed line shows it. Its past values aren't known.
  A comparison counts only the subjects both averages have (yours and the class's), and says so.
- A report card view with half-year and year-end grades, and expected grades where there are none yet.
- Adjustable rounding thresholds.
- Your year ("Az éved", KRÉTA): once the year-end grades are in, a look back at the school year that plays as a story, from
  Home and afterwards from the report card: numbers, best subjects, streaks, absences, your student type. It counts only
  from the downloaded data and leaves out what that can't tell for certain. At the end it can be shared as a picture; absences and the
  class average are never on it, the final grades and the overall average are, unless you switch them off.
- Surprise grades: new grades wait as a question mark on Home and at the top of the Grades tab until a tap reveals them.
  Until then, notifications don't show their value either. A tap on a revealed grade opens its details.

**Several accounts**
- The top of Egyebek can hold several accounts (siblings', or a KRÉTA and a Neptun one): one tap switches, showing the
  other account's last downloaded data at once. Renames, hidden lessons, goals, ticked homework, the calendar export and
  the server's notifications are each account's own; the appearance, Home and rounding are shared.
- Only the chosen account syncs, notifies and shows in the widget (your own server goes on notifying
  about the account signed in there). When a sign-in has expired, its page says whose it is
  and can switch to another. Firka fills in an expired KRÉTA account's user name and school on KRÉTA's page, never the
  password (**not yet checked** with a real account). Neptun doesn't say whose a sign-in is, so the university's name
  shows there, and renewing an expired one starts clean.
- Sign out of each on its own: of the chosen one in Beállítások, of the others by swiping left in the list.

**Messages and more**
- Teacher messages, notices and notes in one list: search, filters (read state, starred, sender), unread marks, stars,
  opening and sharing attachments.
- Writing to teachers and the school's management, replying to teacher messages, sent messages in a list of their own (KRÉTA
  accounts only, no attachments; **not yet checked** with a real account). A message goes out only by the send button and
  never again by itself; if no answer comes, the app says to look among the sent ones first. A draft stays until it is sent
  or deleted, over a change of account too, but quitting the app or signing out drops it.
- Homework can be ticked off (swipe its row, or on its page; kept on this phone only): it leaves Home and folds into
  "Kész" in the list.
- Homework, tests, absences and lateness (a filter at the top right: unexcused, pending, by subject), renaming subjects
  and teachers.
- Absence statistics (the button at the top right of Absences): missed lessons by month and by subject, excused,
  unexcused and pending apart, lateness in occurrences and minutes (one without its minutes as of unknown length), each
  opening its entries. No percentages: the full
  timetable isn't known. When the last refresh couldn't download the absences or class averages, the statistics say
  they show the earlier data.
- Works offline with the last downloaded data.
- Notifications about new grades, cancelled lessons, substitutions, room changes, rescheduled lessons, homework and its
  moved deadlines, tests and their changes (time, topic, type), absences and messages. A lesson counts as rescheduled
  only when KRÉTA kept its identifier; a test gone from the list isn't called cancelled, since KRÉTA doesn't say why. One change
  names its subject in the title and its day, lesson and time (when certain) in the text; a message its sender and
  subject, never its text; grouped by topic. A tap opens that message, test or homework, several changes their list. By default
  from background refresh, whose timing iOS decides; for KRÉTA accounts also within minutes from your own server (see
  below).
- Home Screen and Lock Screen widgets: in a lesson the time left, in a break the room and the next lesson, the medium
  one the day's progress and what comes after, the large one the rest of the day with its changes; a free period only on
  evidence, as on Home. A Live Activity on school days: the day's lessons as self-filling bars with short names and
  rooms; during the last lesson, that lesson with its countdown. iOS doesn't refresh it at a lesson's end (the app isn't
  running then), so it shows no lesson or break in between: the day instead of an expired "Most" or 0:00.

**First use**
- After the first sign-in, a tutorial of at most five pages (Home, surprise grades, hiding a lesson that isn't held,
  widgets, notifications), which can be skipped; the notification permission is asked after it. Beállítások opens it
  again.
- Opening tab (Beállítások › Kezdő fül): the tab Firka opens on. A tapped notification or widget opens its own.

**Personalization** (Beállítások › Személyre szabás)
- System, light or dark appearance. Accent colour: the original Firka green, or a custom colour from the iOS colour
  picker; Firka adjusts a custom colour's shade so it stays readable in light and dark mode.
- Home section visibility and order (with the handle at each row's right edge), preview lengths of 3, 5 or 10 items.
- Fold finished lessons on Home (on by default).
- Home and all personalization can be reset separately; neither touches the account or the downloaded data. If an older
  version hid the subject or room on widgets, or the Live Activity's details, that stays until personalization is reset;
  the reset's confirmation names what will show again.

## KRÉTA and Neptun

| | KRÉTA | Neptun |
|---|---|---|
| Sign-in | on the official KRÉTA page, renewed automatically | on the university's own page, from the list or by address |
| Timetable, grades | yes | yes (credits, credit indexes, term picker) |
| Messages | teacher messages, notices, notes, attachments | titles of the latest 50 messages; the full text is readable in Neptun |
| Exams | – | not downloaded yet (they only appear in the demo) |
| Writing messages | yes, not yet checked | no |
| Server notifications | yes | no |
| Checked with a real account | yes | **no**: see the table in [`NEPTUN_PLAN.md`](NEPTUN_PLAN.md) |

## Installation

**You need:** a Mac with Xcode 27, a USB cable, an iPhone on iOS 18 or later, and an Apple ID (a free one works).

1. Open `Firka.xcodeproj` in Xcode.
2. Under **Xcode › Settings › Accounts**, add your Apple ID with **+**.
3. Create `Config/Local.xcconfig` (it stays out of git) with your own bundle id and team:
   ```
   APP_ID = hu.yourname.firka
   DEVELOPMENT_TEAM = ABCDE12345
   ```
   The team id is under **Xcode › Settings › Accounts › your Apple ID** (Personal Team). `APP_ID` must be unique: the
   widget's bundle id and the App Group derive from it. Don't pick the team on Xcode's Signing tab: that writes it
   into the shared project file.
4. Close and reopen the project so Xcode reads the file.
5. Connect the iPhone, unlock it, tap **Trust**, and choose it as the run destination in Xcode.
6. On the iPhone, turn on **Settings › Privacy & Security › Developer Mode** (it appears after step 5). The phone
   restarts; confirm with **Turn On**.
7. Press **Run** (⌘R). If an "Untrusted Developer" message appears, trust your Apple ID on the iPhone under
   **Settings › General › VPN & Device Management**, and run again.
8. Sign in and allow notifications. Widget: long-press the Home Screen › **Edit** › **Add Widget** › Firka.

> [!WARNING]
> Install the app on a phone with **Run** (⌘R), not with the tests (⌘U). The tests use the real app as their host and
> delete its login and data. Run them only on a dedicated test simulator (see below).

**Free Apple ID limits:** the app stops launching after 7 days; run it again then (the login and data are kept). At
most 3 of your own apps can be on the phone at once. The widget (App Group) and background refresh work with a free
account.

## Automatic renewal

`scripts/renew-on-iphone.sh` re-signs and reinstalls the app before the 7 days run out. It runs daily at 9:00 and
19:00 and does nothing while more than 3 days are left. The install is an update: the login and data are kept.

1. Copy `scripts/renew.local.example.sh` to `scripts/renew.local.sh` and put your iPhone's identifier in it (it can
   keep a second app alive too).
2. Install the schedule once: `scripts/install-renew-schedule.sh`

The Mac must be awake and logged in, the iPhone on the same Wi-Fi or cable, preferably unlocked. If the Mac was asleep,
it runs on waking. It notifies you when it renewed, or when less than a day is left and it couldn't reach the phone.

| | |
|---|---|
| Log | `~/Library/Logs/firka-renew.log` |
| Renew now | `scripts/renew-on-iphone.sh --force` |
| Turn off | `scripts/install-renew-schedule.sh --remove` |

## Notifications from your own server

Without a server, notifications come from background refresh: iOS decides when, and none arrive while the app is
swiped away or in Low Power Mode. For KRÉTA accounts, a server of your own checks KRÉTA every few minutes and notifies
you through the ntfy app; while it isn't working, the phone notifies you itself. The server's address is `PUSH_SERVER`
in `Config/Local.xcconfig`; the public build has none. Turning the switch off pauses the server: it keeps watching KRÉTA but
sends nothing. What it read successfully while paused isn't announced after it's turned on again; what failed to download
then, or changed after its last check, can be. Settings says it's paused only when the server confirmed it; until then, and
with an older server that doesn't know the pause, the warning stays. Setup and operation: [`server/README.md`](server/README.md).

## Development and testing

> [!CAUTION]
> **Run the tests only on a dedicated test simulator, never on your own iPhone.** The tests are hosted by the real
> app: the UI tests' debug launch flags (`FIRKA_DEMO`) delete the saved KRÉTA and Neptun logins, hidden lessons,
> renames and personalization, and start with demo data. Installing on a phone is a separate step (Run or the renewal
> script) and runs no tests.

The scripts go easy on the Mac: `nice -n 15`, one build per run, and when macOS reports the Mac as overheated they
wait before each step (`THERMAL_WAIT`, 600 seconds by default), then stop with exit code 3. One build and one test
run at a time, side by side.

| Command | What it does |
|---|---|
| `scripts/test.sh` | the complete release verification: Node and script tests, unit and UI tests, the EventKit tests with calendar access, the unit tests in America/Los_Angeles, an unsigned Release build |
| `ONLY="ScreenLogicTests,Global.Sync" scripts/test.sh` | only these suites or tests (`Suite/test`); unknown ones and ones that didn't run are errors |
| `FAST=1 scripts/test.sh` | every unit test once, nothing else |
| `LA=1` (with `ONLY` or `FAST`) | the same once more in America/Los_Angeles, without rebuilding |
| `scripts/ui.sh testSchoolBreakOverview testSchoolBreakHome` | named UI tests, one build |
| `scripts/ui.sh smoke` | one UI test per tab and route (`scripts/ui-smoke.txt`) |
| `scripts/ui.sh all` | every UI test (slow, rarely needed) |

- **Simulator:** `SIM` and `SIM_UDID` in `scripts/simulator.local.sh` (not in git); any other device stops the run. A
  run boots a shut-down simulator itself and shuts it down; for several runs in a row, set `KEEP_SIM=1` on all but the
  last.
- **Several agents or windows at once:** one shared lock guards the simulator, only while the tests run; the build goes
  before it, without it. If it's taken, the run stops after the build with exit code 5 and says which worktree has it;
  `SIM_WAIT=3600` queues for at most that many seconds. `scripts/with-simulator.sh` says whether it's free, and
  `scripts/with-simulator.sh <command>` runs anything else (a demo, `simctl`) under the lock.
- **Parallelism:** `JOBS=2` by default, `JOBS=1` is the coolest. Settings go before the command; `scripts/test.sh`
  takes no arguments (`--help`).
- **Development runs** (`ONLY`, `FAST`, `ui.sh`) never stand in for the complete `scripts/test.sh`, and say so at the
  end. Which tests a change needs: [`AGENTS.md`](AGENTS.md) › Testing.
- **CI** (`.github/workflows/ios.yml`, no secrets): on every push, the Node and script tests and an unsigned Release
  build with Xcode 27.2; when GitHub has no free macOS runner, `retry.yml` starts it again. The simulator
  tests are started by hand (Actions › iOS › Run workflow). A fresh clone builds
  without `Config/Local.xcconfig`: bundle id `hu.firkaios.app`, no server address.
- **Demo mode:** on the sign-in screen in debug builds; Release builds have none.
- The app's log in the simulator:
  `xcrun simctl spawn booted log stream --level info --predicate 'subsystem == "firka"' --style compact`

<details>
<summary>Debug launch flags (debug builds only)</summary>

Set them as `SIMCTL_CHILD_<name>=… xcrun simctl launch booted <APP_ID>`. Every `FIRKA_DEMO` value starts over:
it deletes the saved logins, hidden lessons, renames, personalization and a few settings.

| Flag | Effect |
|---|---|
| `FIRKA_DEMO=1` | demo mode with fictional data (what the UI tests use) |
| `FIRKA_DEMO=neptun` | university demo data |
| `FIRKA_TUTORIAL=1` | the first sign-in's tutorial in demo mode too (it stays away there otherwise) |
| `FIRKA_DEMO=stats` | Nagy László's 2026/27 school year up to 16 April 2027 (the statistics UI tests), two grades unrevealed |
| `FIRKA_DEMO=yearEnd` | the same school year on 18 June 2027 with its year-end grades, all revealed (Your year) |
| `FIRKA_RECAP_STILL=1` | Your year doesn't turn its pages by itself or move (screenshots, UI tests) |
| `FIRKA_DEMO=statsDecember` | the statistics' check case on 20 December 2026: falling averages only, a long subject name, a late-only month, absences and class averages that failed to refresh |
| `FIRKA_DEMO=december`, `manyMonths` | 22 December 2026 with long subject names, messages with the same title and a winter break; the same up to 20 June 2027, one month without grades |
| `FIRKA_DEMO=breakGap`, `shortSeptember` | the `december` data: one week of the winter break failed to download, the retry has it; four grades on four consecutive days |
| `FIRKA_DEMO=gradeSyncs` | the `december` data with these syncs in turn: failed; only the grades come; failed; whole; only the two newest grades |
| `FIRKA_DEMO=schoolBreak` | a break at the end of `FIRKA_HOME_NOW`'s week: lessons that week, the next week empty; later weeks download in 1 s: one more empty, then lessons again |
| `FIRKA_CUSTOM_ACCENT=<RRGGBB>` | the custom accent colour, as if picked before (Eredeti stays chosen); `FIRKA_ACCENT=<RRGGBB>`: chosen too |
| `FIRKA_DEMO=freeDays`, `finishedTest`, `reportCard`, `noClassAverages` | free days and a working Saturday; a finished test; half-year grades; no class averages |
| `FIRKA_DEMO=offline`, `offlineFirst`, `slowFirst`, `slowWeeks`, `noMessages`, `manyMessages`, `partialMessages`, `reauth`, `loggedOut` | network and loading states, an expired login, signed out |
| `FIRKA_HOME_NOW`, `FIRKA_TIMETABLE_ENTRY_NOW`, `FIRKA_TIMETABLE_RETURN_NOW` | the clock of Home and the timetable (ISO 8601) |
| `FIRKA_TAPPED_NOTIFICATION` | launch through a tapped notification's link |
| `FIRKA_PUSH_SERVER=<address>`, `FIRKA_SERVER=<state>` | the push server as Settings sees it, without a network (`ok`, `old`, `partial`, `undelivered`, `expired`, `stale`, `loggedOut`, `other`, `installation`, `busy`, `down`) |
| `FIRKA_FORCE_REFRESH=1` | treats the token as expired |
| `FIRKA_HIDE_NEWEST=N` | hides the N newest grades as surprises again |
| `FIRKA_ACTIVITY_DEMO=1` or `=break` | a Live Activity with a fictional day, during a lesson or a break |
| `FIRKA_CHART_PICK`, `FIRKA_CHART_RUNS=1`, `FIRKA_CHART_PLOT=1`, `FIRKA_FAIL_KEYCHAIN_DELETE=1` | UI test helpers: the chart's point, colour sections and plot; a failing sign-out |
| `FIRKA_WIDGET_GALLERY=<state>` | the widget's and the Live Activity's views on one screen, the latter as the phone shows it, the design below it marked as such (`before`, `lesson`, `break`, `free`, `subst`, `last`, `after`, `stale`, `hidden`, `noMore`, `unknown`) |
| `FIRKA_GALLERY_CLEAN=1`, `FIRKA_SCREENSHOT_ZONE=<seconds>` | for the README image: the gallery without its state name or the design; the school time zone at a fixed offset so the fictional morning falls on the real clock the system countdowns run on (also as launch arguments: `-FIRKA_SCREENSHOT_ZONE 57780`, whole minutes, positive) |
| `FIRKA_DEMO=staleLists` | the last refresh missed the tests, homework and messages; the absences never downloaded |
| `FIRKA_DEMO=accounts`, `accountsExpired` | two accounts to switch between; `accountsExpired`: the other one's login has expired |
| `FIRKA_HOME_SECTIONS=a,b`, `FIRKA_HIDE_ALL=1`, `FIRKA_LATE_UNKNOWN=1` | only these Home sections; every lesson hidden; a pending lateness without its minutes |

</details>

## Project structure

<details>
<summary>Files and what they do</summary>

| File | What it does |
|---|---|
| `Firka/Domain.swift` | The app's own models, whichever system they come from |
| `Firka/Kreta.swift`, `KretaModels.swift`, `KretaMapping.swift`, `KretaProvider.swift` | KRÉTA: OAuth + PKCE, token, API client, JSON shapes, mapping, sync |
| `Firka/Neptun.swift`, `NeptunProvider.swift`, `School.swift` | Neptun: session, client, sign-in; the university sync; the `SchoolProvider` protocol and the list of universities |
| `Firka/Keychain.swift` | Where both logins are stored |
| `Firka/Store.swift`, `Snapshot.swift` | `AppStore`: sign-in, refresh, week downloads; the data on disk and the widget's file |
| `Firka/Accounts.swift` | Several accounts: what is where, a switch's steps and what an interruption leaves; the list of accounts |
| `Firka/ScreenLogic.swift`, `Messages.swift`, `TermLoads.swift`, `Grades.swift` | Screen logic without SwiftUI: Home, absences, messages, university terms, averages and rounding |
| `Firka/TimetableNav.swift`, `SchoolBreaks.swift` | Timetable navigation: which week and day show, weekends, swiping; the school breaks |
| `Firka/TimetableView.swift`, `WeekLandscape.swift`, `WeekPortrait.swift`, `DayGrid.swift` | The week and month views; the whole week sideways and upright; where its lessons go |
| `Firka/AverageChart.swift` | The average's chart and its colouring (Grades, a subject, the statistics) |
| `Firka/Personalization.swift`, `PersonalizationView.swift` | Personalization settings and screen, the order of Home's sections |
| `Firka/CalendarExport.swift`, `CalendarSection.swift`, `EventKitCalendars.swift` | Apple Calendar export: the plan, the setting, the EventKit adapter |
| `Firka/HiddenLessons.swift`, `HiddenLessonsUI.swift`, `Renames.swift` | Hidden lessons; your own names for subjects and teachers |
| `Firka/Stats.swift`, `StatsViews.swift` | The statistics' calculations without SwiftUI; their screens |
| `Firka/Recap/` | Your year: the numbers (`RecapFacts`), the lines and the student type, the player, one file per page in `Pages/`, the shared pictures (`RecapShare`) |
| `Firka/MessageCompose.swift` | Writing messages: drafts, sending, recipients, the sent ones, and their screens |
| `Firka/Search.swift`, `SearchView.swift` | Search's local index and ranking without SwiftUI; its screen |
| `Shared/LessonViews.swift`, `Firka/WidgetGallery.swift` | The widget's and the Live Activity's views; the app's gallery that draws the same ones (debug only) |
| `Firka/SurpriseGrades.swift` | Surprise grades on Home and the Grades tab |
| `Firka/Notifier.swift`, `NewsBaseline.swift`, `Background.swift`, `ServerPush.swift` | Notifications; what a sync's changes are compared with; background refresh; notifications from your own server |
| `Firka/LiveActivity.swift`, `FirkaWidget/` | The Live Activity; the widget and Live Activity views |
| `Firka/FirkaApp.swift`, `AppTab.swift` | The app's start; the tabs and `firka://` links (the server's: `server/push/links.json`) |
| `Firka/*View.swift`, `UniversityViews.swift`, `Rows.swift`, `DetailViews.swift`, `Attachments.swift`, `Badges.swift`, `HTMLText.swift`, `Helpers.swift` | The other screens, the university's too, shared rows and list parts, detail pages, attachments, badges, helpers |
| `Firka/Demo.swift`, `Prefs.swift` | Demo data and launch flags (debug only); every settings key |
| `Shared/` | Code shared by the app and the widget |
| `FirkaTests/` | Swift Testing unit tests, the KRÉTA client against a fake server (`Stub.swift`) |
| `FirkaUITests/` | XCUITest journeys through the real app in demo mode |
| `scripts/` | Test runners (`test.sh`, `ui.sh`, `common.sh`, `thermal.sh`), renewal, Neptun scripts |
| `server/` | The push server ([`server/README.md`](server/README.md)) |

</details>

## Before a release

- The complete `scripts/test.sh` passes.
- Bump `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION` for TestFlight) in `Config/Base.xcconfig`.
- App Store steps and blockers: [`APP_STORE_PLAN.md`](APP_STORE_PLAN.md). Neptun status:
  [`NEPTUN_PLAN.md`](NEPTUN_PLAN.md). Development rules: [`AGENTS.md`](AGENTS.md).
