# Firka iOS-re

| <sub>HU</sub> [Magyar](README.md) | <sub>EN</sub> [English](README_en.md) |
|-----------------------------------|---------------------------------------|

A [Firka](https://github.com/QwIT-Development/firka), a QwIT Development nem hivatalos KRÉTA-kliense, újraírva natív SwiftUI-ban, iPhone-ra.

> **Nem hivatalos, saját átirat.** Ezt az iOS-változatot nem a QwIT Development vagy a Firka csapata készíti, tartja karban vagy támogatja, és nem az App Store-ból terjed. A hibáit kérlek, ne a Firka projektnek jelentsd. Az eredeti alkalmazásért, a dizájnért és a KRÉTA-kutatásért minden elismerés a QwIT Developmentet illeti.

**Licenc:** CC BY-NC-SA 4.0, ugyanaz, mint az eredetié (lásd `LICENSE.txt`). Nem adhatod el, és a módosításaidat ugyanezzel a licenccel, a QwIT Development feltüntetésével kell megosztanod. A projekt nem áll kapcsolatban az eKRÉTA Informatikai Zrt.-vel.

## Képernyőképek

Demó adatokkal (debug buildben: Demó mód a bejelentkező képernyőn, vagy `FIRKA_DEMO=1`), iPhone 11 Pro Maxon.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Kezdőlap: meglepetésjegyek, a következő óra, a mai órák">
  <img src="docs/screenshots/timetable.png" width="200" alt="Órarend: egy nap a héten">
  <img src="docs/screenshots/grades.png" width="200" alt="Jegyek: összesített átlag, osztályátlag, eloszlás, grafikon">
  <img src="docs/screenshots/subject.png" width="200" alt="Egy tantárgy: átlag, várható jegy, grafikon, „Mi lenne, ha…”">
</p>
<p>
  <img src="docs/screenshots/absences.png" width="200" alt="Hiányzások: számlálók, szűrő, napok szerint">
  <img src="docs/screenshots/messages.png" width="200" alt="Üzenetek: faliújság, tanári üzenetek (az olvasatlan jelölve), feljegyzések">
  <img src="docs/screenshots/home-dark.png" width="200" alt="Kezdőlap sötét módban">
</p>

### Egyetem (Neptun)

Valódi egyetemi fiókkal még nincs kipróbálva; hogy mi mennyire ellenőrzött, a `NEPTUN_PLAN.md` elején lévő táblázat mutatja. A vizsgák és az üzenetek teljes szövege még nem jön át a Neptunból, ezt az app is jelzi. A lenti képek demó adatokkal készültek (`FIRKA_DEMO=neptun`): a vizsgák csak a demóban látszanak.

<p>
  <img src="docs/screenshots/neptun-login.png" width="200" alt="Bejelentkezés: KRÉTA (középiskola) vagy Egyetem (Neptun)">
  <img src="docs/screenshots/neptun-picker.png" width="200" alt="Egyetem választása: ellenőrzött lista kereséssel, vagy a Neptun címének megadása">
  <img src="docs/screenshots/neptun-grades.png" width="200" alt="Jegyek: súlyozott átlag, kreditindex, korrigált kreditindex, kreditek, félévválasztó, tárgyak">
</p>
<p>
  <img src="docs/screenshots/neptun-exams.png" width="200" alt="Vizsgák: közelgő és korábbi vizsgák eredménnyel">
  <img src="docs/screenshots/neptun-timetable.png" width="200" alt="Órarend: egy egyetemi nap órái">
</p>

## Mit tud?

- KRÉTA-bejelentkezés (a hivatalos OAuth-oldalon, automatikus tokenmegújítással)
- Kezdőlap: a mostani vagy a következő óra visszaszámlálással, a mai órák, a közelgő számonkérések, házik és a legutóbbi jegyek
- Órarend: heti és napi nézet, a napok között húzással lapozhatsz; az elmaradt óra piros, a helyettesítés narancs
- Jegyek: összesített és tantárgyankénti átlag, átlaggrafikon az idő függvényében, jegyeloszlás, „Mi lenne, ha…” kalkulátor
- Hiányzások: igazolt, igazolatlan és igazolandó hiányzások, plusz a késések percben
- Házi feladatok, számonkérések, faliújság, tanári feljegyzések és tanári üzenetek (KRÉTA postaláda), a mellékleteket meg is nyithatod és megoszthatod
- Havi órarend pöttyökkel az órákhoz, számonkérésekhez, változásokhoz és iskolai eseményekhez
- Tantárgyak és tanárok átnevezése (Egyebek › Tantárgyak, tanárok átnevezése); az új név mindenhol megjelenik, a widgetben és az értesítésekben is
- A KRÉTA-ban szereplő, de meg nem tartott órák elrejtése (húzd balra az órát): csak azt az egyet, minden héten, vagy az egész tantárgyat. Az elrejtett óra mindenhonnan eltűnik; az Egyebek › Elrejtett órák alatt találod
- Bizonyítvány nézet (amint van félévi vagy év végi jegy): félévi és év végi jegyek tantárgyanként, és a várható jegy ott, ahol még nincs
- Állítható kerekítési határok, várható tantárgyi jegyek és várható bizonyítványátlag
- Osztályátlag tantárgyanként és összesítve, a grafikonokon szaggatott vonalként is
- Meglepetésjegyek: az új jegyek „?”-ként várnak a kezdőlapon; egy koppintás felfedi, és megmutatja, mit tett a tantárgy átlagával.
- Értesítések új jegyről, elmaradt óráról, helyettesítésről, házi feladatról, számonkérésről, hiányzásról és üzenetről (háttérfrissítéssel, vagyis az időzítést az iOS dönti el; KRÉTA-fióknál a saját szerverről perceken belül is: [`server/README.md`](server/README.md))
- Egyetemek a Neptun Weben (a listából vagy cím alapján): kreditek és kreditindexek, félévválasztó, órarend és üzenetek; valódi adatokon még nincs kipróbálva (lásd fent: Egyetem (Neptun))
- Widget a kezdőképernyőre és a zárolási képernyőre a következő órával
- Live Activity tanítási napokon: a mostani vagy következő óra visszaszámlálással a zárolási képernyőn, és óránként egy magától telő sáv (a Beállításokban ki-be kapcsolható)
- Internet nélkül is működik a legutóbb letöltött adatokkal

## Telepítés iPhone-ra ingyenes Apple ID-vel

Kell hozzá egy Mac Xcode-dal, egy USB-kábel és egy legalább iOS 18-as iPhone.

1. Nyisd meg a `Firka.xcodeproj`-ot Xcode-ban.
2. Menj az **Xcode → Settings → Accounts** pontra, kattints a **+** gombra, és add hozzá az Apple ID-det.
3. Hozd létre a `Config/Local.xcconfig` fájlt (ez nem kerül gitbe) a saját bundle id-ddel és csapatoddal:
   ```
   APP_ID = hu.yourname.firka
   DEVELOPMENT_TEAM = ABCDE12345
   ```
   A csapatazonosítót Xcode-ban a **Settings → Accounts → az Apple ID-d** alatt találod (Personal Team). Az `APP_ID`-nek egyedinek kell lennie; ebből lesz a widget bundle id-ja és az App Group is. A csapatot ne az Xcode Signing fülén válaszd ki: az a közös projektfájlba írná bele.
4. Zárd be és nyisd meg újra a projektet, hogy az Xcode beolvassa a fájlt.
5. Csatlakoztasd az iPhone-t kábellel, oldd fel, és koppints rajta a **Megbízom** gombra. Az Xcode ablak tetején válaszd ki az iPhone-t futtatási célnak.
6. Az iPhone-on kapcsold be a **Beállítások → Adatvédelem és biztonság → Fejlesztői mód** opciót. Ez az 5. lépés után jelenik meg. A telefon újraindul; erősítsd meg a **Bekapcsolás** gombbal.
7. Nyomd meg Xcode-ban a **Run** gombot (⌘R). Az első telepítés megállhat egy „nem megbízható fejlesztő” üzenettel: ilyenkor az iPhone-on menj a **Beállítások → Általános → VPN és eszközkezelés** pontra, koppints az Apple ID-dre, majd a **Megbízom** gombra. Nyomd meg újra a Run gombot.
8. Nyisd meg a Firkát, jelentkezz be, és engedélyezd az értesítéseket. A widgetet a kezdőképernyőről adhatod hozzá: nyomj hosszan egy üres helyre → **Szerkesztés** → **Widget hozzáadása** → Firka.

**Az ingyenes Apple ID korlátai:** az app **7 nap** után nem indul el. Ilyenkor csatlakoztasd a telefont, és nyomd meg újra a Run gombot; a bejelentkezés és az adatok megmaradnak. Ingyenes fiókkal egyszerre legfeljebb 3 saját app lehet a telefonon. Az App Group (ez kell a widgethez) és a háttérfrissítés ingyenes fiókkal is működik.

### Automatikus heti megújítás

A `scripts/renew-on-iphone.sh` újraaláírja és újratelepíti az appot, mielőtt letelne a 7 nap. Naponta 9:00-kor és 19:00-kor fut, és addig nem csinál semmit, amíg 3 napnál több van hátra. Másold a `scripts/renew.local.example.sh` fájlt `scripts/renew.local.sh` néven, és írd bele az iPhone-od azonosítóját (egy második appot is életben tarthat). Utána egyszer telepítsd az ütemezést:

```bash
scripts/install-renew-schedule.sh
```

Amire szüksége van: a Mac legyen ébren és bejelentkezve, az iPhone ugyanazon a Wi-Fi-n (vagy kábelen), lehetőleg feloldva. Ha a Mac aludt az időpontban, ébredéskor fut le. Értesítést küld, ha megújított, vagy ha egy napnál kevesebb volt hátra, és nem érte el a telefont. Napló: `~/Library/Logs/firka-renew.log`. Azonnali megújítás: `scripts/renew-on-iphone.sh --force`. Kikapcsolás: `scripts/install-renew-schedule.sh --remove`.

## Fejlesztés

- **Tesztek:** Xcode-ban ⌘U, vagy futtasd le mindazt, aminek egy kiadás előtt át kell mennie (a push szerver és a scriptek tesztjei, unit- és UI-tesztek a szimulátorban, aztán Release build iPhone-ra):
  ```bash
  scripts/test.sh
  ```
  Fejlesztés közben csak az, amit a változtatás érinthet (melyik változáshoz mi kell: AGENTS.md › Testing). Ezek
  nem helyettesítik a teljes `scripts/test.sh`-t, és a végén ki is írják:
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
  Az `ONLY` a tesztcsomagok típusnevei (a `Global`-ba ágyazottak `Global.Sync` vagy csak `Sync`), egyes tesztek
  `Csomag/teszt` alakban; mindet a csomag saját `@Test` függvényeihez méri, a nem létezőt elutasítja, és a végén
  ellenőrzi, hogy mind tényleg lefutott (nem csak kihagyva). Az üres `ONLY` hiba, sosem a teljes futás. `LA=1`: ugyanezek még egyszer
  Los Angeles-i időzónában, újrafordítás nélkül. A `smoke` a `scripts/ui-smoke.txt`: fülenként egy teszt, egy hivatkozás
  és mindkét bejelentkezés; `scripts/ui.sh all` az összes UI-teszt. Az eredmények a `build/results/` és a `build/ui/`
  mappában vannak.

  Kímélik a gépet: `nice -n 15`, alapból 2 párhuzamos fordítás (`JOBS=1` a leghűvösebb), futásonként egyetlen fordítás,
  és ha a macOS szerint a Mac túlmelegedett, a lépések előtt vár (`THERMAL_WAIT`, legfeljebb 600 másodperc), utána
  megáll (3-as kilépési kód), és később újrafuttatható. A leállított szimulátort maga indítja és a végén leállítja
  (több egymás utáni futásnál `KEEP_SIM=1` az utolsó kivételével; csak sikeres futás adja tovább, a hibás leállítja);
  a már futót nem állítja le. A beállítások a parancs elé kerülnek: a `scripts/test.sh` nem kap argumentumot (`--help`). A
  szimulátort meg kell nevezni (`SIM="…"`, vagy a gitben nem lévő `scripts/simulator.local.sh`-ban, a `SIM_UDID`-del
  együtt, ami egy másik eszközre feloldódó név esetén megállítja a futást). Egyszerre egy szimulátor és egy futás: ha
  másik szimulátor fut, vagy egy másik `test.sh`/`ui.sh` még tart, a szkript megáll és megmondja, miért.

  Két Swift-réteg, mindkettőt a `scripts/test.sh` futtatja:
  - `FirkaTests/` (Swift Testing): a képernyők, a widget és a Live Activity logikája, és a KRÉTA-kliens egy hamis szerver ellen (`Stub.swift`), internet nélkül. A kulcstartót, a gyorsítótárat vagy a UserDefaultst használó tesztek a sorban futó `Global` csomagban vannak.
  - `FirkaUITests/` (XCUITest): a valódi app demó módban (`FIRKA_DEMO=1`): fülek, hétsáv, meglepetésjegyek, óra elrejtése, üzenetek, kijelentkezés.

  **CI** (`.github/workflows/ios.yml`, GitHub-gépeken, titkos adatok nélkül): minden push után lefutnak a Node-tesztek, a scriptek tesztjei és egy aláíratlan Release build Xcode 27.2-vel. A szimulátoros tesztek (unit tesztek, Los Angeles-i időzónában is, és ha kéred, UI-tesztek iPhone 17-en, iOS 27.2-vel) az Actions › iOS › Run workflow gombbal indulnak; az `.xcresult` csomagok 14 napig `xcresults` néven letölthetők. Friss klónból `Config/Local.xcconfig` nélkül is fordul: `hu.firkaios.app` azonosító, szervercím nélkül.

  Tesztvezérelt fejlesztés: minden változtatás egy bukó teszttel kezdődik, minden hiba egy azt előidéző teszttel (lásd AGENTS.md).
- A debug buildekben a bejelentkező képernyőn van egy **Demó mód** gomb kitalált adatokkal, így KRÉTA-fiók nélkül is kipróbálhatod az appot.
- Az app naplója (hibák, frissítések összegzése, osztályátlagok letöltése), amíg a szimulátorban fut:
  ```bash
  xcrun simctl spawn booted log stream --level info --predicate 'subsystem == "firka"' --style compact
  ```
- Csak debug buildben elérhető indítási kapcsolók, hogy ne kelljen valódi eseményekre várni:
  ```bash
  SIMCTL_CHILD_FIRKA_FORCE_REFRESH=1 xcrun simctl launch booted <APP_ID>
  ```
  ```bash
  SIMCTL_CHILD_FIRKA_HIDE_NEWEST=3 xcrun simctl launch booted <APP_ID>
  ```
  `FIRKA_ACTIVITY_DEMO=1` (vagy `=break`): a Live Activity egy kitalált nappal, épp óra (vagy szünet) közben. `FIRKA_FORCE_REFRESH`: lejártnak veszi a tokent, így a következő szinkronnak meg kell újítania. `FIRKA_HIDE_NEWEST=N`: a legújabb N jegyet újra meglepetésnek rejti. `FIRKA_DEMO=1`: tiszta lappal indul demó módban (a UI-tesztek ezt használják). Release buildben egyik sem létezik.
- A `Firka/`, `FirkaWidget/`, `Shared/`, `FirkaTests/` és `FirkaUITests/` mappák fájljait az Xcode magától felveszi. A `Shared/` az appba és a widgetbe is belefordul.
- Az összes beállítás kulcsa a `Firka/Prefs.swift`-ben van.

## Kiadás előtti ellenőrzőlista

- A `scripts/test.sh` hiba nélkül lefut.
- Növeld a `MARKETING_VERSION`-t (TestFlighthoz a `CURRENT_PROJECT_VERSION`-t is) a projekt build-beállításaiban.
- Az App Store-kiadás teendői és akadályai: [`APP_STORE_PLAN.md`](APP_STORE_PLAN.md).

| Fájl | Mit csinál |
|---|---|
| `Firka/Domain.swift` | Az app saját modelljei, bármelyik rendszerből jönnek is |
| `Firka/Kreta.swift`, `KretaModels.swift`, `KretaMapping.swift`, `KretaProvider.swift` | KRÉTA: OAuth + PKCE, token, API-kliens; az API JSON-formái; ezek átalakítása az app modelljeire; a szinkron |
| `Firka/Neptun.swift`, `NeptunProvider.swift`, `School.swift` | Neptun: munkamenet, kliens, a bejelentkezés átvétele; az egyetemi szinkron és a (még nem ellenőrzött) válaszformák; a `SchoolProvider` protokoll és az egyetemek listája |
| `Firka/Keychain.swift` | Ahol mindkét bejelentkezés tárolódik |
| `Firka/Store.swift` | `AppStore`: bejelentkezés, frissítés, hetek letöltése, meglepetésjegyek, üzenetek állapota |
| `Firka/Snapshot.swift` | A lemezen tárolt adatok, és amit a widget kap belőlük |
| `Firka/Notifier.swift` | Az értesítések szabályai (`Notifier.changes`) és kiküldése |
| `Firka/Background.swift` | A háttérfrissítés |
| `Firka/AppTab.swift` | A fülek és a `firka://` linkek (a szerveréi: `server/push/links.json`) |
| `Firka/ScreenLogic.swift`, `Messages.swift`, `TermLoads.swift` | Képernyőlogika SwiftUI nélkül: kezdőlap, jegyek, hiányzások; üzenetek; egy egyetem további félévei |
| `Firka/Grades.swift` | Átlagok, kerekítési határok, bizonyítvány, felfedési megjegyzések (ugyanazok a szabályok, mint a firkában) |
| `Firka/HiddenLessons.swift` | A meg nem tartott órák elrejtésének szabályai (felület: `HiddenLessonsUI.swift`) |
| `Firka/Renames.swift` | Saját nevek tantárgyaknak és tanároknak |
| `Firka/SurpriseGrades.swift` | A meglepetésjegyek rész a kezdőlapon és a Jegyek oldalon |
| `Firka/LiveActivity.swift` | A Live Activity indítása, frissítése, leállítása (nézetek: `FirkaWidget/LessonLiveActivity.swift`) |
| `Firka/ServerPush.swift` | Értesítések a saját szerverről (`server/push`): beállítások szinkronja, állapot, tesztgomb |
| `Firka/*View.swift`, `Rows.swift`, `DetailViews.swift` | A képernyők, mindegyik külön fájlban; a több helyen használt sorok és részletes oldalak |
| `Firka/Badges.swift`, `HTMLText.swift`, `Helpers.swift` | Jegy- és átlagjelvények; a KRÉTA HTML-je szövegként; apró közös segédek |
| `FirkaWidget/FirkaWidget.swift` | A widget |
| `Shared/` | Az app és a widget közös kódja (órák a widgetnek, színek, dátumok) |
| `server/` | A push szerver ([`server/README.md`](server/README.md)) |
