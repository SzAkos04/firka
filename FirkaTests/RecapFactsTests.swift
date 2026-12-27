import Foundation
import Testing
@testable import Firka

private let june = budapest(2027, 6, 15)

private func subject(_ id: String, _ order: Int) -> Subject { Subject(id: id, raw: id, order: order) }

/// A year-end grade.
private func end(_ subject: String = "mat", _ n: Int? = 5, on day: Date = june) -> Grade {
    grade("\(subject)-end", n, nil, on: day, subject: subject, kind: .yearEnd)
}

/// One mid-year grade a day from `day` on.
private func days(_ values: [Int], _ subject: String = "mat", weight: Int = 100, on day: Date = budapest(2026, 10, 1)) -> [Grade] {
    values.enumerated().map { pg($0.offset, $0.element, weight, subject: subject, on: day) }
}

private func snapshot(_ grades: [Grade]) -> Snapshot {
    var s = Snapshot()
    s.grades = grades
    s.updated = budapest(2027, 6, 20)
    return s
}

/// The recap of these grades, all revealed, with a year-end grade added when they have none.
private func recap(_ grades: [Grade], _ edit: (inout Snapshot) -> Void = { _ in }) throws -> YearRecap {
    let all = grades.contains { $0.kind == .yearEnd } ? grades : grades + [end()]
    var s = snapshot(all)
    edit(&s)
    return try #require(YearRecap.make(s, visible: all))
}

@Suite("Recap numbers")
struct RecapFactsTests {
    // MARK: Whether there is one

    @Test("nil: a university account, nothing at all, no year-end grade, or only a hidden one")
    func none() {
        let grades = days([5, 4]) + [end()]
        var university = snapshot(grades)
        university.university = true
        #expect(YearRecap.make(university, visible: grades) == nil)
        #expect(YearRecap.make(Snapshot(), visible: []) == nil)
        let half = days([5, 4]) + [grade("h", 5, nil, on: june, kind: .halfYear)]
        #expect(YearRecap.make(snapshot(half), visible: half) == nil)
        #expect(YearRecap.make(snapshot(grades), visible: days([5, 4])) == nil)
    }

    @Test("a year-end grade alone: the pages that need nothing, and empty numbers")
    func bare() throws {
        let r = try recap([end()])
        #expect(r.gradeCount == 0 && r.counts == [0, 0, 0, 0, 0])
        #expect(r.average == 5, "the fallback, as Jegyek shows it")
        #expect(r.top.isEmpty && r.nemesis == nil && r.streak == nil && r.comeback == nil)
        #expect(r.rhythm == nil && r.pressure == nil && r.duel == nil && r.missed == .init())
        #expect(r.pages == [.intro, .numbers, .missed, .reportCard, .persona, .summary])
    }

    @Test("absences that never downloaded aren't none: no page and no praise; a list kept from before counts")
    func unknownAbsences() throws {
        let unknown = try recap([end()]) { $0.failed = ["absences"] }
        #expect(!unknown.missedKnown && !unknown.pages.contains(.missed) && unknown.persona != .furniture)
        let missed = Absence(id: "a", subject: subject("mat", 0), date: june, late: false, lateMinutes: nil, state: .excused)
        let kept = try recap([end()]) { $0.failed = ["absences"]; $0.loadedKinds = ["absences"]; $0.absences = [missed] }
        #expect(kept.missedKnown && kept.pages.contains(.missed) && kept.missed.lessons == 1)
        let old = try recap([end()]) { $0.failed = ["absences"]; $0.loadedKinds = ["absences"] }
        #expect(!old.missedKnown && !old.pages.contains(.missed) && old.persona != .furniture)
        // KRÉTA's empty answer right after a full list: not believed yet
        let emptied = try recap([end()]) { ($0.loadedKinds, $0.knownIDs) = (["absences"], ["absences": ["h1"]]) }
        #expect(!emptied.missedKnown && emptied.persona != .furniture)
    }

