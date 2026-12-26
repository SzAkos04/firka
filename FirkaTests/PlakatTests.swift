import SwiftUI
import Testing
@testable import Firka

@Suite("Plakát")
struct PlakatTests {
    let day = budapest(2026, 12, 14)
    func content(_ kind: HomeLogic.Card.Kind, now: Int, room: String?) -> NowContent {
        var l = lesson("l", day: day, from: 590, subject: "informatika")
        l.room = room
        return NowContent(HomeLogic.Card(kind: kind, lesson: l, then: nil), now: day.addingTimeInterval(Double(now) * 60))
    }

    @Test("the flip cards say the minutes left, before a lesson the room; without either there are none")
    func flips() {
        #expect(Plakat.NowCard.flips(content(.lesson, now: 600, room: "121")) == ["3", "5"])
        #expect(Plakat.NowCard.flips(content(.lesson, now: 630, room: nil)) == ["5"])
        #expect(Plakat.NowCard.flips(content(.gap, now: 582, room: "F9")) == ["F", "9"])
        #expect(Plakat.NowCard.flips(content(.gap, now: 582, room: "Tornaterem 1")).isEmpty)
        #expect(Plakat.NowCard.flips(content(.before, now: 500, room: nil)).isEmpty)
    }

    @Test("a flip card's half falls to the middle line with the old character, and on from it with the new one")
    func flap() {
        #expect(Plakat.FlipCard.flap(0) == (true, 0))
        #expect(Plakat.FlipCard.flap(0.25) == (true, -45))
        #expect(Plakat.FlipCard.flap(0.5) == (false, 90))
        #expect(Plakat.FlipCard.flap(1) == (false, 0))
    }

    @Test("a long subject wraps between its words, its longest one whole")
    func wrapped() {
        #expect(Plakat.NowCard.wrapped("Magyar nyelv és irodalom", .rounded) == 36)
        let font = ThemeFont.rounded.ui(Plakat.NowCard.wrapped("Mozgóképkultúra és médiaismeret", .rounded), .black)
        #expect(("Mozgóképkultúra" as NSString).size(withAttributes: [.font: font]).width <= 286)
    }

    @Test("the counts' columns: the most common 60 high, none still a line, no grades at all no crash")
    func columns() {
        #expect(Plakat.Counts.height(71, most: 71) == 60 && Plakat.Counts.height(0, most: 71) == 4)
        #expect(Plakat.Counts.height(26, most: 52) == 30 && Plakat.Counts.height(0, most: 0) == 4)
    }

    @Test("the bar's texts are white while the field is under them")
    func covers() {
        #expect(Plakat.covers(top: 90, poster: 300) && Plakat.covers(top: -200, poster: 300))
        #expect(!Plakat.covers(top: -260, poster: 300))
        #expect(Plakat.covers(top: 98, poster: nil) && !Plakat.covers(top: 40, poster: nil))
        let scroll = Plakat.Scroll()
        scroll.moved(to: 98)
        #expect(scroll.covered && scroll.strip == 98 + Plakat.titleField)
        scroll.moved(to: -300)
        #expect(!scroll.covered && scroll.strip == 0)
        scroll.poster(endsAt: 392)
        #expect(scroll.covered, "a poster laid out after the list moved")
        scroll.moved(to: -500)
        #expect(!scroll.covered)
    }

    @Test("its texts read on its colours", arguments: ThemeTests.modes)
    func contrast(_ mode: UIUserInterfaceStyle) {
        func reads(_ what: String, _ a: Color, _ b: Color, _ least: Double = 4.5) {
            let c = ColorTests().contrast(a, b, mode)
            #expect(c >= least, "\(what): \(c)")
        }
        for (name, field) in [("Kezdőlap", Plakat.home), ("Órarend", Plakat.plan), ("Hiányzások", Plakat.absences), ("Egyebek", Plakat.more)] {
            reads("white on \(name)", .white, field)
        }
        reads("yellow on the lesson's poster", Plakat.yellow, Plakat.home)
        reads("today's number", Plakat.yellow, Plakat.plan)
        reads("on yellow", Plakat.onYellow, Plakat.yellow)
        reads("second text on yellow", Plakat.secondOnYellow, Plakat.yellow)
        reads("Órarend's tab", AppTheme.plakat.style.timetable!, AppTheme.plakat.style.card)
        for s in ["house", "envelope", "gear", "pencil", "eye.slash", "paintpalette", "rectangle.grid.1x2", "circle.lefthalf.filled"] {
            reads("the symbol \(s)", .white, Plakat.Setting.color(s))
        }
        // Jegyek's title and the status bar are iOS's own black or white
        for g in 1...5 { reads("the title on a \(g)", .primary, .grade(g)) }
    }
}

