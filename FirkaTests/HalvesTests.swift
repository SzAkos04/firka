import SwiftUI
import Testing
@testable import Firka

/// The iPhone Duo's inner display: what is in which half.
@MainActor struct HalvesTests {
    typealias Page = MoreView.Page
    let subject = Subject(id: "s", raw: "matematika", order: 0)
    func path(_ pages: any Hashable...) -> NavigationPath {
        var p = NavigationPath()
        for page in pages { p.append(page) }
        return p
    }

    @Test("two halves only where both directions have the room: no iPhone upright or on its side")
    func room() {
        #expect(Halves.fit(.regular, .regular))
        #expect(!Halves.fit(.compact, .regular) && !Halves.fit(.regular, .compact) && !Halves.fit(.compact, .compact) && !Halves.fit(nil, nil))
    }

    @Test("a list's page opens on the right")
    func opens() {
        let p = path(subject)
        #expect( Halves.left(p) == path() && Halves.right(p) == path(subject))
    }

    @Test("Egyebek's lists of things to read take the menu's place, and what they open is beside them")
    func lists() {
        for list in [Page.homework, .tests, .messages] {
            var p = path(list)
            #expect(Halves.left(p, staying: true) == path(list) && Halves.right(p, staying: true) == path(), "\(list): nothing is open beside it yet")
            p = path(list, 1)
            // the right one has the list under the page: a page can't be taken out of the start of a path
            #expect(Halves.left(p, staying: true) == path(list) && Halves.right(p, staying: true) == path(list, 1))
        }
        #expect(Halves.left(path(Page.settings), staying: true) == path(), "a page like any other")
        #expect(Halves.left(path(Page.messages)) == path(), "on Home the lesson and the day stay")
    }

    @Test("back in the right half never takes the left one's list")
    func back() {
        var p = path(Page.messages, 1)
        Halves.back(path(Page.messages), in: &p, staying: true)
        #expect(p == path(Page.messages))
        p = path(Page.messages, 1)
        Halves.back(path(), in: &p, staying: true)
        #expect(p == path(Page.messages))
        p = path(subject, 1)
        Halves.back(path(subject), in: &p)
        #expect(p == path(subject))
    }

    @Test("Órarend: beside the day the lesson that is on, else the next one, never a cancelled one; on another day its first")
    func lessonBeside() {
        let day = budapest(2026, 11, 24)
        func lesson(_ id: String, _ hour: Double, cancelled: Bool = false) -> Lesson {
            Lesson(id: id, start: day.addingTimeInterval(hour * 3600), end: day.addingTimeInterval((hour + 0.75) * 3600), name: id, cancelled: cancelled)
        }
        let all = [lesson("a", 8), lesson("b", 9, cancelled: true), lesson("c", 10)]
        func beside(_ hour: Double, _ lessons: [Lesson]) -> String? { TimetableNav.beside(lessons, now: day.addingTimeInterval(hour * 3600))?.id }
        #expect(beside(8.5, all) == "a" && beside(8.8, all) == "c" && beside(9.2, all) == "c")
        #expect(beside(12, all) == "a", "over: the day from its start")
        #expect(beside(-30, all) == "a" && beside(8.5, [lesson("b", 9, cancelled: true)]) == "b" && beside(8.5, []) == nil)
    }

    @Test("Home: the lesson and the day left, the rest right in the student's order; without the two, half and half")
    func home() {
        let all = HomeSection.allCases
        #expect(HomeLogic.halves(all).left == [.now, .today] && HomeLogic.halves(all).right == all.filter { $0 != .now && $0 != .today })
        #expect(HomeLogic.halves([.grades, .today, .tests, .now]).left == [.today, .now])
        #expect(HomeLogic.halves([.tests, .homework, .grades]) == ([.tests, .homework], [.grades]))
        #expect(HomeLogic.halves([.now, .today]) == ([.now], [.today]))
        #expect(HomeLogic.halves([.now]) == ([.now], []) && HomeLogic.halves([]) == ([], []))
    }
}

@Suite("A segmented picker's words")
struct SegmentWidthTests {
    @Test("equal parts while the longest word has room, else by content")
    func cut() {
        let titles = MessageFilter.allCases.map(\.rawValue)
        #expect(segmentsCut(titles, width: 288) && !segmentsCut(titles, width: 374), "equal on a 414 pt phone")
    }
}