    @Test("an empty absence list is no perfect year once the whole sync has failed over it, as on Hiányzások; a list with some still counts")
    func absencesAfterAFailedSync() throws {
        var s = snapshot(days([5, 4]) + [end()])
        s.loadedKinds = ["absences"]
        let empty = try #require(YearRecap.make(s, visible: s.grades, syncFailed: true))
        #expect(!empty.missedKnown && empty.persona != .furniture)
        s.absences = [Absence(id: "a", subject: subject("mat", 0), date: june, late: false, lateMinutes: nil, state: .excused)]
        #expect(try #require(YearRecap.make(s, visible: s.grades, syncFailed: true)).missed.lessons == 1)
    }

    @Test("last year's grades kept over a failed download in September: the new year's absences and class averages aren't theirs")
    func twoSchoolYears() throws {
        let grades = days([5, 4], "a") + days([4, 4], "b") + days([3, 4], "c") + [end("a", 5)]
        let absence = { (id: String, day: Date) in Absence(id: id, subject: subject("mat", 0), date: day, late: false, lateMinutes: nil, state: .excused) }
        let september = { (failed: Set<String>, absences: [Absence]) in
            try recap(grades) { s in
                (s.loadedKinds, s.failed, s.absences) = (["absences"], failed, absences)
                (s.updated, s.classAverages) = (budapest(2027, 9, 14), ["a": 4, "b": 4, "c": 4])
            }
        }
        let new = absence("n", budapest(2027, 9, 10)), old = absence("o", budapest(2027, 3, 10))
        for absences in [[new], []] {
            let mixed = try september(["grades"], absences)
            #expect(!mixed.missedKnown && mixed.missed == .init() && mixed.persona != .furniture && mixed.duel == nil)
        }
        let both = try september([], [old, new])
        #expect(both.missedKnown && both.missed.lessons == 1 && both.duel != nil, "KRÉTA sent both years: its own is told")
        #expect(try !september([], [new]).missedKnown)
    }

    @Test("a full year runs from the autumn to May or June; the story counts ten months only then")
    func fullYear() throws {
        let from = { (m: Int, d: Int, y: Int) in days([4, 5], on: budapest(y, m, d)) }
        #expect(try recap(from(9, 20, 2026) + days([4], "tor", on: budapest(2027, 5, 10))).fullYear)
        let april = try recap(from(9, 20, 2026) + days([4], "tor", on: budapest(2027, 4, 20)))
        let joined = try recap(from(2, 3, 2027) + days([4], "tor", on: budapest(2027, 5, 10)))
        for r in [april, joined, try recap([end()])] {
            #expect(!r.fullYear && !RecapCopy.variants(.intro, r).contains { $0.contains("Tíz hónap") } && !RecapCopy.variants(.intro, r).isEmpty)
        }
    }

    @Test("a final grade entered late, in September, leaves the year what it was")
    func lateFinal() throws {
        let late = end("tor", 2, on: budapest(2027, 9, 2))
        #expect(try recap([end(), late]).schoolYear == "2026/27")
    }

    @Test("the way in stays on Home until the next school year, watched or not; at the report card for good")
    func onHome() {
        let shows = { (day: Date) in RecapCard.shows(onHome: true, year: "2026/27", now: day) }
        #expect(shows(budapest(2027, 6, 15)) && shows(budapest(2027, 8, 31)))
        #expect(!shows(budapest(2027, 9, 1)) && !shows(budapest(2028, 6, 15)), "whoever left school keeps the final grades")
        #expect(RecapCard.shows(onHome: false, year: "2026/27", now: budapest(2028, 6, 15)))
    }

    @Test("a recap opened once stays, though a correction starts the wait again; another year's doesn't count")
    func openedStays() {
        let grades = days([5, 4]) + days([4, 4], "tor") + [end()]  // history has no final grade yet
        let state = { (opened: String?) in RecapEntry.state(snapshot(grades), hidden: [], now: june.adding(days: 1), opened: opened) }
        #expect(state(nil) == .none && state("2025/26") == .none && state("2026/27") == .ready)
        #expect(RecapEntry.state(snapshot(grades), hidden: [grades[0]], now: june.adding(days: 1), opened: "2026/27") == .unrevealed(1), "but it gives nothing away")
        #expect(RecapEntry.state(snapshot(days([5])), hidden: [], now: june, opened: "2026/27") == .none, "no final grades: a new year began")
    }

