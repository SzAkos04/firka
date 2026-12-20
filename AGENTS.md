# Firka for iOS

SwiftUI rewrite of Firka (KRÉTA client). README.md has the layout, install and release steps.
This file is the one authoritative set of rules, testing included; CLAUDE.md only points here.

## How work is done

The aim is a stable, pleasant Firka and a sustainable process: reliable changes without endless audit cycles, needless
complexity, excessive testing or an overheating Mac. Know when to stop. The owner can override any of this.

**Roles.** Claude is the developer: implements features and fixes test-first, picks the smallest sufficient tests
(Testing, below) and reviews its own change before reporting. Codex is the independent QA auditor: reviews meaningful
changes read-only, reports reproducible defects and important regressions with copyable fix prompts, and never invents
findings to justify another cycle. "No actionable defects found. No further changes recommended." is a valid review.

**One review, one verification.** Per change: (1) Claude implements and tests, (2) Codex reviews once, (3) Claude fixes
the confirmed, actionable findings, (4) Codex verifies those fixes once, (5) the task closes. A verification pass checks
the fixes and what they touch, not the whole repository again. More rounds only for: unresolved critical or high
defects, reproducible regressions caused by the fixes, data loss, privacy, authentication or security risks, or the
owner asking.

**Severity** follows real impact and likelihood:
- CRITICAL: crashes in normal use, data loss, one account's data shown to another, exposed credentials, an unusable
  app. Fix at once; blocks a release.
- HIGH: reproducible failures of core features, wrong important information (grades, timetable, assessments,
  absences), broken login, sync or corrupted saved state. Fix before a release once confirmed.
- MEDIUM: real user-facing bugs, wrong UI states, accessibility problems, notable slowness, plausible edge cases. Fix
  when the benefit is worth the change.
- LOW: cosmetic issues, rare edge cases, small maintainability gains. Defer unless cheap and part of the current task.
- THEORETICAL: no credible reproduction or meaningful impact. Note it if useful; don't implement it.

**Evidence before a fix.** The exact source location, the observable impact, deterministic reproduction steps or a
failing test, and whether it was seen at runtime, found by reading code, or is hypothetical. Check whether an existing
safeguard already prevents it, and that the fix isn't out of proportion to the problem. Preferences, optional
refactors, style and unsupported assumptions are not bugs. Validate every finding yourself, whoever (or whichever AI)
reported it.

**Priorities**, in order: (1) user data safety and account isolation; (2) login and reliable KRÉTA/Neptun sync;
(3) accurate grades, timetable, assessments and absences; (4) offline reliability and correct notifications;
(5) battery, launch speed and responsiveness; (6) accessibility and everyday usability; (7) valuable new features;
(8) cosmetics and internal cleanup. Real user feedback and observed failures come before speculative engineering.

**Done** when the requested behaviour works, the relevant tests pass, the affected scope still works, no confirmed
critical or high blocker remains, known limits are stated honestly, and more changes would add little. Proving that
no bug exists is not required. Say plainly when a task is done; don't manufacture follow-up work or propose another
audit by default.

## Token efficiency and audit quality

Applies to Claude and Codex alike.

- Minimize token consumption without compromising correctness, implementation quality or audit thoroughness.
- Read relevant code and dependencies completely. Avoid redundant reads, unnecessary tool output and repeated explanations.
- Prefer concise communication, compact reports and precise, actionable findings.
- Never sacrifice verification, regression coverage, edge-case analysis or data safety to save tokens.
- Prioritize accuracy over token savings whenever they conflict.
- Avoid unnecessary audit cycles and speculative improvements.
- Preserve all existing testing, thermal, simulator and safety policies.

## Test-driven (the owner's rule)

