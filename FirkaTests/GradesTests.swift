import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Firka

private func g(_ id: String, _ n: Int?, _ weight: Int?, day: Int = 1, value: Grade.Value = .grade) -> Grade {
    grade(id, n, weight, on: budapest(2026, 10, day), value: value)
}

@Suite("Averages, rounding, report card")
struct GradesTests {
    let r = Rounding()

    @Test("weighted: 5@200% + 3@100% = 4,33; weightless and text grades don't count")
    func weighted() throws {
        let g = try grades(gradeJSON("a", 5, 200), gradeJSON("b", 3, 100, date: "2025-10-02T08:00:00Z"), gradeJSON("c", 1, nil), gradeJSON("d", nil, 100, valueType: "Szoveges"))
        #expect(abs(try #require(g.average) - 13.0 / 3) < 0.0001)
        #expect(g.runningAverage.map(\.value) == [5, 13.0 / 3])
        #expect(g.overallAverage == g.average)
    }

    @Test("only a half-year grade: the average falls back to it, like firka")
    func fallback() throws {
        #expect(try grades(gradeJSON("h", 4, nil, kind: "felevi_jegy_ertekeles")).average == 4)
    }

    @Test("0% weight alone: no NaN in the chart, average falls back to the grade")
    func zeroWeight() throws {
        let g = try grades(gradeJSON("z", 5, 0))
        #expect(g.runningAverage.isEmpty && g.average == 5)
    }

    @Test func empty() {
        let none: [Grade] = []
        #expect(none.average == nil && none.overallAverage == nil && none.runningAverage.isEmpty)
        #expect(none.average(adding: [WhatIf(5), WhatIf(5)]) == 5)
    }

    @Test("grades of the same moment are one chart point")
    func sameMoment() throws {
        let g = try grades(gradeJSON("a", 5, 100, date: "2025-10-01T08:00:00Z"), gradeJSON("b", 3, 100, date: "2025-10-01T08:00:00Z"),
                           gradeJSON("c", 4, 100, date: "2025-10-08T08:00:00Z"))
        #expect(g.runningAverage.map(\.value) == [4, 4])
        #expect(Set(g.runningAverage.map(\.date)).count == 2)
    }

