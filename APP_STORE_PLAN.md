# App Store readiness

Audit of the Release configuration against Apple's App Review Guidelines and App Privacy documentation, as read on
2026-12-06; source references and the data map rechecked against the code on 2026-12-19 (no guideline re-read). The owner's own path (personal signing via `Config/Local.xcconfig`, `scripts/renew-on-iphone.sh`, the
optional ntfy server) stays as it is: none of it is in a public build (`PUSH_SERVER` is empty in `Config/Base.xcconfig`).

**Verified** = checked in the repo or a clean Release build. **Open** = needs someone's answer, access or permission.

## 1. Blockers

| # | Requirement (guideline) | Status | Evidence | Smallest step |
|---|---|---|---|---|
| B1 | Rights to the code: CC BY-NC-SA 4.0 forbids "Effective Technological Measures" that restrict recipients (§2(a)(5)(c)); App Store distribution adds FairPlay and Apple's EULA. Free distribution alone doesn't settle NonCommercial or ShareAlike either. (5.2.1) | **Open** | `LICENSE.txt` lines 120–127 (NonCommercial), 200–205 (no downstream restrictions), 224 (trademarks not licensed) | Written permission from QwIT Development (the Licensor) to distribute this adaptation on the App Store, or a relicense from them |
| B2 | Name and icon: "Firka" and its logo are QwIT's; another developer's icon or name needs their approval (4.1(c), 2.3.9, 5.2.1) | **Open** | `Firka/Assets.xcassets/AppIcon.appiconset/icon.png` = `Logo.imageset/logo.png` (same 176 793 bytes), added in `d91c3a6` "A SwiftUI port of QwIT Development's Firka"; `CFBundleDisplayName` Firka | Same letter as B1 covering name and icon, or a new name and own icon |
| B3 | Permission to access KRÉTA (5.2.2: "Authorization must be provided upon request"). The app signs in as the official eKRÉTA iOS app | **Open** | `enum Kreta` in `Firka/Kreta.swift` (`clientId` `kreta-ellenorzo-student-mobile-ios`, `userAgent` `eKretaStudent/…`, `apiKey`); same in `server/push/poll.mjs` (`KRETA`) | Written authorization from eKRÉTA Informatikai Zrt., ideally with its own client id; the app can't be submitted without being able to show it |
| B4 | Neptun: each university's Neptun terms (5.2.2), and the feature is unverified | **Open** (decided 2026-12-07: Neptun stays in the public build, a multi-purpose app) | Login offers it to everyone: `Firka/LoginView.swift`, its text "Nem hivatalos KRÉTA- és Neptun-kliens…" and its button `loginNeptun`; `NEPTUN_PLAN.md` | Verify each row of the support table in `NEPTUN_PLAN.md` with an authorized account before submission (guideline 2.2 rejects beta features); check the universities' terms |
| B5 | Privacy policy link in App Store Connect **and inside the app** (5.1.1(i)) | **Verified missing** | the Névjegy section of `Firka/SettingsView.swift` has the original Firka link and the license, no policy | Host a policy (draft in §4), add "Adatvédelem" link to Névjegy |
| B6 | A way for App Review to sign in (2.1(a)): a demo account, or a built-in demo mode only "with prior approval by Apple" | **Verified missing** | Demo is `#if DEBUG` only (`LoginView.swift`, "Demó mód"); the clean Release binary contains no `FIRKA_`, `Demó` or demo data strings | Either an authorized KRÉTA test account (from eKRÉTA, via B3) or ask Apple to approve a Release demo mode that shows every feature; build the latter only after Apple's yes |
| B7 | A paid developer account, bundle id and team that are the public app's | **Open** | `Config/Base.xcconfig` `APP_ID = hu.firkaios.app`; team only in the owner's `Local.xcconfig` | Owner registers the id (and `group.<id>`, `<id>.refresh`) under the publishing account |

