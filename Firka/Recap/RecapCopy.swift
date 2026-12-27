import Foundation

/// The story's jokes: what the page tells (RecapStory.swift) ends in one, which comments on it. No page borrows another's
/// kind of joke: they are read one after the other.
enum RecapCopy {
    /// The page's joke. The same recap always gives the same one.
    static func line(_ page: RecapPage, _ r: YearRecap) -> String { pick(variants(page, r), page.rawValue, r) }
    /// The comment once the grade given most often was guessed.
    static func guessed(_ guess: Int, _ r: YearRecap) -> String { pick(guessVariants(guess, r), "guessed\(guess)", r) }

    /// One of `all` by the year's grades alone (FNV-1a), so it is the same at every opening and on every phone; `hashValue` isn't.
    static func pick(_ all: [String], _ key: String, _ r: YearRecap) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(key) \(r.counts)".utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return all[Int((hash ^ hash >> 32) % UInt64(all.count))]
    }

    /// Every line that is true for this year.
    static func variants(_ page: RecapPage, _ r: YearRecap) -> [String] {
        switch page {
        case .intro: [
            "Megtörtént események alapján. A dolgozatokat kaszkadőr nélkül írtad.",
            "Dőlj hátra: ez az első összefoglalás idén, amelyből nem írsz dolgozatot.",
            "A KRÉTA egész évben jegyzetelt rólad. Most kiderül, mit.",
        ] + (r.fullYear ? ["Tíz hónap pár percben. Az iskola is mehetett volna így."] : [])
        case .numbers: numbers(r)
        // the question's own: nothing here may give the answer away
        case .guess: [
            "Elvileg ott voltál, amikor kaptad őket.",
            "Az egyetlen feleletválasztós, amelyre egész évben készültél.",
            "Tippelj bátran, ezért kivételesen nem jár pontlevonás.",
        ]
        case .top: r.top.first.map(top) ?? nothing
        case .streak: r.streak.map(streak) ?? nothing
        case .comeback: r.comeback.map { comeback($0, r) } ?? nothing
        case .rhythm: r.rhythm.map(rhythm) ?? nothing
        case .pressure: r.pressure.map(pressure) ?? nothing
        case .duel: r.duel.map { duel($0, r) } ?? nothing
        case .missed: missed(r.missed)
        case .nemesis: r.nemesis.map { nemesis($0, r) } ?? nothing
        case .reportCard: reportCard(r)
        // before the card is turned: no hint of what is on it
        case .persona: [
            "A horoszkóphoz elég a születésnapod. Ehhez egy egész tanév kellett.",
            "A jegyeid összeültek, és írtak rólad egy jellemzést.",
            "Egy évig tartott a megfigyelés. Az eredmény a kártya másik oldalán van.",
        ]
        // no word of a holiday: the oldest have their final exams still to come
        case .summary: [
            "Vége. A táskád aljáról azért az uzsonnát még vedd ki.",
            "Egy egész tanév ráfért egyetlen képre. Puskának is beillene.",
            "Ez volt a tanév. Megosztani ér, lemásolni nem.",
            "Házi feladat ehhez nincs. Most az egyszer írásban is megkapod.",
        ]
        }
    }

    /// A page without its data is left out; this is only never to be empty.
    private static let nothing = ["Ehhez idén kevés adat gyűlt össze."]

    private static func numbers(_ r: YearRecap) -> [String] {
        let n = r.gradeCount
        var all = switch n {
        case 0 where r.otherCount > 0 && r.average == nil: ["Átlag nem jött ki belőlük, így elrontani sem lehetett."]
        // a weightless mark or a half-year grade is an average all the same
        case 0 where r.otherCount > 0: ["Ennyi visszajelzésből már kiderült, mi megy. A többi is."]
        case 0: [
            "Se ötös, se egyes. Diplomatikusan oldottad meg az évet.",
            "Évközi jegy egy sem, mégis van bizonyítvány. Ezt sokan megirigyelnék.",
            "Tiszta lappal indultál, és ebből nem engedtél.",
        ]
        case ..<50: [
            "A minőségre mentél. A mennyiségre biztosan nem.",
            "Ennyit fejben is számon lehet tartani. Ez az app most nem figyelt oda.",
            "Takarékos év volt. A naplóban maradt hely a rajzaidnak is.",
        ]
        case ..<140: [
            "Mindegyik mögött van egy történet. Némelyik mögött egy otthon felejtett füzet is.",
            "Ennyiszer került szám a neved mellé. Egy focista beéri eggyel.",
            "Ekkora paklival már kártyázni is lehetne.",
        ] + (r.fullYear ? ["Átlagosan heti \(Int((Double(n) / 36).rounded())) jegy. Van rokon, aki ritkábban jelentkezik."] : [])
        default: [
            (n < 200 ? "Szinte minden tanítási napra jut egy." : "Minden tanítási napra jut egy, és még marad is.") + " A menza nem ilyen következetes.",
            "Ekkora mintából már választást is lehetne jósolni.",
            "Ekkora ellenőrzőhöz már tartalomjegyzék is járna.",
        ]
        }
        if 1..<50 ~= n, r.average ?? 0 < 3 { all[0] = "Nem lett sok, de mindegyikért ott voltál." }
        if n > 0, r.homeworkCount >= 10 { all.append("Hogy hány házi készült a buszon, maradjon titok.") }
        return all
    }

    static func guessVariants(_ guess: Int, _ r: YearRecap) -> [String] {
        let modes = r.modes
        guard let mode = modes.first, let most = r.counts.max() else { return ["Itt nem lehetett nyerni: idén nem volt évközi jegyed."] }
        switch (modes.contains(guess), modes.count > 1) {
        case (true, false): return [
            "Önismeretből ötös.",
            "Pontosan. Ezt \(most) jegy után már nehéz lett volna letagadni.",
            "Telitalálat, és senki sem súgott. Remélhetőleg.",
        ]
        case (true, true): return [
            "Jó válasz, és nem is az egyetlen. Matekon ilyenkor indoklást is kérnek.",
            "Talált. Holtverseny van az élen, te az egyik győztesre tettél.",
            "Több jó válasz is volt. Dolgozatban ez ritkább.",
        ]
        case (false, true): return [
            "Holtverseny lett. Ennyi jó válasz mellett tévedni már teljesítmény.",
            "Több jó válasz is volt. Ez pont nem az.",
            "Holtverseny van az élen. A tipped a lelátóról nézi.",
        ]
        case (false, false): break
        }
        if mode == 2, guess >= 4 { return [
            "Derűlátásból ez ötös.",
            "Bátor tipp. A kettes máshogy emlékszik az évre.",
            "Tedd el ezt a tippet. Egyszer még jó lehet.",
        ] }
        let name = ["egyes", "kettes", "hármas", "négyes", "ötös"][mode - 1], article = [1, 5].contains(mode) ? "az" : "a"
        return switch guess - mode {
        case 1: [
            "Kerekíteni itt sajnos nem lehet.",
            "Eggyel fölé lőttél. Az önbizalmad egészséges.",
            "Egy jeggyel szebb évre emlékszel. Tartsd meg ezt az emléket.",
        ]
        case -1: [
            "Eggyel jobb volt a valóság. Ritka pillanat, élvezd.",
            "Egy jeggyel alábecsülted magad. A jegyeid tiltakoznak.",
            "Egy jeggyel sötétebben láttad. Ilyenkor jó tévedni.",
        ]
        case 2...: [
            "Bátor tipp. \(article.capitalizedFirst) \(name) máshogy emlékszik az évre.",
            "Szép álom volt. \(most) \(name) ébreszt belőle.",
            "Ez nem tipp volt, hanem kívánság.",
        ]
        default: [
            "Ennyire? \(most) \(name) most vérig van sértve.",
            "Jóval jobb volt a helyzet. A tragédiát hagyd meg irodalomra.",
            "Nagyot tévedtél, és most kivételesen örülhetsz neki.",
        ]
        }
    }

    private static func top(_ s: YearRecap.Score) -> [String] {
        let a = s.average.hundredths
        var all = switch a {
        case 450...: [
            "Ha minden órád ilyen lenne, ez az app halálra unná magát.",
            "A többi tárgy innentől háttérvokál.",
            "A jegyeid szerint ez a kedvenc tárgyad. Az érzelmekről nincs adat.",
        ]
        case 350...: [
            "Az első helyhez nem kell hibátlannak lenni. Elég, ha a többi rosszabb.",
            "A jegyeid szerint ez a kedvenc tárgyad. Az érzelmekről nincs adat.",
            "Nálad ez vitte el az aranyat. Az ezüst azóta sem szól hozzá.",
        ]
        default: [
            "Minden listának van eleje. A tiédnek ez.",
            "Itt jött össze a legtöbb. Erre már lehet építeni.",
            "Ha otthon kérdezik, mi volt a suliban, kezdd ezzel.",
        ]
        }
        if a >= 400, let jokes = Theme(s.subject)?.best { return jokes + [all[0]] }
        if a == 500 { all.append("Hibátlan. Innen felfelé már csak a csillagos ötös van.") }
        if a >= 450, s.fives >= 5 { all.append("\(s.fives) ötös egyetlen tárgyból. Itt már törzsvásárlói kártya jár.") }
        return all
    }

    private static func streak(_ s: YearRecap.Streak) -> [String] {
        var all = switch s.length {
        case 10...: [
            "Egy idő után a naplóban beragadt az 5-ös billentyű.",
            "A végén már a hatos sem lett volna meglepő.",
            "Ezt már az órarendbe is be lehetne írni.",
        ]
        case 6...: [
            "Kettő véletlen, három szerencse. Ennyi már szándékos.",
            "Ilyenkor nem szabad tollat cserélni.",
            "A közepén már biztosan te is gyanakodtál.",
        ]
        default: [
            "Rövid volt, de szép. Mint egy hosszú hétvége.",
            "Sorozatnak rövid, dicsekedni bőven elég.",
            "Minden nagy sorozat így indul. Ez pont itt meg is állt.",
        ]
        }
        if s.length == 3 { all.append("Három, mint a mesékben. A fele királyság még úton van.") }
        if Calendar.hu.isDate(s.from, inSameDayAs: s.to) { all.append("Az a nap szobrot érdemel.") }
        return all
    }

    private static func comeback(_ c: YearRecap.Comeback, _ r: YearRecap) -> [String] {
        // no joke of a subject failed all the same
        if r.isFailed(c.subject) || c.to < 2 { return [
            "Az irány jó volt, és te fordítottad meg.",
            "Felfelé elindulni a legnehezebb. Neked ez sikerült.",
            "Ez a javulás a te munkád, akármi lett a vége.",
        ] }
        if (c.to - c.from).hundredths >= 100 { return [
            "Ha ez részvény lenne, most mindenki azt mondaná, hogy előre látta.",
            "A mélypont azóta letagadja, hogy ismer.",
            "Ebből sportfilm lesz, lassítással és zongorával.",
        ] }
        if c.to < 3 { return [
            "Az irány jó. A többi már csak idő kérdése.",
            "Lentről indulni nehezebb. Te onnan indultál.",
            "Innen szép nyerni. Megfordulni már sikerült.",
        ] }
        return [
            "Csendben javítottál. Lehet, hogy ez neked is új hír.",
            "Lépcsőn jöttél, nem rakétával. De felfelé.",
            "A vonal jobb széle a magasabb. Fordítva ez egy szomorúbb oldal lenne.",
        ]
    }

    private static func rhythm(_ r: YearRecap.Rhythm) -> [String] {
        var all = switch r.weekday {
        case 2: [
            "Hétfőn vagy a legjobb. Ezt ne terjeszd, úgysem hiszik el.",
            "A hétfőnek rossz a híre. Az ötöseid nem olvasnak híreket.",
            "Hétfőre kipihened magad, és ez még látszik is.",
        ]
        case 3: [
            "A keddről senkinek nincs véleménye. Neked mostantól legyen.",
            "Hétfőn még csak bejársz, kedden már ötöst is kapsz.",
            "Kedden vagy formában. A nagy döntéseket is tedd arra a napra.",
        ]
        case 4: [
            "Szerdára érsz be, mint a banán. Utána gyorsan kell fogyasztani.",
            "Szerda: a hétnek a közepe, neked a teteje.",
            "Szerdán a többség a pénteket várja. Te az ötöst.",
        ]
        case 5: [
            "Nálad a hét csütörtökön kezdődik. Addig csak próbaüzem.",
            "A csütörtök majdnem péntek. Az ötöseid szerint jobb is.",
            "Három nap alatt lendülsz bele. A hétvége pont elrontja.",
        ]
        case 6: [
            "Pénteken sokan már csak testben vannak jelen. Te ötösben is.",
            "Pénteki ötössel a legjobb hazamenni. Te ezt kitapasztaltad.",
            "Az utolsó napra tartogatod magad. A hét addig izgulhat.",
        ]
        default: [
            "Hétvégén? Az ötöseid nem ismerik a munkaidőt.",
            "A legjobb napod hétvégére esik. Az órarended erről nem tud.",
            "Hétvégi ötösök. Van, aki ilyenkor alszik.",
        ]
        }
        switch Calendar.hu.component(.month, from: r.month) {
        case 12: all.append("Decemberben ez is egyfajta adventi naptár.")
        case 1: all.append("A félév mindig váratlanul érkezik.")
        case 5: all.append("Májusban valakinek feltűnt, hogy mindjárt vége az évnek.")
        default: break
        }
        return all
    }

    private static func pressure(_ p: YearRecap.Pressure) -> [String] {
        switch (p.big - p.small).hundredths {
        case 20...: [
            "Nagy tét kell, hogy felébredj. Akkor viszont nagyon.",
            "A kis jegy a főpróba. Az előadás jobban sikerült.",
            "Amikor duplán számít, duplán figyelsz.",
        ]
        case ...(-20): [
            "A sok kicsi sokra megy. A nagy meg elvisz belőle.",
            "Kicsiben jobban megy. Kár, hogy a nagy számít többet.",
            "A főpróba jobban sikerült, mint a premier. Szólj a rendezőnek.",
        ]
        default: [
            "Röpdoga vagy nagydolgozat, neked egyre megy. Az átlagod sem vette észre.",
            "Téged a 200 százalék sem hat meg. Vagy jó idegeid vannak, vagy jó színész vagy.",
            "Ugyanaz téttel és tét nélkül. A pulzusmérőd biztosan unatkozik.",
        ]
        }
    }

    private static func duel(_ d: YearRecap.Duel, _ r: YearRecap) -> [String] {
        if d.won == d.lost { return [
            "Döntetlen. Az osztályátlaggal most már tegeződhettek.",
            "Döntetlen, büntetők nélkül. A közönség a büfében várta ki a végét.",
            "Az osztályátlag rád nézett, és magára ismert.",
        ] }
        if d.won > d.lost, d.lost == 0 { return [
            "Vereség nélkül. Az osztályátlag fellebbezne, de nincs hova.",
            "Az osztályátlag is pályára lépett. Az eredményen ez nem látszik.",
            "Kapott gól nélkül. Kapus nem is kellett, csak te.",
        ] }
        var all: [String]
        if d.won > d.lost {
            all = [
                "Az osztályátlag visszavágót kér. Nem muszáj válaszolni.",
                "Az osztályátlag kezet fogott, és csendben elhagyta a pályát.",
                "A győztestől nem szokás megkérdezni, mennyire volt szoros.",
            ]
            if d.lead.hundredths >= 30, !r.isFailed(d.best) { all.append("\(d.best.name): itt az osztályátlag már csak a hátadat látta.") }
        } else {
            all = [
                "Az osztályátlag nyert. Igaz, ő egy egész osztállyal jött.",
                "Hagytad nyerni az osztályátlagot. Szép gesztus.",
                "Kikaptál az osztályátlagtól. A válogatottnál ezt tanulságos meccsnek hívják.",
            ]
            if d.won == 1, !r.isFailed(d.best) { all.append("\(d.best.name): a becsületgól megvolt.") }
        }
        return all
    }

    private static func missed(_ m: YearRecap.Missed) -> [String] {
        var all: [String]
        switch m.lessons {
        case 0 where m.lates == 0: return [
            "Minden órán ott voltál. Testben biztosan.",
            "Egyetlen hiányzás sem. Hozzád lehetne igazítani az iskola óráját.",
            "Sehol egy hiányzás. Ha egyszer nem jössz, téged keresni fognak.",
        ]
        case 0: all = [
            "Mindenhol ott voltál, csak nem mindig az elején.",
            "Hiányzásod nincs. Az első perceket viszont másoktól tudod.",
            "A becsengetést inkább javaslatnak vetted. De a végén mindig ott ültél.",
        ]
        case ...20: all = [
            "Ez a hiányzások kóstolója.",
            "Ezt még a büfés sem vette észre.",
            "Statisztikailag te az iskola berendezéséhez tartozol.",
        ]
        case ...55:
            // the extended films together: 726 minutes
            let times = [2: " Kétszer.", 3: " Háromszor."][m.lessons * 45 / 726] ?? ""
            all = [
                "Ennyi idő alatt a teljes, bővített Gyűrűk Ura is lement volna.\(times)",
                "A füzeted néhány fejezete máig ismeretlen szerzőtől származik.",
                "Kihagytál pár epizódot. A történet így is érthető.",
            ]
        default: all = [
            // about 200 km, 42 hours or more
            "Ennyi idő alatt a Balatont is körbesétálhattad volna.",
            "A névsorolvasás nálad gyakran költői kérdés volt.",
            "A padod sokszor egyedül képviselt. Egy rossz szava sem volt rád.",
        ]
        }
        let full = m.lateMinutes / 45
        if full >= 1 {
            let words = ["egy", "két", "három", "négy", "öt", "hat"]
            all.append("A késéseidből kijön \(full > words.count ? "\(full)" : words[full - 1]) teljes tanóra, kamatmentes részletekben.")
        }
        return all
    }

    private static func nemesis(_ s: YearRecap.Score, _ r: YearRecap) -> [String] {
        let a = s.average.hundredths
        // failed, or an average that means it: no joke of that
        if r.isFailed(s.subject) || a < 200 {
            let end = r.reportCard.first { $0.subject.id == s.subject.id }?.level ?? 1
            guard end > 1 else { return [
                "Van ilyen év. Egy tárgy ettől még csak egy tárgy.",
                "Ez egy tárgyról szól, nem rólad.",
                "Ami idén nem jött össze, később még összejöhet.",
            ] }
            let name = ["kettes", "hármas", "négyes", "ötös"][end - 2]
            return [
                "Az év végi jegyed mégis \(name) lett. Ezt kiharcoltad.",
                "A bizonyítványodban viszont \(name) áll. Megvan.",
                "Nehéz volt, de a végére \(name) lett belőle.",
            ]
        }
        let all = switch a {
        case 450...: [
            "Leggyengébbnek ez gyanúsan erős.",
            "Minden történetbe kell egy gonosz. A tiéd kicsit gyengére sikerült.",
            "Valaminek utolsónak is kell lennie. Ez emelt fővel az.",
        ]
        case 350...: [
            "Udvarias ellenfél volt: nem bántott, csak bosszantott.",
            "Ha ez a legrosszabb, akkor a legrosszabb egész jó.",
            "Kijöttetek egymással, csak nem nevetett a vicceiden.",
        ]
        case 250...: [
            "Kapcsolati állapot: bonyolult.",
            "Nem győzött le, csak minden héten megpróbálta.",
            "Nem lettetek barátok. A tankönyv is tartotta a távolságot.",
        ]
        default: [
            "Olyan volt, mint az időjárás: ki kellett várni.",
            "Itt a csengő volt a legjobb barátod.",
            "Idén ez a tárgy nyert. A fáradtság kölcsönös.",
        ]
        }
        if a < 350, let jokes = Theme(s.subject)?.worst { return jokes + [all[0]] }
        return all
    }

    private static func reportCard(_ r: YearRecap) -> [String] {
        let card = r.reportCard
        // no joke of a failed subject; the page after this one is the student's personality
        if !r.failed.isEmpty { return [
            "A bizonyítvány egy évről szól. A következő oldal már rólad.",
            "Ezeket a jegyeket egy évre kaptad, nem egy életre.",
            "Ami nem sikerült, azt még lehet pótolni.",
        ] }
        guard let average = r.reportAverage else { return [
            "Egyetlen osztályzat sincs benne. Pihen a számológép.",
            "Szöveges bizonyítvány: itt tényleg lehet olvasni a sorok között.",
            "Ezt nem lehet átlagolni. Elmesélni annál inkább.",
        ] }
        var all = switch average.hundredths {
        case 500... where r.allFives: [
            "Csupa ötös. A fantáziátlanságnak ez a legszebb formája.",
            "Ehhez már csak a meglepett arcot kell begyakorolni.",
            "Egyetlen számjeggyel le lehet írni az egészet.",
        ]
        case 450...: [
            "Ezt véletlenül az asztalon lehet felejteni. Kinyitva.",
            "A nagyszülőknek ezt kétszer is meg lehet mutatni.",
            "Ehhez nem kell kísérőszöveg. Még ez sem.",
        ]
        case 350...: [
            "Van benne jó is, meg jellem is.",
            "Vegyes felvágott, de a jobbik fajtából.",
            "Bekeretezni nem kell, de eldugni sem.",
        ]
        case ..<300: [
            "Ebben több munka van, mint amennyi a számokon látszik.",
            "Nem hibátlan, de a tiéd, és túl vagy rajta.",
            r.unfinished ? "Bekeretezni nem kötelező. Büszkének lenni rá szabad." : "Minden tárgy megvan. Ezért idén meg kellett dolgozni.",
        ]
        default: [
            "Nem a számok tesznek naggyá. Szerencsére.",
            "Az élet nem a jegyekről szól. Ezt most könnyű belátni.",
            "Őszinte bizonyítvány, nem szépít semmit.",
        ]
        }
        let steps = card.compactMap { f in f.level.flatMap { l in f.half.map { (f.subject, l - $0) } } }
        let up = steps.filter { $0.1 > 0 }, down = steps.filter { $0.1 < 0 }
        if let best = up.max(by: { $0.1 < $1.1 }) { all.append("\(best.0.name): félévkor ez még nem így nézett ki.") }
        if up.count >= down.count + 2 { all.append("Félév óta több a felfelé mutató nyíl. A tavasz neked dolgozott.") }
        if down.count >= up.count + 2 { all.append("Félév óta több a lefelé mutató nyíl. " + (average >= 3.5 ? "A tavasz láthatóan másra kellett." : "A második félév nehezebb volt.")) }
        return all
    }
}

