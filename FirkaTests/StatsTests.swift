import Foundation
import SwiftUI
import Testing
@testable import Firka

private func g(_ id: String, _ n: Int?, _ w: Int?, _ day: Date, subject: String = "mat", kind: Grade.Kind = .midYear,
               value: Grade.Value = .grade) -> Grade {
    grade(id, n, w, on: day, subject: subject, kind: kind, value: value)
}

private func absence(_ id: String, _ day: Date, subject: String = "mat", late: Int? = nil, _ state: Absence.State = .excused) -> Absence {
    Absence(id: id, subject: Subject(id: subject, raw: subject), date: day, late: late != nil, lateMinutes: late, state: state)
}

@Suite("Statistics")
struct StatsTests {
    @Test("periods: calendar months clamped at month ends and leap years, the school year, Budapest days across DST")
    func periods() {
        #expect(StatsLogic.range(.months3, lastDay: budapest(2027, 5, 31)).start == budapest(2027, 3, 1), "not 4 March")
        #expect(StatsLogic.range(.months3, lastDay: budapest(2028, 5, 31)).start == budapest(2028, 3, 1), "leap year")
        #expect(StatsLogic.range(.months3, lastDay: budapest(2027, 3, 31)).start == budapest(2027, 1, 1))
        #expect(StatsLogic.range(.months3, lastDay: budapest(2027, 4, 16)).start == budapest(2027, 1, 17))
        #expect(StatsLogic.range(.days30, lastDay: budapest(2027, 4, 16)).start == budapest(2027, 3, 18), "across 28 March's DST")
        #expect(StatsLogic.range(.year, lastDay: budapest(2027, 4, 16)).start == budapest(2026, 9, 1))
        #expect(StatsLogic.range(.days30, lastDay: budapest(2026, 9, 10)).start == budapest(2026, 9, 1), "never before the school year")
        #expect(StatsLogic.schoolYearStart(budapest(2027, 8, 31)) == budapest(2026, 9, 1))
        #expect(StatsLogic.schoolYearStart(budapest(2027, 9, 1)) == budapest(2027, 9, 1))
        let r = StatsLogic.range(.days30, lastDay: budapest(2027, 4, 16, 15))
        #expect(r.last == budapest(2027, 4, 16))
        #expect(r.contains(budapest(2027, 4, 16, 23, 59)) && !r.contains(budapest(2027, 4, 17)))
        #expect(r.contains(budapest(2027, 3, 18)) && !r.contains(budapest(2027, 3, 17, 23, 59)))
        #expect(StatsLogic.isStale(updated: budapest(2027, 4, 9, 18), now: budapest(2027, 4, 16, 8)))
        #expect(!StatsLogic.isStale(updated: budapest(2027, 4, 16, 0, 5), now: budapest(2027, 4, 16, 23)))
    }

    @Test("months: cut to the period, titled by their real dates")
    func monthsCut() throws {
        let ms = StatsLogic.months(of: StatsLogic.range(.days30, lastDay: budapest(2027, 4, 16)))
        #expect(ms.map(StatsLogic.monthTitle) == ["márc. 18–31.", "ápr. 1–16."])
        #expect(try ms.at(0).last == budapest(2027, 3, 31) && ms.at(1).start == budapest(2027, 4, 1))
        #expect(StatsLogic.monthTitle(DayRange(start: budapest(2027, 3, 1), last: budapest(2027, 3, 31))) == "március")
        #expect(StatsLogic.months(of: StatsLogic.range(.year, lastDay: budapest(2027, 4, 16))).count == 8)
        // #150 one day is a day, not "nov. 30–30."
        #expect(StatsLogic.months(of: StatsLogic.range(.days30, lastDay: budapest(2026, 12, 29))).map(StatsLogic.monthTitle) == ["nov. 30.", "dec. 1–29."])
        #expect(StatsLogic.monthTitle(DayRange(start: budapest(2026, 12, 1), last: budapest(2026, 12, 1))) == "dec. 1.")
    }

    @Test("one rule for a count and its list: mid-year 1–5 grades with a positive weight")
    func eligibility() throws {
        let day = budapest(2026, 12, 10, 8)
        let all = [g("a", 5, 100, day), g("b", 4, 200, day), g("p", 86, nil, day, value: .percent), g("t", nil, nil, day, value: .text),
                   g("z", 2, 0, day), g("n", 3, -100, day), g("x", 7, 100, day), g("w", 1, nil, day),
                   g("h", 4, 100, day, kind: .halfYear), g("e", 5, 100, day, kind: .yearEnd), g("o", 3, 100, budapest(2026, 11, 30, 23))]
        let dec = DayRange(start: budapest(2026, 12, 1), last: budapest(2026, 12, 31))
        #expect(StatsLogic.eligible(all, in: dec).map(\.id) == ["a", "b"])
        #expect(Set(StatsLogic.notCounted(all, in: dec).map(\.id)) == ["p", "t", "z", "n", "x", "w"])
        let m = StatsLogic.months(all, in: dec, average: { _ in nil }, minBefore: 5)
        #expect(try m.count == 1 && m.at(0).grades.map(\.id) == ["a", "b"], "the month's list is its count")
        #expect(try m.at(0).distribution == [0, 0, 0, 0, 1, 1])
        #expect(try m.at(0).own == 1300.0 / 300, "(5 × 100 + 4 × 200) / 300")
        #expect(StatsLogic.weights(all).map(\.weight) == [100, 200])
    }