    // MARK: Grades

    @Test("counted: weighted mid-year 1–5 grades; the average is the overall one of every visible grade")
    func counts() throws {
        let grades = days([1, 2, 3, 4, 5, 5]) + [
            pg(10, 5, 0), pg(11, 5, nil), pg(12, 90, 100, value: .percent), pg(13, nil, 100, value: .text),
            grade("h", 2, nil, on: budapest(2027, 1, 20), kind: .halfYear), end("tor", 2),
        ]
        let r = try recap(grades)
        #expect(r.gradeCount == 6 && r.counts == [1, 1, 1, 1, 2])
        #expect(r.average == grades.overallAverage)
    }

    @Test("guessing the most frequent grade needs 10 of them")
    func guess() throws {
        let nine = try recap(days(Array(repeating: 4, count: 9))), ten = try recap(days(Array(repeating: 4, count: 10)))
        #expect(!nine.pages.contains(.guess) && ten.pages.contains(.guess))
    }

    @Test("top and nemesis need 3 subjects with a counted grade; a subject with only a final one is none of them")
    func topNeedsThree() throws {
        let two = try recap(days([5], "a") + days([3], "b") + [end("c", 1)])
        #expect(two.nemesis == nil && two.top.map(\.subject.id) == ["a", "b"])
        #expect(!two.pages.contains(.top) && !two.pages.contains(.nemesis))
        let three = try recap(days([5], "a") + days([3], "b") + days([4], "c"))
        #expect(three.top.map(\.subject.id) == ["a", "c", "b"] && three.nemesis?.subject.id == "b")
        #expect(three.pages.contains(.top) && three.pages.contains(.nemesis))
    }

    @Test("the five best, best first, and the lowest; equals by KRÉTA's subject order")
    func top() throws {
        // order runs against the names: f is KRÉTA's first
        let values = ["a": [1, 2], "b": [5, 5], "c": [4, 4], "d": [5, 4], "e": [4, 4], "f": [5, 5], "g": [1, 2]]
        let grades = values.flatMap { id, v in
            days(v, id).map { g in
                var g = g
                g.subject = subject(id, ["f", "e", "d", "c", "b", "g", "a"].firstIndex(of: id)!)
                return g
            }
        }
        let r = try recap(grades)
        #expect(r.top.map(\.subject.id) == ["f", "b", "d", "e", "c"])
        #expect(r.top.map(\.average) == [5, 5, 4.5, 4, 4] && r.top.map(\.fives) == [2, 2, 1, 0, 0])
        #expect(r.nemesis == .init(subject: subject("g", 5), average: 1.5, fives: 0))
    }

    // MARK: Streak

    @Test("a streak is at least 3 fives in a row")
    func streakLimit() throws {
        #expect(try recap(days([5, 5, 4, 5, 5])).streak == nil)
        let r = try recap(days([4, 5, 5, 5, 4]))
        #expect(r.streak == .init(length: 3, from: budapest(2026, 10, 2), to: budapest(2026, 10, 4)))
        let two = try recap(days([5, 5]))
        #expect(r.pages.contains(.streak) && !two.pages.contains(.streak))
    }

    @Test("over all subjects; only a counted grade breaks it; of equal ones the earlier")
    func streakRules() throws {
        let across = [pg(0, 5, 100, subject: "a"), pg(1, 5, 100, subject: "b"), pg(2, 3, 0), pg(3, 5, 100, subject: "c")]
        #expect(try recap(across).streak?.length == 3)
        let twice = try recap(days([5, 5, 5, 1, 5, 5, 5]))
        #expect(twice.streak?.from == budapest(2026, 10, 1))
    }

    @Test("grades of one day go by when they were entered, then by id")
    func streakSameDay() throws {
        let day = budapest(2026, 10, 1)
        let at = { (id: String, n: Int, minute: Int) in
            var g = grade(id, n, on: day)
            g.recorded = day.addingTimeInterval(Double(minute) * 60)
            return g
        }
        // entered: 5 5 4 5 — the 4's id sorts last, the entry time counts first
        #expect(try recap([at("a", 5, 1), at("b", 5, 2), at("z", 4, 3), at("c", 5, 4)]).streak == nil)
        // entered together: by id, 5 5 5 then 4
        #expect(try recap([at("d", 4, 1), at("b", 5, 1), at("a", 5, 1), at("c", 5, 1)]).streak?.length == 3)
    }

