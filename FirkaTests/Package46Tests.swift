import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Firka

/// Package 4.6: the rules behind the refined screens (Budapest's days whatever the phone's zone).
@Suite("Package 4.6: UI rules")
struct Package46Tests {
    func event(_ day: Date, _ name: String, days: Int = 0) -> Lesson {
        Lesson(id: "\(name)|\(day.timeIntervalSince1970)", kind: .event, start: day, end: days == 0 ? day : day.adding(days: days), name: name)
    }
    func winter(_ days: ClosedRange<Int>, weekends: Bool = false) -> [Lesson] {  // days after 21 December 2026, a Monday
        days.map { budapest(2026, 12, 21).adding(days: $0) }.filter { weekends || !Calendar.hu.isDateInWeekend($0) }
            .map { event($0, "Téli szünet (Nem órarendi nap) (\($0.hu("EEEE").capitalizedFirst))") }
    }
    /// A school week's lessons: Monday to Friday.
    func school(_ monday: Date) -> [Lesson] { (0..<5).map { lesson("s\(monday.timeIntervalSince1970)-\($0)", day: monday.adding(days: $0), from: 480) } }
    let before = budapest(2026, 12, 14), after = budapest(2027, 1, 4)

    @Test("#244 an event's name without KRÉTA's notes and the day's own weekday; its own brackets stay; the source is untouched", arguments: [
        ("Téli szünet (Nem órarendi nap) (Kedd)", "Téli szünet"), ("Téli szünet  (nem  órarendi nap)(kedd)", "Téli szünet"),
        ("Karácsonyi műsor (díszterem)", "Karácsonyi műsor (díszterem)"), ("Projektnap (Nem órarendi nap) (9. évfolyam)", "Projektnap (9. évfolyam)"),
        ("Áthelyezett munkanap (Órarendi nap) (Hétfő)", "Áthelyezett munkanap (Hétfő)"), ("(Kedd)", "(Kedd)"), ("", "Esemény"), ("Szalagavató", "Szalagavató"),
    ])
    func eventTitles(_ raw: String, _ shown: String) {
        let e = event(budapest(2026, 12, 22), raw)  // a Tuesday
        #expect(e.eventTitle == shown && e.name == raw)
    }

    @Test("#244 #247 a break by exactly its name: across the weekend and the year, its range only when both ends are known")
    func winterBreak() {
        let all = school(before) + winter(0...11) + school(after)
        let b = SchoolBreak.find(all) { _ in true }
        #expect(b == [SchoolBreak(title: "Téli szünet", start: budapest(2026, 12, 21), last: budapest(2027, 1, 1), startKnown: true, endKnown: true)])
        #expect(b.first?.range == "December 21. – január 1." && b.first?.symbol == "snowflake")
        #expect(b.first?.contains(budapest(2026, 12, 27)) == true, "the Sunday inside it")
        #expect(b.first?.contains(budapest(2026, 12, 20)) == false && b.first?.contains(budapest(2027, 1, 2)) == false, "no weekend outside KRÉTA's days is added")
        #expect(SchoolBreak.find(school(before) + winter(0...13, weekends: true) + school(after)) { _ in true }.first?.range == "December 21. – január 3.", "weekends listed too")
        // what isn't downloaded says nothing of an end
        let known = Set([before, before.adding(days: 7), before.adding(days: 14)])
        let cut = SchoolBreak.find(school(before) + winter(0...11)) { known.contains($0) }.first
        #expect(cut?.startKnown == true && cut?.endKnown == false && cut?.range == nil, "the downloaded weeks end with it")
        #expect(SchoolBreak.find(winter(0...11) + school(after)) { $0 != before }.first?.range == nil, "nor of a start")
        #expect(SchoolBreak.find(school(before) + winter(0...11)) { _ in true }.first?.range == nil, "a week after it without a single lesson proves no end")
        // an unknown week in the middle: two pieces, not one across it
        let gap = SchoolBreak.find(school(before) + winter(0...4) + winter(14...18) + school(budapest(2027, 1, 11))) { $0 != budapest(2026, 12, 28) }
        #expect(gap.count == 2 && gap.allSatisfy { $0.range == nil })
    }