extension RecapCopy {
    /// A subject's own picture.
    static func emoji(_ subject: Subject) -> String {
        if subject.raw.lowercased().contains("testnevelés") { return "⚽️" }
        return switch Theme(subject) {
        case .sport: "⚽️"
        case .literature: "📖"
        case .math: "📐"
        case .physics: "🧲"
        case .chemistry: "🧪"
        case .biology: "🌱"
        case .history: "🏛️"
        case .geography: "🌍"
        case .computers: "💻"
        case .language: "💬"
        case .art: "🎨"
        case .music: "🎵"
        case nil: "📚"
        }
    }
}

/// The subjects with jokes of their own, by KRÉTA's name for them.
private enum Theme {
    case sport, literature, math, physics, chemistry, biology, history, geography, computers, language, art, music

    init?(_ subject: Subject) {
        let name = subject.raw.lowercased()
        func has(_ parts: String...) -> Bool { parts.contains { name.contains($0) } }
        // for students who may not do the rest: no word of benches, running or ropes
        if has("gyógytest", "könnyített test") { return nil }
        if has("testnevelés") { self = .sport }
        // before literature ("zeneirodalom")
        else if has("zene", "szolfézs") || name.hasPrefix("ének") || name.hasSuffix("ének") { self = .music }
        else if has("irodalom") { self = .literature }
        else if has("matematika") { self = .math }
        else if has("fizika") { self = .physics }
        else if has("kémia") { self = .chemistry }
        else if has("biológia") { self = .biology }
        else if has("történelem") { self = .history }
        else if has("földrajz") { self = .geography }
        else if has("informatika", "digitális kultúra", "programoz", "szoftver", "adatbázis") { self = .computers }
        else if has("tánc", "kürt") { return nil }  // "latin-amerikai táncok", "franciakürt"
        else if has("angol", "német", "francia", "olasz", "spanyol", "orosz", "latin", "idegen nyelv")
                    || name.hasSuffix(" nyelv") && !name.hasSuffix("magyar nyelv") { self = .language }
        else if has("vizuális") || name.hasPrefix("rajz") { self = .art }  // not "műszaki rajz"
        else { return nil }
    }