    @Test("own average: positive weights only, no fallback; none is none, never 0")
    func ownAverage() {
        let day = budapest(2026, 10, 1, 8)
        #expect(StatsLogic.ownAverage([g("h", 4, nil, day, kind: .halfYear), g("z", 5, 0, day)]) == nil)
        #expect(StatsLogic.ownAverage([]) == nil)
        #expect(StatsLogic.ownAverage([g("a", 1, 100, day)]) == 1)
        #expect(StatsLogic.ownAverage([g("a", 5, Int.max, day), g("b", 1, Int.max, day)]) == 3, "huge weights: no overflow")
    }

    @Test("Összesített átlag is Jegyek's, fallbacks included, whatever the half-year and year-end weights")
    func cumulativeIsJegyek() throws {
        for w in [nil, 0, 100, -100] as [Int?] {
            let gs = [g("a1", 5, 100, budapest(2026, 10, 1, 8)), g("a2", 3, 200, budapest(2026, 11, 3, 8)),
                      g("ah", 4, w, budapest(2027, 1, 22, 8), kind: .halfYear), g("ae", 2, w, budapest(2027, 6, 15, 8), kind: .yearEnd),
                      g("bh", 4, nil, budapest(2027, 1, 22, 8), subject: "b", kind: .halfYear),
                      g("ce", 5, 0, budapest(2027, 6, 15, 8), subject: "c", kind: .yearEnd)]
            let atEnd = StatsLogic.overall(gs.overallRunning, atEndOf: budapest(2027, 6, 30))
            #expect(abs(try #require(atEnd) - #require(gs.overallAverage)) < 1e-9, "weight \(String(describing: w))")
            let year = DayRange(start: budapest(2026, 9, 1), last: budapest(2027, 6, 30))
            #expect(StatsLogic.eligible(gs, in: year).map(\.id) == ["a1", "a2"])
            #expect(StatsLogic.ownAverage(StatsLogic.eligible(gs, in: year)) == 1100.0 / 300, "(5 × 100 + 3 × 200) / 300")
        }
    }

    @Test("a period's chart starts from the value before it, on its first day")
    func chartPoints() {
        let gs = [g("a", 5, 100, budapest(2026, 10, 1, 8)), g("b", 3, 100, budapest(2027, 2, 1, 8)), g("c", 4, 100, budapest(2027, 3, 1, 8))]
        let r = StatsLogic.range(.months3, lastDay: budapest(2027, 4, 16))
        let p = StatsLogic.chartPoints(gs.overallRunning, r)
        #expect(p.map(\.date) == [budapest(2027, 1, 17), budapest(2027, 2, 1, 8), budapest(2027, 3, 1, 8)])
        #expect(p.map(\.value) == [5, 4, 4])
        #expect(StatsLogic.chartPoints(gs.overallRunning, StatsLogic.range(.days30, lastDay: budapest(2027, 4, 16))).isEmpty)
    }

    @Test("changes: no data, no new grades, too little history, unchanged, changed; dated from the period's start")
    func changes() {
        let r = StatsLogic.range(.months3, lastDay: budapest(2027, 4, 16))
        let change = { (gs: [Grade]) in StatsLogic.overallChange(gs, running: gs.overallRunning, in: r) }
        let old = (1...6).map { g("o\($0)", 4, 100, budapest(2026, 10, $0, 8)) }
        let new = { (n: Int, count: Int) in (1...count).map { g("n\($0)", n, 100, budapest(2027, 2, $0 + 1, 8)) } }
        #expect(change([]) == .noData)
        #expect(change(old) == .noNewGrades)
        #expect(change(Array(old.prefix(4)) + new(5, 3)) == .insufficientHistory, "4 before")
        #expect(change(old + new(5, 2)) == .insufficientHistory, "2 new")
        #expect(change(old + new(4, 3)) == .unchanged(from: budapest(2027, 1, 17), before: 4, after: 4))
        let up = change(old + new(5, 3))
        #expect(up == .changed(from: budapest(2027, 1, 17), before: 4, after: 39.0 / 9))
        #expect(up.delta!.signedHu2 == "+0,33" && up.reason == nil && StatsLogic.Change.noNewGrades.reason != nil)
    }