    @Test("overall chart: mean of subject averages, ends on the badge")
    func overallChart() throws {
        // matematika 5@200%, then 4; történelem 2, then 3 at the same moment as the 4
        let g = try grades(gradeJSON("a1", 5, 200, date: "2025-10-01T08:00:00Z"),
                           gradeJSON("b1", 2, 100, date: "2025-10-02T08:00:00Z", subject: historyJSON),
                           gradeJSON("a2", 4, 100, date: "2025-10-03T08:00:00Z"),
                           gradeJSON("b2", 3, 100, date: "2025-10-03T08:00:00Z", subject: historyJSON))
        func close(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 1e-9 } }
        #expect(close(g.runningAverage.map(\.value), [5, 4, 3.8]), "all grades pooled: not the badge's average")
        let overall = g.overallRunning
        let expected: [Double] = [5, 3.5, (14.0 / 3 + 2.5) / 2]
        #expect(close(overall.map(\.value), expected), "\(overall.map(\.value))")
        #expect(Set(overall.map(\.date)).count == 3, "the two grades of one moment are one point")
        #expect(close([try #require(overall.last).value], [try #require(g.overallAverage)]), "the line ends on the badge")
        let first = try g.at(0), math = g.filter { $0.subject.id == first.subject.id }
        #expect(close(math.runningAverage.map(\.value), [5, 14.0 / 3]), "a subject: its weighted average")
    }

    /// A heavy year (825 grades, each its own moment) mixed up the ways the averages differ: no weight, 0%, text
    /// grades, a half-year grade (the fallback), several grades at one moment.
    static var heavyYear: [Grade] {
        let base = Snapshot.demo.grades, start = budapest(2025, 9, 1)
        return (0..<825).map { i in
            var g = base[i % base.count]
            g.id = "g\(i)"
            let hours = Double(i / 3 * 3 * 7), minute = Double(i % 2 * 60)
            g.date = start.addingTimeInterval(hours * 3600 + minute)  // several grades share a moment
            g.number = i % 17 == 0 ? nil : 1 + (i * 7) % 5
            g.weight = i % 11 == 0 ? nil : i % 13 == 0 ? 0 : [50, 100, 200][i % 3]
            if i % 29 == 0 { g.kind = .halfYear; g.weight = nil }
            return g
        }
    }

    @Test("overall chart: the same as recounting every subject at each moment")
    func overallChartMatchesRecount() {
        let g = Self.heavyYear
        let classic = g.filter(\.isClassic)
        let moments: [Date] = Set(classic.map(\.date)).sorted()
        let recount: [(date: Date, value: Double)] = moments.compactMap { d -> (date: Date, value: Double)? in
            classic.filter { $0.date <= d }.overallAverage.map { (d, $0) }
        }
        let fast = g.overallRunning
        #expect(fast.map(\.date) == recount.map(\.date))
        let off = zip(fast, recount).map { abs($0.value - $1.value) }.max() ?? 0
        #expect(off < 1e-9)
    }

    @Test("overall chart: a heavy year's points in a few milliseconds, not a quadratic recount")
    func overallChartIsLinear() {
        let g = Self.heavyYear
        let t = ContinuousClock().measure { _ = g.overallRunning }
        #expect(t < .milliseconds(100), "\(t)")  // the recount took 457 ms here (Debug, M-series simulator)
    }

    @Test("a subject's teacher: whoever gave the newest grade")
    func newestTeacher() throws {
        let g = try grades(gradeJSON("old", 5, 100, date: "2025-09-10T08:00:00Z", teacher: "Régi Tanár"),
                           gradeJSON("new", 4, 100, date: "2025-11-10T08:00:00Z", teacher: "Új Tanár"))
        #expect(g.teacher == "Új Tanár")
        #expect([Grade]().teacher == nil)
    }

    @Test("what-if grades: 100% unless another weight is picked")
    func whatIf() throws {
        let g = try grades(gradeJSON("a", 5, 200), gradeJSON("b", 2, 100))  // 4,00
        #expect(g.average(adding: []) == g.average)
        #expect(g.average(adding: [WhatIf(5)]) == 4.25)
        #expect(abs(try #require(g.average(adding: [WhatIf(1), WhatIf(1)])) - 14.0 / 5) < 0.0001)
        #expect(g.average(adding: [WhatIf(5, weight: 200)]) == 4.4, "(10 + 2 + 10) / 5")
        #expect(g.average(adding: [WhatIf(1, weight: 50)]) == 12.5 / 3.5, "(10 + 2 + 0,5) / 3,5")
    }

    @Test("overall = mean of subject averages, not of all grades")
    func overall() throws {
        let hist = gradeJSON("t1", 3, 100, subject: historyJSON)
        let g = try grades(gradeJSON("m1", 5, 100), gradeJSON("m2", 5, 100), gradeJSON("m3", 5, 100), hist)
        #expect(g.overallAverage == 4)
    }

    @Test("rounding thresholds: x,50 by default", arguments: [(1.49, 1), (1.5, 2), (2.49, 2), (3.5, 4), (4.49, 4), (4.5, 5), (5.0, 5)])
    func defaultRounding(_ v: Double, _ expected: Int) {
        #expect(r.grade(v) == expected)
    }

    @Test func strictRounding() {
        let strict = Rounding(t: [0.5, 0.5, 0.85, 0.75])
        #expect(strict.grade(3.8) == 3 && strict.grade(3.85) == 4 && strict.grade(4.7) == 4 && strict.grade(4.75) == 5)
    }

    @Test func reportCardAverage() throws {
        let g = try grades(gradeJSON("m", 5, 100), gradeJSON("t", 3, 100, subject: historyJSON))
        #expect(g.reportCardAverage(r) == 4)
    }

    @Test("report card: each subject's expected grade, in its own next term without a grade")
    func reportCard() throws {
        let g = try grades(gradeJSON("h1", 4, nil, kind: "felevi_jegy_ertekeles"), gradeJSON("a1", 5, 100),
                           gradeJSON("b1", 5, 100, subject: historyJSON), gradeJSON("b2", 4, 100, subject: historyJSON))
        let card = g.reportCard(r)
        let math = card.first { $0.subject.id == "1,MAT" }!, hist = card.first { $0.subject.id == "2,TOR" }!
        #expect(math.half?.number == 4 && math.expected(.end) == 5 && math.expected(.half) == nil)
        #expect(hist.half == nil && hist.expected(.half) == 5 && hist.expected(.end) == nil, "AUD-015 its half-year grade is still to come")  // 4,5 → 5
        #expect(card.map(\.subject.id) == ["1,MAT", "2,TOR"])  // KRÉTA's sort order
    }

    @Test("two final grades of one day: the one entered later, whatever order KRÉTA lists them in")
    func correctedFinal() throws {
        let day = budapest(2027, 6, 15)
        var first = grade("e1", 2, nil, on: day, kind: .yearEnd), second = grade("e2", 3, nil, on: day, kind: .yearEnd)
        (first.recorded, second.recorded) = (day, day.adding(days: 3))
        #expect(try [first, second].reportCard(Rounding()).at(0).end?.id == "e2" && [second, first].reportCard(Rounding()).at(0).end?.id == "e2")
    }

    @Test("a weightless grade corrected the same day: the average falls back on the later entered, whatever the order")
    func correctedFallback() {
        let day = budapest(2027, 6, 15)
        var first = grade("e1", 2, nil, on: day, kind: .yearEnd), second = grade("e2", 5, nil, on: day, kind: .yearEnd)
        (first.recorded, second.recorded) = (day, day.adding(days: 3))
        for g in [[first, second], [second, first]] {
            #expect(g.average == 5 && g.overallAverage == 5 && g.overallRunning.map(\.value) == [5])
        }
    }

    @Test func reportCardBeforeAnyTerm() throws {
        let card = try grades(gradeJSON("x", 3, 100)).reportCard(r)
        #expect(try card.at(0).expected(.half) == 3)
    }

    @MainActor     @Test("a subject's chips: a percentage fits its chip, 1–5 grades as before")
    func chips() throws {
        let g = try grades(gradeJSON("p", 85, 50, valueType: "Szazalekos"), gradeJSON("q", 100, 100, valueType: "Szazalekos"),
                           gradeJSON("a", 5, 50), gradeJSON("b", 4, 100), gradeJSON("c", 3, 200))
        // each theme's own face, at its scale and (where that doesn't fit the row) at 1, as GradeStrip draws them
        for theme in AppTheme.allCases {
            for scale in Set([1, theme.style.chipScale]) {
                for chip in g.prefix(2).map(GradeStrip.chip) {
                    let font = theme.style.face.ui(chip.font * scale, .bold)
                    let width = (chip.text as NSString).size(withAttributes: [.font: font]).width
                    withKnownIssue("Kihegyezve's wide face: \"100\" is wider than a percentage's chip") {
                        #expect(width <= chip.width * scale, "\(theme) \(chip.text): \(width) in \(chip.width * scale)")
                    } when: { theme == .kihegyezve && chip.text == "100" }
                }
            }
        }
        let small = g.dropFirst(2).map(GradeStrip.chip)
        #expect(small.map(\.text) == ["5", "4", "3"] && small.map(\.width) == [12, 17, 24] && small.map(\.font) == [10, 11, 11])
    }

    @Test func gradeDisplay() throws {
        let pct = try grades(gradeJSON("p", 85, 100, valueType: "Szazalekos")).at(0)
        #expect(pct.display == "85%" && pct.level == 4 && !pct.countsInAverage)
        let text = try grades(gradeJSON("t", nil, nil, valueType: "Szoveges", text: "Nem írt", short: "-")).at(0)
        #expect(text.display == "-" && text.level == nil)
    }

    @Test("a result in words is said in words, never as KRÉTA's dash, and spelled out on the report card")
    func resultInWords() throws {
        func final(_ text: String, _ short: String?) throws -> Grade {
            try grades(gradeJSON("t", nil, nil, valueType: "Szoveges", kind: "evvegi_jegy_ertekeles", text: text, short: short)).at(0)
        }
        let dash = try final("Jól megfelelt", "-"), bare = try final("Jól megfelelt", nil), short = try final("Kiválóan megfelelt", "KM")
        #expect([dash, bare, short].map(\.said) == ["Jól megfelelt", "Jól megfelelt", "KM"])
        #expect([dash, bare, short].map(\.words) == ["Jól megfelelt", "Jól megfelelt", nil], "KM fits its badge")
        let brief = try final("Jó", "-")
        #expect(brief.words == nil && brief.badge == "Jó" && short.badge == "KM", "a badge alone never says a dash for it")
        let number = try grades(gradeJSON("n", 4, nil, kind: "evvegi_jegy_ertekeles"), gradeJSON("p", 85, 100, valueType: "Szazalekos"))
        #expect(number.map(\.badge) == ["4", "85%"] && number.map(\.said) == ["4", "85%"] && number.allSatisfy { $0.words == nil })
        #expect([[dash], [bare], [short], [try number.at(0)]].map { $0.reportCard(Rounding()).contains(where: \.inWords) } == [true, true, false, false])
        #expect(NewGradeRow.spoken(dash, hidden: false).hasPrefix("Matematika: Jól megfelelt"))
    }

    @Test("#27 only 1–5 grades with a weight of 0 or more count in averages")
    func invalidGradesStayOut() {
        #expect([g("a", 6, 100)].average == nil)
        #expect([g("a", 5, 100), g("b", 1, -50, day: 2)].average == 5)
        #expect([g("a", 5, 100), g("b", 0, 100, day: 2)].average == 5)
        #expect([g("a", 5, 100), g("b", 7, 100, day: 2)].runningAverage.map(\.value) == [5])
        #expect([g("a", 4, 100), g("b", 9, 100, day: 2)].overallRunning.map(\.value) == [4, 4])
        #expect([g("a", 4, 100), g("b", 9, -1, day: 2)].average(adding: [WhatIf(2)]) == 3)
        #expect([g("a", 6, nil, day: 1)].average == nil, "not even as the fallback")
        #expect(g("a", 6, 100).level == nil)
    }

    @Test("#51 an explicitly negative weight isn't a fallback average; weightless and 0% grades still are")
    func negativeWeightFallback() {
        func g(_ id: String, _ n: Int, _ w: Int?, day: Int) -> Grade { grade(id, n, w, on: budapest(2026, 10, day)) }
        #expect([g("a", 2, -50, day: 1)].average == nil)
        #expect([g("a", 2, -50, day: 1)].overallRunning.isEmpty)
        #expect([g("a", 4, nil, day: 1), g("b", 2, -50, day: 2)].average == 4, "the latest valid one")
        #expect([g("a", 3, nil, day: 1)].average == 3, "a weightless (half-year) grade is the fallback, as before")
        #expect([g("a", 3, 0, day: 1)].average == 3, "a 0% grade alone too")
        #expect([g("a", 4, nil, day: 1), g("b", 2, -50, day: 2)].overallRunning.map(\.value) == [4, 4])
    }

    @Test("#153 an average exactly on a boundary is on it, whatever the order or the weights")
    func boundaryAverages() {
        let r = Rounding()
        for w in [50, 80, 100, 150, 200, 300] {
            for o in [[5, 5, 4, 4], [4, 4, 5, 5], [5, 4, 5, 4], [4, 5, 5, 4]] {
                let gs = o.enumerated().map { pg($0, $1, w) }, label = Comment(rawValue: "\(o) @\(w)%")
                #expect(gs.average == 4.5, label)
                #expect(r.grade(gs.average ?? 0) == 5, label)
                #expect(gs.runningAverage.last?.value == 4.5, label)
                #expect(gs.overallRunning.last?.value == 4.5, label)
                #expect(gs.overallAverage == 4.5, label)
                #expect(gs.reportCard(r).first?.expected == 5, label)
                #expect(gs.reportCardAverage(r) == 5, label)
                #expect(StatsLogic.nextGrade(gs, rounding: r) == nil, label)
                #expect(StatsLogic.ownAverage(gs) == 4.5, label)
            }
        }
        // mixed weights, and a 0% grade, which counts nothing
        let mixed = [pg(0, 5, 80), pg(1, 4, 80), pg(2, 5, 150), pg(3, 4, 150), pg(4, 1, 0)]
        #expect(mixed.average == 4.5 && r.grade(mixed.average ?? 0) == 5)
        #expect([pg(0, 4, 80), pg(1, 4, 80)].average(adding: [WhatIf(5, weight: 80), WhatIf(5, weight: 80)]) == 4.5, "what if")
        // a custom boundary of 3,60: 4,4,4,3,3 at 80% is exactly on it
        #expect(Rounding(t: [0.5, 0.5, 0.6, 0.5]).grade([4, 4, 4, 3, 3].enumerated().map { pg($0, $1, 80) }.average ?? 0) == 4)
        // below and above; below, though shown as the boundary
        let below = [pg(0, 5, 199), pg(1, 4, 201)].average ?? 0
        #expect(r.grade(below) == 4 && below.hu2 == "4,50", "4,4975: shown 4,50, still a four")
        #expect(r.grade([pg(0, 5, 201), pg(1, 4, 199)].average ?? 0) == 5)
        // a reveal after an exact five: how many fives bring the five back
        let before = [5, 5, 4, 4].enumerated().map { pg($0, $1, 80) }
        #expect(pg(9, 1, 80).revealNote(previous: before, rounding: r)?.text.hasSuffix("6 ötössel újra 5-ös") == true,
                "\(String(describing: pg(9, 1, 80).revealNote(previous: before, rounding: r)?.text))")
    }

    @Test("#153a the overall on a boundary is on it, the badge's and the chart's last point alike, whatever the subjects' order")
    func overallBoundary() {
        let r = Rounding()
        for set in 0..<48 {
            var i = 0
            let subject = { (k: Int, ns: [Int]) in ns.map { n -> Grade in i += 1; return pg(i, n, 100, subject: "s\(set):\(k)") } }
            let all = subject(0, [5]) + subject(1, [5, 5, 5, 5, 5, 4]) + subject(2, [4, 4, 3])  // 5, 29/6, 11/3: exactly 4,5
            for grades in [all, all.reversed()] {
                #expect(grades.overallAverage == 4.5, "set \(set)")
                #expect(grades.overallRunning.last?.value == 4.5, "set \(set)")
                #expect(r.grade(grades.overallAverage ?? 0) == 5 && r.grade(grades.overallRunning.last?.value ?? 0) == 5)
            }
        }
        // just below: two subjects at 4,4975 stay a four on both paths
        let below = [pg(0, 5, 199), pg(1, 4, 201), pg(2, 5, 199, subject: "b"), pg(3, 4, 201, subject: "b")]
        #expect(r.grade(below.overallAverage ?? 0) == 4 && below.overallAverage == below.overallRunning.last?.value)
    }

    @Test("#160 a 0% grade isn't one the weighted average is made of")
    func countedInAverage() {
        #expect([pg(0, 5, 100), pg(1, 2, 0)].countedInAverage == 1)
    }

    @Test("#160a what an average rests on: a fallback is said as such, never \"0 jegy\"")
    func averageBasis() {
        let day = budapest(2026, 10, 1)
        #expect(GradesLogic.basis([pg(0, 4, 0)]) == "súly nélküli jegy alapján", "only a 0% grade")
        #expect(GradesLogic.basis([pg(0, 4, nil, kind: .halfYear)]) == "súly nélküli jegy alapján", "only a weightless half-year grade")
        let normal = (0..<5).map { pg($0, 5, 100) }
        #expect(GradesLogic.basis(normal) == "5 jegy alapján")
        #expect(GradesLogic.basis(normal + [pg(9, 4, 100, kind: .halfYear), pg(9, 4, 100, kind: .yearEnd)]) == "7 jegy alapján",
                "weighted term grades are in its average")
        #expect(GradesLogic.basis(normal + [pg(0, 2, 0, subject: "fiz"), pg(1, 3, nil, subject: "bio", kind: .halfYear)])
                == "5 súlyozott és 2 súly nélküli jegy alapján", "mixed subjects")
        #expect(GradesLogic.basis([pg(0, 90, nil, value: .percent, on: day)]) == nil && GradesLogic.basis([]) == nil, "no average")
        // the statistics keep their own scope: weighted mid-year grades only
        #expect(StatsLogic.eligible(normal + [pg(9, 4, 100, kind: .halfYear)], in: StatsLogic.range(.year, lastDay: day.adding(days: 30))).count == 5)
    }

    @Test("AUD-014 averages and differences round one way: exact halves up, as schools do")
    func roundingHalves() {
        #expect((33.0 / 8).hu2 == "4,13" && (801.0 / 200).hu2 == "4,01" && 4.25.hu2 == "4,25" && (35.0 / 8).hu2 == "4,38")
        #expect(4.4975.hu2 == "4,50" && 4.4949.hu2 == "4,49" && 0.0.hu2 == "0,00")
        #expect(0.125.signedHu2 == "+0,13" && (-0.125).signedHu2 == "−0,13" && (-0.004).signedHu2 == "0,00")
        #expect(4.386.hu2 == "4,39" && 4.384.hu2 == "4,38" && 5.0.hu2 == "5,00")
        #expect(0.4.signedHu2 == "+0,40" && (-0.21).signedHu2 == "−0,21" && 0.004.signedHu2 == "0,00" && 0.0.signedHu2 == "0,00")
        for d in 1...400 {  // every fraction a few weighted grades can give
            for n in stride(from: d, through: 5 * d, by: 7) {
                let exact = (200 * n + d) / (2 * d)  // the hundredths, halves up, in whole numbers
                #expect((Double(n) / Double(d)).hu2 == "\(exact / 100),\(exact % 100 < 10 ? "0" : "")\(exact % 100)", "\(n)/\(d)")
            }
        }
    }

    @Test("AUD-015 the report card's forecast, subject by subject: the half-year's until its grade is there, then the year's")
    func forecastPerSubject() throws {
        let monday = budapest(2026, 12, 14)
        func g(_ subject: String, _ n: Int, _ kind: Grade.Kind = .midYear) -> Grade {
            grade("\(subject)\(n)\(kind)", n, on: monday, subject: subject, kind: kind)
        }
        func row(_ s: String, _ all: [Grade]) throws -> ReportRow { try #require(all.reportCard(Rounding()).first { $0.subject.id == s }) }
        var all = [g("a", 5), g("b", 3)]
        #expect(try row("a", all).expected(.half) == 5 && row("b", all).expected(.half) == 3 && row("a", all).expected(.end) == nil, "before any")
        all.append(g("a", 4, .halfYear))
        #expect(try row("a", all).expected(.end) == 5 && row("a", all).expected(.half) == nil)
        #expect(try row("b", all).expected(.half) == 3 && row("b", all).expected(.end) == nil, "still to come")
        let january = all.reportCard(Rounding())
        #expect(GradesLogic.termAverage(january, .half) == "3,50", "every subject's, given or expected")
        #expect(GradesLogic.termAverage(january, .end) == "–", "only some subjects' forecasts: no average to compare it with")
        all.append(g("b", 2, .halfYear))
        #expect(GradesLogic.termAverage(all.reportCard(Rounding()), .half) == "3,00" && GradesLogic.termAverage(all.reportCard(Rounding()), .end) == "4,00")
        // June: the first year-end grade ends the half-year's forecasts, the others keep the year's
        all += [g("c", 4), g("a", 5, .yearEnd)]
        #expect(try row("a", all).expected == nil && row("b", all).expected(.end) == 3)
        #expect(try row("c", all).expected(.half) == nil && row("c", all).expected(.end) == 4, "one without a half-year grade")
    }

    @MainActor @Test("a revealed grade says what it did to the average; a hidden one says nothing of it")
    func revealedNoteIsSpoken() throws {
        let g = try grades(gradeJSON("a", 5, 100)).at(0), note = RevealNote(text: "Átlag 4,00 → 4,50 ▲", good: true)
        #expect(NewGradeRow.spoken(g, hidden: false, note: note).hasSuffix("Átlag 4,00 → 4,50 ▲"))
        #expect(!NewGradeRow.spoken(g, hidden: true, note: note).contains("Átlag"))
    }

    @Test("a year-end grade's kind is said once in its row")
    func termGradeKindOnce() throws {
        var g = try grades(gradeJSON("y", 5, 100, kind: "evvegi_jegy_ertekeles")).at(0)
        (g.topic, g.mode, g.kindText) = (nil, nil, "Év végi jegy")
        #expect(!g.isMidYear && !g.rowDetails.contains("Év végi jegy"), "said by the day already: \(g.rowDetails)")
    }
}