    /// For an average of 4 or better.
    var best: [String] {
        switch self {
        case .sport: ["Az egyetlen tárgy, ahol a futás nem menekülés.", "Ezt az első helyet szó szerint kiizzadtad."]
        case .literature: ["Erre gondolt a költő.", "Költői túlzás nélkül ez a legjobb tárgyad."]
        case .math: ["A közös pizzát mostantól te osztod el.", "Ha kérdezik, mire jó a matek: például egy első helyre."]
        case .physics: ["A gravitáció mindent lehúz. Ezt az átlagot nem.", "Newtonnak ehhez egy alma kellett, neked egy tanév."]
        case .chemistry: ["Elemedben voltál. Egyszerre mind a 118-ban.", "Az év legerősebb kötése: te és ez a tárgy."]
        case .biology: ["Természetes kiválasztódás: a tárgyaid közül ez maradt talpon.", "Evolúciós előnyben vagy. Főleg dolgozatoknál."]
        case .history: ["A történelmet a győztesek írják. Te dolgozatban.", "A csatákat mások nyerték benne, a jegyeket te."]
        case .geography: ["Megvan az a pont a térképen, ahol otthon vagy.", "Navigáció nélkül találtál fel a csúcsra."]
        case .computers: ["Itt minden működött, pedig újra sem kellett indítani.", "A jutalmad: mostantól te javítod a rokonok nyomtatóját."]
        case .language: ["Most már hivatalos: a sorozatnézés is tanulás volt.", "Ezzel külföldön is el tudsz dicsekedni. Külföldiül."]
        case .art: ["Művészlélek vagy, és ezt most jegyek is igazolják.", "Ebből kiállítást lehetne nyitni, pogácsával."]
        case .music: ["Művészlélek vagy, és ezt most jegyek is igazolják.", "Ebből koncertet lehetne adni, pogácsával."]
        }
    }

