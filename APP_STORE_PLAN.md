# App Store readiness

Audit of the Release configuration against Apple's App Review Guidelines and App Privacy documentation, as read on
2026-12-06. The owner's own path (personal signing via `Config/Local.xcconfig`, `scripts/renew-on-iphone.sh`, the
optional ntfy server) stays as it is: none of it is in a public build (`PUSH_SERVER` is empty in `Config/Base.xcconfig`).

**Verified** = checked in the repo or a clean Release build. **Open** = needs someone's answer, access or permission.

## 1. Blockers

| # | Requirement (guideline) | Status | Evidence | Smallest step |
|---|---|---|---|---|
| B1 | Rights to the code: CC BY-NC-SA 4.0 forbids "Effective Technological Measures" that restrict recipients (§2(a)(5)(c)); App Store distribution adds FairPlay and Apple's EULA. Free distribution alone doesn't settle NonCommercial or ShareAlike either. (5.2.1) | **Open** | `LICENSE.txt` lines 120–127 (NonCommercial), 200–205 (no downstream restrictions), 224 (trademarks not licensed) | Written permission from QwIT Development (the Licensor) to distribute this adaptation on the App Store, or a relicense from them |
| B2 | Name and icon: "Firka" and its logo are QwIT's; another developer's icon or name needs their approval (4.1(c), 2.3.9, 5.2.1) | **Open** | `Firka/Assets.xcassets/AppIcon.appiconset/icon.png` = `Logo.imageset/logo.png` (same 176 793 bytes), added in `d91c3a6` "A SwiftUI port of QwIT Development's Firka"; `CFBundleDisplayName` Firka | Same letter as B1 covering name and icon, or a new name and own icon |
| B3 | Permission to access KRÉTA (5.2.2: "Authorization must be provided upon request"). The app signs in as the official eKRÉTA iOS app | **Open** | `Firka/Kreta.swift:83-86` (`clientId` `kreta-ellenorzo-student-mobile-ios`, `userAgent` `eKretaStudent/…`, `apiKey`), `:317`; same in `server/push/poll.mjs:29-31` | Written authorization from eKRÉTA Informatikai Zrt., ideally with its own client id; the app can't be submitted without being able to show it |
| B4 | Neptun: each university's Neptun terms (5.2.2), and the feature is unverified | **Open** (decided 2026-12-07: Neptun stays in the public build, a multi-purpose app) | Login offers it to everyone: `Firka/LoginView.swift:20` "Nem hivatalos KRÉTA- és Neptun-kliens…", `:36-39` button `loginNeptun`; `NEPTUN_PLAN.md` | Verify it on real accounts before submission; check the universities' terms; describe it in the listing only once verified |
| B5 | Privacy policy link in App Store Connect **and inside the app** (5.1.1(i)) | **Verified missing** | `Firka/SettingsView.swift:141-145` Névjegy has the original Firka link and the license, no policy | Host a policy (draft in §4), add "Adatvédelem" link to Névjegy |
| B6 | A way for App Review to sign in (2.1(a)): a demo account, or a built-in demo mode only "with prior approval by Apple" | **Verified missing** | Demo is `#if DEBUG` only (`LoginView.swift:43-44`); the clean Release binary contains no `FIRKA_`, `Demó` or demo data strings | Either an authorized KRÉTA test account (from eKRÉTA, via B3) or ask Apple to approve a Release demo mode that shows every feature; build the latter only after Apple's yes |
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
| A4 | Large text: the chart's y-axis labels 1–5 overlap each other and the x-axis dates run together | **Verified**, not fixed | `testChartReadoutReadable` "nagy betű" screenshots | Cap the axis labels' Dynamic Type size (e.g. `.dynamicTypeSize(...DynamicTypeSize.xxLarge)`) or fewer labels at large sizes |
| A5 | Notifications without the server depend on iOS background refresh: iOS chooses when, none after force-quit, fewer in Low Power Mode | **Verified** (platform behaviour) | `BGAppRefreshTask` only (`Firka/Background.swift`, `UIBackgroundModes` fetch) | Say so next to the notification toggles and in the listing; don't promise instant notifications |
| A6 | Logs mark errors `privacy: .public` (21 places); a `URLError` can carry the school subdomain and dates | **Verified**, minor | `grep "privacy: .public" Firka/*.swift` | Make error text `.private` except in DEBUG; stays on device either way |
| A7 | Privacy manifest comment said data goes "only between the phone and KRÉTA" | **Fixed** | `Firka/PrivacyInfo.xcprivacy:5` (Neptun and the owner's server exist) | Reword the comment |
| A8 | Whether the widget extension needs its own privacy manifest | **Open** | The widget uses no required-reason APIs (grep: no UserDefaults or file timestamp calls in `FirkaWidget/`, `Shared/`) | Check the App Store Connect upload's warnings at the first TestFlight build |

## 3. Data map

All of it stays on the phone, between the phone and the school's KRÉTA (`<institute>.e-kreta.hu`, `idp.e-kreta.hu`),
or for university accounts the Neptun server. Nothing reaches the developer in a public build.

| Data | Where | Kept until |
|---|---|---|
| KRÉTA / Neptun tokens | Keychain, this device only | Sign out, or a fresh install (A3) |
| Timetable, grades, absences, homework, tests, messages, notes | `Application Support` snapshot; widget file in the App Group (today's lessons only, no grades) | Sign out (`clearAccountData`) |
| Attachments opened | cache folder | Sign out / iOS cache purge |
| Renames, hidden lessons, seen grades, settings | UserDefaults | Renames/hidden/seen: sign out; display preferences stay on the device |
| Notifications, Live Activity | local, generated on the phone | Removed on sign out |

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
> az újratelepítéskor. Értesítéseket a telefon
> maga készít, ha engedélyezed. Kérdés: <kapcsolat>.

## 5. Checks that need access or permission

- **Rights holders:** QwIT Development (B1, B2), eKRÉTA Informatikai Zrt. (B3, B6 test account), universities (B4).
- **App Store Connect / paid account:** bundle ids (B7), upload validation (A8), demo-mode approval request (B6).
- **Physical device:** background refresh timing and notifications over a school week (A5), Live Activity.
- **Real accounts:** KRÉTA sign-in and sync on a Release build, Neptun at each university.
