import Foundation
import Testing
@testable import Firka

/// A small fixed random source: the same made-up years at every run.
private struct Dice {
    var state: UInt64
    mutating func roll(_ range: ClosedRange<Int>) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return range.lowerBound + Int((state >> 33) % UInt64(range.count))
    }
    mutating func one<T>(_ of: [T]) -> T { of[roll(0...of.count - 1)] }
}

/// A year as KRÉTA might send it on a bad day: weightless, malformed, repeated and missing values, lists that didn't load.
private func messyYear(_ seed: Int) -> Snapshot {
    var d = Dice(state: UInt64(seed) &* 0x9E3779B97F4A7C15)
    let names = ["matematika", "mozgóképkultúra és médiaismeret", "", "ANGOL NYELV", "ének-zene", "fizika 2.", "magyar nyelv és irodalom", "hon- és népismeret"]
    let subjects = names.prefix(d.roll(1...names.count)).enumerated().map { Subject(id: "s\($0)", raw: $1, order: d.roll(0...3) == 0 ? nil : $0) }
    let first = budapest(2026, 9, 1)
    var s = Snapshot()
    s.updated = budapest(2027, 6, 20)
    s.studentName = d.one(["", " ", "László", "Nagy László", "Dr. Nagy-Kovács Anna Mária", "Nagy  László"])
    s.grades = (0..<d.one([0, 1, 4, 12, 90, 260])).map { i in
        let day = first.adding(days: d.one([d.roll(0...285), 40, 41])).addingTimeInterval(Double(d.roll(0...2)) * 3600)
        return Grade(id: "g\(i)", date: day, recorded: day.adding(days: d.roll(-1...20)), subject: d.one(subjects), kind: d.one([.midYear, .midYear, .midYear, .halfYear, .other]),
                     value: d.one([.grade, .grade, .grade, .percent, .text]), number: d.one([1, 2, 3, 4, 5, 5, 5, nil, 0, 9, 100]), text: d.one([nil, "", "Jól megfelelt"]),
                     weight: d.one([100, 100, 200, 50, 300, 0, nil, -100]))
    }
    for (i, subject) in subjects.enumerated() where d.roll(0...4) != 0 {
        for n in 0..<d.one([1, 1, 2]) {
            let day = budapest(2027, 6, 14 + n)
            s.grades.append(Grade(id: "e\(i)-\(n)", date: day, recorded: day, subject: subject, kind: .yearEnd, value: d.one([.grade, .grade, .text, .percent]),
                                  number: d.one([1, 3, 5, nil, 80]), text: d.one([nil, "", "Kiválóan megfelelt"])))
        }
    }
    s.absences = (0..<d.one([0, 3, 200])).map { i in
        let late = d.roll(0...3) == 0
        return Absence(id: "a\(i)", subject: d.one(subjects), date: first.adding(days: d.roll(0...285)), late: late, lateMinutes: late ? d.one([nil, 5, 45]) : nil,
                       state: d.one([.excused, .unexcused, .pending]))
    }
    s.classAverages = d.one([nil, [:], Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, Double(d.roll(100...500)) / 100) })])
    if d.roll(0...3) == 0 { s.failed = ["classAverages"] }
    return s
}

@Suite("Recap: messy years from the data to the last joke")
struct RecapStressTests {
    @Test("no crash, nothing contradicts itself, and every page has something true to say")
    func messyYears() {
        var told = 0
        for seed in 1...600 {
            let s = messyYear(seed), finals = s.grades.filter { $0.kind == .yearEnd }
            #expect((YearRecap.make(s, visible: s.grades) == nil) == finals.isEmpty, "year \(seed)")
            guard let r = YearRecap.make(s, visible: s.grades) else { continue }
            told += 1
            var shuffled = s
            shuffled.grades.reverse()
            shuffled.absences.reverse()
            var other = YearRecap.make(shuffled, visible: shuffled.grades)
            other?.average = r.average  // Jegyek's own, which goes by the list's order between weightless grades of one day
            #expect(other == r, "year \(seed): the order the lists came in")
            let jegyek = s.grades.overallAverage
            #expect(r.average == jegyek && r.counts.reduce(0, +) == r.gradeCount, "year \(seed): as Jegyek shows it")
            #expect(r.streak.map { $0.length <= r.counts[4] && $0.from <= $0.to } ?? true, "year \(seed): \(String(describing: r.streak))")
            #expect(r.comeback.map { $0.to > $0.from && $0.line.first == $0.from && $0.line.last == $0.to } ?? true, "year \(seed)")
            #expect((r.top + [r.nemesis].compactMap { $0 }).allSatisfy { (1...5).contains($0.average) }, "year \(seed)")
            #expect(r.pages.first == .intro && r.pages.last == .summary && Set(r.pages).count == r.pages.count)
            #expect(!r.reportCard.isEmpty && r.reportCard.allSatisfy { !$0.shown.isEmpty && (1...5).contains($0.level ?? 1) }, "year \(seed): \(r.reportCard)")
            #expect(r.schoolYear == "2026/27")
            for page in r.pages {
                let line = RecapCopy.line(page, r)
                #expect(!line.isEmpty && !line.contains("nil") && !line.contains("Optional") && !line.contains("{"), "year \(seed), \(page): \(line)")
            }
            for guess in 1...5 { #expect(!RecapCopy.guessed(guess, r).isEmpty) }
            #expect(!r.persona.name.isEmpty)
        }
        #expect(told > 400, "most made-up years have a recap: \(told)")
    }

    @Test("a hidden grade changes nothing and isn't told, whichever it is")
    func hiddenGrade() throws {
        for seed in [7, 21, 42] {
            let s = messyYear(seed)
            for g in s.grades.filter({ $0.kind != .yearEnd }).prefix(30) {
                let visible = s.grades.filter { $0.id != g.id }
                var without = s
                without.grades = visible
                #expect(YearRecap.make(s, visible: visible) == YearRecap.make(without, visible: visible), "year \(seed), \(g.id)")
            }
        }
    }
}