    @Test("#145 exactly ±0,05 (as shown) is a change, below it isn't; subject and overall alike")
    func meaningfulBoundary() {
        let r = StatsLogic.range(.months3, lastDay: budapest(2027, 4, 16)), from = budapest(2027, 1, 17)
        let old = (1...19).map { g("o\($0)", 4, 100, budapest(2026, 10, $0, 8)) }
        let change = { (new: [Grade]) in StatsLogic.subjectChange(old + new, all: old + new, in: r) }
        let at = { (n: Int, w: Int) in g("n\(n)-\(w)", n, w, budapest(2027, 2, 1, 8)) }
        #expect(change([at(5, 100)]) == .changed(from: from, before: 4, after: 81.0 / 20), "4,00 → 4,05")
        #expect(change([at(3, 100)]) == .changed(from: from, before: 4, after: 79.0 / 20), "4,00 → 3,95")
        #expect(change([at(5, 80)]).delta.map { $0 < 0.045 } == true && change([at(5, 80)]) == .unchanged(from: from, before: 4, after: 8000.0 / 1980), "+0,04")
        #expect(change([at(5, 120)]) == .changed(from: from, before: 4, after: 8200.0 / 2020), "+0,06")
        let three = [at(5, 100), g("x", 4, 100, budapest(2027, 2, 2, 8)), g("y", 4, 100, budapest(2027, 2, 3, 8))]  // 4,00 → 4,045…: "+0,05"
        let all = old + three
        if case .changed = StatsLogic.overallChange(all, running: all.overallRunning, in: r) {} else { Issue.record("shown as +0,05: a change") }
    }

    @Test("a school-year period compares from the 1st after the 5th grade's month; a subject needs 3 before")
    func yearAnchor() {
        let gs = (1...5).map { g("s\($0)", 3, 100, budapest(2026, 9, $0 + 1, 8)) } + (1...4).map { g("l\($0)", 5, 100, budapest(2027, 3, $0 + 1, 8)) }
        let r = StatsLogic.range(.year, lastDay: budapest(2027, 4, 16))
        #expect(StatsLogic.comparisonStart(r, grades: gs) == budapest(2026, 10, 1))
        #expect(StatsLogic.subjectChange(gs, all: gs, in: r) == .changed(from: budapest(2026, 10, 1), before: 3, after: 35.0 / 9))
        let b = [g("b1", 4, 100, budapest(2026, 9, 20, 8), subject: "b"), g("b2", 4, 100, budapest(2026, 9, 21, 8), subject: "b"),
                 g("b3", 5, 100, budapest(2027, 2, 1, 8), subject: "b")]
        #expect(StatsLogic.subjectChange(b, all: gs + b, in: r) == .insufficientHistory, "2 grades before October")
        let early = StatsLogic.range(.year, lastDay: budapest(2026, 10, 2))
        #expect(StatsLogic.overallChange(gs, running: gs.overallRunning, in: early) == .insufficientHistory, "nothing to compare with yet")
    }

    @Test("Javuló and Romló: only changes that way; the sorts leave the unranked apart")
    func ranking() throws {
        let from = budapest(2027, 1, 17)
        let row = { (id: String, before: Double, after: Double) in
            StatsLogic.SubjectRow(subject: Subject(id: id, raw: id), average: after, count: 3,
                                  change: abs(after - before) < 0.05 ? .unchanged(from: from, before: before, after: after) : .changed(from: from, before: before, after: after))
        }
        let rows = [row("a", 3, 3.4), row("b", 4, 4.4), row("c", 4, 3.75), row("d", 4, 4.01),
                    StatsLogic.SubjectRow(subject: Subject(id: "e", raw: "e"), average: 4, count: 1, change: .insufficientHistory)]
        // #142 Javuló / Romló: only meaningful changes in that direction, the largest first
        let up = StatsLogic.sorted(rows, by: .improvement)
        #expect(up.ranked.map(\.id) == ["b", "a"] && up.unranked.map(\.id) == ["e"], "no fall, no unchanged one among the rises")
        #expect(StatsLogic.sorted(rows, by: .decline).ranked.map(\.id) == ["c"])
        #expect(try StatsLogic.sorted([rows.at(2), rows.at(3)], by: .improvement).ranked.isEmpty, "a fall and an unchanged one: no rise at all")
        #expect(StatsLogic.Sort.improvement.title == "Javuló" && StatsLogic.Sort.decline.title == "Romló")
        #expect(StatsLogic.sorted(rows, by: .average).ranked.first?.id == "b" && StatsLogic.sorted(rows, by: .average).unranked.isEmpty)
    }