@Suite("Surprise grade reveal notes")
struct RevealNoteTests {
    let r = Rounding()

    @Test func badGradeSaysHowToRecover() throws {
        let g = try grades(gradeJSON("m1", 5, 200), gradeJSON("m2", 2, 100))
        let note = try g.at(1).revealNote(previous: [g.at(0)], rounding: r)
        #expect(note == RevealNote(text: "Átlag 5,00 → 4,00 · 3 ötössel újra 5-ös", good: false))
    }

    @Test func goodGrades() throws {
        let m = try grades(gradeJSON("m1", 5, 200), gradeJSON("m2", 2, 100), gradeJSON("m3", 4, 100))
        #expect(try m.at(2).revealNote(previous: Array(m.prefix(2)), rounding: r)?.text == "Átlag 4,00, tartod a szintet")
        #expect(try m.at(2).revealNote(previous: [m.at(1)], rounding: r)?.text == "Átlag 2,00 → 3,00 ▲")
        #expect(try m.at(0).revealNote(previous: [], rounding: r)?.text == "Átlag: 5,00")
        let fives = try grades(gradeJSON("g1", 5, 50), gradeJSON("g2", 5, 100), gradeJSON("g3", 5, 50))
        #expect(try fives.at(2).revealNote(previous: Array(fives.prefix(2)), rounding: r) == RevealNote(text: "Hibátlan maradt: 3/3 ötös", good: true))
    }

