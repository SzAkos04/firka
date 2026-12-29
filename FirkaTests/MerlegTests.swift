import SwiftUI
import Testing
@testable import Firka

@Suite("Mérleg")
struct MerlegTests {
    private let day = budapest(2026, 12, 14)
    private func grade(_ n: Int, _ weight: Int = 100) -> Grade {
        Grade(id: UUID().uuidString, date: day, recorded: day, subject: Subject(id: "m", raw: "matematika"), kind: .midYear, value: .grade, number: n, weight: weight)
    }
    private func balance(_ grades: [(Int, Int)] = [(5, 100), (5, 100), (3, 100), (3, 100)]) -> Balance { Balance(grades.map { .init(grade: $0.0, percent: $0.1) }) }

    @Test("at rest it is level on the average, and nothing has to be drawn again")
    func rest() {
        let b = balance()
        #expect(b.support == 4 && b.angle == 0 && b.isSettled)
        #expect(Balance([]).isSettled, "no grades: an empty beam, no division by zero")
    }

    @Test("a grade falls, tips the beam to its side as it lands, and the support walks to the new average")
    func falls() {
        var b = balance()
        b.set([WhatIf(1)])
        #expect(!b.isSettled)
        b.advance(0.15)
        #expect(b.angle == 0 && b.support == 4, "still in the air")
        b.advance(0.6)
        #expect(b.angle < -0.08 && abs(b.support - 4) < 0.05, "down on the left, the support not yet moving: \(b.angle), \(b.support)")
        b.advance(6)
        #expect(b.isSettled && b.support == 3.4 && b.angle == 0)
        b.set([])
        b.advance(6)
        #expect(b.isSettled && b.support == 4, "taken back")
    }

    @Test("a heavier grade tips it further, and lands on the average it makes")
    func weights() {
        var (light, heavy) = (balance(), balance())
        light.set([WhatIf(3, weight: 50)]); heavy.set([WhatIf(3, weight: 300)])
        var most = (0.0, 0.0)
        for _ in 0..<120 { light.advance(1 / 60); heavy.advance(1 / 60); most = (min(most.0, light.angle), min(most.1, heavy.angle)) }
        #expect(most.1 < most.0 && most.0 < 0, "\(most)")
        heavy.advance(6)
        #expect(abs(heavy.support - 25 / 7) < 1e-9)
    }

    @Test("it always ends on the app's own average, whatever is added in whatever order", arguments: [[1], [5, 5, 2], [1, 1, 1, 1, 1], Array(repeating: 4, count: 20)])
    func sameAverage(_ added: [Int]) throws {
        let grades = [grade(5), grade(4, 200), grade(3, 50), grade(2)], whatIf = added.enumerated().map { WhatIf($1, weight: [50, 100, 200, 300][$0 % 4]) }
        var b = Balance(grades.map { .init(grade: $0.number!, percent: $0.weight!) })
        #expect(b.support == grades.average)
        for i in whatIf.indices { b.set(Array(whatIf[...i])); b.advance(0.1) }  // tapped fast, one after the other
        b.advance(10)
        let want = try #require(grades.average(adding: whatIf))
        #expect(b.isSettled && b.support == want, "\(b.support), not \(want)")
    }

    @Test("a long pause between two frames is no leap: the same end as in small steps, and never past the limit")
    func frames() {
        var b = balance()
        b.set([WhatIf(1, weight: 300), WhatIf(1, weight: 300)])
        for _ in 0..<300 { b.advance(0.21); #expect(abs(b.angle) <= Balance.steepest) }
        #expect(b.isSettled)
    }

    @Test("every grade stays on the beam and under the card's top, side by side when there are many", arguments: [280.0, 374], [1, 4, 9, 25, 60])
    func room(_ width: Double, _ count: Int) {
        for g in 1...5 {
            var b = Balance((0..<count).map { .init(grade: g, percent: $0 % 5 == 0 ? 200 : 100) })
            b.set([WhatIf(g, weight: 300)])
            b.advance(8)
            let balls = b.balls(width: width, height: 170)
            #expect(balls.count == count + 1)
            for k in balls { #expect(k.x - k.radius >= -0.5 && k.x + k.radius <= width + 0.5 && k.y + k.radius <= 170.5 && k.radius > 2, "\(count) × \(g): \(k)") }
        }
    }

    @Test("subjects stand at their own averages, one over the other where they'd overlap, as large as there is height for")
    func blocks() {
        let averages = [2.6, 3.2, 3.9, 3.95, 4, 4.22, 4.5, 4.75, 4.8, 5], (side, places) = Balance.blocks(averages, width: 374, height: 236)
        #expect(places.count == 10 && side > 30)
        for (i, a) in places.enumerated() {
            #expect(abs(a.x - Balance.x(averages[i], width: 374)) <= side / 2 && Double(a.level + 1) * (side + 2) <= 238)
            for b in places[(i + 1)...] where a.level == b.level { #expect(abs(a.x - b.x) >= side, "\(a), \(b)") }
        }
        #expect(Balance.blocks([], width: 374, height: 236).places.isEmpty)
        #expect(Balance.blocks(Array(repeating: 5, count: 30), width: 280, height: 236).side >= 8, "never none")
    }

    @Test("the minutes left and over tip the beam: right as the lesson starts, level at half-time, left at its end")
    func minutes() {
        #expect(Balance.tilt(over: 0, left: 45) > 0 && Balance.tilt(over: 20, left: 20) == 0 && Balance.tilt(over: 45, left: 0) == -Balance.tilt(over: 0, left: 45))
        #expect(Balance.tilt(over: 0, left: 0) == 0)
        #expect(Balance.side(10, of: 45) < Balance.side(35, of: 45) && Balance.side(0, of: 45) == 0 && Balance.side(45, of: 45) == Balance.side(90, of: 90))
    }

    @Test("a day is as high as it has lessons: those over, cancelled and with a test told apart, hidden ones and events left out")
    func dayLoad() {
        let a = lesson("a", day: day, from: 480), b = lesson("b", day: day, from: 535, cancelled: true), c = lesson("c", day: day, from: 590), e = lesson("e", day: day, from: 600, event: true), h = lesson("h", day: day, from: 645)
        let load = DayContent.load([c, a, e, b, h], tests: [c.occurrence], isHidden: { $0.id == "h" }, now: day.addingTimeInterval(530 * 60))
        #expect(load[day] == [.init(kind: .over, test: false), .init(kind: .cancelled, test: false), .init(kind: .ahead, test: true)])
        #expect(DayContent.count(load[day] ?? []) == 2, "a cancelled one is no lesson to go to")
    }

    @Test("its texts read on its grounds", arguments: ThemeTests.modes)
    func contrast(_ mode: UIUserInterfaceStyle) {
        let s = AppTheme.merleg.style, c = ColorTests()
        #expect(c.contrast(Merleg.onInk, Merleg.ink, mode) > 12 && c.contrast(Merleg.ink, s.background, mode) > 12)
        #expect(c.contrast(Merleg.substitute, s.background, mode) >= 4.5 && c.contrast(Merleg.substituteOnInk, Merleg.ink, mode) >= 4.5)
        #expect(c.contrast(.white, s.toggle ?? .white, mode) >= 2, "a switch's knob on it")
    }

    @Test("a passing minute fades from one number into the next; a whole one is only itself")
    func numbers() {
        #expect(Balance.numbers(10).map(\.0) == [10] && Balance.numbers(0).map(\.0) == [0])
        let half = Balance.numbers(10.25)
        #expect(half.map(\.0) == [10, 11] && half.map(\.1) == [0.75, 0.25])
    }
}