    @Test("a month's change: how its average moved, with enough before it")
    func monthChange() throws {
        let gs = (1...5).map { g("a\($0)", 4, 100, budapest(2026, 9, $0 + 1, 8)) } + [g("b", 5, 500, budapest(2026, 10, 5, 8))]
        let ms = StatsLogic.months(gs, in: StatsLogic.range(.year, lastDay: budapest(2026, 11, 20)),
                                   average: { StatsLogic.overall(gs.overallRunning, atEndOf: $0) }, minBefore: 5)
        #expect(ms.map(\.grades.count) == [5, 1, 0])
        #expect(try ms.at(0).change == nil, "nothing before September")
        #expect(try abs(#require(ms.at(1).change) - 0.5) < 1e-9 && ms.at(1).average == 4.5)
        #expect(try ms.at(2).change == nil && ms.at(2).own == nil && ms.at(2).average == 4.5, "no grade: no change, the average carries on")
        #expect(try !ms.at(2).isWhole && ms.at(1).isWhole)
    }

    @Test("next grade at the student's own rounding: its boundary, and when the shown average hides that it's below (#168)")
    func nextGrade() {
        var r = Rounding()
        r.t[2] = 0.75  // 4 from 3,75
        let day = budapest(2026, 10, 1, 8)
        let at = [4, 4, 4, 3].enumerated().map { g("a\($0.offset)", $0.element, 100, day) }
        #expect(StatsLogic.nextGrade(at, rounding: r) == .init(grade: 5, threshold: 4.5), "3,75 is already a 4")
        #expect(StatsLogic.nextGrade(at, rounding: r)?.title == "Az ötös határa")
        let below = (0..<10).map { g("b\($0)", $0 < 7 ? 4 : 3, 100, day) }  // 3,70
        #expect(StatsLogic.nextGrade(below, rounding: r) == .init(grade: 4, threshold: 3.75))
        #expect(StatsLogic.nextGrade(below, rounding: r)?.title == "A négyes határa")
        let close = [g("c", 4, 100, day), g("d", 3, 99, day)]  // 3,50 and a hair: already a 4
        #expect(StatsLogic.nextGrade(close, rounding: Rounding())?.grade == 5)
        let hair = [g("e", 4, 1, day), g("f", 3, 1000, day)]  // 3,000999…
        #expect(StatsLogic.nextGrade(hair, rounding: Rounding()) == .init(grade: 4, threshold: 3.5))
        let shownAsIt = [g("j", 5, 199, day), g("k", 4, 201, day)]  // 4,4975: shown 4,50, still a four
        #expect(StatsLogic.nextGrade(shownAsIt, rounding: Rounding()) == .init(grade: 5, threshold: 4.5, justBelow: true))
        #expect(StatsLogic.nextGrade([g("h", 4, nil, day, kind: .halfYear)], rounding: r) == nil, "only a fallback")
        #expect(StatsLogic.nextGrade([g("i", 5, 100, day)], rounding: r) == nil)
    }

    @Test("class comparison: the same subjects on both sides")
    func classComparison() {
        let day = budapest(2026, 10, 1, 8)
        let gs = [g("m", 4, 100, day), g("t", 5, 100, day, subject: "tes")]
        let c = StatsLogic.classComparison(gs, classAverages: ["mat": 3.5, "fiz": 2])
        #expect(c?.rows.map(\.subject.id) == ["mat"] && c?.mine == 4 && c?.theirs == 3.5 && c?.subjects == 2)
        #expect(c?.difference.signedHu2 == "+0,50")
        #expect(StatsLogic.classComparison(gs, classAverages: nil) == nil && StatsLogic.classComparison(gs, classAverages: ["fiz": 2]) == nil)
    }

    @Test("absences: missed lessons by status, lateness apart in times and minutes, by month and subject")
    func absences() throws {
        let all = [absence("a", budapest(2027, 3, 10, 8)), absence("b", budapest(2027, 3, 10, 9), .unexcused),
                   absence("c", budapest(2027, 4, 13, 8), subject: "bio", .pending), absence("d", budapest(2027, 4, 8, 8), late: 3, .pending),
                   absence("e", budapest(2027, 4, 9, 8), late: 12), absence("f", budapest(2026, 12, 1, 8), subject: "bio")]
        let r = DayRange(start: budapest(2027, 3, 1), last: budapest(2027, 4, 16))
        let ms = StatsLogic.absenceMonths(all, in: r)
        #expect(ms.map(\.stats.missed) == [2, 1])
        #expect(try ms.at(0).stats.justified == 1 && ms.at(0).stats.unjustified == 1 && ms.at(1).stats.pending == 1)
        #expect(try ms.at(1).stats.lates == 2 && ms.at(1).stats.lateMinutes == 15)
        #expect(ms.flatMap(\.items).count == 5, "December's is outside")
        let s = StatsLogic.absenceSubjects(all, in: r)
        #expect(try s.map(\.subject.id) == ["mat", "bio"] && s.at(0).stats.lates == 2 && s.at(0).stats.missed == 2)
        // Hiányzások' list by subject is the same one, over everything; equally many missed: the later one first
        #expect(StatsLogic.absenceSubjects(all).map(\.stats.missed) == [2, 2])
        #expect(StatsLogic.absenceSubjects(all).map(\.subject.id) == ["mat", "bio"], "mat has the lateness")
    }