    @Test("a percentage result: what it did to the subject's percentage average")
    func percentage() throws {
        let p = try grades(gradeJSON("p1", 60, 100, valueType: "Szazalekos"), gradeJSON("p2", 80, 100, valueType: "Szazalekos"),
                           gradeJSON("p3", 90, 100, valueType: "Szazalekos"), gradeJSON("p4", 40, 100, valueType: "Szazalekos"),
                           gradeJSON("x", 5, 100))
        #expect(try p.at(2).revealNote(previous: [p.at(0), p.at(1), p.at(4)], rounding: r) == RevealNote(text: "Átlag 70% → 77%", good: true))
        #expect(try p.at(3).revealNote(previous: [p.at(0), p.at(1)], rounding: r) == RevealNote(text: "Átlag 70% → 60%", good: false))
        #expect(try p.at(0).revealNote(previous: [p.at(4)], rounding: r) == RevealNote(text: "Eredmény: 60%", good: false))
    }

    @Test("text grade shows its text; half-year grade without weight has no note")
    func noAverage() throws {
        let text = try grades(gradeJSON("t", nil, nil, valueType: "Szoveges", text: "Nem írt", short: "-")).at(0)
        #expect(text.revealNote(previous: [], rounding: r)?.text == "Nem írt")
        let half = try grades(gradeJSON("h", 4, nil, kind: "felevi_jegy_ertekeles")).at(0)
        #expect(half.revealNote(previous: [], rounding: r) == nil)
    }

