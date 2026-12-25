# What is being built, and by whom

Written 2026-12-25 against `6823ef6`; the owner asked for all of it to be built by several agents. AGENTS.md stays the
authority on tests, the simulator and reviews; this file says what to build, who owns which file, and in what order.

- **Year recap**: a full-screen story of the student's year in the style of Spotify Wrapped, once the report card is in.
- **Goal planner** and **homework ticks**.
- **Writing messages** to teachers.
- **Timetable**: the running break, and the whole week upright.
- **First use**: a short tutorial, and the tab the app opens on.
- **Several accounts**, with the login page filled in for a known one.
- **Calendar export** that refreshes itself.

## 1. Decisions

| | Decision |
|---|---|
| Half-year version | none (owner) |
| Jokes | welcome wherever they are funny, absences and bad grades included (owner) |
| School systems | KRÉTA only for the recap, goals, homework and messages. Neptun has credits and no report card: nothing of this shows there |
| Source of ideas | our own code, texts and look. Radír is AGPL-3.0, Firka CC BY-NC-SA 4.0: nobody opens its source for this. How KRÉTA's own server wants a message is a fact, written down in package 10. No Spotify name, logo, font or "Wrapped" in the app |
| Data | the recap counts only what is already downloaded, on the phone |
| Real accounts | no agent signs in with one, sends a message with one, or touches the owner's iPhone |
| Name in the app | working title "Az éved" until the owner names it |
| Home | a card above the sections until the recap is first opened, then it is gone |

The recap has time: year-end grades come in June 2027. Until then it is seen only with demo data.

## 2. The recap

### When it is there