    @Test("#140 month slots: 1–12 months, cut first and last months, across the new year; labels that fit")
    func monthSlots() {
        for n in 1...12 {  // a school year from September: n months, the last one cut
            let last = Calendar.hu.date(byAdding: .month, value: n - 1, to: budapest(2026, 9, 10))!
            let ms = StatsLogic.months(of: DayRange(start: budapest(2026, 9, 1), last: last))
            #expect(ms.count == n && ms.first?.start == budapest(2026, 9, 1) && ms.last?.last == last, "\(n) months")
            #expect(zip(ms, ms.dropFirst()).allSatisfy { $0.end == $1.start }, "no gap, no overlap")
        }
        let r = StatsLogic.range(.months3, lastDay: budapest(2026, 12, 20))  // the owner's case
        #expect(r.start == budapest(2026, 9, 21))
        let ms = StatsLogic.months(of: r)
        #expect(ms.map(StatsLogic.slotLabel) == ["szept.", "okt.", "nov.", "dec."] && ms.map(StatsLogic.monthTitle) == ["szept. 21–30.", "október", "november", "dec. 1–20."])
        #expect(StatsLogic.months(of: DayRange(start: budapest(2026, 12, 28), last: budapest(2027, 1, 3))).map(StatsLogic.monthTitle) == ["dec. 28–31.", "jan. 1–3."])
        let normal = StatsLogic.labelCapacity(width: 300, large: false), large = StatsLogic.labelCapacity(width: 300, large: true)
        #expect(normal == 8 && large == 3 && StatsLogic.labelCapacity(width: 0, large: false) == 7)
        #expect((0..<8).allSatisfy { StatsLogic.labelled($0, count: 8, capacity: normal) }, "8 fit a phone's chart")
        #expect((0..<12).filter { StatsLogic.labelled($0, count: 12, capacity: normal) } == [1, 3, 5, 7, 9, 11], "every 2nd, the newest labelled")
        #expect((0..<12).filter { StatsLogic.labelled($0, count: 12, capacity: large) } == [3, 7, 11])
        #expect((0..<4).filter { StatsLogic.labelled($0, count: 4, capacity: large) } == [1, 3], "3 hónap at the largest text")
        #expect(StatsLogic.countAxis(max: 29) == (top: 40, ticks: [0, 20, 40]) && StatsLogic.countAxis(max: 0).top == 4, "room above the highest bar")
        #expect(StatsLogic.countAxis(max: 20).top == 24 && StatsLogic.countAxis(max: 3).ticks == [0, 2, 4])
        #expect([10.0, 99, 101, 399, 400].map { StatsLogic.slot(at: $0, in: 0...400, count: 4) } == [0, 0, 1, 3, 3], "a tap: the slot under it")
        #expect(StatsLogic.slot(at: -1, in: 0...400, count: 4) == nil && StatsLogic.slot(at: 5, in: 0...0, count: 4) == nil)
    }

    @Test("#148 no evaluation, only ones no average counts, or counted grades")
    func emptyNote() {
        let r = DayRange(start: budapest(2026, 11, 21), last: budapest(2026, 12, 20))
        #expect(StatsLogic.emptyNote([], in: r) == "Ebben az időszakban nincs értékelés.")
        #expect(StatsLogic.emptyNote([], in: r, month: true) == "Ebben a hónapban nincs értékelés.")
        let other = [g("p", 88, nil, budapest(2026, 12, 10, 8), value: .percent), g("z", 2, 0, budapest(2026, 12, 15, 8))]
        #expect(StatsLogic.emptyNote(other, in: r) == "Ebben az időszakban nincs az átlagba beszámító évközi jegy.")
        #expect(StatsLogic.emptyNote(other, in: r, month: true) == "Ebben a hónapban nincs az átlagba beszámító évközi jegy.", "#148a: the month's own average only")
        #expect(StatsLogic.emptyNote(other + [g("a", 4, 100, budapest(2026, 12, 1, 8))], in: r) == nil)
        #expect(StatsLogic.emptyNote([g("h", 4, nil, budapest(2026, 12, 1, 8), kind: .halfYear)], in: r) == "Ebben az időszakban nincs évközi értékelés.", "#163 a half-year grade isn't a mid-year evaluation")
    }