    /// For an average under 3,5.
    var worst: [String] {
        switch self {
        case .sport: ["A kispad is a csapat része.", "Kötélmászás közben sajnos senki sem tud súgni."]
        case .literature: ["Mire gondolt a költő? Ez idén sem derült ki.", "Olyan volt, mint egy kötelező: hosszú, és a film sem segített."]
        case .math: ["Egész évben az x-et kerested. Ő végig tudta, hol vagy.", "Itt már a betűk is számok, és egyik sem áll a te oldaladon."]
        case .physics: ["A súrlódás elvileg elhanyagolható. Köztetek nem volt az.", "Légellenállás nélkül biztosan könnyebb lett volna."]
        case .chemistry: ["Volt köztetek kémia. Sajnos pont ez.", "Köztetek nem jött létre kötés."]
        case .biology: ["A mitokondrium a sejt erőműve. A többi részletkérdés.", "Az evolúció is lassan haladt. Végül abból is lett valami."]
        case .history: ["Több is veszett Mohácsnál.", "Egy évszám négy számjegy. Az négy lehetőség a tévedésre."]
        case .geography: ["Idén itt tévedtél el a legtöbbször.", "A kontinensek is lassan mozdulnak. Adj neki időt."]
        case .computers: ["Ki- és bekapcsolni már próbáltad, ugye?", "Hiába a Mentés másként, az átlag ugyanaz maradt."]
        case .language: ["Van, amit nem lehet lefordítani. Például ezt az átlagot.", "Két nyelven is el tudod mondani, hogy otthon maradt a házi."]
        case .art, .music: ["A nagy művészeket sem értették meg a maguk korában.", "A közönség még nem érett meg rád."]
        }
    }
}
