import Foundation

/// What kind of student the year shows. The order is the rule: the first that fits wins, the rare ones before the common ones.
enum Persona: String, CaseIterable {
    case machine, furniture, ghost, comeback, late, terminator, monday, factory, genius, lifter, suspect, survivor, extremes, collector, finisher,
         fours, saver, middle

    var name: String { card.name }
    var emoji: String { card.emoji }
    var text: String { card.text }

    private var card: (name: String, emoji: String, text: String) {
        switch self {
        case .machine: ("Kitűnő gépezet", "🤖", "Minden tárgyból hibátlan végtermék. Karbantartás nyáron, vízparton.")
        case .furniture: ("Leltári tétel", "🪑", "Mindig ott voltál, és mindig időben. Nyáron valaki majd leporol.")
        case .ghost: ("Szellemdiák", "👻", "Hol itt vagy, hol nem. Az osztályképen azért jó lenne látszani.")
        case .comeback: ("A nagy visszatérő", "🪃", "Volt egy pont, ahonnan ritkán indul járat felfelé. Te felszálltál rá.")
        case .late: ("Akadémiai negyedóra", "⏰", "Az óra eleje nálad csak ajánlott irodalom. A lényegre többnyire azért odaérsz.")
        case .terminator: ("Témazáró-terminátor", "🦾", "A nagydolgozat jobban fél tőled, mint te tőle. A röpdogáknak erről ne szólj.")
        case .monday: ("Hétfői csoda", "☕️", "Hétfőnként vagy csúcson, pedig ez elvileg lehetetlen. A tudomány dolgozik a magyarázaton.")
        case .factory: ("Ötösgyáros", "🏭", "Ha beindul a gyártósor, nincs, aki leállítsa. Az ötösöket raklapon kellene szállítani.")
        case .genius: ("Egytantárgyas zseni", "🔬", "Van egy tárgy, amelyben nem ismersz tréfát. A többi erről tud, és tiszteletben tartja.")
        case .lifter: ("Átlagemelő", "🏋️", "Az osztályátlagot te cipeled felfelé. Az osztály a liftben áll, és integet.")
        case .suspect: ("Kitűnőgyanús", "🕵️", "A tökéletestől pár jegy választ el. Azok a jegyek pontosan tudják, kik ők.")
        case .survivor: ("Túlélő", "🏕️", "Nem volt könnyű év, de itt vagy. Rólad a természetfilmesek forgatnának.")
        case .extremes: ("Két véglet", "🎭", "Van tárgy, amelyet taníthatnál, és van, amelyet inkább kerülnél. Az átlagod köztük a békebíró.")
        case .collector: ("Jegygyűjtő", "📚", "Mások bélyeget gyűjtenek, te érdemjegyet. A te albumod legalább nem porosodik.")
        case .finisher: ("Hajrázó", "🏁", "Szeptemberben még csak bemelegítettél, a végén sprinteltél. A rajt amúgy is túlértékelt.")
        case .fours: ("Négyeskirály", "🍀", "Az ötösért tanulni kell, a hármasért magyarázkodni. A négyes maga a béke.")
        case .saver: ("Takarékláng", "🔋", "Pont annyi energiát adsz bele, amennyi kell. A bolygó hálás érte.")
        case .middle: ("Arany középút", "👌", "Se dráma, se csoda, csak egy rendes tanév. Film nem készül belőle, de jó volt benne lenni.")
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
        case .extremes: if let best = r.top.first, let worst = r.nemesis { best.average >= 4 && (best.average - worst.average).hundredths >= 200 } else { false }
        case .collector: r.gradeCount >= 130
        case .finisher: r.fullYear && r.rhythm.map { [5, 6].contains(Calendar.hu.component(.month, from: $0.month)) } ?? false
        case .fours: r.modes == [4]
        case .saver: r.modes == [3]
        case .middle: true
        }
    }
}

extension YearRecap {
    var persona: Persona {
        let first = Persona.allCases.first { $0.fits(self) } ?? .middle
        // three down since the half-year: no sprint at the end, not "just enough", no "no drama"; a subject failed: no joke of
        // the grades missing or of a subject to avoid either
        let steps = reportCard.map(RecapReportCardPage.step)
        let fell = steps.count { $0 < 0 } >= 3 && steps.reduce(0, +) <= -2
        let untrue: [Persona] = !failed.isEmpty ? [.suspect, .extremes, .finisher, .saver, .middle] : fell ? [.finisher, .saver, .middle] : []
        return untrue.contains(first) ? .survivor : first
    }

    /// A five in every subject, none still to come. Conduct and diligence are graded in words, and are no subjects.
    var allFives: Bool {
        let subjects = reportCard.filter { $0.level != nil || !$0.conduct }
        return !unfinished && !subjects.isEmpty && subjects.allSatisfy { $0.level == 5 }
    }

    /// How many subjects the report card has.
    var subjectCount: Int { reportCard.filter { !$0.conduct }.count }

    var failed: [Final] { reportCard.filter(\.failed) }
    var passed: [Final] { reportCard.filter(\.passed) }

    func isFailed(_ s: Subject) -> Bool { failed.contains { $0.subject.id == s.id } }

    /// The grades given most often, more than one in a tie; none without a grade.
    var modes: [Int] {
        guard let most = counts.max(), most > 0 else { return [] }
        return counts.indices.filter { counts[$0] == most }.map { $0 + 1 }
    }
}

extension YearRecap.Final {
    var conduct: Bool { subject.isConduct }

    /// No pass: a 1, or KRÉTA's words in place of one. Conduct is neither passed nor failed.
    var failed: Bool { !conduct && (level.map { $0 == 1 } ?? says(["nem osztályozható", "nem értékelhető", "nem felelt meg"])) }

    /// What says so: a teacher's other words, or an exemption, are neither a pass nor a failure.
    var passed: Bool { !conduct && (level.map { $0 >= 2 } ?? (!failed && says(["kiváló", "kitűn", "jól", "megfelel", "részt vett"]))) }

    private func says(_ starts: [String]) -> Bool { [words ?? "", shown].contains { text in starts.contains { (text.spaced ?? "").lowercased().hasPrefix($0) } } }
}

extension Subject {
    /// Conduct and diligence are no subjects.
    var isConduct: Bool { ["magatartás", "szorgalom"].contains(raw.lowercased()) }
}