    @Test("#147 a drill-down is its rule over the data now: corrected, deleted and new records land where they belong")
    func picks() {
        let r = DayRange(start: budapest(2026, 12, 1), last: budapest(2026, 12, 31)), day = budapest(2026, 12, 10, 8)
        let fives = StatsLogic.GradePick(kind: .grade(5), range: r)
        let before = [g("a", 5, 100, day), g("b", 5, 200, day, subject: "tor"), g("c", 4, 100, day)]
        #expect(StatsLogic.grades(before, fives).map(\.id) == ["a", "b"])
        var after = before
        after[0].number = 3                                    // corrected 5 → 3, same id
        after.remove(at: 1)                                    // deleted
        after += [g("d", 5, 100, day), g("e", 5, 100, budapest(2027, 1, 2, 8)), g("f", 5, 0, day)]  // new; another month; 0%
        #expect(StatsLogic.grades(after, fives).map(\.id) == ["d"])
        #expect(StatsLogic.grades(before, .init(kind: .weight(200), range: r)).map(\.id) == ["b"])
        #expect(StatsLogic.grades(before, .init(kind: .counted, range: r, subjectID: "tor")).map(\.id) == ["b"])
        #expect(StatsLogic.grades(after, .init(kind: .notCounted, range: r)).map(\.id) == ["f"])
        let abs = [absence("x", day, .pending), absence("y", day, late: 5, .pending), absence("z", day, subject: "tor", .excused)]
        let pending = StatsLogic.AbsencePick(kind: .missed(.pending), range: r)
        #expect(StatsLogic.absences(abs, pending).map(\.id) == ["x"], "a lateness isn't a missed lesson")
        #expect(StatsLogic.absences(abs, .init(kind: .late, range: r)).map(\.id) == ["y"])
        #expect(StatsLogic.absences(abs, .init(kind: .all, range: r, subjectID: "tor")).map(\.id) == ["z"])
        var excused = abs
        excused[0].state = .excused                            // excused since
        #expect(StatsLogic.absences(excused, pending).isEmpty)
    }

    @Test("#146 data a failed sync kept is never shown as current; a good sync clears it")
    func freshness() {
        var s = Snapshot()
        s.updated = budapest(2026, 12, 9)
        s.absences = [absence("x", budapest(2026, 12, 9), .pending)]
        s.classAverages = ["mat": 3.62]
        #expect(absencesNote(s, syncFailed: false) == nil && StatsLogic.classAveragesCurrent(s))
        #expect(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(s)) == "jelenlegi osztályátlag")
        s.failed = ["absences", "classAverages"]
        #expect(absencesNote(s, syncFailed: false) == "Nem sikerült frissíteni. A korábban letöltött adatok láthatók.")
        #expect(!StatsLogic.classAveragesCurrent(s) && StatsLogic.classAverageName(current: false) == "korábban letöltött osztályátlag")
        #expect(StatsLogic.classAverageTitle(current: true) == "Osztályátlag" && StatsLogic.classAverageTitle(current: false) == "Korábban letöltött osztályátlag", "#146a Jegyek and subject rows")
        s.failed = ["classAverages"]
        #expect(absencesNote(s, syncFailed: false) == nil, "absences fine, class averages still old")
        s.failed = ["absences"]
        s.absences = []
        #expect(absencesNote(s, syncFailed: false) == nil, "nothing cached: the list's own error, no stale statistics")
        s.failed = []
        #expect(StatsLogic.classAveragesCurrent(s), "recovered")
    }

    @Test("#142 empty Javuló / Romló: no such change, or too little to compare")
    func directionNote() {
        let from = budapest(2027, 1, 17)
        let fall = StatsLogic.SubjectRow(subject: Subject(id: "a", raw: "a"), average: 3, count: 2, change: .changed(from: from, before: 4, after: 3))
        let few = StatsLogic.SubjectRow(subject: Subject(id: "b", raw: "b"), average: 4, count: 1, change: .insufficientHistory)
        #expect(StatsLogic.directionNote([fall, few], .improvement) == "Ebben az időszakban nem volt jelentős javulás.")
        let slight = StatsLogic.SubjectRow(subject: Subject(id: "c", raw: "c"), average: 4.04, count: 1, change: .unchanged(from: from, before: 4, after: 4.04))
        #expect(StatsLogic.directionNote([slight], .improvement) == "Ebben az időszakban nem volt jelentős javulás.", "#142a +0,04: not significant, not none")
        #expect(StatsLogic.directionNote([slight], .decline) == "Ebben az időszakban nem volt jelentős romlás.")
        #expect(StatsLogic.directionNote([fall, few], .decline) == nil)
        #expect(StatsLogic.directionNote([few], .decline) == "Kevés adat az összevetéshez.")
        #expect(StatsLogic.directionNote([few], .average) == nil)
    }