    @Test("#10 a huge weight in a reveal note doesn't trap on Int overflow")
    func revealHugeWeight() {
        let note = g("b", 2, 5_000_000_000_000_000_000, day: 2).revealNote(previous: [g("a", 5, 100)], rounding: Rounding())
        #expect(note != nil)
        let pct = g("p", 1, nil, day: 2, value: .percent).revealNote(previous: [g("q", .max, nil, value: .percent)], rounding: Rounding())
        #expect(pct != nil)
    }
}

@Suite("Surprise grades: the feel of a reveal")
struct RevealFeelTests {
    @Test("one haptic per reveal, success if any is a 4 or 5")
    func oneBuzz() throws {
        let g = try grades(gradeJSON("a", 2, 100), gradeJSON("b", 5, 100), gradeJSON("c", 3, 100))
        #expect(try RevealFeel.of([g.at(0), g.at(2)]) == .light)
        #expect(RevealFeel.of(g) == .success)
        #expect(RevealFeel.of([]) == nil)
    }
}

@Suite("The chart's readout")
struct ChartReadoutTests {
    // a 300-pt plot; the y-axis labels (1…5) sit beside it on the trailing side
    let plot = CGRect(x: 0, y: 26, width: 300, height: 120)

    @Test("readout at the line's end stays off the axis labels")
    func lastPoint() {
        let x = AverageChart.readoutX(point: 300, width: 90, plot: plot)
        #expect(x + 90 <= plot.maxX)
    }