    @Test("#247 not joined or painted: other names, a lesson's day, a working Saturday; a non-teaching holiday inside is the break's")
    func breaksApart() {
        let monday = budapest(2026, 10, 26)
        let autumn = (0..<5).map { event(monday.adding(days: $0), "Őszi szünet") }
        #expect(SchoolBreak.find(school(monday.adding(days: -7)) + autumn + school(monday.adding(days: 7))) { _ in true }.map(\.range) == ["Október 26. – október 30."])
        #expect(SchoolBreak.find([event(monday, "Őszi szünet"), event(monday.adding(days: 1), "Tanítási szünet")]) { _ in true }.map(\.title) == ["Őszi szünet", "Tanítási szünet"])
        let held = SchoolBreak.find(autumn + [lesson("x", day: monday.adding(days: 2), from: 480)]) { _ in true }
        #expect(held.map(\.start) == [monday, monday.adding(days: 3)] && !held.contains { $0.contains(monday.adding(days: 2)) }, "a day with a lesson isn't free")
        let saturday = monday.adding(days: 5), second = (7..<10).map { event(monday.adding(days: $0), "Őszi szünet") }
        #expect(SchoolBreak.find(autumn + second) { _ in true }.count == 1)
        #expect(SchoolBreak.find(autumn + second + [event(saturday, "Áthelyezett munkanap (Órarendi nap) (Szombat)")]) { _ in true }.count == 2, "a working Saturday ends it")
        #expect(SchoolBreak.find(autumn + second + [lesson("y", day: saturday, from: 480, cancelled: true)]) { _ in true }.count == 2, "a school day even with its lesson cancelled")
        let holiday = event(monday.adding(days: 2), "Munkaszüneti nap (Nem órarendi nap)")
        #expect(SchoolBreak.find(autumn.filter { $0.start != holiday.start } + [holiday]) { _ in true }.count == 1)
        #expect(SchoolBreak.find(autumn.filter { $0.start != holiday.start } + [event(holiday.start, "Sportnap")]) { _ in true }.count == 2, "an unexplained day isn't filled in")
        for name in ["Szünetelő szakkörök", "A téli szünet előtti utolsó nap", "Munkaszüneti nap", "Téli szünet (Órarendi nap)"] {
            #expect(SchoolBreak.find([event(monday, name)]) { _ in true }.isEmpty, "\(name)")
        }
        #expect(SchoolBreak.find([event(monday, "Nyári szünet", days: 10)]) { _ in true }.first?.last == monday.adding(days: 9), "one event of several days")
    }

    @Test("#248 the whole range only when every week it covers is downloaded; what is cached of a failed one still shows the break")
    func breakCoverage() {
        let failed = budapest(2026, 12, 28), fails = { (d: Date) in d != failed }
        let long = [event(budapest(2026, 12, 21), "Téli szünet (Nem órarendi nap)", days: 14)]
        for (name, days) in [("daily", winter(0...13, weekends: true)), ("one event", long)] {
            let all = school(before) + days + school(after)
            #expect(SchoolBreak.find(all) { _ in true }.map(\.range) == ["December 21. – január 3."], "\(name)")
            let cut = SchoolBreak.find(all, isLoaded: fails)
            #expect(!cut.isEmpty && cut.allSatisfy { $0.range == nil }, "\(name): a failed week inside it: \(cut.map(\.range))")
            #expect(cut.contains { $0.contains(budapest(2026, 12, 22)) } && cut.contains { $0.contains(budapest(2026, 12, 30)) }, "\(name): its days still are the break's")
            #expect(SchoolBreak.find(all) { $0 != budapest(2026, 12, 21) }.allSatisfy { $0.range == nil }, "\(name): its first week failed")
        }
        // a month's end inside it, no year's
        let monday = budapest(2026, 10, 26), autumn = (0..<12).map { event(monday.adding(days: $0), "Őszi szünet") }
        let around = school(monday.adding(days: -7)) + autumn + school(monday.adding(days: 14))
        #expect(SchoolBreak.find(around) { _ in true }.map(\.range) == ["Október 26. – november 6."])
        #expect(SchoolBreak.find(around) { $0 != monday.adding(days: 7) }.allSatisfy { $0.range == nil })
    }

    @Test("#250 KRÉTA's notes are read alike whatever their spaces and capitals: a working day ends a break", arguments: [
        "(Órarendi nap)", "(Órarendi  nap)", "( órarendi nap )", "(ÓRARENDI NAP)", "(Órarendi\u{00A0}nap)",
    ])
    func workingSaturdayNotes(_ note: String) {
        let monday = budapest(2026, 10, 26), saturday = monday.adding(days: 5)
        let days = (0..<5).map { event(monday.adding(days: $0), "Őszi szünet") } + (7..<10).map { event(monday.adding(days: $0), "Őszi szünet") }
        let working = event(saturday, "Áthelyezett munkanap \(note) (Hétfő)")
        #expect(working.saysTeaching && !working.saysNoTeaching && working.eventTitle == "Áthelyezett munkanap (Hétfő)", "the replacement weekday stays")
        for rows in [[], [lesson("z", day: saturday, from: 480)]] {
            let found = SchoolBreak.find(days + [working] + rows) { _ in true }
            #expect(found.count == 2 && !found.contains { $0.contains(saturday) }, "\(note), \(rows.count) lessons")
        }
    }

