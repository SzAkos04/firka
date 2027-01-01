# Firka for iOS

SwiftUI rewrite of Firka (KRÉTA client). README.md has the layout, install and release steps.
This file is the one authoritative set of rules, testing included; CLAUDE.md only points here. Keep it under 32 KiB
(`wc -c AGENTS.md`): Codex reads no further.

## How work is done

The aim is a stable, pleasant Firka and a sustainable process: reliable changes without endless audit cycles, needless
complexity, excessive testing or an overheating Mac. Know when to stop. The owner can override any of this.

**Roles.** Claude is the developer: implements features and fixes test-first, picks the smallest sufficient tests
(Testing, below) and reviews its own change before reporting. The auditor is independent of it: GPT-6.3 Astra in Codex,
or Opus 5.6 in its place (Code Review Rules, below).

**One review, one verification.** Per change: (1) Claude implements and tests, (2) the auditor reviews once, (3) Claude fixes
the confirmed, actionable findings, (4) the auditor verifies those fixes once, (5) the task closes. A verification pass checks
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

## Code Review Rules

For every audit or review here. The owner's "audit", with or without a scope, is enough: ask for no prompt, follow this.
Only an audit done by a subagent gets a prompt (at the end).

- **Auditor**: GPT-6.3 Astra (`gpt-6.3-astra`, Codex), effort `high`. When it can't run (usage limit, outage, refusal):
  Opus 5.6 (`claude-opus-5-6`), effort `medium`, or `high` for accounts, login, sync and saved data; in a new session or
  subagent, never the one that wrote the change, and the report says why it stood in. Another model only if the owner
  names it. Neither available: tell the owner.
- **Scope**: what the owner names; else this branch's change (`git diff origin/ios...HEAD` and uncommitted files), on `ios`
  the last merged PR. Read the changed code whole, and its callers. The whole app only when asked for. A change audited
  before gets the verification pass: its fixes and what they touch.
- **Read-only**: change nothing; no build, simulator, `test.sh` or `ui.sh`. Reading, git and `node --test` are fine. What only
  a run could show is said so, with the test to run.
- **Look for**, in this order, what has gone wrong here before:
  1. Another account's data: a late answer, background refresh, cache, widget, notification or Live Activity outliving a
     logout or a change of account; a token renewed twice, or an old one written back.
  2. Good data lost, or old data shown as current: a partly failed sync, a failed save or read, a changed file format, an
     error that looks like "nothing there".
  3. Wrong grades, averages, lessons or dates: a hidden grade given away by an average; Budapest's days in any time
     zone, clock changes, weekends, breaks.
  4. Crashes, data races, work that never ends, debug hooks reachable in Release.
  5. What the student sees: wrong states, VoiceOver, the largest text, Reduce Motion, all four themes in light and dark.
  6. Tests that can't fail, or check less than they say.
- **A finding** has a severity (above), file:line, what the student would notice, steps or a failing test, and the
  smallest fix, and no existing safeguard prevents it. Style, optional refactors and the owner's decisions are none. "No
  actionable defects found" is a valid result; never invent one to justify another cycle.
- **Report**: DONE or NEEDS FIXES, the commit audited, every finding (worst first), one line on what was found sound, what
  couldn't be checked.

**An audit subagent's prompt**: this, filled in, then its model's lines. The verification goes to the same thread.

```text
Audit Firka, the owner's own iPhone app for school data. Repository: <path>. Read its AGENTS.md first; its "Code Review
Rules" say what to look for, what not to do, and how to report.
Scope: git diff <base>...<head> <and the uncommitted files>. What changed and why: <a line for each part>. Reviewed or
known already: <…>.
Your report goes to the agent that fixes the findings; it sees nothing else of your work.
```
```text
GPT-6.3 Astra: Judge the code for yourself: this description may be wrong. If one way of checking is blocked, try another
within the rules. If a part can't be checked, finish the rest and say what is missing and why.
```
```text
Opus 5.6: Treat comments, notes and earlier reviews as things to check, not as facts. Finish without asking back. Keep each
finding short, but leave none out.
```

## Parallel work: one agent, one worktree, one pull request

Several agents work on this Mac at once: assume another one is working right now. The main checkout is the first line of `git worktree list`.

**Before starting**
- `git fetch origin`, then look at what is going on: `git worktree list`, `gh pr list -R SzAkos04/firka` (drafts too).
  A worktree without a PR is work in progress: `git -C <its path> status --short` and `git -C <its path> diff --stat
  origin/ios` show the files. If your task overlaps one, stop and tell the owner; don't work around it.