    @Test("#162a a 100% half-year grade moved the average: not put down to a weightless one")
    func termGradeMoved() {
        let r = StatsLogic.range(.days30, lastDay: budapest(2027, 1, 20))
        let grades = (0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + [pg(0, 1, 100, kind: .halfYear, on: budapest(2027, 1, 15))]
        let change = StatsLogic.overallChange(grades, running: grades.overallRunning, in: r)
        #expect(change.delta.map(\.signedHu2) == "−0,67", "\(change)")
        #expect(change.note != "súly nélküli jegy miatt", "\(String(describing: change.note))")
        #expect(change.note == "félévi jegy miatt")
        let moved = { (new: [Grade]) in StatsLogic.overallChange((0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + new,
                                                                running: ((0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + new).overallRunning, in: r) }
        let jan = budapest(2027, 1, 15)
        #expect(moved([pg(0, 1, 100, kind: .yearEnd, on: jan)]).note == "év végi jegy miatt")
        #expect(moved([pg(0, 2, 0, subject: "fiz", on: jan)]).note == "súly nélküli jegy miatt", "a 0% grade, its subject's fallback")
        #expect(moved([pg(0, 2, nil, subject: "fiz", on: jan)]).note == "súly nélküli jegy miatt", "no weight at all")
        let mixed = moved([pg(0, 1, 100, kind: .halfYear, on: jan), pg(1, 2, 0, subject: "fiz", on: jan)])
        #expect(mixed.delta != nil && mixed.note == nil, "a mix: the change, no single cause")
        #expect(moved([pg(0, 5, 100, kind: .halfYear, on: jan)]) == .noNewGrades, "no change")
        #expect(moved([]) == .noNewGrades && moved([]).reason == "Nincs új súlyozott évközi jegy.")
    }

    @Test("#161 the class's overall and the comparison use the same subjects")
    func classSubjects() {
        let grades = [pg(0, 5, 100), pg(1, 80, 100, subject: "fiz", value: .percent)]
        let classes = ["mat": 3.62, "fiz": 4.05]
        #expect(StatsLogic.classComparison(grades, classAverages: classes)?.theirs == 3.62)
    }

    @Test("#163 only half-year or year-end grades in the period: no mid-year evaluation, not none at all")
    func termOnlyPeriod() {
        let r = DayRange(start: budapest(2027, 1, 1), last: budapest(2027, 1, 31))
        let half = [pg(0, 4, nil, kind: .halfYear, on: budapest(2027, 1, 20))]
        #expect(StatsLogic.emptyNote(half, in: r) == "Ebben az időszakban nincs évközi értékelés.")
        #expect(StatsLogic.emptyNote([], in: r) == "Ebben az időszakban nincs értékelés.")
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

    @Test("a subject's change: the rolling three months by name, a date only for a later start")
    func subjectChangeNote() {
        let r = StatsLogic.range(.months3, lastDay: budapest(2026, 12, 25)), early = StatsLogic.range(.months3, lastDay: budapest(2026, 11, 20))
        let note = StatsLogic.subjectChangeNote
        #expect(note(.changed(from: r.start, before: 5, after: 4.93), r) == "az elmúlt 3 hónapban")
        #expect(note(.unchanged(from: r.start, before: 5, after: 4.98), r) == "az elmúlt 3 hónapban")
        #expect(note(.changed(from: budapest(2026, 10, 1), before: 5, after: 4.93), early) == "okt. 1. óta")
        #expect(note(.noNewGrades, r) == "az elmúlt 3 hónapban · Nincs új súlyozott évközi jegy.")
    }

    @Test("#237 every bar carries its number only where none touches the next one's")
    func barNumbers() {
        let fits = { (width: Double, count: Int, size: DynamicTypeSize) in StatsLogic.everyValueFits(width: width, count: count, value: "4,40".width(.caption2, size)) }
        #expect(fits(300, 4, .large) && fits(300, 8, .large) && !fits(300, 10, .large))
        #expect(fits(300, 4, .accessibility1) && !fits(300, 6, .accessibility1) && !fits(0, 4, .large) && !fits(300, 0, .large))
        // #251 nine months at the largest ordinary size: a number is wider than its month's room
        #expect("4,40".width(.caption2, .xxxLarge) > 308.0 / 9 && !fits(308, 9, .xxxLarge) && fits(308, 4, .xxxLarge))
    }

    @Test("#237 the months' own averages, exactly; an empty month has none; the colours follow the student's own rounding")
    func monthAverages() throws {
        let s = Snapshot.decemberDemo(), r = StatsLogic.range(.year, lastDay: budapest(2026, 12, 22))
        let own = StatsLogic.months(s.grades, in: r, average: { _ in nil }, minBefore: 5).map(\.own)
        #expect(own.map { $0?.hu2 } == ["4,90", "4,40", "4,42", "4,00"])
        var strict = Rounding()
        strict.t[3] = 0.3
        let second = try #require(try own.at(1))
        #expect(Rounding().grade(second) == 4 && strict.grade(second) == 5, "4,40 is a 5 from 4,30")
        let many = StatsLogic.months(Snapshot.decemberDemo(manyMonths: true).grades, in: StatsLogic.range(.year, lastDay: budapest(2027, 6, 20)), average: { _ in nil }, minBefore: 5)
        #expect(try many.count == 10 && many.at(0).own == 5 && many.at(1).own == 1 && many.at(5).own == nil)
    }
    #if DEBUG
    @Test("the statistics demo is the prototype's Nagy László year, value for value")
    func demo() throws {
        let s = Snapshot.statsDemo
        #expect(s.grades.count == 160 && s.grades.filter(\.isMidYear).count == 150 && s.grades.filter(StatsLogic.eligible).count == 146)
        let visible = s.grades.filter { !["h1", "h2"].contains($0.id) }
        #expect(abs(try #require(visible.overallAverage) - 4.160946136205736) < 1e-9)
        let ms = StatsLogic.months(visible, in: StatsLogic.range(.year, lastDay: s.updated!), average: { _ in nil }, minBefore: 5)
        #expect(ms.map(\.grades.count) == [19, 20, 20, 9, 29, 26, 14, 7])
        #expect(s.grades.filter { $0.kind == .halfYear }.count == 10 && s.absences.count == 32)
    }

    @Test("the December QA case: September 21 onwards, falls only, December's evaluations uncounted, lateness apart")
    func decemberDemo() throws {
        let s = Snapshot.statsDecemberDemo, r = StatsLogic.range(.months3, lastDay: s.updated!)
        #expect(r.start == budapest(2026, 9, 21) && s.failed == ["absences", "classAverages"])
        let rows = StatsLogic.subjectRows(s.grades, classAverages: s.classAverages, in: r)
        #expect(StatsLogic.sorted(rows, by: .improvement).ranked.isEmpty && StatsLogic.sorted(rows, by: .decline).ranked.map(\.id) == ["mat", "tor"])
        #expect(StatsLogic.classComparison(s.grades, classAverages: s.classAverages)?.rows.first { $0.subject.id == "mozgo" }.map { ($0.mine - $0.theirs).signedHu2 } == "−1,16")
        let running = s.grades.overallRunning
        let ms = StatsLogic.months(s.grades, in: r, average: { StatsLogic.overall(running, atEndOf: $0) }, minBefore: 5)
        #expect(try ms.map(\.grades.count) == [0, 5, 2, 0] && StatsLogic.emptyNote(s.grades, in: ms.at(3).range, month: true) == "Ebben a hónapban nincs az átlagba beszámító évközi jegy.")
        // #148a December: no own average, but the 0% physics 2 is fizika's fallback (Grades.swift): the cumulative 4,08 → 3,74
        #expect(try ms.at(3).own == nil && ms.at(3).average.map(\.hu2) == "3,74" && ms.at(2).average.map(\.hu2) == "4,08")
        // 4,0833 → 3,7361: −0,3472, shown −0,35 (the exact change, not the difference of the two rounded figures)
        #expect(try ms.at(3).change.map(\.signedHu2) == "−0,35", "the cumulative's change is shown even without a grade in the month's own average")
        #expect(try ms.at(0).change == nil && ms.at(0).average != nil, "an empty September: the average, no change")
        let dec = try #require(StatsLogic.absenceMonths(s.absences, in: r).last)
        #expect(dec.stats.missed == 2 && dec.stats.pending == 2 && dec.stats.lates == 1 && dec.stats.lateMinutes == 5)
        let nov = try StatsLogic.absenceMonths(s.absences, in: r).at(2)
        #expect(nov.stats.missed == 0 && nov.stats.lates == 1, "late only")
    }

    @Test("#162 December's 30 days: no weighted grade, but the cumulative average moved, and the change says so")
    func cumulativeMoved() {
        let s = Snapshot.statsDecemberDemo, r = StatsLogic.range(.days30, lastDay: s.updated!)
        let change = StatsLogic.overallChange(s.grades, running: s.grades.overallRunning, in: r)
        #expect(change.delta.map(\.signedHu2) == "−0,35", "\(change)")
        #expect(change.note == "súly nélküli jegy miatt", "#162a the December case: its 0% physics 2, said so")
    }
    #endif

    @Test("the absences' days, oldest to newest; none without any")
    func absenceRange() throws {
        #expect(StatsLogic.absenceRange([]) == nil)
        let older = budapest(2026, 10, 1), newer = budapest(2026, 12, 11)
        for list in [[absence("a", newer), absence("b", older)], [absence("b", older), absence("a", newer)]] {
            let range = try #require(StatsLogic.absenceRange(list))
            #expect(range == DayRange(start: older, last: newer))
        }
    }

    @Test("the class difference is between the two averages as they are shown")
    func classDifferenceAsShown() {
        let day = budapest(2026, 10, 1, 8)
        let c = StatsLogic.classComparison([g("m", 4, 100, day)], classAverages: ["mat": 3.925])
        #expect(c?.theirs.hu2 == "3,93" && c?.difference.signedHu2 == "+0,07")
        #expect(StatsLogic.shownDifference(4, 3.925).signedHu2 == "+0,07", "a subject's row and page")
    }
}
