import Foundation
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
