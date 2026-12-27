import SwiftUI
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

    @Test("a day of the month whose week isn't known is no day without lessons to VoiceOver either")
    func spokenDay() {
        let said = { (n: Int, loaded: Bool, awaited: Bool) in TimetableNav.spokenLessons(n, loaded: loaded, awaited: awaited) }
        #expect(said(0, true, false) == "0 óra" && said(5, true, false) == "5 óra")
        #expect(said(4, false, false) == "4 óra", "kept from before")
        #expect(said(0, false, true) == "betöltés…" && said(0, false, false) == "nem sikerült betölteni")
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

extension Global {
    /// Lists in a real window, over a first sync.
    @Suite("Skeleton lists", .serialized) @MainActor final class SkeletonLists {
        let state = SavedAppState()

        enum Page: String, CaseIterable {
            case home, grades, absences, homework, tests, messages
            @MainActor @ViewBuilder var view: some View {
                switch self {
                case .home: HomeView()
                case .grades: GradesView(showRecent: .constant(false), showList: .constant(false))
                case .absences: AbsencesView(showList: .constant(false))
                case .homework: NavigationStack { HomeworkList() }
                case .tests: NavigationStack { TestsList() }
                case .messages: NavigationStack { MessagesList() }
                }
            }
        }

        @Test("a first sync that failed, pulled down again: the pull goes on under the shapes, and its data come", arguments: Page.allCases)
        func pullAfterAFailedFirstSync(_ page: Page) async throws {
            let provider = FakeProvider(), s = AppStore()
            s.provider = provider
            provider.fetchError = URLError(.notConnectedToInternet)
            await s.refresh()
            #expect(s.data.updated == nil && s.syncFailed)
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: page.view.environment(s))
            window.isHidden = false
            defer { window.isHidden = true }
            func control(_ v: UIView) -> UIRefreshControl? { (v as? UIScrollView)?.refreshControl ?? v.subviews.lazy.compactMap(control).first }
            await until(2) { control(window) != nil }
            (provider.fetchError, provider.gate) = (nil, Gate())
            provider.snapshot.updated = Date()
            try #require(control(window)).sendActions(for: .valueChanged)
            await until(2) { s.firstSync }
            #expect(s.firstSync, "the pull has started a sync")
            try await Task.sleep(for: .milliseconds(300))  // the shapes are on screen
            provider.gate?.release()
            await until(2) { !s.loading }
            #expect(s.data.updated != nil, "what it brought is kept")
        }

        @Test("a search typed during the first sync doesn't empty the shapes")
        func searchDuringTheFirstSync() async throws {
            let s = AppStore()
            (s.data, s.loading) = (Snapshot(), true)
            #expect(s.firstSync)
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene), window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: Page.messages.view.environment(s))
            window.isHidden = false
            defer { window.isHidden = true }
            func find<V: UIView>(_ v: UIView) -> V? { v as? V ?? v.subviews.lazy.compactMap { find($0) as V? }.first }
            func rows() -> Int { (find(window) as UICollectionView?).map { l in (0..<l.numberOfSections).map(l.numberOfItems).reduce(0, +) } ?? 0 }
            await until(2) { rows() > 8 && (find(window) as UISearchTextField?) != nil }
            let before = rows(), field = try #require(find(window) as UISearchTextField?)
            #expect(before > 8)
            field.text = "zzz"
            field.sendActions(for: .editingChanged)
            try await Task.sleep(for: .milliseconds(500))
            #expect(rows() >= 8, "\(before) rows before, \(rows()) now")
        }
    }
}