extension Global {
    @MainActor @Suite("Plakát's field in a list", .serialized) struct PosterFieldTests {
        @MainActor @Observable final class Shown { var theme = AppTheme.plakat; var tab = 0 }
        struct Page: View {
            @Bindable var shown: Shown
            var body: some View {
                TabView(selection: $shown.tab) {
                    Tab("B", systemImage: "gear", value: 1) { Text("B") }
                    Tab("A", systemImage: "house", value: 0) {
                        NavigationStack {
                            ThemeList {
                                Section { Color.clear.frame(height: 300).listRowBackground(NowGroundSlot()) }
                                Section("B") { ForEach(0..<60, id: \.self) { Text("\($0)") } }
                            }
                            .environment(\.posterTop, PosterTop(color: Plakat.home, poster: true, title: 29))
                            .toolbarTitleDisplayMode(.inlineLarge)
                            .navigationTitle("Cím")
                            .toolbar { ToolbarItem(placement: .topBarTrailing) { NavigationLink("X") { Text("Y") } } }
                        }
                    }
                }
                .environment(\.theme, shown.theme)
            }
        }
        func all<T: UIView>(_ v: UIView, _ t: T.Type) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all($0, t) } }

        @Test("the bar's and the status bar's texts are white on the poster, dark once it is scrolled away, white again back at the top")
        func bar() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            let shown = Shown()
            Personalization.shared.theme = .plakat
            defer { Personalization.shared.theme = .kihegyezve; window.rootViewController = root }
            window.rootViewController = UIHostingController(rootView: Page(shown: shown))
            try await Task.sleep(for: .seconds(1.2))
            let bar = try #require(all(window, UINavigationBar.self).first), list = try #require(all(window, UICollectionView.self).first)
            #expect(bar.traitCollection.userInterfaceStyle == .dark && scene.statusBarManager?.statusBarStyle == .lightContent)
            for y in stride(from: 0.0, through: 700, by: 35) {  // as a finger does it: the poster's cell is given to other rows
                list.contentOffset.y = y
                try await Task.sleep(for: .milliseconds(16))
            }
            try await Task.sleep(for: .seconds(0.4))
            #expect(bar.traitCollection.userInterfaceStyle == .light && scene.statusBarManager?.statusBarStyle == .default)
            list.contentOffset.y = -list.adjustedContentInset.top
            try await Task.sleep(for: .seconds(0.4))
            #expect(bar.traitCollection.userInterfaceStyle == .dark && scene.statusBarManager?.statusBarStyle == .lightContent)

            // another theme, picked on another tab: the bar is iOS's own again
            shown.tab = 1
            try await Task.sleep(for: .seconds(0.4))
            (Personalization.shared.theme, shown.theme) = (.kockas, .kockas)
            try await Task.sleep(for: .seconds(0.4))
            shown.tab = 0
            try await Task.sleep(for: .seconds(0.8))
            #expect(bar.traitCollection.userInterfaceStyle == .light && scene.statusBarManager?.statusBarStyle == .default, "after it")
            #expect(bar.topItem?.scrollEdgeAppearance == nil)
            window.overrideUserInterfaceStyle = .dark
            defer { window.overrideUserInterfaceStyle = .unspecified }
            try await Task.sleep(for: .seconds(0.8))
            #expect(bar.traitCollection.userInterfaceStyle == .dark, "it follows the app again")
        }

        /// As Jegyek: only Plakát has the poster's row.
        struct Averages: View {
            @Bindable var shown: Shown
            var body: some View {
                TabView(selection: $shown.tab) {
                    Tab("B", systemImage: "gear", value: 1) { Text("B") }
                    Tab("A", systemImage: "house", value: 0) {
                        NavigationStack {
                            ThemeList {
                                if shown.theme == .plakat {
                                    Section { Color.clear.frame(height: 300).listRowBackground(Plakat.PosterGround(color: Color.grade(4), ink: .black)) }
                                } else {
                                    Section { Text("A").frame(height: 200) }
                                }
                                Section("B") { ForEach(0..<60, id: \.self) { Text("\($0)") } }
                            }
                            .environment(\.posterTop, PosterTop(poster: true, title: 29))
                            .navigationTitle("Cím")
                        }
                    }
                }
                .environment(\.theme, shown.theme)
            }
        }

        @Test("another theme picked on another tab: the poster's field is gone from the list, and back once with Plakát")
        func field() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            let shown = Shown()
            Personalization.shared.theme = .plakat
            defer { Personalization.shared.theme = .kihegyezve; window.rootViewController = root }
            window.rootViewController = UIHostingController(rootView: Averages(shown: shown))
            try await Task.sleep(for: .seconds(1))
            func fields() throws -> Int { try #require(all(window, UICollectionView.self).first).subviews.count { $0.layer.zPosition == -1 && $0.layer.cornerRadius == 40 } }
            #expect(try fields() == 1)
            for (t, count) in [(AppTheme.kockas, 0), (.kihegyezve, 0), (.plakat, 1), (.negyvenot, 0)] {
                shown.tab = 1
                try await Task.sleep(for: .seconds(0.4))
                (Personalization.shared.theme, shown.theme) = (t, t)
                try await Task.sleep(for: .seconds(0.4))
                shown.tab = 0
                try await Task.sleep(for: .seconds(0.8))
                #expect(try fields() == count, "\(t)")
            }
        }

        @Test("an open page's title is in the theme's typeface, also in the themes picked after Plakát")
        func title() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            let shown = Shown()
            defer { Personalization.shared.theme = .kihegyezve; ThemeBars.apply(.kihegyezve, .large); window.rootViewController = root }
            (Personalization.shared.theme, shown.theme) = (.negyvenot, .negyvenot)
            ThemeBars.apply(.negyvenot, .large)
            window.rootViewController = UIHostingController(rootView: Page(shown: shown))
            for t in [AppTheme.negyvenot, .plakat, .negyvenot, .kockas, .plakat, .kihegyezve] {
                (Personalization.shared.theme, shown.theme) = (t, t)
                ThemeBars.apply(t, .large)
                try await Task.sleep(for: .seconds(1))
                let bar = try #require(all(window, UINavigationBar.self).first)
                let title = try #require(all(bar, UILabel.self).first { $0.text == "Cím" && !$0.isHidden && $0.font.pointSize > 25 })
                #expect(title.font.fontName == t.style.largeTitle(.large).fontName, "\(t)")
            }

            // picked on another tab: this one's bar isn't in the window then
            for t in [AppTheme.plakat, .kockas, .kihegyezve] {
                (Personalization.shared.theme, shown.theme) = (t, t)
                ThemeBars.apply(t, .large)
                try await Task.sleep(for: .seconds(0.8))
                shown.tab = 1
                try await Task.sleep(for: .seconds(0.4))
            }
            shown.tab = 0
            try await Task.sleep(for: .seconds(0.8))
            let bar = try #require(all(window, UINavigationBar.self).first)
            let title = try #require(all(bar, UILabel.self).first { $0.text == "Cím" && !$0.isHidden && $0.font.pointSize > 25 })
            #expect(title.font.fontName == AppTheme.kihegyezve.style.largeTitle(.large).fontName, "from another tab")
        }
    }
}