Not blockers (checked): no account is created in the app, so 5.1.1(v) account deletion doesn't apply (sign out deletes
everything, §3); 4.8 login services: exempt as an education app with an existing school account; notifications are
optional and nothing requires them (5.1.2(i)); `ITSAppUsesNonExemptEncryption` false (HTTPS only); `PrivacyInfo.xcprivacy`
declares UserDefaults reason CA92.1, the only required-reason API used.

## 2. App issues (reliability, accessibility)

| # | Issue | Status | Evidence / impact | Fix |
|---|---|---|---|---|
| A1 | Chart readout covered the y-axis "5" at the line's end | **Fixed** | `AverageChart.readoutX` clamped to the overlay, not the plot; `ChartReadoutTests` (3) failed before, pass now; `testChartReadoutReadable` large-text screenshots checked | Clamped to the plot frame |
| A2 | Friday evening, next week not loaded: Home listed Friday's finished lessons as "Mai órák" while the timetable opened Monday | **Fixed** | `HomeLogic.today` fell back to today; `ScreenLogicTests/fridayEvening` failed before, passes now. Home shows "Az órarend egy részét még nem sikerült letölteni" with Újrapróbálás instead | No lessons listed when the next school day isn't loaded |
| A3 | Logins survived deleting the app (Keychain outlives it), so a reinstall was signed in | **Fixed** | `Global/Reinstall` tests (2); `Store.forgetLoginsAfterReinstall` drops them on a fresh install, keeps them on an update | — |
| A4 | Large text: the chart's y-axis labels 1–5 overlapped each other and the x-axis dates ran together | **Fixed** | `ChartReadoutTests.largeTextAxis`; `testChartReadoutReadable` "nagy betű" screenshots | At accessibility sizes the labels keep their size and fewer are shown (1, 3, 5; about two dates) |
| A5 | Notifications without the server depend on iOS background refresh: iOS chooses when, none after force-quit, fewer in Low Power Mode | **Verified** (platform behaviour) | `BGAppRefreshTask` only (`Firka/Background.swift`, `UIBackgroundModes` fetch) | Say so next to the notification toggles and in the listing; don't promise instant notifications |
| A6 | Logs printed full error descriptions as `.public`; a `URLError` carries the school's URL and dates | **Fixed** | `LogSummaryTests` (a synthetic `URLError` with a school URL); every logged error goes through `logSummary` | Kind, code and HTTP status stay public; ids and paths private |
| A7 | Privacy manifest comment said data goes "only between the phone and KRÉTA" | **Fixed** | the first comment in `Firka/PrivacyInfo.xcprivacy` (Neptun and the owner's server exist) | Reword the comment |
| A8 | Whether the widget extension needs its own privacy manifest | **Open** | The widget uses no required-reason APIs (grep: no UserDefaults or file timestamp calls in `FirkaWidget/`, `Shared/`) | Check the App Store Connect upload's warnings at the first TestFlight build |

## 3. Data map

Traced in code on 2026-12-07, extended on 2026-12-19 (public build: `PUSH_SERVER` empty, so no owner server; the
owner's build adds the push server described below).

**Outbound:** only to the school system the user signs in to. KRÉTA: `idp.e-kreta.hu` (login, token renewal),
`<institute>.e-kreta.hu` (data), `eugyintezes.e-kreta.hu` (teacher messages, attachments), `mobil.e-kreta.hu` (the
login's redirect page). Neptun: the university's own web and API hosts (`Institution.discover`). Nothing goes to the
developer. The owner's build can add its push server (`ServerPush`: KRÉTA account id, notification settings,
renames, hidden lessons); the public build has none.

| Data | Where (code) | Survives |
|---|---|---|
| KRÉTA token / Neptun session; the parked accounts' logins with their name and school | Keychain, `AfterFirstUnlockThisDeviceOnly` (`Keychain.swift`) | logout deletes it; a fresh install forgets a deleted copy's (`forgetLoginsAfterReinstall`) |
| Parked accounts' data and settings | `Application Support/accounts/<id>` in the app's container, protected as the snapshot (`Accounts.swift`) | that account's logout deletes it; back in place when it's switched to |
| Timetable (this and next week), grades, absences, homework, tests, messages, notes | `snapshot-v2.json` in the App Group container (`Snapshot.file`), protected until first unlock | offline use and failed refreshes (each failed part keeps its last value); same-account re-login keeps it; logout deletes it, another account moves it to the parked ones |
| Widget file | `widget.json` in the App Group (`Snapshot.writeWidgetData`): every cached lesson of both weeks (subject as renamed, room, times, number, cancelled, substituted), the weeks loaded and when; no grades, teachers, hidden lessons or messages; a failed rewrite removes the old file rather than keep what may be hidden by now | rewritten on every save; deleted on logout |
| Live Activity | built from the widget lessons, filtered to today (`LessonLive.syncNow`) | ended on logout |
| Apple Calendar export (opt-in) | a calendar named "Firka – Órarend" in the account the user picks (it may sync through iCloud): subject, start, end, room for the current week and the next three, written on a tap and then by itself after a sync that changed them (`CalendarExport`) | **survives logout and app deletion** until removed in the app (its events) or in the Calendar app (the calendar) |
| Personalization | UserDefaults: appearance, accent (original or a custom colour), Home layout and folding | stays on the device across accounts; reset in Személyre szabás |
| Attachments opened | `Caches/attachments` | logout or another account deletes them; iOS may purge |
| Renames, hidden lessons, goals, ticked homework, seen grades, account marker, settings | UserDefaults | the account's own (`Accounts.keys`): logout deletes them, another account parks them; display and notification settings stay on the device |
| Local notifications | text on the lock screen: subject names, grade values (not with surprise grades on), message titles | delivered ones removed on logout or another account |
| Logs | OSLog on the device: operation, error kind and HTTP status (`logSummary`); message and term ids, request paths private | iOS's own retention |

Deleting the app removes the App Group container, caches and settings; the Keychain item stays until the next
install's first launch forgets it.

Grade hiding ("meglepetés"): checked on every surface: lists use `visibleGrades`, notifications omit the value, the
widget and Live Activity show no grades.

Proposed App Privacy answer: **Data Not Collected** (Apple: data processed only on device, or sent to a third-party
service the user signs in to without the developer having access, isn't "collected"). Confirm when B3 is settled: if
eKRÉTA requires anything to go through a developer server, this changes.

## 4. Privacy policy draft (Hungarian, to host)

> **Adatvédelem.** A Firka nem gyűjt adatot: nincs saját szervere, nincs analitika, reklám vagy követés.
> Bejelentkezéskor a telefon közvetlenül az iskolád KRÉTA-rendszerével (egyetemnél a Neptunnal) kommunikál; a
> belépési adatok a telefon kulcskarikájában, az órarend, jegyek, hiányzások, üzenetek a telefonon tárolódnak.
> Kijelentkezéskor ezeket az alkalmazás törli. Az alkalmazás törlésekor a tárolt adatok törlődnek, a belépés pedig
> az újratelepítéskor. Értesítéseket a telefon maga készít, ha engedélyezed. Ha bekapcsolod az órarend exportját az
> Apple Naptárba, az órák (tantárgy, időpont, terem) a választott naptárfiókba kerülnek, és ott kijelentkezés után is
> megmaradnak, amíg az alkalmazásban vagy a Naptár appban nem törlöd őket. Kérdés: <kapcsolat>.

## 5. Checks that need access or permission

- **Rights holders:** QwIT Development (B1, B2), eKRÉTA Informatikai Zrt. (B3, B6 test account), universities (B4).
- **App Store Connect / paid account:** bundle ids (B7), upload validation (A8), demo-mode approval request (B6).
- **Physical device:** background refresh timing and notifications over a school week (A5), Live Activity.
- **Real accounts:** KRÉTA sign-in and sync on a Release build, Neptun at each university.