    @Test("#250 a non-teaching day is the break's unless it is another named break; that one bounds it")
    func namedBreaksApart() {
        let monday = budapest(2026, 10, 26), wednesday = monday.adding(days: 2)
        let autumn = [0, 1, 3, 4].map { event(monday.adding(days: $0), "Őszi szünet (Nem órarendi nap)") }
        let around = school(monday.adding(days: -7)) + school(monday.adding(days: 7))
        #expect(SchoolBreak.find(around + autumn + [event(wednesday, "Munkaszüneti nap ( NEM  órarendi nap )")]) { _ in true }.map(\.range) == ["Október 26. – október 30."])
        let apart = SchoolBreak.find(around + autumn + [event(wednesday, "Tanítási szünet (Nem órarendi nap)")]) { _ in true }
        #expect(apart.map(\.title) == ["Őszi szünet", "Tanítási szünet", "Őszi szünet"], "\(apart.map(\.title))")
        #expect(apart.first?.range == "Október 26. – október 27.", "the other break is its end")
        #expect(SchoolBreak.find(around + autumn + [event(wednesday, "Szalagavató")]) { _ in true }.count == 2, "an unrelated event explains nothing")
    }

    @Test("#252 a room KRÉTA fills with dashes is none on screen; the lesson keeps what came", arguments: ["-", "–", "--", " - ", "— —"])
    func dashRooms(_ raw: String) {
        var l = lesson("r", day: before, from: 480)
        l.room = raw
        var s = Snapshot()
        s.lessons = [l]
        #expect(!l.spoken.contains("terem"), "\(l.spoken)")
        #expect(s.widgetLessons.allSatisfy { $0.room == nil } && s.lessons[0].room == raw)
        l.room = "A-12"
        #expect(l.spoken.hasSuffix("terem: A-12"))
    }

