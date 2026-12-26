import Foundation
import Testing
@testable import Firka

/// The shapes a week still loading is drawn with.
@Suite("Skeletons")
struct SkeletonTests {
    let monday = budapest(2026, 10, 19)
    func at(_ id: String, week: Int = 0, day: Int, _ h: Int, cancelled: Bool = false, substitute: String? = nil) -> Lesson {
        lesson(id, day: monday.adding(days: 7 * week + day), from: h * 60, cancelled: cancelled, substitute: substitute)
    }

    @Test("the known week's lessons at the same time of the same weekday, over a clock change too")
    func usualWeek() {
        let known = [at("a", day: 0, 8), at("b", day: 4, 13)]
        let ghosts = Skeleton.week(monday.adding(days: 14), like: known)
        #expect(ghosts.map(\.start) == [budapest(2026, 11, 2, 8), budapest(2026, 11, 6, 13)])
        #expect(ghosts.map(\.end) == [budapest(2026, 11, 2, 8, 45), budapest(2026, 11, 6, 13, 45)])
        #expect(Skeleton.week(monday.adding(days: -7), like: known).map(\.start) == [budapest(2026, 10, 12, 8), budapest(2026, 10, 16, 13)])
    }

    @Test("the fullest of the known weeks: one cut short by a break says little about another")
    func fullestWeek() {
        let known = [at("a", day: 0, 8), at("b", week: 1, day: 1, 9), at("c", week: 1, day: 2, 10)]
        #expect(Skeleton.week(monday, like: known).map(\.start) == [budapest(2026, 10, 20, 9), budapest(2026, 10, 21, 10)])
    }

    @Test("nothing of that week's own news: no cancelled or substituted lesson, test, homework, event or working Saturday")
    func onlyShapes() {
        var marked = at("a", day: 0, 8, cancelled: true, substitute: "Fekete Lili")
        (marked.testID, marked.homeworkID) = ("t", "h")
        let event = lesson("e", day: monday, from: 0, event: true)
        let ghosts = Skeleton.week(monday, like: [marked, event, at("sat", day: 5, 8)])
        #expect(ghosts.count == 1)
        #expect(ghosts.allSatisfy { !$0.cancelled && $0.substitute == nil && $0.testID == nil && $0.homeworkID == nil })
    }

    @Test("nothing known yet: an ordinary week, Monday to Friday")
    func plainWeek() {
        let ghosts = Skeleton.week(monday, like: [])
        #expect(Set(ghosts.map(\.start.startOfDay)) == Set((0..<5).map { monday.adding(days: $0) }))
        #expect(Set(ghosts.map(\.id)).count == ghosts.count)
    }

    @Test("a day is never without a shape: its usual lessons, else plain ones, at the weekend one")
    func day() {
        let known = [at("a", day: 0, 8), at("b", day: 0, 9)]
        #expect(Skeleton.day(monday.adding(days: 7), like: known).map(\.start) == [budapest(2026, 10, 26, 8), budapest(2026, 10, 26, 9)])
        #expect(Skeleton.day(monday.adding(days: 8), like: known).count == 5)
        #expect(Skeleton.day(monday.adding(days: 12), like: known).count == 1)
    }

    @Test("until the first sync is through every screen has something to draw, and Home a lesson that is on")
    func sample() {
        let s = Skeleton.sample, now = Skeleton.now
        #expect(!s.grades.isEmpty && !s.absences.isEmpty && !s.homework.isEmpty && !s.tests.isEmpty && !s.messages.isEmpty && !s.courses.isEmpty)
        let (_, _, _, lessons) = HomeLogic.today(s.lessons, now: now, isHidden: { _ in false })
        #expect(HomeLogic.card(lessons, now: now)?.kind == .lesson)
        #expect(HomeLogic.freshness(updated: s.updated, syncedWeeks: s.syncedWeeks, now: now) == .fresh)
        #expect(!HomeLogic.openHomework(s.homework, today: now.startOfDay, isDone: { _ in false }).isEmpty)
    }
}