    // MARK: Comeback

    @Test("a comeback needs 5 grades and a rise of 0,30")
    func comebackLimits() throws {
        #expect(try recap(days([2, 2, 2, 5])).comeback == nil, "four grades")
        // 3,00 → 3,30
        let at = try recap(days([3, 3, 3, 3, 3, 3, 3, 4, 4, 4]))
        let c = try #require(at.comeback)
        #expect(c.from == 3 && abs(c.to - 3.3) < 1e-9 && c.line.count == 8 && c.line.first == 3 && c.line.last == c.to)
        #expect(at.pages.contains(.comeback))
        // 3,00 → 3,29
        let under = try recap(days([3, 3, 3, 3]) + [pg(4, 5, 68)])
        #expect(under.comeback == nil && !under.pages.contains(.comeback))
    }

    @Test("from the lowest running average once 3 grades are in")
    func comebackFrom() throws {
        let c = try #require(try recap(days([1, 5, 5, 5, 5])).comeback)
        #expect(abs(c.from - 11.0 / 3) < 1e-9 && abs(c.to - 4.2) < 1e-9 && c.line.count == 3)
    }

    @Test("the largest rise wins; equals by subject order")
    func comebackPick() throws {
        let small = days([3, 3, 3, 4, 4], "a"), big = days([2, 2, 2, 5, 5], "b")
        #expect(try recap(small + big).comeback?.subject.id == "b")
        #expect(try recap(days([2, 2, 2, 5, 5], "c") + big).comeback?.subject.id == "b")
    }

    // MARK: Rhythm

    @Test("rhythm needs 10 fives")
    func rhythmLimit() throws {
        let nine = try recap(days(Array(repeating: 5, count: 9)))
        #expect(nine.rhythm == nil && !nine.pages.contains(.rhythm))
        #expect(try recap(days(Array(repeating: 5, count: 10))).pages.contains(.rhythm))
    }

    @Test("Budapest's weekday with the most fives and month with the most grades; equals: the earlier one")
    func rhythm() throws {
        let on = { (id: String, n: Int, day: Date) in grade(id, n, on: day) }
        // 5 Thursdays and 5 Fridays, the first a Thursday just after midnight (Wednesday elsewhere)
        let fives = (0..<5).flatMap { i in
            [on("t\(i)", 5, budapest(2026, 10, 1, 0, 30).adding(days: 7 * i)), on("f\(i)", 5, budapest(2026, 11, 6).adding(days: 7 * i))]
        }
        // a Monday's 2 makes November's grades as many as October's
        let tied = fives + [on("x", 2, budapest(2026, 11, 2))]
        let r = try #require(try recap(tied).rhythm)
        #expect(r.weekday == 5 && r.weekdayFives == 5)
        #expect(r.month == budapest(2026, 10, 1) && r.monthGrades == 5, "October and November both 5")
        // a fifth Friday more, and November has most grades, fives or not
        let more = try #require(try recap(tied + [on("f5", 5, budapest(2026, 12, 11)), on("y", 2, budapest(2026, 11, 3))]).rhythm)
        #expect(more.weekday == 6 && more.weekdayFives == 6 && more.month == budapest(2026, 11, 1) && more.monthGrades == 6)
    }

    // MARK: Big tests

    @Test("big tests (200% and up) against small grades (100% and down), 3 of each")
    func pressure() throws {
        let big = days([5, 4], weight: 200) + [pg(2, 3, 300)]
        let small = days([2, 4], "tor") + [pg(2, 3, 50, subject: "tor")]
        let between = pg(20, 1, 150)
        let r = try recap(big + small + [between])
        #expect(r.pressure == .init(big: 2700.0 / 700, small: 750.0 / 250) && r.pages.contains(.pressure))
        #expect(try recap(Array(big.dropLast()) + small).pressure == nil)
        let twoSmall = try recap(big + small.dropLast())
        #expect(twoSmall.pressure == nil && !twoSmall.pages.contains(.pressure))
    }