    @Test("#246 #252 a room said as one, once", arguments: [
        ("0", "0-s terem"), ("100", "100-as terem"), ("1000", "1000-es terem"),
        ("7", "7-es terem"), ("21", "21-es terem"), ("204", "204-es terem"), ("3", "3-as terem"), ("105", "105-ös terem"), ("110", "110-es terem"), ("6", "6-os terem"),
        (" 21 ", "21-es terem"), ("F9", "F9-es terem"), ("B 12", "B 12-es terem"), ("IB.025", "IB.025 terem"), ("QBF13", "QBF13 terem"), ("K.287", "K.287 terem"), ("204/A", "204/A terem"), ("12.", "12. terem"), ("A", "A terem"),
        ("Tornaterem", "Tornaterem"), ("Tornaterem 2.", "Tornaterem 2."), ("Fizika labor", "Fizika labor"), ("12-es terem", "12-es terem"), ("terem 5", "terem 5"),
        ("Könyvtár", "Könyvtár"), ("Aula", "Aula"), ("II. emelet 14", "II. emelet 14"),
    ])
    func rooms(_ raw: String, _ shown: String) { #expect(raw.roomLabel == shown) }

    @Test("#235 an absence's day and second line: only what is known, no \"Hiányzás\"")
    func absenceRows() {
        let now = budapest(2026, 12, 22, 10)
        #expect(Absence.dayHeader(budapest(2026, 12, 11), now: now) == "December 11., péntek")
        #expect(Absence.dayHeader(budapest(2025, 12, 11), now: now) == "2025. december 11., csütörtök")
        #expect(Absence.dayHeader(budapest(2026, 12, 31), now: budapest(2027, 1, 1)) == "2026. december 31., csütörtök", "Budapest's year")
        let a = { (n: Int?, late: Bool, m: Int?, state: Absence.State, excuse: String?) in
            Absence(id: "a", subject: Subject(id: "s", raw: "x"), date: budapest(2026, 12, 11), lessonNumber: n, late: late, lateMinutes: m, state: state, excuse: excuse)
        }
        #expect(a(3, true, 5, .pending, nil).rowDetail() == "3. óra · 5 perc késés" && a(4, false, nil, .pending, nil).rowDetail() == "4. óra")
        #expect(a(3, true, nil, .pending, nil).rowDetail() == "3. óra · késés, ismeretlen időtartam" && a(nil, true, 0, .excused, nil).rowDetail() == "0 perc késés")
        #expect(a(nil, true, nil, .pending, nil).rowDetail() == "Késés, ismeretlen időtartam" && a(nil, false, nil, .unexcused, nil).rowDetail() == nil)
        #expect(a(0, false, nil, .excused, "Orvosi igazolás").rowDetail(day: true) == "Dec. 11. · 0. óra · Orvosi igazolás")
    }

    @Test("#233 the lateness once: its length, and how many to excuse; nothing without any")
    func lateSummary() {
        let late = { (m: Int?, state: Absence.State) in Absence(id: UUID().uuidString, subject: Subject(id: "s", raw: "x"), date: budapest(2026, 12, 1), late: true, lateMinutes: m, state: state) }
        func said(_ all: [Absence]) -> [String?] { AbsenceStats(all).lateSummary.map { [$0.length, $0.pending] } ?? [] }
        #expect(said([]) == [] && said([late(5, .pending)]) == ["5 perc", "1 igazolandó"] && said([late(5, .excused), late(7, .unexcused)]) == ["12 perc", nil])
        #expect(said([late(0, .excused)]) == ["0 perc", nil], "a real zero")
        #expect(said([late(nil, .pending)]) == ["ismeretlen időtartam", "1 igazolandó"] && said([late(nil, .pending), late(5, .pending)]) == ["legalább 5 perc", "2 igazolandó"])
        let s = AbsenceStats([late(5, .pending)])
        #expect(s.pending == 0 && s.justified == 0 && s.unjustified == 0, "never a missed lesson")
    }

    @Test("#238 a month by its name; the dates only when it's part of one")
    func months() {
        let r = { (a: Date, b: Date) in DayRange(start: a, last: b) }
        let dec = r(budapest(2026, 12, 1), budapest(2026, 12, 22)), nov = r(budapest(2026, 11, 1), budapest(2026, 11, 30)), one = r(budapest(2026, 11, 30), budapest(2026, 11, 30))
        #expect(StatsLogic.monthName(dec) == "December" && StatsLogic.monthPart(dec) == "dec. 1–22.")
        #expect(StatsLogic.monthName(nov) == "November" && StatsLogic.monthPart(nov) == nil)
        #expect(StatsLogic.monthName(one) == "November" && StatsLogic.monthPart(one) == "nov. 30.")
    }

    @Test("#241 the change in words: a number and one date only for a real one; every other state says itself")
    func changeWords() {
        let from = budapest(2026, 10, 1)
        func w(_ c: StatsLogic.Change) -> [String?] { let x = StatsLogic.changeWords(c); return [x.value, x.note] }
        #expect(w(.changed(from: from, before: 4.8, after: 4.28)) == ["−0,52", "Október 1. óta"])
        #expect(w(.unchanged(from: from, before: 4.5, after: 4.52)) == [nil, "Október 1. óta nincs érdemi változás."], "no \"0,00\" or \"+0,02\"")
        #expect(w(.notMidYear(from: from, before: 4, after: 4.2, cause: "félévi jegy miatt")) == ["+0,20", "Október 1. óta · félévi jegy miatt"])
        #expect(w(.notMidYear(from: from, before: 4, after: 4.2, cause: nil)) == ["+0,20", "Október 1. óta"])
        #expect(w(.noData) == [nil, "Még nincs jegy."] && w(.noNewGrades) == [nil, "Nincs új súlyozott évközi jegy."] && w(.insufficientHistory) == [nil, "Kevés adat az összevetéshez."])
    }

    @Test("#237 every bar carries its number only where none touches the next one's")
    func barNumbers() {
        let fits = { (width: Double, count: Int, size: DynamicTypeSize) in StatsLogic.everyValueFits(width: width, count: count, value: "4,40".width(.caption2, size)) }
        #expect(fits(300, 4, .large) && fits(300, 8, .large) && !fits(300, 10, .large))
        #expect(fits(300, 4, .accessibility1) && !fits(300, 6, .accessibility1) && !fits(0, 4, .large) && !fits(300, 0, .large))
        // #251 nine months at the largest ordinary size: a number is wider than its month's room
        #expect("4,40".width(.caption2, .xxxLarge) > 308.0 / 9 && !fits(308, 9, .xxxLarge) && fits(308, 4, .xxxLarge))
    }

    @Test("#251 the dates under a chart: as many as keep apart, evenly, each still at its own day; one always")
    func dateLabels() {
        // four days in September on narrow and wide charts, at ordinary and the largest text
        for (width, size) in [(CGFloat(240), DynamicTypeSize.large), (290, .xLarge), (290, .xxxLarge), (334, .xxxLarge), (334, .accessibility1), (300, .accessibility5)] {
            let xs = (0..<4).map { CGFloat($0) * (width - 20) / 3.67 }, widths = (10...13).map { "szept. \($0).".width(.caption2, size) }
            let shown = AverageChart.labelled(at: xs, widths: widths, in: width)
            let spans = shown.map { i in (min(max(0, xs[i] - widths[i] / 2), max(0, width - widths[i])), widths[i]) }
            #expect(!shown.isEmpty && zip(spans, spans.dropFirst()).allSatisfy { $0.0 + $0.1 + 6 <= $1.0 }, "\(width) \(size): \(shown)")
            #expect(Set(zip(shown, shown.dropFirst()).map { $1 - $0 }).count <= 1, "evenly")
        }
        #expect(AverageChart.labelled(at: [50, 150, 250], widths: [40, 40, 40], in: 300) == [0, 1, 2], "all where they fit")
        #expect(AverageChart.labelled(at: [0, 60], widths: [50, 50], in: 300) == [0], "the first moved in from the edge")
        #expect(AverageChart.labelled(at: [], widths: [], in: 300) == [] && AverageChart.labelled(at: [10], widths: [500], in: 300) == [0])
    }

    @Test("#249 a day's cards: its break once, listed that day or not, and the day's other events")
    func dayCards() {
        let monday = budapest(2026, 12, 21), long = event(monday, "Téli szünet (Nem órarendi nap)", days: 14)
        let gala = event(monday.adding(days: 3), "Szenteste (Nem órarendi nap)"), twice = event(monday.adding(days: 3), "Téli szünet")
        for all in [winter(0...13) + [gala, twice], [long, gala, twice]] {
            let breaks = SchoolBreak.find(school(before) + all + school(after)) { _ in true }
            let cards = { (n: Int) in SchoolBreak.day(monday.adding(days: n), events: all.filter { $0.start == monday.adding(days: n) }, breaks: breaks) }
            for n in [0, 1, 3, 5, 6, 7, 10] {
                #expect(cards(n).breaks.map(\.title) == ["Téli szünet"] && cards(n).others.map(\.eventTitle) == (n == 3 ? ["Szenteste"] : []), "day \(n)")
            }
            #expect(cards(-1).breaks.isEmpty && cards(-1).others.isEmpty)
        }
        // a break's own event on a day with a lesson is no part of the break: an event of the day
        let held = SchoolBreak.find([event(monday, "Téli szünet"), lesson("x", day: monday, from: 480)]) { _ in true }
        #expect(SchoolBreak.day(monday, events: [event(monday, "Téli szünet")], breaks: held).others.count == 1)
    }

    @Test("#237 the months' own averages, exactly; an empty month has none; the colours follow the student's own rounding")
    func monthAverages() {
        let s = Snapshot.decemberDemo(), r = StatsLogic.range(.year, lastDay: budapest(2026, 12, 22))
        let own = StatsLogic.months(s.grades, in: r, average: { _ in nil }, minBefore: 5).map(\.own)
        #expect(own.map { $0?.hu2 } == ["4,90", "4,40", "4,42", "4,00"])
        var strict = Rounding()
        strict.t[3] = 0.3
        #expect(Rounding().grade(own[1]!) == 4 && strict.grade(own[1]!) == 5, "4,40 is a 5 from 4,30")
        let many = StatsLogic.months(Snapshot.decemberDemo(manyMonths: true).grades, in: StatsLogic.range(.year, lastDay: budapest(2027, 6, 20)), average: { _ in nil }, minBefore: 5)
        #expect(many.count == 10 && many[0].own == 5 && many[1].own == 1 && many[5].own == nil)
    }

    @Test("#239 the chart's readout stays inside the plot, away from the line")
    func readoutPlace() {
        let plot = CGRect(x: 0, y: 10, width: 300, height: 100)
        for v in stride(from: 1.0, through: 5.0, by: 0.25) {
            let y = AverageChart.readoutY(value: v, height: 22, plot: plot), line = plot.maxY - (v - 1) / 4 * plot.height
            #expect(y >= plot.minY && y + 22 <= plot.maxY && !(y...(y + 22)).contains(line), "\(v)")
        }
    }

    @Test("#232 messages with one title and day are each their own; the names as renamed")
    func distinctMessages() {
        let m = Snapshot.decemberDemo().messages.filter { $0.title == "Téli sportnap" }
        #expect(Set(m.map(\.id)).count == 2 && Set(m.map { $0.date.startOfDay }).count == 1 && m.compactMap(\.author).sorted() == ["Igazgatóság", "Varga Béla"])
    }
}