Every change starts with a test, so anything that breaks shows up as a failing test:
1. Inspect the affected files, what depends on them and their existing tests; pick the smallest sufficient test set (Testing, below).
2. Write the test first and run it: it must fail, for the reason you expect.
3. Write the least code that makes it pass; rerun the selected tests; then tidy with them green.
4. A bug is fixed only after a test reproduces it (fails before the fix, passes after).
5. Logic goes in functions without UI (e.g. `TimetableNav`, `Notifier.changes`, `Ora.keep`) so it can be tested; views only call them.
6. Network code is tested against `FirkaTests/Stub.swift` (fake KRÉTA); tests touching the keychain, cache file or UserDefaults go in the serialized `Global` suite.
7. Screens get a UI test in `FirkaUITests/` (demo mode, `FIRKA_DEMO=1`); give tapped elements an `accessibilityIdentifier`.
8. Light and dark mode both: `testContrastInLightAndDarkMode` audits the main screens' contrast in each; own colour pairs (grade badges, absence states, the Live Activity, which UI tests can't reach) go in `FirkaTests/ColorTests.swift`.

## Testing: the smallest sufficient set

The Mac (Apple M5 Pro, 24 GB) overheats under long simulator runs. Choose the tests yourself for every change; the
owner doesn't name them.

- Run only what the change can break: its suites, the relevant `AuditRegressionTests.swift` suites, and a UI test only when
  what a screen shows changes. Widen only when the change's reach justifies it (shared code, many callers).
- Never run the whole suite after each edit. The complete `scripts/test.sh` runs before a commit, a release or a phone
  install, or when the owner asks: not otherwise.
- Batch the chosen tests into one invocation. Date-sensitive change: add `LA=1` (the same selection again in
  America/Los_Angeles, not rebuilt); otherwise no second time zone.
- Selectors are type names, not file names: `ScreenLogicTests` (display name "Screens"), and the serialized ones are
  nested in `Global` (`Global.Sync` or just `Sync`). Check `@Suite`/`struct`/`class` in `FirkaTests/` when unsure.
- A run that ran zero tests is a failure (the scripts refuse it); read the passed/failed/skipped counts every time.
- No automatic retries of a failing full run, no benchmark loops, no clean builds or deleting `build/` (incremental builds are the cool path).
- Never run the complete verification just because an ordinary development task is finished.
- The runner (`scripts/test.sh`, `ui.sh`, `common.sh`, `thermal.sh` and their stubbed tests) is frozen as of the #75–#90
  fixes. Change it only when a real test run fails, required coverage is silently skipped, a simulator safety rule
  fails, it causes measurable slowness or heat, a new feature truly needs it, or the owner asks. No tests for the
  tests' tests.

### Commands

```bash
ONLY="ScreenLogicTests" scripts/test.sh                        # one unit suite
ONLY="ScreenLogicTests,TimetableNavTests" scripts/test.sh      # several, one invocation
ONLY="ScreenLogicTests/testDuplicateLink,Global.Sync" scripts/test.sh   # single tests and serialized suites
ONLY="ScreenLogicTests" LA=1 scripts/test.sh                   # …and again in America/Los_Angeles
FAST=1 scripts/test.sh                                         # every unit test once, nothing else
scripts/ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList   # UI journeys, one build, one run
scripts/ui.sh smoke                                            # scripts/ui-smoke.txt: one journey per tab and route
scripts/test.sh                                                # complete release verification
```

On the owner's Mac `scripts/simulator.local.sh` (not in git) pins `SIM` and `SIM_UDID`; an environment naming another
device is refused. `JOBS=2` is the default, `JOBS=1` the coolest. The scripts run under `nice -n 15`, build once per run
and reuse that build for every pass, and hold a lock so only one simulator run goes at a time. Before booting, each
build, each test pass and the Release build they check macOS's thermal state (`scripts/thermal.sh`): while serious or
critical they wait up to `THERMAL_WAIT` (600 s), then stop with exit 3 ("THERMAL TIMEOUT"): rerun the same command
later, never lower the bar to push on.

- `ONLY` entries are checked against each suite's own `@Test` functions before anything starts, and against the
  xcresult afterwards: every requested selector must have run (not only been skipped), named when it didn't. An empty
  `ONLY`/`FAST`/`LA` is an error, never the complete run.