    // MARK: Class averages

    @Test("a double weight alone makes no big test: an oral, a quick quiz or homework is none, whatever its weight")
    func bigTests() throws {
        let year = { (mode: String?) in
            days([2, 2, 2], weight: 200, on: budapest(2026, 11, 2)).map { var g = $0; g.id += "b"; g.mode = mode; return g } + days([4, 4, 4])
        }
        for mode in ["Írásbeli témazáró dolgozat", "Témazáró", "Írásbeli", nil] { #expect(try recap(year(mode)).pressure == .init(big: 2, small: 4), "\(mode ?? "")") }
        for mode in ["Szóbeli felelet", "Írásbeli röpdolgozat", "Házi dolgozat", "Projektmunka", "Gyakorlati feladat", "Órai munka"] {
            #expect(try recap(year(mode)).pressure == nil, "\(mode)")
        }
        let said = { (mode: String, topic: String) in year(mode).map { var g = $0; g.topic = topic; return g } }
        for topic in ["Röpdolgozat", "Szóbeli felelet", "házi feladat"] { #expect(try recap(said("Írásbeli", topic)).pressure == nil, "\(topic)") }
        for (mode, topic) in [("Írásbeli", "Háziállatok"), ("Írásbeli", "Feleletválasztós teszt az ókorról"), ("Írásbeli témazáró dolgozat", "Röpdolgozatok anyaga")] {
            #expect(try recap(said(mode, topic)).pressure != nil, "\(topic): what the test was about")
        }
    }

    @Test("subjects against the class: a score and the largest lead; an equal one counts for neither")
    func duel() throws {
        let grades = days([5, 5], "a") + days([4, 4], "b") + days([3, 3, 4], "c") + days([2, 2], "d") + [end("e", 5)]
        let classes = ["a": 4.0, "b": 4.5, "c": 3.33, "d": 1.0, "e": 1.0]
        let r = try recap(grades) { $0.classAverages = classes }
        let d = try #require(r.duel)
        #expect(d.won == 2 && d.lost == 1, "c's 3,33 is the class's; e has no counted grade")
        #expect(d.best.id == "a" && d.lead == 1 && r.pages.contains(.duel), "a and d lead by 1: the first")
        #expect(d.rows.count == 4 && d.rows.first { $0.subject.id == "b" }?.lead == -0.5 && d.rows.first { $0.subject.id == "c" }?.lead == 0)
        // 3,625 shows as 3,63, the class's
        let shown = try recap(days([4, 4, 4, 4, 4, 3, 3, 3], "a") + days([4], "b") + days([3], "c")) { $0.classAverages = ["a": 3.63, "b": 4, "c": 3] }
        #expect(shown.duel?.won == 0 && shown.duel?.lost == 0)
        // 3,333… and 3,325 both show as 3,33: no lead of a hundredth either
        let tied = try recap(days([4, 3, 3], "a") + days([4], "b") + days([3], "c")) { $0.classAverages = ["a": 3.325, "b": 4, "c": 3] }
        #expect(tied.duel?.won == 0 && tied.duel?.lead == 0)
    }

    @Test("no duel: under 3 subjects, no class averages, or ones kept from before")
    func noDuel() throws {
        let grades = days([5], "a") + days([4], "b") + days([3], "c")
        let classes = ["a": 4.0, "b": 4.0, "c": 4.0]
        #expect(try recap(grades) { $0.classAverages = classes }.duel != nil)
        #expect(try recap(grades) { $0.classAverages = ["a": 4.0, "b": 4.0] }.duel == nil)
        #expect(try recap(grades).duel == nil)
        let stale = try recap(grades) { ($0.classAverages, $0.failed) = (classes, ["classAverages"]) }
        #expect(stale.duel == nil && !stale.pages.contains(.duel))
    }

    // MARK: Absences

    @Test("missed lessons and latenesses apart, unknown minutes not added")
    func missed() throws {
        let a = { (id: String, late: Bool, minutes: Int?, state: Absence.State) in
            Absence(id: id, subject: subject("mat", 0), date: budapest(2026, 10, 1), late: late, lateMinutes: minutes, state: state)
        }
        let r = try recap([end()]) {
            $0.absences = [a("1", false, nil, .excused), a("2", false, nil, .unexcused), a("3", false, nil, .pending),
                           a("4", true, 7, .unexcused), a("5", true, nil, .pending)]
        }
        #expect(r.missed == .init(lessons: 3, unexcused: 1, lates: 2, lateMinutes: 7, unknownLates: 1))
    }

    // MARK: Report card

    @Test("each subject's newest year-end grade in KRÉTA's order, with the half-year's; a text one stays out of the average")
    func reportCard() throws {
        let of = { (g: Grade, order: Int) in
            var g = g
            g.subject = subject(g.subject.id, order)
            return g
        }
        var text = end("enek", nil)
        (text.value, text.text, text.shortText) = (.text, "Kiválóan megfelelt", "KM")
        var redone = end("mat", 3, on: budapest(2027, 8, 28))
        redone.id = "mat-redone"
        let grades = [of(end("mat", 1), 1), of(redone, 1), of(grade("h", 2, nil, on: budapest(2027, 1, 20), kind: .halfYear), 1),
                      of(end("abc", 4), 2), of(text, 0), of(pg(0, 5, 100, subject: "nincs"), 3)]
        let r = try recap(grades)
        #expect(r.reportCard == [.init(subject: subject("enek", 0), shown: "KM", level: nil, half: nil, words: "Kiválóan megfelelt"),
                                 .init(subject: subject("mat", 1), shown: "3", level: 3, half: 2),
                                 .init(subject: subject("abc", 2), shown: "4", level: 4, half: nil)])
        #expect(r.reportAverage == 3.5)
        #expect(try recap([text]).reportAverage == nil)
    }