`RecapEntry.state` decides, from the snapshot:
- `.none`: a university account, or no year-end grade.
- `.none` too while year-end grades are still coming in: some subject with a weighted mid-year grade has none yet **and**
  the newest year-end grade was recorded less than 7 days ago. (A subject may never get one, so it can't wait forever.)
- `.unrevealed(count)`: complete, but surprise grades still wait. The card asks to reveal them; nothing of the recap leaks.
- `.ready`.

Everything counts from `store.visibleGrades`, never `data.grades`. It disappears by itself when KRÉTA's new school year
replaces the grades; nothing is archived in this version (the shared pictures stay).

### The story

One idea per page, huge type, about 6 seconds each, 14 pages at most. A page without enough data is left out, never
shown empty.

| # | `RecapPage` | What happens | Left out when |
|---|---|---|---|
| 1 | `intro` | the first name and the school year, flying in | never |
| 2 | `numbers` | the number of grades counts up; a line for homework and tests | never |
| 3 | `guess` | "Melyik jegyből kaptad a legtöbbet?": the student taps 1–5, then the bars grow and it comments on the guess | under 10 grades |
| 4 | `top` | top five subjects counted down from 5 to 1, the winner fills the screen | under 3 subjects |
| 5 | `streak` | the longest run of fives, one after the other landing in a row | under 3 |
| 6 | `comeback` | the subject that climbed most, its line drawing itself | no rise of 0,30 |
| 7 | `rhythm` | the weekday with the most fives, the month with the most grades | under 10 fives |
| 8 | `pressure` | big tests against small grades: who is better when it counts | under 3 of either |
| 9 | `duel` | subjects above the class average, as a score ("7 : 3") | class averages missing, not current, or under 3 subjects |
| 10 | `missed` | lessons missed, minutes late, turned into something absurd | never: none missed is a joke too |
| 11 | `nemesis` | the hardest opponent: the lowest average | under 3 subjects |
| 12 | `reportCard` | the final grades dropping in, the average, arrows against half-year | never |
| 13 | `persona` | the "diákszemélyiség": a card to tap and flip, confetti, haptic | never |
| 14 | `summary` | the year on one poster, **Megosztás** and **Újra** | never |

"Top x% of students" can't be done honestly: Firka knows no other students. The class average (9) is the real comparison.

### How it behaves

- Bars on top, one per page. Tap right: next; left: back; hold: pause; swipe down or ×: close.
- `guess` and `persona` wait for the student; the clock stops there.
- Leaving the app pauses. It opens again from the first page.
- VoiceOver: no autoplay, buttons for next and back, each page read as one sentence.
- Reduce Motion: no autoplay, no flying or confetti; pages cross-fade with their final values.
- Large text: a page scrolls instead of cutting anything. The app is upright outside Órarend, so is this.
- Cool: the background moves slowly or not at all, nothing redraws per frame except confetti (3 s) and running counters.

### Look

Bold two-colour gradients, one pair per page, heavy rounded system type, white text with at least 4,5 : 1 contrast on the
whole gradient (tested). It is always dark-on-colour, the same in light and dark mode. It has its own look on purpose and
changes no other screen.

### Sharing

A 1080 × 1920 picture of the persona, the top five or the summary, through the system share sheet.
- On it: first name, school year, subjects, numbers. Never: school, teachers, class average, reasons for absences.
- The report card's grades only on the summary, and only after the student switches "A jegyeim is látszódjanak" on.
- The share sheet offers "Kép mentése": without `NSPhotoLibraryAddUsageDescription` iOS kills the app there. No such key was
  found in the project file or `Config/`; package 6 checks the plists and adds it (`project.pbxproj`, this package only).

## 3. Contracts

Package 0 puts these in place with stubs; afterwards each package fills only its own files. A contract that turns out
wrong is changed by the lead, never quietly in a package.

```swift
// Firka/Recap/Recap.swift
struct YearRecap: Equatable {
    struct Score: Equatable { var subject: Subject; var average: Double; var fives: Int }
    struct Streak: Equatable { var length: Int; var from: Date; var to: Date }
    struct Comeback: Equatable { var subject: Subject; var from: Double; var to: Double; var line: [Double] }
    struct Rhythm: Equatable { var weekday: Int; var weekdayFives: Int; var month: Date; var monthGrades: Int }
    struct Pressure: Equatable { var big: Double; var small: Double }
    struct Duel: Equatable { var won: Int; var lost: Int; var best: Subject; var lead: Double }
    struct Missed: Equatable { var lessons: Int; var unexcused: Int; var lates: Int; var lateMinutes: Int }
    struct Final: Equatable { var subject: Subject; var shown: String; var level: Int?; var half: Int? }

    var firstName: String
    var schoolYear: String            // "2026/27"
    var gradeCount: Int
    var counts: [Int]                 // [1-es, …, 5-ös]
    var homeworkCount: Int
    var testCount: Int
    var average: Double?              // as Jegyek shows it (`overallAverage`)
    var top: [Score]                  // at most 5, best first
    var nemesis: Score?
    var streak: Streak?
    var comeback: Comeback?
    var rhythm: Rhythm?
    var pressure: Pressure?
    var duel: Duel?
    var missed: Missed
    var reportCard: [Final]
    var reportAverage: Double?
}

enum RecapPage: String, CaseIterable {
    case intro, numbers, guess, top, streak, comeback, rhythm, pressure, duel, missed, nemesis, reportCard, persona, summary
}
enum RecapEntry: Equatable { case none, unrevealed(Int), ready }

extension YearRecap {
    static func make(_ data: Snapshot, visible: [Grade]) -> YearRecap?   // package 1
    var pages: [RecapPage] { get }                                       // package 1
    static let sample: YearRecap                                         // package 0, debug: every page has data
}
extension RecapEntry { static func state(_ data: Snapshot, hidden: [Grade], now: Date) -> RecapEntry }   // package 1

enum Persona: String, CaseIterable { … }                                 // package 2
extension YearRecap { var persona: Persona { get } }                     // package 2
enum RecapCopy { static func line(_ page: RecapPage, _ r: YearRecap) -> String }   // package 2

/// `waiting`: before its turn; `playing`: animate in; `still`: the final picture at once (sharing, Reduce Motion, tests).
enum RecapMotion { case waiting, playing, still }
/// Every page view: `init(recap: YearRecap, motion: RecapMotion)`; `guess` and `persona` also `answered: () -> Void`.
struct RecapPageView: View { … }     // package 0: the switch over the pages, never edited again
```

```swift
// Firka/OwnMarks.swift, package 0: what the student marks on this phone, kept in UserDefaults like HiddenLessons
@Observable final class OwnMarks {
    enum Goal: Codable, Equatable { case grade(Int), average(Double) }
    static let shared: OwnMarks
    var goals: [String: Goal]        // Subject.id → goal
    var doneHomework: Set<String>    // Homework.id
    var recapOpened: String?         // the school year whose recap was opened
    func clear()                     // called by AppStore.clearAccountData()
}
```

As built, where it says more than the above: the pages are in `Firka/Recap/Pages/`; `RecapKit.swift` has `RecapGradient` (tested),
the fonts, `RecapStage` (a page's one on/off switch) and `RecapCounter`; `RecapPage.asks`; `RecapCopy.guessed(_:_:)`; `summary` also
gets `again: () -> Void`; `RecapPlayer(recap:start:close:)`. The code wins over this file.

Debug hooks, package 0: `FIRKA_DEMO=yearEnd` (the `stats` demo carried on to 18 June 2027, with final grades),
`FIRKA_RECAP=<page>` (opens the story there with `YearRecap.sample`), `FIRKA_RECAP_STILL=1` (no autoplay, `still` pages).

## 4. Packages

Each is one agent, one worktree, one branch. "Owns" is the full list of files it may change; new files
under `Firka/`, `FirkaTests/` and `FirkaUITests/` join the project by themselves, so nobody edits `project.pbxproj` but 6.

| # | Package | Needs | Size |
|---|---|---|---|
| 0 | Recap contracts, stubs, own marks, demo (the lead) | – | M |
| 1 | Recap: the numbers | 0 | M |
| 2 | Recap: persona and jokes | 0 | M |
| 3 | Recap: the story player | 0 | M |
| 4 | Recap: pages 1–5 and 7 | 0 | L |
| 5 | Recap: pages 6 and 8–11 | 0 | L |
| 6 | Recap: pages 12–14, sharing | 0 | L |
| 7 | Homework ticks | 0 | S |
| 8 | Goal planner | 0 | M |
| 9 | Recap: entry points, UI tests, docs (the lead) | 1–8 | M |
| 10 | Writing messages | – | L |
| 11 | Timetable: the running break, the week upright | – | L |
| 12 | First use: tutorial, opening tab | – | M |
| 13 | Calendar export refreshing itself | – | S |
| 14 | Several accounts | 0, 7, 10, 12, 13 | L |

| Wave | At the same time |
|---|---|
| A | 0 (the lead), 10, 11, 12 |
| B | 1, 2, 3, 7, and 13 when one is done |
| C | 4, 5, 6, 8 |
| D | 9 (the lead), 14 |
| E | reviews, fixes, the complete test run |

**At most four at once on this Mac**: builds and the simulator go one at a time anyway, more would only queue and heat it.
The page packages draw `YearRecap.sample` instead of waiting for 1 and 2. Nothing in the app leads to the recap until 9.

### 0. Base

- **Owns:** `Firka/Recap/Recap.swift`, `RecapPageView.swift`, `RecapKit.swift` (gradient pairs, type sizes, the counter),
  one stub file per page and per package below, `Firka/OwnMarks.swift`, `Prefs.swift`, `Demo.swift`, the one line in
  `Store.swift` (`clearAccountData`), the debug hook in `FirkaApp.swift`, `FirkaTests/OwnMarksTests.swift`, `ColorTests.swift`.
- **Tests:** own marks survive a relaunch, are cleared at logout and account switch, and an unreadable save is empty, not a
  crash (in the serialized `Global` suite); white on every gradient pair at both ends and the middle ≥ 4,5.
- **Done when:** `FIRKA_RECAP=intro` shows a stub, the contracts compile as written here, and every stub names its owner.

### 1. Facts

- **Owns:** `Firka/Recap/RecapFacts.swift`, `FirkaTests/RecapFactsTests.swift`.
- **Rules:** the grades that count are `StatsLogic.eligible`. Reuse `average`, `overallAverage`, `runningAverage`,
  `reportCard`, `AbsenceStats` and `WeightedMean`; no second formula for a number another screen shows.
  - `streak`: fives in a row over all subjects, by date, then `recorded`, then id.
  - `comeback`: at least 5 grades; from the lowest running average after the 3rd to the final one.
  - `pressure`: weight ≥ 200% against ≤ 100%. `duel`: only subjects with both averages, and only current class averages.
  - `missed`: absences and latenesses apart; a lateness without minutes adds to `lates`, not to `lateMinutes`.
  - `reportCard`: final text grades too (`level` nil), left out of `reportAverage`.
  - Ties go by KRÉTA's subject order, so the same data always gives the same recap.
- **Tests:** each rule at its limit and just under; empty data, one subject, no class averages, unknown late minutes, text
  finals, an unrevealed grade changing nothing, every `RecapEntry` state with the 7-day rule. Dates: run with `LA=1`.

### 2. Persona and jokes

- **Owns:** `Firka/Recap/RecapPersona.swift`, `RecapCopy.swift`, `FirkaTests/RecapPersonaTests.swift`.
- **Persona:** at least 12, each with a name, an SF Symbol or emoji, two lines of text and one of `RecapKit`'s gradients; the first rule that
  fits wins, the last one always fits. Starting points: *Ötösgyáros* (streak ≥ 8), *A nagy visszatérő* (comeback ≥ 1,0),
  *Témazáró-terminátor*, *Akadémiai negyedóra* (an hour late in all), *Szellemdiák* (many lessons missed), *Túlélő*,
  *Két véglet* (best and worst far apart), *Egytantárgyas zseni*, *Kitűnő gépezet*, *Hétfői csoda*, *Arany középút*.
- **Jokes:** at least three per page and result range, dry and short, informal second person, natural Hungarian. Subject
  names come from the data, with suffixes avoided ("Matematika: …") as they can be anything.
- The pick must stay the same each time it is opened: choose by the numbers, never by `hashValue` or a random number.
- **Tests:** every persona reachable, always exactly one; every page × range has text, no unfilled placeholder, no
  "0 perc késés összesen" said as an achievement; the same recap gives the same lines.
- The report comes with every joke in a table (`JOKES.md` in the scratchpad, not in git), for the owner to strike any.

### 3. Player

- **Owns:** `Firka/Recap/RecapPlayer.swift`, `RecapClock.swift`, `FirkaTests/RecapClockTests.swift`.
- `RecapClock` is plain logic: page, elapsed time, paused, waiting for an answer; what a tick, tap, hold, answer and going
  to the background do. The view only draws it. Everything under "How it behaves" is this package's.
- **Tests:** first and last page edges, hold and release keep the elapsed time, an unanswered page never moves on, the
  background pauses, no autoplay with VoiceOver or Reduce Motion.
- **Look at it** in the simulator with the stub pages, at the largest text too.

### 4. Pages A: `intro`, `numbers`, `guess`, `top`, `streak`, `rhythm`
### 5. Pages B: `comeback`, `pressure`, `duel`, `missed`, `nemesis`

- **Own:** the stub file of each of their pages, nothing else. A helper both need is asked from the lead, for `RecapKit`.
- Each page: one hero number or word, one line from `RecapCopy`, one animation that means something (a count, a race, a
  line, a landing), its final state right in `still`. No page looks like the one before it.
- **Tests:** logic only where there is some (the guess's answer, the line's scaling). Pictures: `still` screenshots of
  every page at normal and largest text, looked at before reporting.

### 6. Finale: `reportCard`, `persona`, `summary` and sharing

- **Owns:** those three stub files, `Firka/Recap/RecapShare.swift`, `FirkaTests/RecapShareTests.swift`, the photo
  permission in `project.pbxproj`.
- The flip and confetti play once; the haptic is `RevealFeel.success`. Pictures by `ImageRenderer` from `still` views.
- **Tests:** the picture is 1080 × 1920; what goes on it (`RecapShare.content`) has no school, teacher or class average,
  and grades only with the switch on; 20 subjects with long names still fit.

### 7. Homework ticks

- **Owns:** `HomeworkRow` in `Rows.swift`, `HomeworkList` in `MoreView.swift`, `HomeworkDetail` and `LessonDetail`'s homework
  part in `DetailViews.swift`, `openHomework` in `ScreenLogic.swift`, its two calls in `HomeView.swift`,
  their unit tests in `ScreenLogicTests.swift`, the UI test in `FirkaUITests+Home.swift`.
- Done = KRÉTA's `done` or the student's tick, by one function everywhere. A swipe on the row and a button on the page tick
  it and take it back; KRÉTA's own can't be taken back. Done ones leave Home and fold into "Kész" on the list.
- Say once, on the page: "Csak ezen a telefonon jelölöd késznek, a tanárod nem látja."
- Ticks of homework no longer in a **successful** download are dropped; a failed download drops nothing.
- **Tests:** the shared rule, Home's list, the sections, dropping; UI: `testHomeworkTick`.

### 8. Goal planner

- **Owns:** `Firka/GoalPlanner.swift`, `SubjectView` in `GradesView.swift`, `FirkaTests/GoalPlannerTests.swift`, its UI test in
  `FirkaUITests+Grades.swift`.
- `func needed(_ grade: Int, weight: Int, toReach target: Double) -> Int?` on `[Grade]`, with `WeightedMean`: 0 when it is
  reached, nil when that grade can't do it or it takes more than 20.
- Its own section after "Mi lenne, ha…", using the weight picked there. The target: a grade 2–5 by the student's own
  rounding limits, or an average in steps of 0,05. One row per useful grade: "3 db 5-ös", "7 db 4-es".
- A grade goal follows a changed rounding limit. Reached: said so. Unrevealed grades don't count. Not at a university.
- **Tests:** exact limits (4,50 reached is reached), 50% and 300% weights, a target of 5,00 after a 4, no grades yet, a
  changed rounding; UI: `testGoalPlanner`.

### 9. Join

- **Owns:** the recap's card in `HomeView.swift`, its button in the Bizonyítvány view (`GradesView.swift`),
  `FirkaUITests/FirkaUITests+Recap.swift`, `ui-smoke.txt`, README (both languages) and AGENTS.md's test table.
- Starts when 1–8 are merged. Swaps the sample for `YearRecap.make`, once per opening and off the main list's redraw.
- **UI tests:** `testYearRecap` (card → every page → persona flip → summary → closed, card gone, still in Bizonyítvány) and
  `testRecapWaitsForReveals`.
- Looks at the whole story once with `FIRKA_DEMO=yearEnd`, and gives the owner a screen recording.

### 10. Writing messages

- **Owns:** `MessagesView.swift`, `Messages.swift`, new `Firka/MessageCompose.swift`; the sending parts of `School.swift`
  (`SchoolProvider`), `KretaProvider.swift`, `Kreta.swift` (a POST beside `response`) and `KretaModels.swift`;
  `FirkaTests/MessageComposeTests.swift`, the UI test in `FirkaUITests+Messages.swift`. Not the inbox's own behaviour.
- **What:** "Új üzenet" on the messages list and "Válasz" on a teacher's message; recipients with search; subject, text;
  sent ones under "Elküldött". A draft survives leaving the page, until it is sent or thrown away. No attachments.
- **KRÉTA's side** (host and headers as `Kreta.messaging` has them; checked by nobody on Firka's side yet):
  - `GET /adatszotarak/cimzetttipusok`: `azonosito`, `kod`, `leiras`, `nev`, `rovidNev`; a student may write to `TANAR` and
    `IGAZGATOSAG`. `GET /kreta/alkalmazottak/tanar` and `…/igazgatosag`: `kretaAzonosito`, `nev`.
  - `POST /kommunikacio/uzenetek`, `Content-Type: application/json`, `X-Uzenet-Lokalizacio: hu-HU`. Body: `cimzettLista`
    (`azonosito` and `kretaAzonosito` both the recipient's id, `nev`, `tipus` as above), `csatolmanyok: []`, `azonosito` (any
    number), `feladoNev`, `feladoTitulus` (`Diák`, a parent `Szülő`), `kuldesDatum` (ISO 8601), `targy`, `szoveg`.
  - An answer with `hibakod` = `UzenetKuldesEngedelyRule`: the school doesn't let students write.
  - `GET /kommunikacio/postaladaelemek/elkuldott`: the sent ones, shaped as the inbox's.
- **A message can't be taken back**, so: it is sent only by the button, once (disabled while sending), after a page that names
  the recipients when there is more than one. **Never sent again by itself**: a timeout or a lost connection says "Lehet, hogy
  elment. Nézd meg az elküldöttek között, mielőtt újra elküldöd.", and the draft stays. Only a 401 turned away before is retried.
- Logging out or changing account meanwhile drops drafts and never sends under the other account.
- **Tests:** only against `Stub.swift`: the exact body, the refusal, a timeout, a double tap, a 401 then success (sent once), an
  unreadable answer, parent and student. UI: writing and sending in the demo, which sends nothing.
- The first real message is the owner's to send, to a teacher who knows about it. Until then the README says "még nem ellenőrzött".

### 11. Timetable

- **Owns:** `TimetableView.swift`, `DayGrid.swift`, new `Firka/WeekPortrait.swift`, `FirkaTests/DayGridTests.swift`, the UI tests in
  `FirkaUITests+Timetable.swift`. `WeekLandscape.swift` only to share a piece of it.
- **The running break:** between the two lessons around now, a quiet row "Szünet · még 6 perc" in today's list. Only then; a free
  period only on the evidence Home uses (`FreePeriod`). No other break is listed and no lesson row changes.
- **The week upright:** a third choice beside Hét and Hónap, or a button, whichever keeps the bar uncrowded at every text size:
  Monday to Friday on one screen (a working Saturday too), short subject and room, cancelled, substituted and test marks as the
  landscape week has them, a tap opens the lesson. At accessibility text sizes it isn't offered. Swiping changes the week.
- The owner likes the day list as it is: nothing else in it moves.
- **Tests:** the row at a break's first and last minute, a cancelled lesson beside it, hidden lessons, a holiday; the grid with
  overlaps and seven lessons; the UI tests of the week, the month and the landscape still pass. `LA=1`.

### 12. First use

- **Owns:** new `Firka/Tutorial.swift`, `FirkaApp.swift` (`MainTabs`), `SettingsView.swift`, `AppTab.swift`, their tests, one UI test in
  `FirkaUITests+Settings.swift`; its two keys in `Prefs.swift`.
- **Tutorial:** after the very first login, five pages at most, each one thing worth knowing: what Home shows, surprise grades (tap to
  reveal), hiding a lesson that isn't held (swipe), widgets and the lock screen, notifications. "Kihagyás" on every page. Shown once
  per installation, never to someone already logged in when the update comes, and again from Beállítások.
- It comes before the notification permission is asked, so the question makes sense. University accounts get only the pages
  that are true for them.
- **Opening tab:** Beállítások, "Kezdő fül", Kezdőlap by default. A tapped notification or widget still wins.
- **Tests:** who sees it and when, the pages per account kind, the opening tab against a link; in demo mode it stays away unless
  asked (`FIRKA_TUTORIAL=1`), or every other UI test would meet it.

### 13. Calendar export refreshing itself

- **Owns:** `CalendarExport.swift`, `CalendarSection.swift`, `CalendarExportTests.swift`; one line in `Store.swift` after a good sync.
- Only while the export is on and has access: after a successful foreground sync whose lessons changed, at most once an hour,
  quietly. It uses the refresh that is there, with all its guards; failures show in its section, never as an alert.
- The section's text and the README stop saying that it is refreshed by hand.

### 14. Several accounts

- **Owns:** new `Firka/Accounts.swift`, `Store.swift`, `Snapshot.swift`, `Kreta.swift`'s `Token`, `Neptun.swift`'s session storage,
  `Keychain.swift`, `Background.swift`, `LoginView.swift`, `MoreView.swift`, new `FirkaTests/AccountsTests.swift`, the account tests.
- **One account is active; the others are parked.** Everything that is there today goes on knowing a single account. Switching
  parks the active one whole (login, snapshot, and its own settings: seen grades, hidden lessons, renames, own marks, server
  push, calendar) and brings the other one back. Only the active one syncs, notifies and feeds the widget and Live Activity.
- **The danger is one student's data under another's name.** The switch is written down before it starts and finished or undone
  at the next launch; a write that fails leaves the active account as it was; work begun under one account ends with it
  (`AppStore.account`); a renewed token always lands with its own account.
- Accounts are listed at the top of Egyebek: name and school, a tap switches, "Fiók hozzáadása", and logging out one of them.
  KRÉTA and Neptun may be mixed. Logging out the active one brings the next parked one forward.
- A parked login may have expired: its cached data opens, with the usual expired-login page.
- **The login page filled in:** for a known KRÉTA account, user name and school are put into KRÉTA's own page, by a script that runs
  on `idp.e-kreta.hu` only; the password never. If the page has changed, it simply stays empty.
- **An update keeps** the login and everything on the phone of someone who has one account.
- **Tests:** a switch interrupted at each step, every setting staying with its own account, failed Keychain and disk writes, a sync
  and a background refresh crossing a switch, an expired parked login, updating from today's storage, logging out each way.

## 5. Running it

**One branch, one pull request.** Every package branches from `build-all` and is brought back onto it by the lead, one at a time;
the lead alone pushes and keeps the draft pull request to `ios`. Nothing reaches `ios` before the owner says so, once, at the end.

**An agent** commits on its own branch in small steps and reports in at most ten lines: what changed, tests passed / failed /
skipped, what it could not check. It changes only what it owns; one line elsewhere, if unavoidable, is named in the report. What it
needs from another package it asks the lead. It starts no agents, pushes nothing and opens no pull request.

**The simulator** is the bottleneck: write and build in parallel, then queue once with every selected test, in the background
(`SIM_WAIT=3600 ONLY="RecapFactsTests" LA=1 scripts/test.sh`). Screenshots in one turn under `scripts/with-simulator.sh`. BUSY
(exit 5) is no failure.

**Review:** Codex once per group, on the merged branch: accounts; messages; the recap; the rest. Then one verification of the fixes.
Worth its time: one account's data shown to another, a message sent twice or by the wrong account, an unrevealed grade leaking,
wrong numbers against Jegyek and Statisztikák, what a shared picture gives away, crashes on thin data.

**Finished** when the reviews are closed and the complete `scripts/test.sh` has passed on the branch after its last rebase onto `ios`.

**Only the owner can check:** the first real message, two real accounts, year-end grades in June 2027.

## 6. Left out

Live Activity through breaks (needs a paid developer account), a demo button for everyone (App Store work, `APP_STORE_PLAN.md`
B6), notes and to-dos (the phone's own apps do it better), shared themes and news (need a public server), own grade colours.