    @Test("readout centred on the point, clamped at the start")
    func middleAndStart() {
        #expect(AverageChart.readoutX(point: 150, width: 90, plot: plot) == 105)
        #expect(AverageChart.readoutX(point: 0, width: 90, plot: plot.offsetBy(dx: 10, dy: 0)) == 10)
    }

    @Test("accessibility text sizes: fewer axis labels, so the large ones don't overlap")
    func largeTextAxis() {
        #expect(AverageChart.yLabels(large: false) == [1, 2, 3, 4, 5])
        #expect(AverageChart.yLabels(large: true) == [1, 3, 5])
        #expect(AverageChart.xLabelCount(large: false) == 4)
        #expect(AverageChart.xLabelCount(large: true) == 2)
    }

    @Test("readout wider than the plot starts at its leading edge")
    func widerThanPlot() {
        #expect(AverageChart.readoutX(point: 280, width: 320, plot: plot) == plot.minX)
    }

    @Test("#202 the chart's days are Budapest's: marks at its midnights, Hungarian labels as the readout's")
    func chartDays() {
        let d = budapest(2026, 12, 16)
        #expect(AverageChart.xLabel(d) == "dec. 16.", "\(AverageChart.xLabel(d))")
        #expect(AverageChart.xTicks(from: budapest(2026, 12, 14), to: budapest(2026, 12, 17, 15), count: 4) == (14...17).map { budapest(2026, 12, $0) })
        for (a, b) in [(budapest(2026, 3, 1), budapest(2026, 4, 30)), (budapest(2026, 1, 28), budapest(2026, 2, 5)), (budapest(2026, 9, 1), budapest(2027, 6, 15))] {
            for count in [2, 4] {
                let ticks = AverageChart.xTicks(from: a, to: b, count: count)
                #expect((1...count + 1).contains(ticks.count) && ticks.allSatisfy { $0 == $0.startOfDay && $0 >= a.startOfDay && $0 <= b },
                        "\(a)–\(b), \(count): \(ticks)")
            }
        }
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