    @Test("two final grades nothing tells apart: the one Jegyek shows, whatever the order")
    func tiedFinals() throws {
        var a = end("mat", 2), b = end("mat", 5)
        (a.id, b.id) = ("a", "b")
        for g in [[a, b], [b, a]] { #expect(try recap(g).reportCard.map(\.level) == [g.reportCard(Rounding()).at(0).end?.level]) }
    }

    @Test("a subject still without its final grade: no perfect year, but the card's own average")
    func unfinished() throws {
        let fives = ["a", "b", "c"].map { end($0, 5) }
        #expect(try recap(fives).persona == .machine && !recap(fives).unfinished)
        let r = try recap(fives + days([1], "d"))
        #expect(r.unfinished && r.persona != .machine && r.reportAverage == 5)
        #expect(!RecapCopy.variants(.reportCard, r).contains { $0.contains("Csupa ötös") })
    }

    // MARK: Name, year, homework

    @Test("the first name as Home greets with it: the first given name")
    func firstName() throws {
        for (name, first) in [("Nagy László", "László"), ("Nagy Anna  Mária", "Anna"), ("László", "László"), ("Nagy\u{00A0}Anna", "Anna"), ("Dr.\u{00A0}Nagy Anna", "Anna"), ("", ""),
                              ("Kovács B. Anna", "Anna"), ("Cs. Nagy Anna", "Anna"), ("Kovács Anna B.", "Anna")] {
            #expect(try recap([end()]) { $0.studentName = name }.firstName == first)
        }
    }

    @Test("the school year of the year-end grades, and that year's homework and tests")
    func schoolYear() throws {
        let hw = { (id: String, day: Date) in Homework(id: id, subject: subject("mat", 0), given: day, due: day) }
        let test = { (id: String, day: Date) in AnnouncedTest(id: id, date: day, announced: day, subject: subject("mat", 0)) }
        let edit = { (s: inout Snapshot) in
            s.homework = [hw("old", budapest(2026, 8, 31)), hw("a", budapest(2026, 9, 1)), hw("b", june), hw("next", budapest(2027, 9, 1))]
            s.tests = [test("old", budapest(2026, 6, 1)), test("a", budapest(2027, 3, 1))]
        }
        let r = try recap([end()], edit)
        #expect(r.schoolYear == "2026/27" && r.homeworkCount == 2 && r.testCount == 1)
        #expect(try recap([end(on: budapest(2027, 8, 31))]).schoolYear == "2026/27")
        #expect(try recap([end(on: budapest(2100, 6, 15))]).schoolYear == "2099/00")
        // a final grade is no September's: entered late, it is the year's before
        #expect(try recap([end(on: budapest(2027, 9, 2))], edit).schoolYear == "2026/27" && recap([end(on: budapest(2027, 9, 2))], edit).homeworkCount == 2)
        #expect(YearRecap.year(snapshot([end(on: budapest(2027, 9, 2))])) == "2026/27", "off Home from September on")
    }

    // MARK: The same every time

    private var mixed: [Grade] {
        ["a", "b", "c", "d"].flatMap { days([5, 5, 5, 2, 4, 5, 5, 5], $0) + days([3, 5, 4], $0, weight: 200, on: budapest(2026, 11, 2)).map { g in
            var g = g
            g.id += "-big"
            return g
        } } + ["a", "b", "c", "d"].map { end($0, 4) }
    }

    @Test("the same data in another order gives the same recap")
    func order() throws {
        let classes = { (s: inout Snapshot) in s.classAverages = ["a": 3, "b": 3, "c": 3, "d": 3] }
        let first = try recap(mixed, classes)
        for grades in [Array(mixed.reversed()), mixed.shuffled(), mixed.shuffled()] {
            #expect(try recap(grades, classes) == first)
        }
    }

    @Test("a hidden grade changes nothing in the recap")
    func hidden() throws {
        let surprise = pg(30, 1, 200, subject: "a")
        #expect(YearRecap.make(snapshot(mixed + [surprise]), visible: mixed) == YearRecap.make(snapshot(mixed), visible: mixed))
    }

    // MARK: When it can be opened

    @Test("none: a university account or no year-end grade")
    func stateNone() {
        var university = snapshot(days([5]) + [end()])
        university.university = true
        #expect(RecapEntry.state(university, hidden: [], now: june) == .none)
        #expect(RecapEntry.state(Snapshot(), hidden: [], now: june) == .none)
        #expect(RecapEntry.state(snapshot(days([5])), hidden: days([5]), now: june) == .none)
    }

    @Test("a subject still without its year-end grade: waited for until the newest one is 7 days old")
    func stateComing() {
        var late = end("tor")
        late.recorded = june.addingTimeInterval(3600)
        let s = snapshot(days([5]) + days([4], "tor") + days([3], "fiz") + [end(on: june.adding(days: -20)), late])
        let week = late.recorded.adding(days: 7)
        #expect(RecapEntry.state(s, hidden: [], now: june.adding(days: 1)) == .none)
        #expect(RecapEntry.state(s, hidden: [], now: week.addingTimeInterval(-1)) == .none)
        #expect(RecapEntry.state(s, hidden: [], now: week) == .ready)
        #expect(RecapEntry.state(s, hidden: [end()], now: june.adding(days: 1)) == .none, "nothing to reveal for yet")
        #expect(RecapEntry.state(s, hidden: [end()], now: week) == .unrevealed(1))
    }

    @Test("complete at once: ready, or first the surprise grades; a subject without weighted grades isn't waited for")
    func stateComplete() {
        let grades = days([5]) + [pg(0, 5, 0, subject: "tes"), pg(1, 80, 100, subject: "ang", value: .percent), end()]
        #expect(RecapEntry.state(snapshot(grades), hidden: [], now: june) == .ready)
        #expect(RecapEntry.state(snapshot(grades), hidden: [grades[0], grades[3]], now: june) == .unrevealed(2))
    }

    // MARK: Demo

    @Test("FIRKA_DEMO=yearEnd: every page, ready, and Jegyek's average")
    func yearEndDemo() throws {
        let s = Snapshot.yearEndDemo
        let r = try #require(YearRecap.make(s, visible: s.grades))
        #expect(r.average == s.grades.overallAverage)
        #expect(r.pages == RecapPage.allCases)
        #expect(r.schoolYear == "2026/27" && r.firstName == "László" && r.reportCard.count == 10 && r.top.count == 5)
        #expect(RecapEntry.state(s, hidden: [], now: try #require(s.updated)) == .ready)
    }
}