@Suite("Plakát's field after its poster is gone")
struct PosterGoneTests {
    @Test("moved down or hidden, the lesson card's poster leaves nothing behind: the bar is dark on the list again")
    func gone() {
        let scroll = Plakat.Scroll()
        scroll.poster(endsAt: 300)
        scroll.moved(to: -100)
        #expect(scroll.covered, "still behind the bar")
        scroll.poster(endsAt: nil)
        #expect(!scroll.covered)
    }
}

extension Global {
    @MainActor @Suite("The whole week as it opens", .serialized) struct WeekOpeningTests {
        @Test("the shown week is there from the first layout, not the first of all the pages before it")
        func opens() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            defer { window.rootViewController = root }
            let monday = budapest(2026, 12, 21), index = try #require(TimetableNav.weekPages(anchor: monday, today: monday).firstIndex(of: monday))
            window.rootViewController = UIHostingController(rootView: WeekLandscape(
                week: monday, today: monday, days: { w in (0..<5).map { w.adding(days: $0) } }, workingWeekend: { _ in false }, lessons: { w in [lesson("a", day: w, from: 600, subject: "fizika")] },
                title: "", atToday: true, todayWeek: monday, move: { _ in }, open: { _ in }, upright: { _ in [] }) { _ in EmptyView() })
            window.layoutIfNeeded()
            func pages(_ v: UIView) -> UIScrollView? { (v as? UIScrollView).flatMap { $0.contentSize.width > $0.bounds.width * 3 ? $0 : nil } ?? v.subviews.lazy.compactMap(pages).first }
            let scroll = try #require(pages(window))
            #expect(abs(scroll.contentOffset.x - CGFloat(index) * scroll.bounds.width) < 1, "at once: \(scroll.contentOffset.x / scroll.bounds.width), not \(index)")
            try await Task.sleep(for: .seconds(0.5))
            #expect(abs(scroll.contentOffset.x - CGFloat(index) * scroll.bounds.width) < 1, "and it stays")
        }
    }
}
