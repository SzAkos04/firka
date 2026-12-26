import Foundation

/// What kind of student the year shows, on a card of any colour but the page's. The order is the rule: the first that fits wins, the rare ones before the common ones.
enum Persona: String, CaseIterable {
    case machine, furniture, ghost, comeback, late, terminator, monday, factory, genius, lifter, suspect, survivor, extremes, collector, finisher,
         fours, saver, middle

    var name: String { card.name }
    var emoji: String { card.emoji }
    var text: String { card.text }
    var color: RecapColor { card.color }

    private var card: (name: String, emoji: String, text: String, color: RecapColor) {
        switch self {
        case .machine: ("Kitűnő gépezet", "🤖", "Minden tárgyból hibátlan végtermék. Karbantartás nyáron, vízparton.", .blue)
        case .furniture: ("Leltári tétel", "🪑", "Mindig ott voltál, és mindig időben. Nyáron valaki majd leporol.", .green)
        case .ghost: ("Szellemdiák", "👻", "Hol itt vagy, hol nem. Az osztályképen azért jó lenne látszani.", .berry)
        case .comeback: ("A nagy visszatérő", "🪃", "Volt egy pont, ahonnan ritkán indul járat felfelé. Te felszálltál rá.", .green)
        case .late: ("Akadémiai negyedóra", "⏰", "Az óra eleje nálad csak ajánlott irodalom. A lényegre többnyire azért odaérsz.", .blue)
        case .terminator: ("Témazáró-terminátor", "🦾", "A nagydolgozat jobban fél tőled, mint te tőle. A röpdogáknak erről ne szólj.", .red)
        case .monday: ("Hétfői csoda", "☕️", "Hétfőnként vagy csúcson, pedig ez elvileg lehetetlen. A tudomány dolgozik a magyarázaton.", .berry)
        case .factory: ("Ötösgyáros", "🏭", "Ha beindul a gyártósor, nincs, aki leállítsa. Az ötösöket raklapon kellene szállítani.", .red)
        case .genius: ("Egytantárgyas zseni", "🔬", "Van egy tárgy, amelyben nem ismersz tréfát. A többi erről tud, és tiszteletben tartja.", .blue)
        case .lifter: ("Átlagemelő", "🏋️", "Az osztályátlagot te cipeled felfelé. Az osztály a liftben áll, és integet.", .berry)
        case .suspect: ("Kitűnőgyanús", "🕵️", "A tökéletestől pár jegy választ el. Azok a jegyek pontosan tudják, kik ők.", .berry)
        case .survivor: ("Túlélő", "🏕️", "Nem volt szép, nem volt könnyű, de itt vagy. Rólad a természetfilmesek forgatnának.", .green)
        case .extremes: ("Két véglet", "🎭", "Van tárgy, amelyet taníthatnál, és van, amelyet inkább kerülnél. Az átlagod köztük a békebíró.", .red)
        case .collector: ("Jegygyűjtő", "📚", "Mások bélyeget gyűjtenek, te érdemjegyet. A te albumod legalább nem porosodik.", .blue)
        case .finisher: ("Hajrázó", "🏁", "Szeptemberben még csak bemelegítettél, a végén sprinteltél. A rajt amúgy is túlértékelt.", .red)
        case .fours: ("Négyeskirály", "🍀", "Az ötösért tanulni kell, a hármasért magyarázkodni. A négyes maga a béke.", .green)
        case .saver: ("Takarékláng", "🔋", "Pont annyi energiát adsz bele, amennyi kell. A bolygó hálás érte.", .green)
        case .middle: ("Arany középút", "👌", "Se dráma, se csoda, csak egy rendes tanév. Film nem készül belőle, de jó volt benne lenni.", .green)
        }
    }

    fileprivate func fits(_ r: YearRecap) -> Bool {
        switch self {
        case .machine: r.reportCard.count >= 3 && r.allFives
        case .furniture: r.missedKnown && r.missed.lessons == 0 && r.missed.lates == 0
        case .ghost: r.missed.lessons >= 100
        case .comeback: r.comeback.map { ($0.to - $0.from).hundredths >= 100 } ?? false
        case .late: r.missed.lateMinutes >= 60
        case .terminator: r.pressure.map { $0.big >= 4 && ($0.big - $0.small).hundredths >= 30 } ?? false
        // a fifth of the fives would be any Monday
        case .monday: r.rhythm.map { $0.weekday == 2 && $0.weekdayFives >= 10 && $0.weekdayFives * 10 >= r.counts[4] * 3 } ?? false
        case .factory: r.streak.map { $0.length >= 10 } ?? false
        case .genius: r.top.count >= 2 && r.top[0].average >= 4.5 && (r.top[0].average - r.top[1].average).hundredths >= 50
        case .lifter: r.duel.map { $0.won >= 5 && $0.won >= 5 * $0.lost } ?? false
        case .suspect: r.reportAverage.map { $0.hundredths >= 450 } ?? false
        case .survivor: r.average.map { $0.hundredths < 275 } ?? false
        case .extremes: if let best = r.top.first, let worst = r.nemesis { (best.average - worst.average).hundredths >= 200 } else { false }
        case .collector: r.gradeCount >= 130
        case .finisher: r.fullYear && r.rhythm.map { [5, 6].contains(Calendar.hu.component(.month, from: $0.month)) } ?? false
        case .fours: r.modes == [4]
        case .saver: r.modes == [3]
        case .middle: true
        }
    }
}

extension YearRecap {
    var persona: Persona { Persona.allCases.first { $0.fits(self) } ?? .middle }

    /// A five in every subject, none still to come.
    var allFives: Bool { !unfinished && !reportCard.isEmpty && reportCard.allSatisfy { $0.level == 5 } }

    /// The grades given most often, more than one in a tie; none without a grade.
    var modes: [Int] {
        guard let most = counts.max(), most > 0 else { return [] }
        return counts.indices.filter { counts[$0] == most }.map { $0 + 1 }
    }
}