- `scripts/ui.sh` takes exact `func test…()` names, `smoke` or `all` (nothing after those); each must have run.
- Settings go before the command: `scripts/test.sh` takes no arguments (`--help` shows usage), so a misplaced
  `scripts/test.sh ONLY=X` is refused instead of becoming the complete run.
- A run boots a shut-down simulator itself and shuts it down at its end; one that was already running is left alone.
  In a batch, pass `KEEP_SIM=1` to every run but the last, so the simulator boots once: only a run that passed hands it
  on; a failing, timed-out or interrupted one shuts it down. A shutdown is checked: if it fails the run says
  "SIMULATOR CLEANUP FAILED", keeps `build/simulator-owner` for a retry and (if the tests passed) exits 4.
- Development runs (`FAST`, `ONLY`, `ui.sh`) end by saying they are not a release verification. `scripts/test.sh`
  alone is the complete check: Node and script tests, unit and UI tests (both bundles must have run, and every
  EventKit adapter test: skipped ones get calendar access on the pinned simulator and run alone on the same build, each
  checked again; otherwise the run is INCOMPLETE), the unit tests again in Los Angeles, the unsigned Release build. No
  development setting can trim it.
- `scripts/test-sh.test.sh` tests the runner itself with stubs and synthetic results, without a simulator; it also
  checks that the three script test suites clean up their own temporary folders and touch nothing else.

### What to run for a change

Candidates, not a checklist: take the ones the change touches. Audit suites live in `AuditRegressionTests.swift`.

