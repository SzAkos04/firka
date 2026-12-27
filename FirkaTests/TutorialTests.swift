import SwiftUI
import Testing
@testable import Firka

extension Global {
    @MainActor @Suite("Tutorial and opening tab")
    final class TutorialTests {
        private let d = UserDefaults(suiteName: "TutorialTests")!

        init() { d.removePersistentDomain(forName: "TutorialTests") }

        private func due(demo: Bool = false, forced: Bool = false) -> Bool {
            Tutorial.due(seen: d.bool(forKey: Pref.tutorial), demo: demo, forced: forced)
        }
        private func launch(loggedIn: Bool, forced: Bool = false) { Tutorial.atLaunch(loggedIn: loggedIn, forced: forced, d) }

        @Test("the first login is shown it, also after the app was closed halfway; skipped or finished, never again")
        func firstLogin() {
            launch(loggedIn: false)
            #expect(due())
            d.set(false, forKey: Pref.tutorial)  // on screen
            launch(loggedIn: true)
            #expect(due())
            Tutorial.finish(d)  // "Kihagyás" and "Kezdjük" alike
            #expect(!due())
            launch(loggedIn: false)  // logged out, then in again
            #expect(!due())
            Tutorial.finish(d)  // asked for again from Beállítások, and closed
            #expect(!due())
        }

        @Test("an update: whoever is signed in, or has been before, isn't shown it")
        func update() {
            launch(loggedIn: true)
            #expect(!due())
            d.removePersistentDomain(forName: "TutorialTests")
            d.set("an earlier login", forKey: Pref.account)
            launch(loggedIn: false)
            #expect(!due())
        }

        @Test("demo mode stays away unless FIRKA_TUTORIAL asks, which starts as a first installation")
        func demo() {
            #expect(!due(demo: true))
            Tutorial.finish(d)
            launch(loggedIn: false, forced: true)
            #expect(due(demo: true, forced: true))
            Tutorial.finish(d)
            #expect(!due(demo: true, forced: true))
        }

        @Test("the app first, then the look, the notifications last as iOS asks about them next; a university's pages say nothing of what it doesn't have")
        func pages() {
            #expect(TutorialPage.allCases == [.home, .surprise, .hide, .widgets, .theme, .notifications])
            let university = TutorialPage.allCases.map { $0.text(university: true).lowercased() }.joined()
            let school = TutorialPage.allCases.map { $0.text(university: false).lowercased() }.joined()
            for word in ["házi", "számonkérés", "hiányzás", "kréta"] { #expect(!university.contains(word), "\(word)") }
            for word in ["házi", "számonkérés", "hiányzás"] { #expect(school.contains(word), "\(word)") }
        }

        private func pager(_ v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, s.contentSize.width > s.bounds.width * 2 { return s }
            return v.subviews.firstHit(pager)
        }

        /// As a finger does it, which rests there.
        private func slide(_ pager: UIScrollView, to x: CGFloat) async throws {
            let from = pager.contentOffset.x
            for i in 1...24 {
                pager.contentOffset.x = (from + (x - from) * CGFloat(i) / 24).rounded()
                try await Task.sleep(for: .milliseconds(16))
            }
        }

        /// `way`: to the page after it, or before. Looked at from one place, short of the middle, where it is still the page shown.
        /// Each in a tutorial of its own, side by side: they mostly wait.
        @Test("a page's picture stays as it is until it's out of sight, and plays again when the page comes back; the widget's countdown never goes back up as its page is left")
        func pagesLeft() async throws {
            try await withThrowingTaskGroup(of: Void.self) { all in
                for (page, way) in [(TutorialPage.surprise, 1.0), (.hide, 1), (.notifications, -1)] { all.addTask { try await self.pictureStays(page, way) } }
                all.addTask { try await self.countdownGoesOn() }
                try await all.waitForAll()
            }
        }
        private func pictureStays(_ page: TutorialPage, _ way: CGFloat) async throws {
            let width: CGFloat = 414, stage = try Stage(TutorialView(university: false, done: {}).environment(AppStore()), CGSize(width: width, height: 896))
            defer { stage.close() }
            await until(3) { self.pager(stage.window) != nil }
            let pager = try #require(pager(stage.window)), at = CGFloat(try #require(TutorialPage.allCases.firstIndex(of: page)))
            func picture() throws -> [UInt8] { try stage.picture(CGRect(x: way > 0 ? 100 : 188, y: 130, width: 100, height: 400)) }
            let rest = at * width, look = rest + way * 188, past = rest + way * 250
            for i in 1...Int(at) { try await slide(pager, to: CGFloat(i) * width) }
            try await slide(pager, to: look)
            try await Task.sleep(for: .milliseconds(2000))
            let played = try picture()

            try await slide(pager, to: past)
            try await Task.sleep(for: .milliseconds(400))
            try await slide(pager, to: look)
            let left = Motion.differing(try picture(), played)
            #expect(left < 0.002, "\(page): left, but not out of sight")

            try await slide(pager, to: rest + way * width)
            try await Task.sleep(for: .milliseconds(400))
            try await slide(pager, to: look)
            let back = Motion.differing(try picture(), played)
            #expect(back > 0.005, "\(page): back in sight, it is still to play")
            try await Task.sleep(for: .milliseconds(2000))
            let again = Motion.differing(try picture(), played)
            #expect(again < 0.002, "\(page): played again")
        }

        private func countdownGoesOn() async throws {
            let width: CGFloat = 414, stage = try Stage(TutorialView(university: false, done: {}).environment(AppStore()), CGSize(width: width, height: 896))
            defer { stage.close() }
            await until(3) { self.pager(stage.window) != nil }
            let pager = try #require(pager(stage.window)), look = 3 * width - 188
            var shown: [[UInt8]] = [], again = false
            /// The small widget's minutes and seconds: each picture of them comes once.
            func watch(_ seconds: Double) async throws {
                let end = CACurrentMediaTime() + seconds
                while CACurrentMediaTime() < end {
                    let now = try stage.picture(CGRect(x: 320, y: 420, width: 88, height: 60))
                    if now != shown.last {
                        again = again || shown.contains(now)
                        shown.append(now)
                    }
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
            for i in 1...3 { try await slide(pager, to: CGFloat(i) * width) }
            try await slide(pager, to: look)
            try await watch(3)
            #expect(shown.count > 2, "it counts")
            try await slide(pager, to: look - 62)  // past the middle: the page before is the one shown
            try await slide(pager, to: look)
            try await watch(1.5)
            #expect(!again, "the widget's countdown went back up")
        }

        @Test("the opening tab: the saved one, Kezdőlap for an unknown one, and a link's over both")
        func openingTab() {
            #expect(AppTab.opening(nil) == .home)
            #expect(AppTab.opening("messages") == .home)
            #expect(AppTab.opening("grades") == .grades)
            #expect(AppTab.first(saved: "grades", link: URL(string: "firka://timetable/2026-12-02")) == .timetable)
            #expect(AppTab.first(saved: "grades", link: URL(string: "https://example.com")) == .grades)
            #expect(AppTab.first(saved: "absences", link: nil) == .absences)
        }

        @Test("the picker names the tabs as the tab bar does, for either account")
        func tabTitles() {
            #expect(AppTab.allCases.map { $0.title(university: false) } == ["Kezdőlap", "Órarend", "Jegyek", "Hiányzások", "Egyebek"])
            #expect(AppTab.allCases.map { $0.title(university: true) } == ["Kezdőlap", "Órarend", "Jegyek", "Vizsgák", "Egyebek"])
        }
    }
}