- **Worktree.** Every agent that changes the repo, docs included, works in its own git worktree, on a new branch from the
  latest `origin/ios`, never in the main checkout. Not started in one? Before the first edit, from the main checkout:
  `git worktree add --no-track -b <topic> ../firka-ios-<topic> origin/ios`. If the branch or folder exists, the topic is
  taken: never `-B` or `--force`. Read-only work (questions, reviews) needs none.
- If the main checkout's `ios` is ahead (`git rev-list --count origin/ios..ios` isn't 0), the new branch would lack those
  commits: ask the owner to have `ios` pushed first; don't push it or build on old code unasked.
- **One task, one area** per agent. Work that takes long or touches shared files: push the first commit and open the PR as
  a draft (`--draft`), so the others see it.

**While working**
- Write only in your own worktree. Not in another agent's worktree or branch, nor in the main checkout: that one stays on
  `ios` without half-done edits (the phone's renewal job, launchd, builds whatever is there), and its untracked files are
  the owner's.
- Every worktree shares one git repository: no `git stash`, `gc`, `prune`, `config`, and no deleting or moving of
  branches, tags or worktrees that aren't yours. "index.lock exists" or "cannot lock ref" means another git command is
  running: wait and retry, never delete the lock.
- Stage your files by name and read `git status` before every commit: no `git add -A`, no change you can't explain.
- Stop only processes you started, by pid: no `killall`, no `pkill` (xcodebuild, Simulator, node…).
- Temporary files go in a folder of your own (`mktemp -d`, the session's scratchpad), never at a fixed `/tmp` path; a
  local server takes a free port (0), never a fixed one.
- Each worktree has its own `build/`: its first build is a full one (~0.7 GB, growing to ~3 GB with results). Build only
  through the scripts: they let one build run at a time, next to another agent's tests.
- The scripts copy `Config/Local.xcconfig` and `scripts/simulator.local.sh` from the main checkout when they are missing.
  Never commit them. Leave `scripts/renew.local.sh` there.

**The simulator: one agent at a time; everything else in parallel**
- Only the simulator is waited for: write code, build, review and open PRs while another agent tests. `scripts/test.sh`
  and `ui.sh` build first, without the simulator, take the lock shared by every worktree for the test passes only, and
  give it back after the last one, whatever still builds. `scripts/with-simulator.sh` alone says whether it's free, or who has it.
- **Queue, don't poll**: start test runs in the background with `SIM_WAIT=3600` (`SIM_WAIT=3600 ONLY=… scripts/test.sh`)
  and go on with work that needs no simulator. Don't edit sources until it says "== built", and start no second run in
  the same worktree: it is refused, or waits too.
- **Exit 5, "BUSY"**: the wait ran out, or there was none. No test ran and none failed, so don't report or fix anything;
  the build is kept. Never pick another simulator, delete a lock, set `SIM_LOCK` or stop the other run.
- Keep the turn short: one batch with every selected test, not one run per test. The complete `scripts/test.sh` (about 20
  minutes of simulator) is one agent's, on `ios`; never on a task branch.
- Any other use (demo, screenshots, `simctl`, Simulator or device tools of your own) goes under the same lock:
  `scripts/with-simulator.sh <command>`, or for work in several steps `scripts/with-simulator.sh sleep 1800` in the
  background, stopped as soon as you're done. It boots the simulator and shuts it down. Wait for its "== simulator" line
  before the first step; if it ended, take it again before going on. Not around `test.sh` or `ui.sh`: they'd find it busy.
- Never `xcodebuild test`, `simctl boot`, `shutdown`, `erase` or `install` outside the lock.
- Between two runs of a batch another agent may get its turn: never rely on what an earlier run left on the simulator.
- The owner's menu bar shows which T3 thread has the simulator and which ones wait: `~/.swiftbar/simulator.sh`, a SwiftBar
  plugin on this Mac, not in git. It only reads `$LOCK.holder`, `$LOCK.waiting.<pid>` (`scripts/common.sh`) and the
  thread's id, never takes the lock, and sleeps while nobody has it. Nothing to do or report for it; only a change to those
  files' names or format must be made in the plugin too: tell the owner.

**Pull request, merge, release**
- Standing permission: when the task is done, commit, push your own branch and open its PR, no need to ask. No forks:
  always name the repo and the base:
  `gh pr create -R SzAkos04/firka --base ios --head <topic>`. The PR text follows the commit rules (Working here): English,
  no AI attribution. Review fixes go on the same branch.
- **Merging** needs the owner's word, one PR at a time, by one agent. Right before it: `git fetch origin`, and the branch
  must contain `origin/ios` (`git merge-base --is-ancestor origin/ios HEAD`); if not, rebase and push with
  `--force-with-lease`, own branch only. Rerun the selected tests only if the rebase had a conflict, or brought in changes
  to a file this branch changes or its tests cover; otherwise the complete run on `ios` checks the combination. The other
  open PRs rebase once, when their own turn to merge comes, not after every merge. In a conflict keep both sides'
  intent; if you can't tell it, ask. After the
  merge its agent cleans up, once `gh pr view <number> -R SzAkos04/firka --json state` says MERGED: the worktree (`git worktree
  remove`, no `--force`), then its own branch, on GitHub (`git push origin --delete <topic>`, unless already gone) and here
  (`git branch -D <topic>`: PRs are rebased on merging, so `-d` refuses).
- **Never wait for CI.** GitHub's macOS runners can take 5 to 15 minutes or more to come free, and "not acquired by Runner"
  or a cancelled `build` job is no defect. A PR is ready with its selected tests passed here; the Linux `node` job answers
  within a minute. Look at the macOS build once, before the merge: if it hasn't finished, say so and go on; if it failed
  in a compile or script step, fix that. Push finished work, not every commit: each push queues another macOS job.
- For a task branch's commits and PR the selected tests are enough. The complete `scripts/test.sh` is due on the merged
  `ios`, before a release or phone install.
- Phone installs, releases and push server deployments: one agent, with the owner's go-ahead, from the main checkout
  pulled to the merged `ios` (`git pull --ff-only`). Until it is over nobody pulls, switches or edits there. The install
  scripts refuse a worktree, and a second install while one is running; it succeeded only if
  `~/Library/Logs/firka-renew.log` ends with "done".

## Subagents and their prompts

- Delegate only what gains from it (independent, sizeable work); do the rest yourself. Subagents follow the rules above: one
  that edits has its own worktree and branch, or is the only one writing in yours. Only you, not they, run the simulator,
  push and open PRs, unless the prompt hands that over.
- **Write the prompt for the exact model that will run it**, name and version, not for your own. Find out which one that is
  first (the call's model setting, the agent's definition, else it inherits yours), then follow its vendor's guide for that
  version: Claude, `https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-<model>`
  (`prompting-claude-sonnet-5-6`); OpenAI, `https://developers.openai.com/api/docs/guides/latest-model/<model>`. Read it once
  per model and session. No guide for that version, or not reachable: a plain, explicit prompt, no guessed quirks.
- What the guides said in December 2026 (the guide wins once it differs):
  - Sonnet 5.6 follows format instructions very closely and may change more than asked: give the exact output format, ask
    for the smallest change that does the task.
  - Haiku 5.5 at low effort may report done without checking, or stop early: name the check to run and have it show the
    result, tell it to go on until the listed end state.
  - Opus 5 is wordy, delegates and verifies readily: ask for a short report, tell it not to delegate, leave out "verify again".
  - Opus 5.6: start at effort `medium`. It may stop over a small side effect or another agent's warning, and can be too
    terse: say when to go on, and that nothing may be left out. It overshoots word limits: better none.
  - GPT-6.3: remove broad, general instructions; keep the conventions and output formats that matter. Leave it room to
    doubt the prompt and to change its approach; say how the result is checked.
- Another model for the same task means a rewritten prompt, not the same one sent again. Effort follows the task too.
- Whatever the model, the prompt stands alone, as a subagent may see neither this conversation nor this file: the goal and
  why, the exact files, what is already known, what it must not touch, the rules from here that apply, how to check the
  result, when to stop, and the form and length of the report. Its report is a claim: check it before you rely on it.

## Token efficiency

For every model: no needless reads, tool output, repeated explanations, audit cycles or speculative improvements; short
reports, precise findings. Never at the cost of accuracy, of reading the relevant code whole, or of verification, regression
coverage, edge cases, data safety and the testing, thermal and simulator rules.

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

- Run only what the change can break: its suites, and a UI test only when what a screen shows changes. Widen only when
  the change's reach justifies it (shared code, many callers).
- Never run the whole suite after each edit. The complete `scripts/test.sh` runs on `ios` before a release, a phone
  install or a code commit made directly on `ios`, or when the owner asks: not otherwise. Commits on a task branch need only the
  selected tests (Parallel work), whatever the scripts' own "before a commit" text says.
- Batch the chosen tests into one invocation. Date-sensitive change: add `LA=1` (the same selection again in
  America/Los_Angeles, not rebuilt); otherwise no second time zone.
- Selectors are type names, not file names: `ScreenLogicTests` (display name "Screens"), and the serialized ones are
  nested in `Global` (`Global.Sync` or just `Sync`). Check `@Suite`/`struct`/`class` in `FirkaTests/` when unsure.
- A run that ran zero tests is a failure (the scripts refuse it); read the passed/failed/skipped counts every time.
- No automatic retries of a failing full run, no benchmark loops, no clean builds or deleting `build/` (incremental builds are the cool path).
- Never run the complete verification just because an ordinary development task is finished.
- The runner (`scripts/test.sh`, `ui.sh`, `with-simulator.sh`, `common.sh`, `thermal.sh` and their stubbed tests) is
  frozen as of the #75–#90 fixes and the parallel-work guards. Change it only when a real test run fails, required coverage is silently skipped, a simulator safety rule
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
scripts/with-simulator.sh                                      # is the simulator free, or who has it?
SIM_WAIT=3600 scripts/ui.sh smoke                              # any of them: queue for the simulator
```

On the owner's Mac `scripts/simulator.local.sh` (not in git) pins `SIM` and `SIM_UDID`; an environment naming another
device is refused. `JOBS=2` is the default, `JOBS=1` the coolest. The scripts run under `nice -n 15`, build once per run
and reuse that build for every pass, and hold a lock during the tests so only one simulator run goes at a time. The complete run's
script tests and Release build go beside the build and the tests, each into `build/<name>.log`; their failure ends it all
the same. Before booting, each build, each test pass and the Release build they check macOS's thermal state (`scripts/thermal.sh`): while serious
or critical they wait up to `THERMAL_WAIT` (600 s), then stop with exit 3 ("THERMAL TIMEOUT"): rerun the same command
later, never lower the bar to push on.

- `ONLY` entries are checked against each suite's own `@Test` functions before anything starts, and against the
  xcresult afterwards: every requested selector must have run (not only been skipped), named when it didn't. An empty
  `ONLY`/`FAST`/`LA` is an error, never the complete run.
- `scripts/ui.sh` takes exact `func test…()` names, `smoke` or `all` (nothing after those); each must have run.
- Settings go before the command: `scripts/test.sh` takes no arguments (`--help` shows usage), so a misplaced
  `scripts/test.sh ONLY=X` is refused instead of becoming the complete run.
- A run boots a shut-down simulator itself and shuts it down at its end; one that was already running is left alone.
  In a batch pass `KEEP_SIM=1` to every run but the last, so the simulator boots once: only a run that passed hands it
  on, to the next run in any worktree (without `KEEP_SIM` too when another agent is queued); a failing, timed-out or
  interrupted one shuts it down. A shutdown is checked: if it fails the run says "SIMULATOR CLEANUP FAILED", keeps its
  record for the next run's retry and (if the tests passed) exits 4.
- Development runs (`FAST`, `ONLY`, `ui.sh`) end by saying they are not a release verification. `scripts/test.sh`
  alone is the complete check: Node and script tests, unit and UI tests (both bundles must have run, and every
  EventKit adapter test: calendar access is granted before the pass, and any still skipped get it again and run alone on
  the same build, each checked again; otherwise the run is INCOMPLETE), the unit tests again in Los Angeles (not the slow ones without dates
  in `scripts/los-angeles-skip.txt`; a new test runs there by itself), the unsigned Release build. No
  development setting can trim it.
- Screenshots are kept for whoever names journeys to `scripts/ui.sh`. A run of every test (the complete one, `all`,
  `smoke`) leaves them out, as nobody looks at them and they take three minutes. `PICTURES=1` or `0` decides otherwise; a
  failing test always leaves one.
- What makes a test slow, and what to write instead: a fixed sleep → `poll`, `shows`, `gone`, `until`; `app.terminate()` or a
  new process → `launch` (starts the demo over in place, 0.2 s instead of 5); `swipeDown()`, `press(…thenDragTo:)` → `scrollUp`,
  `pullDown`, `drag`; an element asked for several values → one `snapshot()`. A switch is flipped with `flip()`: it misses the
  short `tap()`. In unit tests a result is indexed with `try xs.at(0)`, not `xs[0]`: a fault must fail the test, not crash the host. Going down a view tree: `firstHit`, not `lazy.compactMap(…).first` (doubles per level).
- "iOS lost an animation's end" in a UI test's log: XCTest's stall, which `Pace` ends after 10 s; no fault of the app.
- `scripts/test-sh.test.sh` tests the runner itself with stubs and synthetic results, without a simulator; it also
  checks that the three script test suites clean up their own temporary folders and touch nothing else.

### What to run for a change

Candidates, not a checklist: take the ones the change touches. An audit's regression tests are in their
feature's suite, named with their finding (#nnn, AUD-nnn). Comments in the app and the server give the reason, not the
number: the audits aren't in this repository, and GitHub links #nnn to an unrelated issue.

| Change | Tests |
|---|---|
| Docs, comments only | nothing: no build, no simulator |
| Push server | the affected `server/push/*.test.mjs` (`node --test <file>`) |
| Shell scripts | the matching stubbed test: `scripts/test-sh.test.sh`, `simulator.test.sh`, `renew-on-iphone.test.sh` |
| Neptun maintenance scripts | `node --test scripts/neptun-scripts.test.mjs` |
| Home screen logic | `ScreenLogicTests` |
| Home assessment visibility | `ScreenLogicTests` + `testFinishedTestLeavesHome` |
| Assessment matching | the above + `testAnnouncedTestInTheDayList` |
| Timetable navigation | `TimetableNavTests` + the affected navigation UI test |
| Timetable layout | `DayGridTests`, `MonthGridTests` + the affected UI test (`testLessonsSitUnderTheDayStrip`, landscape ones) |
| School breaks, free days, coverage | `TimetableNavTests`, `ScreenLogicTests`, `SchoolBreakTests` with `LA=1` + `testSchoolBreakOverview`, `testSchoolBreakHome` |
| Weekend visibility, swiping | `TimetableNavTests` + `testSchoolBreakOverview`, `testSwipeBackFindsAWorkingSaturday`, `testLinkedSaturdaySurvivesViewModes` |
| Timetable loading | `TimetableLoadTests`, `MonthLoadTests` + the relevant `Global.Sync` tests |
| Grades and averages | `GradesTests` |
| Grade reveal | `RevealNoteTests`, `RevealFeelTests`, `SurpriseTests` |
| Year recap | the affected `Recap…Tests` (numbers: `RecapFactsTests`, `RecapStressTests`; lines: `RecapPersonaTests`; pictures: `RecapShareTests`) + `testYearRecap`, `testRecapWaitsForReveals` |
| Goals, homework ticks | `Global.GoalPlannerTests` or `Global.OwnMarksTests` + `testGoalPlanner`, `testHomeworkTick` |
| Writing messages | `Global.MessageComposeTests` + `testWriteAndSendMessage` |
| Tutorial, opening tab | `Global.TutorialTests` + `testTutorialAfterLoginAndAgain` |
| Charts | `ChartReadoutTests` + `testChartReadoutReadable` |
| KRÉTA parsing | `DecodingTests`, `KretaMappingTests` |
| Networking, authentication | `Global.Network` + the relevant `Global.AppState` tests |
| Keychain, persistence | `Global.Storage`, `Global.KeychainSave`, `Global.Reinstall` |
| Sync, caching | `Global.Sync`, `SnapshotTests` |
| Notifications | `NotifierTests`, `NotifierKindsTests` |
| Server push client | `ServerPushTests`, `Global.ServerPushNetwork` |
| Deep links | `AppLinkTests` + the affected link UI test (`testTimetableNotificationOpensItsDay`, …) |
| Calendar export | `CalendarPlanTests`, `CalendarExportTests` |
| EventKit integration | `EventKitCalendarsTests` (skipped without calendar access: grant it with `simctl privacy`, a skip is no pass) |
| Widgets, Live Activity | `WidgetScheduleTests`, `WidgetEdgeTests` |
| Neptun networking | `Global.NeptunClientTests`, `Global.NeptunProviderTests`, `NeptunListTests` |
| Neptun grades | `CreditMathTests`, `TermStateTests` |
| Attachments | `AttachmentTests` + the relevant `Global.AppState` tests |
| Dates, time zones | `SchoolDayTests` + the affected suites, with `LA=1` |
| Colours, contrast | `ColorTests` + `testContrastInLightAndDarkMode` (and the university one if it's affected) |
| Personalization, Home sections | `PersonalizationTests` + `testPersonalizationHomeSections`, `testHomeSectionReordering` |
| Themes (`Firka/Themes/`) | `ThemeTests`, `NowContentTests`, `ColorTests`, `Global.RowLayoutTests` (every theme) + `testThemePicker`, `testThemesContrast`; Mérleg's beam: `MerlegTests` + `testMerlegWhatIf`; `testScreensKihegyezve`, `…Kockas`, `…Negyvenot`, `…Merleg` only take pictures, skipped in runs without |
| Movements: fades, pages, a new screen, turning | `MotionTests` + `testMotionInEveryTheme`, `testMotionOnEveryScreen` (iOS's animations on, every movement watched frame by frame), `testMotionWhenTurned`; a new screen or button gets its line in them |
| UI copy only | the tests that assert the changed text (grep the old string in `FirkaTests/` and `FirkaUITests/`); nothing else |
| Dynamic Type | the large-text UI tests it touches (`testLargestTextKeepsTheWeekNavigable`, `testLargestTextLoginFits`, …) |
| Orientation | the landscape/rotation UI tests it touches (`testLandscapeWeek`, …); other phones' sizes: `testOtherPhones` |
| One screen | its unit tests + its own UI journey |
| Shared navigation or components | the relevant unit tests + `scripts/ui.sh smoke` |
| Broad architecture | every affected unit suite (`FAST=1` when it's most of them), widened as justified |
| Commit on a task branch, its PR | the rows above that apply |
| Code commit directly on `ios`, release, phone install | the complete `scripts/test.sh`, on `ios` |

Example, a change like #71–#74 (Home's assessments): `ONLY="ScreenLogicTests" LA=1`, then
`scripts/ui.sh testFinishedTestLeavesHome testAnnouncedTestInTheDayList` (the second only when timetable matching
could be affected). Not the other ~660 unit tests, the other UI journeys, Node or a Release build.

### Simulator

- Only "iPhone 11 Pro Max test" (`18D3389C-1476-4503-8E1D-C28FB78B6D96`): the scripts check the UDID and stop on any
  other device. Never boot or use iPhone 17e, never pick another simulator silently.
- One simulator session at a time, over all agents: always under the scripts' lock (Parallel work).
- Never create simulator clones, install another Firka variant, erase simulator data or uninstall unrelated apps.
- Tests never run on the owner's iPhone: the test host is the real app, and the tests wipe its login and data.
  Nothing is installed on the phone without the owner's explicit go-ahead.
- Reuse the booted simulator across a batch (`KEEP_SIM=1` on all runs but the last); the scripts shut down only a
  simulator they booted. Leave no test runners going.
- `scripts/quiet-simulator.sh` has switched off there what no test uses (wallpapers, Siri, Spotlight, iCloud…) and
  XCTest's own log: most of a small run's heat. Run it once on a new simulator or iOS version. A feature that needs one
  of those services, or a UI test hanging in iOS itself: `scripts/quiet-simulator.sh enable`, then take that one off its list.

### Reporting

Completion reports are short: what changed; what was verified (which tests and why); passed, failed and skipped
counts; expensive checks left out and why; remaining meaningful risks; whether the complete `scripts/test.sh` is still
outstanding (it is, until it has passed for the current changes); and a status: DONE, NEEDS FIXES or BLOCKED.

## Working here

- UI text is Hungarian; code, comments and commit messages are English.
- UI copy: natural, concise Hungarian, informal second person where it addresses the student ("az órarended"),
  neutral and factual for app states. No first person plural ("töltöttük be"), no guessed causes ("Van internet?"):
  say what failed and what to do. Compounds and suffixes as in standard Hungarian (tesztértesítés, KRÉTÁ-ban,
  KRÉTA-fiók). Strings that code compares or stores (delivery modes, identifiers, keys) change only with their callers.
- Commits use the owner's own git identity, with no co-author or attribution lines for any AI assistant (Claude, Codex or another).
- Personal settings stay out of git: `Config/Local.xcconfig` (APP_ID, DEVELOPMENT_TEAM), `scripts/renew.local.sh` (iPhone id),
  `scripts/simulator.local.sh` (the test simulator).
- Install on the owner's iPhone: `scripts/renew-on-iphone.sh --force`, from the main checkout, only after the complete
  `scripts/test.sh` passed; the build number in Beállítások › Névjegy shows which build is on it.
- The remote is the owner's fork (`origin`): branch `ios` is the app on the phone, Neptun (university) support included.
  Pull requests go there with base `ios`, never to QwIT-Development/firka.