    @Test("#239 the chart's readout stays inside the plot, away from the line")
    func readoutPlace() {
        let plot = CGRect(x: 0, y: 10, width: 300, height: 100)
        for v in stride(from: 1.0, through: 5.0, by: 0.25) {
            let y = AverageChart.readoutY(value: v, height: 22, plot: plot), line = plot.maxY - (v - 1) / 4 * plot.height
            #expect(y >= plot.minY && y + 22 <= plot.maxY && !(y...(y + 22)).contains(line), "\(v)")
        }
    }
}

/// #127 the average chart coloured by its value at the student's own rounding thresholds.
@Suite("The chart's grade colours")
struct GradeCurveTests {
    typealias P = GradeCurve.Point
    let custom = Rounding(t: [0.3, 0.6, 0.45, 0.75])  // 2 from 1,30, 3 from 2,60, 4 from 3,45, 5 from 4,75

    @Test("#127 just below a threshold is the lower grade, at and above it the higher one, at every custom boundary")
    func boundaries() {
        for (n, b) in [(1, 1.3), (2, 2.6), (3, 3.45), (4, 4.75)] {
            for (v, want) in [(b - 0.01, n), (b, n + 1), (b + 0.01, n + 1)] {
                #expect(GradeCurve.runs([P(x: 0, y: v), P(x: 1, y: v)], rounding: custom).map(\.grade) == [want], "\(v)")
            }
        }
        #expect(GradeCurve.runs([P(x: 0, y: 4.74), P(x: 1, y: 4.74)], rounding: custom).map(\.grade) == [4], "4,74 with 5 from 4,75")
        #expect(GradeCurve.runs([P(x: 0, y: 4.74), P(x: 1, y: 4.74)], rounding: Rounding()).map(\.grade) == [5], "the default: 5 from 4,50")
    }