| Change | Tests |
|---|---|
| Docs, comments only | nothing: no build, no simulator |
| Push server | the affected `server/push/*.test.mjs` (`node --test <file>`) |
| Shell scripts | the matching stubbed test: `scripts/test-sh.test.sh`, `simulator.test.sh`, `renew-on-iphone.test.sh` |
| Neptun maintenance scripts | `node --test scripts/neptun-scripts.test.mjs` |
| Home screen logic | `ScreenLogicTests` |
| Home assessment visibility | `ScreenLogicTests` + `testFinishedTestLeavesHome` |
| Assessment matching | the above + `testAnnouncedTestInTheDayList` |
| Timetable navigation | `TimetableNavTests`, `AuditTimetableNavTests` + the affected navigation UI test |
| Timetable layout | `DayGridTests`, `MonthGridTests` + the affected UI test (`testLessonsSitUnderTheDayStrip`, landscape ones) |
| School breaks, free days, coverage | `TimetableNavTests`, `ScreenLogicTests`, `Audit2LogicTests/emptyWeekend` with `LA=1` + `testSchoolBreakOverview`, `testSchoolBreakHome` |
| Weekend visibility, swiping | `TimetableNavTests`, `AuditTimetableNavTests` + `testWeekendPreferenceNavigation`, `testSwipeBackFindsAWorkingSaturday`, `testLinkedSaturdaySurvivesViewModes` |
| Timetable loading | `TimetableLoadTests`, `MonthLoadTests` + the relevant `Global.Sync` tests |
| Grades and averages | `GradesTests`, `AuditGradeTests` |
| Grade reveal | `RevealNoteTests`, `RevealFeelTests`, `SurpriseTests` |
| Charts | `ChartReadoutTests` + `testChartReadoutReadable` |
| KRÉTA parsing | `DecodingTests`, `KretaMappingTests` |
| Networking, authentication | `Global.Network` + the relevant `Global.AuditAppState` / `Global.Audit2AppState` tests |
| Keychain, persistence | `Global.Storage`, `Global.KeychainSave`, `Global.Reinstall` |
| Sync, caching | `Global.Sync`, `AuditSnapshotTests` |
| Notifications | `NotifierTests`, `NotifierKindsTests`, `AuditNotifierTests` |
| Server push client | `ServerPushTests`, `Global.ServerPushNetwork` |
| Deep links | `AppLinkTests` + the affected link UI test (`testTimetableNotificationOpensItsDay`, …) |
| Calendar export | `CalendarPlanTests`, `CalendarExportTests`, `AuditCalendarTests` |
| EventKit integration | `EventKitCalendarsTests` (skipped without calendar access: grant it with `simctl privacy`, a skip is no pass) |
| Widgets, Live Activity | `WidgetScheduleTests`, `WidgetEdgeTests` |
| Neptun networking | `Global.NeptunClientTests`, `Global.NeptunProviderTests`, `NeptunListTests` |
| Neptun grades | `CreditMathTests`, `TermNewGradesTests`, `TermStateTests` |
| Attachments | `AttachmentTests` + the relevant `Global.Audit2AppState` tests |
| Dates, time zones | `SchoolDayTests` + the affected suites, with `LA=1` |
| Colours, contrast | `ColorTests` + `testContrastInLightAndDarkMode` (and the university one if it's affected) |
| Personalization, Home sections | `PersonalizationTests` + `testPersonalizationHomeSections`, `testHomeSectionReordering` (accent: `testPersonalizationAccent`) |
| UI copy only | the tests that assert the changed text (grep the old string in `FirkaTests/` and `FirkaUITests/`); nothing else |
| Dynamic Type | the large-text UI tests it touches (`testLargestTextKeepsTheWeekNavigable`, `testLargestTextLoginFits`, …) |
| Orientation | the landscape/rotation UI tests it touches (`testLandscapeWeek`, …) |
| One screen | its unit tests + its own UI journey |
| Shared navigation or components | the relevant unit tests + `scripts/ui.sh smoke` |
| Broad architecture | every affected unit suite (`FAST=1` when it's most of them), widened as justified |
| Commit, release, phone install | the complete `scripts/test.sh` |

Example, a change like #71–#74 (Home's assessments): `ONLY="ScreenLogicTests" LA=1`, then
`scripts/ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList` (the second only when timetable matching
could be affected). Not the other ~470 unit tests, the other UI journeys, Node or a Release build.

### Simulator

- Only "iPhone 11 Pro Max test" (`18D3389C-1476-4503-8E1D-C28FB78B6D96`): the scripts check the UDID and stop on any
  other device. Never boot or use iPhone 17e, never pick another simulator silently.
- One simulator session at a time; never two runs at once.
- Never create simulator clones, install another Firka variant, erase simulator data or uninstall unrelated apps.
- Tests never run on the owner's iPhone: the test host is the real app, and the tests wipe its login and data.
  Nothing is installed on the phone without the owner's explicit go-ahead.
- Reuse the booted simulator across a batch (`KEEP_SIM=1` on all runs but the last); the scripts shut down only a
  simulator the batch booted. Leave no test runners going.

### Reporting

Completion reports are short: what changed; what was verified (which tests and why); passed, failed and skipped
counts; expensive checks left out and why; remaining meaningful risks; whether the complete `scripts/test.sh` is still
outstanding (it is, until it has passed for the current changes); and a status: DONE, NEEDS FIXES or BLOCKED.
After work from an audit, the summary also goes in one plain-text code block, ready to paste to the reviewer.

## Working here

- UI text is Hungarian; code, comments and commit messages are English.
- UI copy: natural, concise Hungarian, informal second person where it addresses the student ("az órarended"),
  neutral and factual for app states. No first person plural ("töltöttük be"), no guessed causes ("Van internet?"):
  say what failed and what to do. Compounds and suffixes as in standard Hungarian (tesztértesítés, KRÉTÁ-ban,
  KRÉTA-fiók). Strings that code compares or stores (delivery modes, identifiers, keys) change only with their callers.
- Commits use the owner's own git identity, with no co-author or attribution lines for any AI assistant (Claude, Codex or another).
- Personal settings stay out of git: `Config/Local.xcconfig` (APP_ID, DEVELOPMENT_TEAM), `scripts/renew.local.sh` (iPhone id),
  `scripts/simulator.local.sh` (the test simulator).
- Install on the owner's iPhone: `scripts/renew-on-iphone.sh --force`, only after the complete `scripts/test.sh` passed;
  the build number in Beállítások › Névjegy shows which build is on it.
- The remote is the owner's fork (`origin`): branch `ios` is the app on the phone, Neptun (university) support included.
  Never open pull requests against QwIT-Development/firka.
