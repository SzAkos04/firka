import Foundation
import Testing
@testable import Firka

/// Grades of one value and weight, one a day.
private func given(_ n: Int, _ weight: Int? = 100, times: Int = 1, kind: Grade.Kind = .midYear) -> [Grade] {
    (0..<times).map { grade("\(n)-\(weight ?? -1)-\($0)", n, weight, on: budapest(2026, 10, 1 + $0), kind: kind) }
}

extension Global {
    /// In `Global`: the saved goals are in UserDefaults.
    @MainActor @Suite("Goal planner: how many grades reach a target", .serialized)
    final class GoalPlannerTests {
        let r = Rounding()

        @Test("a limit exactly reached is reached: 4,50 is a 5")
        func exactLimit() {
            #expect(given(4).needed(5, weight: 100, toReach: 4.5) == 1)
            #expect((given(4) + given(5)).needed(5, weight: 100, toReach: 4.5) == 0)
            #expect((given(4) + given(5)).needed(1, weight: 100, toReach: 4.5) == 0, "reached: whatever the grade")
        }

        @Test("weights of 50, 200 and 300%")
        func weights() {
            #expect(given(4).needed(5, weight: 50, toReach: 4.5) == 2)
            #expect(given(3).needed(5, weight: 200, toReach: 4.5) == 2)
            #expect(given(3).needed(5, weight: 300, toReach: 4.5) == 1)
            #expect(given(4, 50).needed(3, weight: 300, toReach: 4.5) == nil)
        }

        @Test("a 5,00 is out of reach after a 4, and reached after only fives")
        func allFives() {
            #expect(given(4).needed(5, weight: 300, toReach: 5) == nil)
            #expect(given(5, 100, times: 3).needed(5, weight: 100, toReach: 5) == 0)
            #expect(given(4, 100, times: 2).needed(4, weight: 100, toReach: 4.5) == nil, "more of the same never gets higher")
        }

        @Test("no counted grade: one suitable one is enough, a weightless half-year grade or a 0% one is none")
        func noGrades() {
            for grades in [[], given(5, nil, kind: .halfYear), given(5, 0)] {
                #expect(grades.needed(5, weight: 100, toReach: 4.5) == 1)
                #expect(grades.needed(4, weight: 100, toReach: 4.5) == nil)
                #expect(grades.needed(4, weight: 50, toReach: 3.5) == 1)
            }
        }

        @Test("20 grades are offered, 21 aren't")
        func twenty() {
            #expect(given(4, 100, times: 20).needed(5, weight: 100, toReach: 4.5) == 20)
            #expect(given(4, 100, times: 21).needed(5, weight: 100, toReach: 4.5) == nil)
        }

        @Test("a grade goal is the lowest average rounding to it by the student's limits; an average goal is itself")
        func targets() {
            #expect(OwnMarks.Goal.grade(2).target(r) == 1.5 && OwnMarks.Goal.grade(5).target(r) == 4.5)
            #expect(OwnMarks.Goal.average(4.35).target(r) == 4.35)
            let strict = Rounding(t: [0.5, 0.5, 0.5, 0.8])
            #expect(OwnMarks.Goal.grade(5).target(strict) == 4.8 && OwnMarks.Goal.grade(4).target(strict) == 3.5)
            #expect(given(4).needed(5, weight: 100, toReach: OwnMarks.Goal.grade(5).target(strict)) == 4)
            // a saved value from outside the choices mustn't trap
            #expect(OwnMarks.Goal.grade(9).target(r) == 4.5 && OwnMarks.Goal.grade(0).target(r) == 1.5)
        }

        @Test("first offered: the next better grade, within 2 and 5")
        func suggestion() {
            #expect(OwnMarks.Goal.suggested(for: given(4), rounding: r) == .grade(5))
            #expect(OwnMarks.Goal.suggested(for: given(5), rounding: r) == .grade(5))
            #expect(OwnMarks.Goal.suggested(for: given(1), rounding: r) == .grade(2))
            #expect(OwnMarks.Goal.suggested(for: given(3), rounding: r) == .grade(4))
            #expect(OwnMarks.Goal.suggested(for: [], rounding: r) == .grade(5))
        }

        @Test("between a grade and an average goal: its limit on the 0,05 steps, and back")
        func switching() {
            #expect(OwnMarks.Goal.grade(5).asAverage(r) == .average(4.5))
            #expect(OwnMarks.Goal.grade(5).asAverage(Rounding(t: [0.5, 0.5, 0.5, 0.72])) == .average(4.75), "up: never below the limit")
            #expect(OwnMarks.Goal.grade(2).asAverage(Rounding(t: [0.1, 0.5, 0.5, 0.5])) == .average(1.5))
            #expect(OwnMarks.Goal.average(4.55).asGrade(r) == .grade(5) && OwnMarks.Goal.average(4.45).asGrade(r) == .grade(4))
            #expect(OwnMarks.Goal.average(1.5).asGrade(r) == .grade(2))
        }

        @Test("the rows: the grades that can, the best first")
        func rows() {
            let ways = given(3).ways(weight: 100, toReach: 3.5)
            #expect(ways.map(\.grade) == [5, 4] && ways.map(\.count) == [1, 1])
            #expect(given(4).ways(weight: 100, toReach: 3.5).first?.count == 0)
            #expect(given(4).ways(weight: 100, toReach: 5).isEmpty)
        }

        @Test("removing a subject's goal leaves the others saved")
        func otherSubjects() {
            let state = SavedAppState()
            defer { withExtendedLifetime(state) { OwnMarks.shared.clear() } }
            OwnMarks.shared.goals = ["mat": .grade(5), "tor": .average(4.25)]
            OwnMarks.shared.goals["mat"] = nil
            #expect(OwnMarks().goals == ["tor": .average(4.25)])
        }
    }
}
