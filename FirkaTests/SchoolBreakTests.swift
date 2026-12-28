import Foundation
import Testing
@testable import Firka

/// SchoolBreak: which of KRÉTA's days make a break, and how far it is known (Budapest's days, whatever the phone's zone).
@Suite("School breaks")
struct SchoolBreakTests {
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
        ("Áthelyezett munkanap (Órarendi nap) (Hétfő)", "Áthelyezett munkanap (Hétfő)"), ("(Kedd)", "(Kedd)"), ("Nap (a (kedd) b) (c", "Nap (a b) (c"), ("Nap) (kedd", "Nap) (kedd"), ("", "Esemény"), ("Szalagavató", "Szalagavató"),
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

    @Test("why a day has no lessons, for its column in the whole week: its break and its own events, each with its sign; never another day's")
    func reasons() {
        let monday = budapest(2027, 3, 15), all = [event(monday, "Ünnepnap (Nem órarendi nap) (Hétfő)")] + school(monday).dropFirst()
        #expect(SchoolBreak.reasons(monday, in: all, breaks: []) == [.init(title: "Ünnepnap", symbol: "flag.fill")])
        #expect(SchoolBreak.reasons(monday.adding(days: 1), in: all, breaks: []).isEmpty)
        let days = winter(0...11) + [event(budapest(2026, 12, 24), "Szenteste (Nem órarendi nap)")], breaks = SchoolBreak.find(days) { _ in true }
        #expect(SchoolBreak.reasons(budapest(2026, 12, 24), in: days, breaks: breaks)
            == [.init(title: "Téli szünet", symbol: "snowflake"), .init(title: "Szenteste", symbol: "flag.fill")])
    }
}
