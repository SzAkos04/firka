# Firka iOS-re

| <sub>HU</sub> [Magyar](README.md) | <sub>EN</sub> [English](README_en.md) |
|-----------------------------------|---------------------------------------|

A [Firka](https://github.com/QwIT-Development/firka), a QwIT Development nem hivatalos KRÉTA-kliense, natív
SwiftUI-ban újraírva iPhone-ra. Egyetemistáknak Neptun-támogatással.

> [!IMPORTANT]
> **Nem hivatalos, saját átirat.** Ezt az iOS-változatot nem a QwIT Development vagy a Firka csapata készíti, tartja
> karban vagy támogatja, és nem az App Store-ból terjed. A hibáit ne a Firka projektnek jelentsd. Az eredeti
> alkalmazásért, a dizájnért és a KRÉTA-kutatásért minden elismerés a QwIT Developmentet illeti. A projekt nem áll
> kapcsolatban az eKRÉTA Informatikai Zrt.-vel.

**Licenc:** CC BY-NC-SA 4.0, ugyanaz, mint az eredetié ([`LICENSE.txt`](LICENSE.txt)). Nem adhatod el, és a
módosításaidat ugyanezzel a licenccel, a QwIT Development feltüntetésével kell megosztanod.

## Tartalom

- [Képernyőképek](#képernyőképek)
- [Mit tud?](#mit-tud)
- [KRÉTA és Neptun](#kréta-és-neptun)
- [Telepítés](#telepítés)
- [Automatikus megújítás](#automatikus-megújítás)
- [Értesítések saját szerverről](#értesítések-saját-szerverről)
- [Fejlesztés és tesztelés](#fejlesztés-és-tesztelés)
- [A projekt felépítése](#a-projekt-felépítése)
- [Kiadás előtt](#kiadás-előtt)

## Képernyőképek

A valódi app képei kitalált demóadatokkal (Nagy László, Demó Gimnázium), az iPhone 11 Pro Max szimulátorban.

<p>
  <img src="docs/screenshots/home.png" width="200" alt="Kezdőlap: a mostani óra és ami utána jön, a mai órák a hátralévők számával">
  <img src="docs/screenshots/timetable.png" width="200" alt="Órarend: hétsáv és a kiválasztott nap órái">
  <img src="docs/screenshots/grades.png" width="200" alt="Jegyek: összesített átlag, osztályátlag, a statisztikák gombja, tantárgyak">
  <img src="docs/screenshots/subject.png" width="200" alt="Egy tantárgy: átlag, várható jegy, a jegyek színében rajzolt grafikon, rövid statisztika">
</p>

<details>
<summary>További képernyők</summary>

<p>
  <img src="docs/screenshots/absences.png" width="200" alt="Hiányzások: összesítő kártya, alatta a hiányzások napok szerint; a szűrő a jobb felső gombok egyike">
  <img src="docs/screenshots/messages.png" width="200" alt="Üzenetek: tanári üzenetek, faliújság és feljegyzések egy listában">
  <img src="docs/screenshots/month.png" width="200" alt="Havi órarend: pöttyök jelmagyarázattal, a téli szünet egybefüggő sávja, alatta a kiválasztott nap">
  <img src="docs/screenshots/home-dark.png" width="200" alt="Kezdőlap sötét módban">
</p>
<p>
  <img src="docs/screenshots/stats.png" width="200" alt="Statisztikák: időszak, az átlag alakulása és változása, havi összesítés">
  <img src="docs/screenshots/absence-stats.png" width="200" alt="A hiányzások statisztikája: mulasztott órák havonta és tantárgyanként">
  <img src="docs/screenshots/search.png" width="200" alt="Keresés a kezdőlapról: tantárgyak, órák, számonkérések, jegyek">
  <img src="docs/screenshots/widgets.png" width="200" alt="Widgetek lyukasórában: a terem és a visszaszámlálás; alattuk az Élő tevékenység, ahogy a telefon mutatja: a nap sávjai">
</p>
<p>
  <img src="docs/screenshots/landscape.png" width="420" alt="Fekvő nézet: az egész hét idővonalon">
</p>
</details>

### Személyre szabás és szünetek

<p>
  <img src="docs/screenshots/theme-kockas.png" width="200" alt="Kockás füzet: csempék kockás papíron, szövegkiemelő és toll">
  <img src="docs/screenshots/theme-negyvenot.png" width="200" alt="Negyvenöt: a mostani óra percei fényjelekként a kártya körül">
  <img src="docs/screenshots/theme-merleg.png" width="200" alt="Mérleg: egy tantárgy jegyei súlyokként egy mérlegen, amelynek az átlag a támasza">
  <img src="docs/screenshots/personalization.png" width="200" alt="Személyre szabás: a kezdőlap és a megjelenés">
  <img src="docs/screenshots/home-sections.png" width="200" alt="A kezdőlap szakaszai: kapcsolók és fogantyúk a sorrendhez">
  <img src="docs/screenshots/break-timetable.png" width="200" alt="Órarend a szünet előtti hétvégén: „Hétvége van”, és a következő tanítási nap">
  <img src="docs/screenshots/break-home.png" width="200" alt="Kezdőlap szünetben: a következő tanítási nap">
</p>

### Egyetem (Neptun)

Demóadatokkal (`FIRKA_DEMO=neptun`). A vizsgák csak a demóban látszanak, valódi fióknál az app jelzi, hogy egyelőre a
Neptunban érhetők el.

<p>
  <img src="docs/screenshots/neptun-login.png" width="200" alt="Bejelentkezés: KRÉTA vagy egyetem (Neptun)">
  <img src="docs/screenshots/neptun-picker.png" width="200" alt="Egyetem választása: ellenőrzött lista kereséssel, vagy a Neptun címének megadása">
  <img src="docs/screenshots/neptun-grades.png" width="200" alt="Jegyek: súlyozott átlag, kreditindexek, kreditek, félévválasztó, tárgyak">
</p>
<p>
  <img src="docs/screenshots/neptun-timetable.png" width="200" alt="Órarend: egy egyetemi nap órái">
  <img src="docs/screenshots/neptun-exams.png" width="200" alt="Vizsgák a demóban: közelgő és korábbi vizsgák">
</p>

## Mit tud?

**Kezdőlap**
- A mostani óra (terem, hátralévő idő) és hogy hová mész utána; szünetben a következő óra, lyukasóránál „Lyukasóra”
  (csak ha egy elmaradt óra vagy egy hiányzó óraszám mutatja), az utolsó óránál „utolsó óra”. Tanítás után a következő
  tanítási nap első órája.
- A mai (este a következő tanítási nap) órái; a fejlécben, hogy hány óra van még és meddig. A befejezett órák egy
  kinyitható sorba kerülnek. A nap változásai (később kezdesz, korábban végzel, elmarad egy óra, helyettesítés) a lista
  élén, csak a mai, friss órarendből.
- Közelgő számonkérések, házi feladatok, legutóbbi jegyek; igény szerint legutóbbi üzenetek (cím, küldő, nap) és
  hiányzás-összesítő.
- Egy számonkérésnél a nap, és ha biztos, melyik óra: „Holnap, 2. óra · 8:55–9:40”; ha nem biztos, csak a nap. A
  házi feladatok határideje relatív („Holnap”), a pontos dátum a részleteknél. Egy számonkérés az órája végén lekerül a
  listáról.
- Keresés a jobb felső gombbal: tantárgyak (átnevezve és rövidítve is: „matek”, „töri”), tanárok, termek, órák,
  számonkérések, házi feladatok, jegyek, üzenetek és hiányzások, a fajtájukra is („jegy”, „elmarad”), csak a letöltött
  adatokból. A felfedetlen jegyek és az elrejtett órák kimaradnak; a keresések nem maradnak meg.
- Ha valami nem frissült, egy sor mondja meg a köszönés alatt, az érintett szakasznál pedig „korábbi adat” áll; a sorra
  koppintva látszik, mi friss, mi korábbi és mi nem töltődött le, újrapróbálással. Lejárt bejelentkezésnél a „Később”
  után is láthatók a letöltött adatok; ilyenkor ez a sor vezet a bejelentkezéshez.
- Szünetben megmondja a következő tanítási napot. Ha a letöltött órarendben nincs több óra, legfeljebb négy további
  hetet tölt le, egyenként, amíg órát nem talál; ha így sem talál, csak azt mondja, meddig érhető el az órarend. A
  letöltött órarend vége sosem a szünet vége.
- Ha az órarend régi vagy hiányos, ezt jelzi, és újrapróbálást kínál.

**Órarend**
- Heti nézet hétsávval és húzással lapozható napokkal, havi nézet pöttyökkel, és fekvő nézet az egész hét idővonalával.
  Az egész hét álló helyzetben is megnyitható (a bal felső gomb): rövidített tantárgynév, terem, koppintásra az óra.
- A mai listában a két óra között futó szünet látszik: „Szünet · még 6 perc” (lyukasórának csak akkor nevezi, amikor a
  kezdőlap is).
- A havi nézetben jelmagyarázat, és az iskolai szünet egybefüggő sávként; a napjára koppintva a neve, és ha a letöltött
  órarendből biztos, az is, hogy mettől meddig tart.
- Elmaradt óra pirossal, helyettesítés narancssárgával, számonkérés piros ponttal a hétsávon.
- Munkanapos szombat is megjelenik; a szabad hétvége nem foglal oszlopot. A tanár és a terem mindig látszik, ha ismert.
- Szünetben „Hétvége van” vagy „Ezen a héten nincs órád”, és a következő tanítási nap, ugyanaz, mint a kezdőlapon; ha
  az nem ismert, akkor az, hogy meddig érhető el az órarend. Ha egy hetet nem sikerült letölteni, azt nem mutatja szabadnak, és
  azon túl nem következtet semmire.
- A meg nem tartott órákat elrejtheted (húzd balra): csak azt az egyet, minden héten, vagy a tantárgy összes óráját.
  Visszaállítás: Egyebek › Elrejtett órák, vagy a nap alján.
- Az órák exportálhatók az Apple Naptárba (Beállítások › Órarend az Apple Naptárban): az aktuális és a következő három
  hét egy „Firka – Órarend” nevű naptárba kerül. Az első frissítést a gombbal indítod, utána a Firka magától frissíti,
  ha az app használata közben változást talál az órarendben (legfeljebb óránként; a háttérben nem). Teljes
  naptár-hozzáférés kell hozzá, és kijelentkezés után is megmarad, amíg az appban nem törlöd. Magát a naptárat a
  Naptár appban törölheted.

**Jegyek**
- Összesített és tantárgyankénti átlag, osztályátlag, jegyeloszlás, átlaggrafikon, „Mi lenne, ha…” kalkulátor.
- Cél tantárgyanként (KRÉTA): jegy 2–5 vagy átlag; megmutatja, melyik jegyből hány kell hozzá a „Mi lenne, ha…” súlyával,
  a saját kerekítési határaiddal (legfeljebb 20 jegy, a felfedetlenek nélkül).
- A grafikon minden pontja annak a jegynek a színében, amelyet az átlag a saját kerekítési határaiddal ér (a pontok
  között is), a határoknál finom átmenettel a kitöltésben.
- Statisztikák (a Jegyek jobb felső gombja): az összesített átlag alakulása az elmúlt 30 napban, 3 hónapban vagy a
  tanévben és a változása, havi összesítés (a hónap jegyeinek átlaga oszlopokon, az összesített átlag a hónap végén
  külön), tantárgyak összehasonlítása, jegyek és súlyok megoszlása. Minden számból a mögötte lévő
  jegyek nyílnak. Változást csak elég korábbi jegy mellett mutat; a felfedetlen jegyek kimaradnak.
- A tantárgy oldalán rövid Statisztika: változás az elmúlt 3 hónapban, eltérés a jelenlegi osztályátlagtól, és a
  következő jegy határa a saját kerekítési határaiddal.
- Az osztályátlag a legutóbbi frissítés szerinti érték; a grafikonok szaggatott vonala ezt mutatja, korábbi értékei
  nem ismertek. Az összevetés csak a közös tantárgyakból számol (a saját átlagodból és az osztályéból is), és ezt ki is írja.
- Bizonyítvány nézet félévi és év végi jegyekkel, és várható jegyekkel ott, ahol még nincs.
- Állítható kerekítési határok.
- Az éved (KRÉTA): az év végi jegyek után történetként lejátszható visszatekintés a tanévre, a kezdőlapról, utána a
  Bizonyítvány nézetből: számok, legjobb tárgyak, sorozatok, hiányzások, diákszemélyiség. Csak a letöltött adatokból
  számol, és ami azokból nem biztos, azt kihagyja. A végén képként megosztható; a hiányzások és az osztályátlag sosem
  kerül a képre, a bizonyítvány jegyei és az összesített átlag alapból igen, de egy kapcsolóval lehagyhatók.
- Meglepetésjegyek: az új jegyek kérdőjellel várnak a kezdőlapon és a Jegyek fül tetején, amíg fel nem fedi őket egy
  koppintás. Addig az értesítés sem mondja meg az értéküket. A felfedett jegyre koppintva a részletei nyílnak meg.

**Több fiók**
- Az Egyebek tetején több fiók is lehet (testvéreké, vagy egy KRÉTA és egy Neptun): egy koppintás vált, és rögtön a másik
  fiók legutóbb letöltött adatai látszanak. Az átnevezések, elrejtett órák, célok, kipipált házik, a naptárexport és a
  szerveres értesítések fiókonként külön vannak; a megjelenés, a kezdőlap és a kerekítés közös.
- Csak a kiválasztott fiók frissül, értesít, és látszik a widgeten (a saját szerver a nála bejelentkezett fiókról értesít
  tovább). Ha egy fiók bejelentkezése lejárt, az oldala megmondja,
  kié, és onnan is át lehet váltani. A lejárt KRÉTA-fiók felhasználónevét és iskoláját a Firka beírja a KRÉTA oldalára, a
  jelszót soha (valódi fiókkal **még nem ellenőrzött**). A Neptun nem mondja meg, kié a bejelentkezés, ezért ott az egyetem
  neve látszik, és egy lejárt bejelentkezés megújítása tiszta lappal indul.
- Kijelentkezni fiókonként lehet: a kiválasztottból a Beállításokban, a többiből a listán balra húzva.

**Üzenetek és a többi**
- Tanári üzenetek, faliújság és feljegyzések egy listában: keresés, szűrők (olvasottság, csillagozottak, küldő),
  olvasatlan jelölés, csillagok, mellékletek megnyitása és megosztása.
- Üzenetírás tanároknak és az igazgatóságnak, válasz a tanári üzenetekre, az elküldöttek külön listában (csak KRÉTA-fiókkal,
  melléklet nélkül; valódi fiókkal **még nem ellenőrzött**). Egy üzenet csak a Küldés gombra megy el, és magától soha nem
  megy el újra; ha nem jön rá válasz, az app szól, hogy előbb nézd meg az elküldöttek között. A piszkozat az elküldésig vagy a
  törlésig megmarad, fiókváltáskor is, de az app bezárása és a kijelentkezés törli.
- A házi feladatot késznek jelölheted (a soron elhúzva vagy a részleteinél; csak ezen a telefonon látszik): lekerül a
  Kezdőlapról, a listában a „Kész” alá kerül.
- Házi feladatok, számonkérések, hiányzások és késések (szűrő a jobb felső sarokban: igazolatlan, igazolandó,
  tantárgyanként), tantárgyak és tanárok átnevezése.
- A hiányzások statisztikája (a Hiányzások jobb felső gombja): mulasztott órák havonta és tantárgyanként, igazolt,
  igazolatlan és igazolandó külön, a késések alkalmakban és percben (az időtartam nélküli késés ismeretlen hosszúként),
  mindegyikből a mögötte lévő bejegyzések. Arányt nem
  számol: a teljes órarend nem ismert. Ha a legutóbbi frissítés nem érte el a hiányzásokat vagy az osztályátlagot, a
  statisztika jelzi, hogy a korábban letöltött adatokat mutatja.
- Internet nélkül is működik a legutóbb letöltött adatokkal.
- Értesítések új jegyről, elmaradt óráról, helyettesítésről, teremváltozásról, áthelyezett óráról, házi feladatról és
  módosult határidejéről, számonkérésről és módosulásáról (időpont, téma, típus), hiányzásról és üzenetről. Áthelyezett
  órát csak akkor jelez, ha a KRÉTA megtartotta az óra azonosítóját; a listából eltűnt számonkérést nem mondja
  elmaradtnak, mert a KRÉTA nem közli az okát. Egy változásnál a címben a tantárgy, a szövegben a nap, az óra és az idő (ha biztos), üzenetnél a küldő és
  a tárgy, a szöveg soha; témánként csoportosítva. Egy koppintás az adott üzenetet, számonkérést vagy házi feladatot
  nyitja meg, több változásnál a listát. Alapból a háttérfrissítésből, amelynek időzítését az iOS
  dönti el; KRÉTA-fióknál saját szerverről percek alatt is (lásd lent).
- Widgetek a kezdőképernyőre és a zárolási képernyőre: óra közben a hátralévő idő, szünetben a terem és a következő
  óra, a közepesen a nap haladása és az „Utána”, a nagyon a nap hátralévő órái a változásokkal; lyukasóra csak
  bizonyítékkal, mint a kezdőlapon. Élő tevékenység tanítási napokon: a nap órái önmagukat töltő sávokkal, a rövid
  névvel és a teremmel; az utolsó óra alatt a mostani óra visszaszámlálással. Óra végén az iOS nem frissíti magától
  (az app ilyenkor nem fut), ezért köztes órát és szünetet nem mutat külön: a lejárt „Most” vagy 0:00 helyett a nap
  látszik.

**Első használat**
- Az első bejelentkezés után hatoldalas bemutató (kezdőlap, meglepetésjegyek, elmaradó óra elrejtése, widgetek,
  téma választása, értesítések), átugorható; az értesítési engedélyt ezután kéri. A Beállításokból újra megnyitható.
- Kezdő fül (Beállítások › Kezdő fül): melyik fülön nyíljon meg a Firka. Egy koppintott értesítés vagy widget a sajátját
  nyitja meg.

**Személyre szabás** (Beállítások › Személyre szabás)
- Rendszer, világos vagy sötét megjelenés, és négy téma: Kihegyezve (alapértelmezett), Kockás füzet, Negyvenöt és Mérleg.
  Saját színeik és betűik vannak; a jegyek színe mindegyikben ugyanaz. A Mérlegben a „Mi lenne, ha…” jegye ráesik a
  tantárgy mérlegére, és az az új átlagnál áll meg.
- A kezdőlap szakaszainak láthatósága és sorrendje (a sor jobb szélén lévő fogantyúval), az előnézetek hossza (3, 5
  vagy 10 elem).
- A befejezett órák összecsukása a kezdőlapon (alapból be).
- Külön visszaállítható a kezdőlap és az egész személyre szabás; a fiókot és a letöltött adatokat egyik sem érinti. Aki egy
  korábbi verzióban elrejtette a tantárgyat vagy a termet a widgeteken, illetve a részleteket az Élő tevékenységben, annál
  ez megmarad, amíg vissza nem állítja a személyre szabást; a visszaállítás megerősítése megnevezi, mi lesz újra
  látható.

## KRÉTA és Neptun

| | KRÉTA | Neptun |
|---|---|---|
| Bejelentkezés | a hivatalos KRÉTA-oldalon, automatikus megújítással | az egyetem saját oldalán, a listából vagy cím alapján |
| Órarend, jegyek | igen | igen (kreditek, kreditindexek, félévválasztó) |
| Üzenetek | tanári üzenetek, faliújság, feljegyzések, mellékletek | a legutóbbi 50 üzenet címe; a teljes szöveg a Neptunban olvasható |
| Vizsgák | – | még nem töltődnek le (csak a demóban látszanak) |
| Üzenetírás | igen, még nem ellenőrzött | nem |
| Szerveres értesítések | igen | nem |
| Valódi fiókkal ellenőrizve | igen | **nem**: a részleteket a [`NEPTUN_PLAN.md`](NEPTUN_PLAN.md) táblázata mutatja |

## Telepítés

**Kell hozzá:** Mac Xcode 27-tel, USB-kábel, legalább iOS 18-as iPhone és egy (akár ingyenes) Apple ID.

1. Nyisd meg a `Firka.xcodeproj`-ot Xcode-ban.
2. Az **Xcode › Settings › Accounts** alatt a **+** gombbal add hozzá az Apple ID-det.
3. Hozd létre a `Config/Local.xcconfig` fájlt (nem kerül gitbe) a saját bundle id-ddel és csapatoddal:
   ```
   APP_ID = hu.yourname.firka
   DEVELOPMENT_TEAM = ABCDE12345
   ```
   A csapatazonosítót az **Xcode › Settings › Accounts › az Apple ID-d** alatt találod (Personal Team). Az `APP_ID`
   legyen egyedi: ebből lesz a widget bundle id-ja és az App Group is. A csapatot ne az Xcode Signing fülén válaszd
   ki, mert az a közös projektfájlba írná.
4. Zárd be és nyisd meg újra a projektet, hogy az Xcode beolvassa a fájlt.
5. Csatlakoztasd az iPhone-t, oldd fel, koppints a **Megbízom** gombra, és Xcode-ban válaszd ki futtatási célnak.
6. Kapcsold be az iPhone-on a **Beállítások › Adatvédelem és biztonság › Fejlesztői mód** opciót (az 5. lépés után
   jelenik meg). A telefon újraindul; erősítsd meg a **Bekapcsolás** gombbal.
7. Nyomd meg a **Run** gombot (⌘R). Ha „nem megbízható fejlesztő” üzenet jön, az iPhone-on a **Beállítások ›
   Általános › VPN és eszközkezelés** alatt bízz meg az Apple ID-dben, és futtasd újra.
8. Jelentkezz be, és engedélyezd az értesítéseket. Widget: nyomj hosszan a kezdőképernyőn › **Szerkesztés** ›
   **Widget hozzáadása** › Firka.

> [!WARNING]
> Telefonra az appot a **Run** gombbal (⌘R) telepítsd, ne a tesztekkel (⌘U). A tesztek a valódi appot használják
> gazdaként, és törlik a bejelentkezést és az adatokat. Csak külön tesztszimulátoron futtasd őket (lásd lent).

**Az ingyenes Apple ID korlátai:** az app 7 nap után nem indul el; ilyenkor futtasd újra (a bejelentkezés és az adatok
megmaradnak). Egyszerre legfeljebb 3 saját app lehet a telefonon. A widget (App Group) és a háttérfrissítés ingyenes
fiókkal is működik.

## Automatikus megújítás

A `scripts/renew-on-iphone.sh` újraaláírja és újratelepíti az appot, mielőtt letelne a 7 nap. Naponta 9:00-kor és
19:00-kor fut, és addig nem csinál semmit, amíg 3 napnál több van hátra. A telepítés frissítés: a bejelentkezés és az
adatok megmaradnak.

1. Másold a `scripts/renew.local.example.sh` fájlt `scripts/renew.local.sh` néven, és írd bele az iPhone-od
   azonosítóját (egy második appot is életben tarthat).
2. Telepítsd egyszer az ütemezést: `scripts/install-renew-schedule.sh`

A Mac legyen ébren és bejelentkezve, az iPhone ugyanazon a Wi-Fi-n vagy kábelen, lehetőleg feloldva. Ha a Mac aludt,
ébredéskor fut le. Értesít, ha megújított, vagy ha egy napnál kevesebb van hátra, és nem érte el a telefont.

| | |
|---|---|
| Napló | `~/Library/Logs/firka-renew.log` |
| Azonnali megújítás | `scripts/renew-on-iphone.sh --force` |
| Kikapcsolás | `scripts/install-renew-schedule.sh --remove` |

## Értesítések saját szerverről

Szerver nélkül az értesítések a háttérfrissítéssel jönnek: az iOS dönti el, mikor, az appváltóban bezárt appnál és
alacsony fogyasztású módban nem. KRÉTA-fióknál egy saját szerver néhány percenként ellenőrzi a KRÉTÁ-t, és az ntfy
appon keresztül értesít; amíg nem működik, a telefon értesít helyette. A szerver címe a `Config/Local.xcconfig`
`PUSH_SERVER` értéke, a nyilvános buildben üres. A kapcsoló kikapcsolása szünetelteti a szervert: a KRÉTÁ-t tovább figyeli, de
nem értesít. Amit szünet közben sikeresen feldolgozott, arról a visszakapcsolás után sem jön értesítés; ami akkor nem
töltődött le, vagy az utolsó ellenőrzés után változott, arról jöhet. A Beállítások csak akkor írja, hogy szünetel, ha a
szerver megerősítette; addig, és a szüneteltetést nem ismerő régebbi szervernél is, a figyelmeztetés marad. Beállítás és üzemeltetés:
[`server/README.md`](server/README.md).

## Fejlesztés és tesztelés

> [!CAUTION]
> **A teszteket csak egy külön, erre szánt szimulátoron futtasd, soha ne a saját iPhone-odon.** A tesztek gazdája a
> valódi app: a UI-tesztek debug indítási kapcsolói (`FIRKA_DEMO`) törlik a mentett KRÉTA- és Neptun-bejelentkezést,
> az elrejtett órákat, az átnevezéseket és a személyre szabást, és demóadatokkal indítanak. A telefonra telepítés
> külön lépés (Run vagy a megújító szkript), és tesztet nem futtat.

A szkriptek a gépet kímélik: `nice -n 15`, futásonként egy fordítás, és ha a macOS szerint a Mac túlmelegedett, a
lépések előtt várnak (`THERMAL_WAIT`, alapból 600 másodperc), utána 3-as kóddal megállnak. Egyszerre egy fordítás és egy
tesztfutás mehet, egymás mellett.

| Parancs | Mire való |
|---|---|
| `scripts/test.sh` | a teljes kiadás előtti ellenőrzés: Node- és szkripttesztek, unit- és UI-tesztek, az EventKit-tesztek naptár-hozzáféréssel, a unit-tesztek Los Angeles-i időzónában (a dátumtól független lassúak nélkül: `scripts/los-angeles-skip.txt`), aláíratlan Release build |
| `ONLY="ScreenLogicTests,Global.Sync" scripts/test.sh` | csak ezek a csomagok vagy tesztek (`Csomag/teszt`); a nem létezőt és a le nem futottat hibának veszi |
| `FAST=1 scripts/test.sh` | minden unit-teszt egyszer, más semmi |
| `LA=1` (`ONLY`-val vagy `FAST`-tal) | ugyanezek még egyszer America/Los_Angeles időzónában, újrafordítás nélkül |
| `scripts/ui.sh testSchoolBreakOverview testSchoolBreakHome` | megnevezett UI-tesztek egy fordítással |
| `scripts/ui.sh smoke` | fülenként és útvonalanként egy UI-teszt (`scripts/ui-smoke.txt`) |
| `scripts/ui.sh all` | minden UI-teszt (lassú, ritkán kell) |

- **Szimulátor:** a `SIM` és a `SIM_UDID` a gitben nem lévő `scripts/simulator.local.sh`-ban; más eszközön a futás
  megáll. A leállított szimulátort a futás maga indítja és leállítja; több egymás utáni futásnál az utolsó kivételével
  `KEEP_SIM=1`.
- **Több ügynök vagy ablak egyszerre:** a szimulátort egy közös zár védi, csak a tesztek idejére; a fordítás előtte,
  nélküle megy. Ha foglalt, a futás a fordítás után 5-ös kóddal megáll, és kiírja, melyik munkafa használja;
  `SIM_WAIT=3600` legfeljebb ennyi másodpercig sorban áll. A `scripts/with-simulator.sh`
  megmondja, szabad-e, a `scripts/with-simulator.sh <parancs>` pedig bármi mást (demó, `simctl`) a zár alatt futtat.
- **Párhuzamosság:** `JOBS=2` az alap, `JOBS=1` a leghűvösebb. A beállítások a parancs elé kerülnek; a `scripts/test.sh`
  nem kap argumentumot (`--help`).
- **Fejlesztői futás** (`ONLY`, `FAST`, `ui.sh`) nem helyettesíti a teljes `scripts/test.sh`-t, és a végén ki is írja.
  Melyik változáshoz mi kell: [`AGENTS.md`](AGENTS.md) › Testing.
- **CI** (`.github/workflows/ios.yml`, titkos adatok nélkül): minden pushra Node- és szkripttesztek, aláíratlan
  Release build Xcode 27.2-vel; ha a GitHubnak nincs szabad macOS-gépe, a `retry.yml` újraindítja.
  A szimulátoros tesztek kézzel indulnak (Actions › iOS › Run workflow). Friss klónból
  `Config/Local.xcconfig` nélkül is fordul: `hu.firkaios.app` azonosító, szervercím nélkül.
- **Demó mód:** debug buildben a bejelentkező képernyőn; Release buildben nincs.
- Az app naplója a szimulátorban:
  `xcrun simctl spawn booted log stream --level info --predicate 'subsystem == "firka"' --style compact`

<details>
<summary>Debug indítási kapcsolók (csak debug buildben)</summary>

`SIMCTL_CHILD_<név>=… xcrun simctl launch booted <APP_ID>` formában adhatók meg. A `FIRKA_DEMO` minden értéke
tiszta lappal indul: törli a mentett bejelentkezéseket, az elrejtett órákat, az átnevezéseket, a személyre szabást és
néhány beállítást.

| Kapcsoló | Hatás |
|---|---|
| `FIRKA_DEMO=1` | demó mód kitalált adatokkal (a UI-tesztek ezt használják) |
| `FIRKA_DEMO=neptun` | egyetemi demóadatok |
| `FIRKA_TUTORIAL=1` | az első bejelentkezés utáni bemutató demó módban is (egyébként ott nem jelenik meg) |
| `FIRKA_DEMO=stats` | Nagy László 2026/27-es tanéve 2027. április 16-ig (a statisztikák UI-tesztjei), két felfedetlen jeggyel |
| `FIRKA_DEMO=yearEnd` | ugyanez a tanév 2027. június 18-án, év végi jegyekkel, mind felfedve (Az éved) |
| `FIRKA_RECAP_STILL=1` | Az éved magától nem lapoz és nem mozog (képernyőképek, UI-tesztek) |
| `FIRKA_DEMO=statsDecember` | a statisztikák ellenőrző esete 2026. december 20-án: csak romló átlagok, hosszú tantárgynév, csak késéses hónap, sikertelenül frissített hiányzások és osztályátlagok |
| `FIRKA_DEMO=december`, `manyMonths` | 2026. december 22-e hosszú tantárgynevekkel, azonos című üzenetekkel és téli szünettel; ugyanez 2027. június 20-ig, egy jegy nélküli hónappal |
| `FIRKA_DEMO=breakGap`, `shortSeptember` | a `december` adatai: a téli szünet egyik hete nem töltődött le, az újrapróbálás pótolja; négy jegy négy egymást követő napon |
| `FIRKA_DEMO=gradeSyncs` | a `december` adatai sorban ilyen frissítésekkel: sikertelen; csak a jegyek jönnek meg; sikertelen; teljes; csak a két legújabb jegy |
| `FIRKA_DEMO=schoolBreak` | szünet a `FIRKA_HOME_NOW` hetének végén: az a hét órákkal, a következő üres; a többi hét letöltése 1 mp: még egy üres, utána újra órák |
| `FIRKA_THEME=<kihegyezve, kockas, negyvenot, merleg>` | az a téma |
| `FIRKA_DEMO=freeDays`, `finishedTest`, `reportCard`, `noClassAverages` | szabad napok és munkanapos szombat; lezajlott számonkérés; félévi jegyek; osztályátlag nélkül |
| `FIRKA_DEMO=offline`, `offlineFirst`, `slowFirst`, `slowWeeks`, `noMessages`, `manyMessages`, `partialMessages`, `reauth`, `loggedOut` | hálózati és betöltési állapotok, lejárt bejelentkezés, kijelentkezett állapot |
| `FIRKA_HOME_NOW`, `FIRKA_TIMETABLE_ENTRY_NOW`, `FIRKA_TIMETABLE_RETURN_NOW` | a kezdőlap és az órarend órája (ISO 8601) |
| `FIRKA_HOME_TICKS=<másodperc 1970 óta>` | a kezdőlap órája ettől az időponttól másodpercenként egy percet lép |
| `FIRKA_ANIMATIONS=1`, `FIRKA_MOTION=<mappa>` | az iOS animációi demó módban is mennek; a képernyő mozgását képkockánként figyeli és méri a mappába (`testMotion…`) |
| `FIRKA_TAPPED_NOTIFICATION` | indítás egy koppintott értesítés hivatkozásával |
| `FIRKA_PUSH_SERVER=<cím>`, `FIRKA_SERVER=<állapot>` | a push szerver a Beállításokban, hálózat nélkül (`ok`, `old`, `partial`, `undelivered`, `expired`, `stale`, `loggedOut`, `other`, `installation`, `busy`, `down`) |
| `FIRKA_FORCE_REFRESH=1` | lejártnak veszi a tokent |
| `FIRKA_HIDE_NEWEST=N` | a legújabb N jegyet újra meglepetésnek rejti |
| `FIRKA_ACTIVITY_DEMO=1` vagy `=break` | Élő tevékenység egy kitalált nappal, óra vagy szünet közben |
| `FIRKA_CHART_PICK`, `FIRKA_CHART_RUNS=1`, `FIRKA_CHART_PLOT=1`, `FIRKA_FAIL_KEYCHAIN_DELETE=1` | UI-tesztek segédei: a grafikon pontja, színszakaszai és területe; meghiúsuló kijelentkezés |
| `FIRKA_WIDGET_GALLERY=<állapot>` | a widget és az Élő tevékenység nézetei egy képernyőn, az utóbbi úgy, ahogy a telefon mutatja, alatta jelölve a tervezet (`before`, `lesson`, `break`, `free`, `subst`, `last`, `after`, `stale`, `hidden`, `noMore`, `unknown`) |
| `FIRKA_GALLERY_CLEAN=1`, `FIRKA_SCREENSHOT_ZONE=<másodperc>` | README-képhez: a galéria állapotnév és tervezet nélkül; az iskolai időzóna rögzített eltolással, hogy a kitalált reggel a valódi órán legyen, amelyen a rendszer visszaszámlálásai futnak (indítási argumentumként is: `-FIRKA_SCREENSHOT_ZONE 57780`, egész perc, pozitív) |
| `FIRKA_DEMO=staleLists` | a legutóbbi frissítés nem érte el a számonkéréseket, házi feladatokat és üzeneteket; a hiányzások még sosem töltődtek le |
| `FIRKA_DEMO=accounts`, `accountsExpired` | két fiók, a másikra át lehet váltani; `accountsExpired`: annak lejárt a bejelentkezése |
| `FIRKA_HOME_SECTIONS=a,b`, `FIRKA_HIDE_ALL=1`, `FIRKA_LATE_UNKNOWN=1` | csak ezek a kezdőlapi szakaszok; minden óra elrejtve; egy igazolandó késés időtartam nélkül |

</details>

## A projekt felépítése

<details>
<summary>Fájlok és szerepük</summary>

| Fájl | Mit csinál |
|---|---|
| `Firka/Domain.swift` | Az app saját modelljei, bármelyik rendszerből jönnek is |
| `Firka/Kreta.swift`, `KretaModels.swift`, `KretaMapping.swift`, `KretaProvider.swift` | KRÉTA: OAuth + PKCE, token, API-kliens, JSON-formák, átalakítás, szinkron |
| `Firka/Neptun.swift`, `NeptunProvider.swift`, `School.swift` | Neptun: munkamenet, kliens, bejelentkezés; egyetemi szinkron; a `SchoolProvider` protokoll és az egyetemek listája |
| `Firka/Keychain.swift` | A bejelentkezések tárolása |
| `Firka/Store.swift`, `Snapshot.swift` | `AppStore`: bejelentkezés, frissítés, hetek letöltése; a lemezen tárolt adatok és a widget fájlja |
| `Firka/Accounts.swift` | Több fiók: mi hol van, a váltás lépései, és mi történik, ha félbeszakad; a fiókok listája |
| `Firka/ScreenLogic.swift`, `Messages.swift`, `TermLoads.swift`, `Grades.swift` | Képernyőlogika SwiftUI nélkül: kezdőlap, hiányzások, üzenetek, egyetemi félévek, átlagok és kerekítés |
| `Firka/TimetableNav.swift`, `SchoolBreaks.swift` | Az órarend navigációja: melyik hét és nap látszik, hétvégék, lapozás; az iskolai szünetek |
| `Firka/TimetableView.swift`, `WeekLandscape.swift`, `WeekPortrait.swift`, `DayGrid.swift` | Heti és havi nézet; az egész hét fekve és állva; az órák helye benne |
| `Firka/AverageChart.swift` | Az átlag grafikonja és színezése (Jegyek, tantárgy, statisztikák) |
| `Firka/Personalization.swift`, `PersonalizationView.swift` | A személyre szabás beállításai és képernyője, a kezdőlap szakaszainak sorrendje |
| `Firka/CalendarExport.swift`, `CalendarSection.swift`, `EventKitCalendars.swift` | Export az Apple Naptárba: a terv, a beállítás, az EventKit-illesztő |
| `Firka/HiddenLessons.swift`, `HiddenLessonsUI.swift`, `Renames.swift` | Elrejtett órák; saját nevek tantárgyaknak és tanároknak |
| `Firka/Stats.swift`, `StatsViews.swift` | A statisztikák számításai SwiftUI nélkül; a képernyőik |
| `Firka/Themes/`, `Firka/Fonts/` | A négy téma: a színeik és betűik (`Theme`), a témánként másképp rajzolt részek (`Slots`), témánként egy fájl, a választó (`ThemePicker`); a Mérleg számítása (`Balance`); a Lexend és a Geologica betűtípus (SIL Open Font License 1.1) |
| `Firka/Recap/` | Az éved: a számok (`RecapFacts`), a szövegek és a diákszemélyiség, a lejátszó, oldalanként egy fájl a `Pages/` mappában, a megosztott képek (`RecapShare`) |
| `Firka/MessageCompose.swift` | Üzenetírás: piszkozatok, küldés, címzettek, elküldöttek, a képernyőikkel |
| `Firka/Search.swift`, `SearchView.swift` | A keresés helyi indexe és rangsora SwiftUI nélkül; a képernyője |
| `Shared/LessonViews.swift`, `Firka/WidgetGallery.swift` | A widget és az Élő tevékenység nézetei; az app hibakereső galériája, amely ugyanezeket rajzolja (csak debug) |
| `Firka/SurpriseGrades.swift` | Meglepetésjegyek a kezdőlapon és a Jegyek fülön |
| `Firka/Notifier.swift`, `NewsBaseline.swift`, `Background.swift`, `ServerPush.swift` | Értesítések; amihez a frissítés változásait hasonlítják; háttérfrissítés; értesítések a saját szerverről |
| `Firka/LiveActivity.swift`, `FirkaWidget/` | Élő tevékenység; a widget és az Élő tevékenység nézetei |
| `Firka/FirkaApp.swift`, `AppTab.swift` | Az app indulása; a fülek és a `firka://` hivatkozások (a szerveréi: `server/push/links.json`) |
| `Firka/*View.swift`, `UniversityViews.swift`, `Rows.swift`, `DetailViews.swift`, `Attachments.swift`, `Badges.swift`, `HTMLText.swift`, `Helpers.swift` | A többi képernyő, az egyetemiek is, közös sorok és listarészek, részletes oldalak, mellékletek, jelvények, segédek |
| `Firka/Demo.swift`, `Prefs.swift` | Demóadatok és indítási kapcsolók (csak debug); az összes beállítás kulcsa |
| `Shared/` | Az app és a widget közös kódja |
| `FirkaTests/` | Swift Testing unit-tesztek, a KRÉTA-kliens egy hamis szerver (`Stub.swift`) ellen |
| `FirkaUITests/` | XCUITest-utak a valódi appal, demó módban |
| `scripts/` | Tesztfuttatók (`test.sh`, `ui.sh`, `common.sh`, `thermal.sh`), megújítás, Neptun-szkriptek |
| `server/` | A push szerver ([`server/README.md`](server/README.md)) |

</details>

## Kiadás előtt

- A teljes `scripts/test.sh` hiba nélkül lefut.
- Növeld a `MARKETING_VERSION`-t (TestFlighthoz a `CURRENT_PROJECT_VERSION`-t is) a `Config/Base.xcconfig` fájlban.
- App Store-kiadás teendői és akadályai: [`APP_STORE_PLAN.md`](APP_STORE_PLAN.md). Neptun állapota:
  [`NEPTUN_PLAN.md`](NEPTUN_PLAN.md). Fejlesztési szabályok: [`AGENTS.md`](AGENTS.md).