    @Test("#133 sample → runs → fillStops: a flat stretch exactly on a threshold is one grade, between a rise and a fall, at every threshold")
    func flatOnThreshold() throws {
        for step in 2...19 {
            let t = Double(step) * 0.05, r = Rounding(t: [t, t, t, t])
            for n in 1...4 {
                let level = r.threshold(n)  // grade n + 1 from here: the boundary itself (#153), not n + t's binary sum
                let flat = GradeCurve.runs(GradeCurve.sample([P(x: 0, y: level), P(x: 1, y: level)]), rounding: r)
                #expect(flat.map(\.grade) == [n + 1], "constant \(level)")
                #expect(GradeCurve.fillStops(flat, soft: 0.015).map(\.grade) == [n + 1, n + 1])
                let low = max(1, level - 0.4)
                let curve = GradeCurve.sample([P(x: 0, y: low), P(x: 1, y: level), P(x: 2, y: level), P(x: 3, y: level), P(x: 4, y: low)])
                let runs = GradeCurve.runs(curve, rounding: r)
                #expect(runs.map(\.grade) == [n, n + 1, n], "rise, flat \(level), fall")
                guard runs.count == 3 else { continue }
                #expect(try runs.at(1).points.first?.x == 1 && runs.at(1).points.last?.x == 3, "exactly the flat stretch: \(level)")
                #expect(GradeCurve.fillStops(runs, soft: 0.015).map(\.grade) == [n, n, n + 1, n + 1, n, n])
                for (a, b) in zip(curve, curve.dropFirst()) where a.x >= 1 && b.x <= 3 { #expect(a.y == level && b.y == level, "\(a)") }
            }
        }
    }

    @Test("#133 the curve never leaves its two data points' range, and a real crossing still splits")
    func withinNeighbours() {
        let data = [P(x: 0, y: 2.75), P(x: 1, y: 4.85), P(x: 2, y: 4.85), P(x: 3, y: 1.3), P(x: 4, y: 3.6), P(x: 5, y: 3.6)]
        let curve = GradeCurve.sample(data)
        for (p, q) in zip(data, data.dropFirst()) {
            for c in curve where c.x >= p.x && c.x <= q.x { #expect(c.y >= min(p.y, q.y) && c.y <= max(p.y, q.y), "\(c)") }
        }
        #expect(GradeCurve.runs(GradeCurve.sample([P(x: 0, y: 2.74), P(x: 1, y: 2.75)]), rounding: Rounding(t: [0.5, 0.75, 0.5, 0.5])).map(\.grade) == [2, 3])
    }

    @Test("the plot's own scale: the first day at its start, the last one short of its end, 5 on top and 1 at the bottom")
    func plotScale() {
        let a = budapest(2026, 10, 1), scale = PlotScale(from: a, to: a.adding(days: 10), pad: 9), size = CGSize(width: 309, height: 120)
        #expect(scale.x(a, 309) == 0 && scale.x(a.adding(days: 10), 309) == 300 && scale.x(a.adding(days: 5), 309) == 150)
        #expect(scale.y(5, 120) == 0 && scale.y(1, 120) == 120 && scale.point(P(x: a.timeIntervalSinceReferenceDate, y: 3), size) == CGPoint(x: 0, y: 60))
        #expect(PlotScale(from: a, to: a, pad: 9).x(a, 309) == 0, "one moment")
    }

    @Test("a year of grades is drawn in as many steps as a phone can show, a few grades in 12 each")
    func steps() {
        #expect([2, 10, 16, 31, 100, 300].map(GradeCurve.steps) == [12, 12, 12, 6, 2, 2] && GradeCurve.steps(1) == 12)
    }

    @Test("#127 a constant 3,00 is grade 3 all the way: no other colour under or along it")
    func constant() throws {
        let runs = GradeCurve.runs(GradeCurve.sample([P(x: 0, y: 3), P(x: 0.5, y: 3), P(x: 1, y: 3)]), rounding: Rounding())
        #expect(try runs.map(\.grade) == [3] && runs.at(0).points.first?.x == 0 && runs.at(0).points.last?.x == 1)
    }

    @Test("#127 5 → 3: green, lime, yellow, each section ending exactly at its threshold, sharing the crossing point")
    func descending() throws {
        let curve = GradeCurve.sample([P(x: 0, y: 5), P(x: 0.4, y: 4.4), P(x: 1, y: 3)])
        let runs = GradeCurve.runs(curve, rounding: Rounding())
        #expect(runs.map(\.grade) == [5, 4, 3])
        #expect(try runs.at(0).points.last?.y == 4.5 && runs.at(1).points.first == runs.at(0).points.last, "the crossing, on 4,50")
        #expect(try runs.at(1).points.last?.y == 3.5 && runs.at(2).points.first == runs.at(1).points.last)
        for r in runs { for p in r.points.dropFirst().dropLast() { #expect(Rounding().grade(p.y) == r.grade, "\(p)") } }
        #expect(runs.flatMap(\.points).map(\.x) == runs.flatMap(\.points).map(\.x).sorted(), "left to right")
    }

    @Test("#127 the curve is monotone: through every average, never past its neighbours (nothing coloured that isn't drawn)")
    func monotone() {
        let data = [P(x: 0, y: 3.4), P(x: 0.2, y: 3.8), P(x: 0.35, y: 3.45), P(x: 0.6, y: 4.6), P(x: 1, y: 4.6)]
        let curve = GradeCurve.sample(data, per: 10)
        for d in data { #expect(curve.contains(d), "\(d)") }
        for (a, b) in zip(data, data.dropFirst()) {
            for p in curve where p.x > a.x && p.x < b.x { #expect(p.y >= min(a.y, b.y) - 1e-9 && p.y <= max(a.y, b.y) + 1e-9, "\(p)") }
        }
        #expect(GradeCurve.runs(curve, rounding: Rounding()).map(\.grade) == [3, 4, 3, 4, 5], "up, down, up again: every crossing")
    }

    @Test("#127 one step over two thresholds: a section for each grade in between, at its own height")
    func steep() throws {
        let runs = GradeCurve.runs([P(x: 0, y: 2), P(x: 1, y: 5)], rounding: Rounding())
        #expect(runs.map(\.grade) == [2, 3, 4, 5])
        #expect(runs.map { $0.points.last?.y } == [2.5, 3.5, 4.5, 5])
        #expect(try abs(#require(runs.at(0).points.last).x - 1.0 / 6) < 1e-9, "2,50 a sixth of the way from 2 to 5")
    }

    @Test("#127 C's fill: each section's colour, blended only around the crossings; the line's sections stay exact")
    func fillStops() {
        let runs = GradeCurve.runs([P(x: 0, y: 5), P(x: 1, y: 4)], rounding: Rounding())  // crosses 4,50 at x 0,5
        #expect(GradeCurve.fillStops(runs, soft: 0.25) == [.init(location: 0, grade: 5), .init(location: 0.25, grade: 5),
                                                          .init(location: 0.75, grade: 4), .init(location: 1, grade: 4)])
        #expect(GradeCurve.fillStops(GradeCurve.runs([P(x: 0, y: 3), P(x: 1, y: 3)], rounding: Rounding()), soft: 0.25)
                == [.init(location: 0, grade: 3), .init(location: 1, grade: 3)])
    }
}

extension Global {
    /// On a screen, with a store of its own: it reads the saved state.
    @MainActor @Suite("The chart under a finger", .serialized) struct ChartPickTests {
        private let saved = SavedAppState()

        @Test("a finger moving along the chart moves its label; the chart isn't drawn again")
        func pickingLeavesTheChart() async throws {
            let points = (0..<30).map { (date: budapest(2026, 10, 1).adding(days: $0), value: 3 + Double($0 % 4) / 4) }
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), window = UIWindow(windowScene: scene), pick = AverageChart.Pick()
            window.rootViewController = UIHostingController(rootView: AverageChart(points: points, pick: pick).environment(AppStore()).frame(width: 340))
            window.isHidden = false
            defer { window.isHidden = true }
            await until { AverageChart.drawn > 0 }
            try await Task.sleep(for: .milliseconds(300))  // its sizes have been measured
            let drawn = AverageChart.drawn
            for d in [3, 12, 25] {
                let labels = AverageChart.labelled
                pick.date = points[d].date.addingTimeInterval(3600)
                await until { AverageChart.labelled > labels }
                #expect(AverageChart.labelled > labels && pick.nearest(points)?.date == points[d].date, "\(d)")
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(AverageChart.drawn == drawn)
        }
    }
}
