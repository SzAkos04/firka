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

    @Test("a title's field stretches as the list is pulled down, and is never less than none")
    func strip() {
        let scroll = Plakat.Scroll()
        scroll.moved(to: 98)
        #expect(scroll.strip == 98 + Plakat.titleField)
        scroll.moved(to: -300)
        #expect(scroll.strip == 0, "the bar's own (BarCover) is there")
    }

    @Test("an average's page has its grade's colour behind the bar and its ink on it; without one the tile's")
    func graded() {
        let four = PosterTop.average(4, title: 29), none = PosterTop.average(nil)
        func same(_ a: Color?, _ b: Color) -> Bool { a.map { UIColor($0).cgColor == UIColor(b).cgColor } == true }
        #expect(same(four.color, .grade(4)) && same(four.ink, .onGrade(4)) && four.poster && four.title == 29)
        #expect(same(none.color, ThemeStyle.plakat.tile) && none.ink == .primary && none.poster)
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
        /// Until `ok`, at most 2 s; then a moment more, as it must stay so.
        func comes(_ ok: () -> Bool) async throws {
            await until(2, ok)
            try await Task.sleep(for: .seconds(0.2))
        }
        /// The tab with the list, or the other one, on screen.
        func open(_ tab: Int, _ shown: Shown, in window: UIWindow) async throws {
            shown.tab = tab
            let there = { all(window, UICollectionView.self).isEmpty == (tab == 1) }
            await until(2, there)
            try #require(there(), "tab \(tab) on screen")
            try await Task.sleep(for: .seconds(0.1))
        }

        @Test("the bar's and the status bar's texts are white on the poster, and stay so on its colour once it is scrolled away")
        func bar() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            let shown = Shown()
            Personalization.shared.theme = .plakat
            defer { Personalization.shared.theme = .kihegyezve; window.rootViewController = root }
            window.rootViewController = UIHostingController(rootView: Page(shown: shown))
            let style = { all(window, UINavigationBar.self).first?.traitCollection.userInterfaceStyle }
            try await comes { style() == .dark && scene.statusBarManager?.statusBarStyle == .lightContent }
            let bar = try #require(all(window, UINavigationBar.self).first), list = try #require(all(window, UICollectionView.self).first)
            #expect(bar.traitCollection.userInterfaceStyle == .dark && scene.statusBarManager?.statusBarStyle == .lightContent)
            for y in stride(from: 0.0, through: 700, by: 35) {  // as a finger does it: the poster's cell is given to other rows
                list.contentOffset.y = y
                try await Task.sleep(for: .milliseconds(16))
            }
            try await Task.sleep(for: .seconds(0.3))
            #expect(bar.traitCollection.userInterfaceStyle == .dark && scene.statusBarManager?.statusBarStyle == .lightContent)

            // another theme, picked on another tab: the bar is iOS's own again
            try await open(1, shown, in: window)
            (Personalization.shared.theme, shown.theme) = (.kockas, .kockas)
            try await open(0, shown, in: window)
            try await comes { bar.window != nil && style() == .light && scene.statusBarManager?.statusBarStyle == .default && bar.topItem?.scrollEdgeAppearance == nil }
            #expect(bar.traitCollection.userInterfaceStyle == .light && scene.statusBarManager?.statusBarStyle == .default, "after it")
            #expect(bar.topItem?.scrollEdgeAppearance == nil)
            window.overrideUserInterfaceStyle = .dark
            defer { window.overrideUserInterfaceStyle = .unspecified }
            try await comes { style() == .dark }
            #expect(bar.traitCollection.userInterfaceStyle == .dark, "it follows the app again")
        }

        /// The bar's right half between the title and the button, small.
        func band(_ window: UIWindow, _ bar: UINavigationBar) throws -> [UInt8] {
            let r = CGRect(x: window.bounds.width * 0.66, y: 0, width: window.bounds.width * 0.14, height: bar.convert(bar.bounds, to: window).maxY - 14)
            let format = UIGraphicsImageRendererFormat(); (format.scale, format.preferredRange) = (1, .standard)
            let image = UIGraphicsImageRenderer(size: r.size, format: format).image { _ in
                window.drawHierarchy(in: CGRect(origin: CGPoint(x: -r.minX, y: -r.minY), size: window.bounds.size), afterScreenUpdates: true)
            }
            return Array(try #require(image.cgImage?.dataProvider?.data) as Data)
        }

        @Test("scrolled, the bar keeps its page's own ground: the paper's squares, the poster's colour", arguments: [AppTheme.kockas, .plakat])
        func cover(_ theme: AppTheme) async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = try #require(scene.windows.first { $0.isKeyWindow }), root = window.rootViewController
            let shown = Shown()
            (Personalization.shared.theme, shown.theme) = (theme, theme)
            defer { Personalization.shared.theme = .kihegyezve; window.rootViewController = root }
            window.rootViewController = UIHostingController(rootView: Page(shown: shown))
            try await comes { !all(window, UICollectionView.self).isEmpty }
            let bar = try #require(all(window, UINavigationBar.self).first), list = try #require(all(window, UICollectionView.self).first)
            try await Task.sleep(for: .seconds(0.5))
            let rest = try band(window, bar)
            // the ground itself, not only one that stays the same
            let color = UIColor(theme == .plakat ? Plakat.home : theme.style.background).resolvedColor(with: UITraitCollection(userInterfaceStyle: window.traitCollection.userInterfaceStyle))
            let want = try #require(color.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components).prefix(3).map { Int(($0 * 255).rounded()) }
            let pixels = stride(from: 0, to: rest.count - 3, by: 4).map { i in (0..<3).map { Int(rest[i + $0]) } }
            let ground = [want, want.reversed()]  // RGB or BGR, as the renderer has it
            #expect(pixels.count { p in ground.contains { zip($0, p).allSatisfy { abs($0 - $1) < 6 } } } > pixels.count / 2)
            if theme == .kockas { #expect(Set(rest).count > 8, "squares") }
            for y in [150.0, 317, 480] {
                list.contentOffset.y = y
                try await Task.sleep(for: .seconds(0.5))
                let now = try band(window, bar)
                #expect(zip(rest, now).allSatisfy { abs(Int($0) - Int($1)) < 12 }, "\(theme) at \(y)")
            }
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
            func fields() -> Int? { all(window, UICollectionView.self).first?.subviews.count { $0.layer.zPosition == -1 && $0.layer.cornerRadius == 40 } }
            try await comes { fields() == 1 }
            #expect(fields() == 1)
            for (t, count) in [(AppTheme.kockas, 0), (.kihegyezve, 0), (.plakat, 1), (.negyvenot, 0), (.merleg, 0)] {
                try await open(1, shown, in: window)
                (Personalization.shared.theme, shown.theme) = (t, t)
                try await open(0, shown, in: window)
                try await comes { fields() == count }
                #expect(fields() == count, "\(t)")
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
            func title() -> UILabel? { all(window, UINavigationBar.self).first.flatMap { all($0, UILabel.self).first { $0.text == "Cím" && !$0.isHidden && $0.font.pointSize > 25 } } }
            func font(_ t: AppTheme) -> String { t.style.largeTitle(.large).fontName }
            for t in [AppTheme.negyvenot, .plakat, .negyvenot, .kockas, .plakat, .kihegyezve] {
                (Personalization.shared.theme, shown.theme) = (t, t)
                ThemeBars.apply(t, .large)
                try await comes { title()?.font.fontName == font(t) }
                #expect(try #require(title()).font.fontName == font(t), "\(t)")
            }

            // picked on another tab: this one's bar isn't in the window then
            for t in [AppTheme.plakat, .kockas, .kihegyezve] {
                (Personalization.shared.theme, shown.theme) = (t, t)
                ThemeBars.apply(t, .large)
                if shown.tab == 0 { try await comes { title()?.font.fontName == font(t) } } else { try await Task.sleep(for: .seconds(0.3)) }
                try await open(1, shown, in: window)
            }
            try await open(0, shown, in: window)
            try await comes { title()?.font.fontName == font(.kihegyezve) }
            #expect(try #require(title()).font.fontName == font(.kihegyezve), "from another tab")
        }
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
            func pages(_ v: UIView) -> UIScrollView? { (v as? UIScrollView).flatMap { $0.contentSize.width > $0.bounds.width * 3 ? $0 : nil } ?? v.subviews.firstHit(pages) }
            let scroll = try #require(pages(window))
            #expect(abs(scroll.contentOffset.x - CGFloat(index) * scroll.bounds.width) < 1, "at once: \(scroll.contentOffset.x / scroll.bounds.width), not \(index)")
            try await Task.sleep(for: .seconds(0.5))
            #expect(abs(scroll.contentOffset.x - CGFloat(index) * scroll.bounds.width) < 1, "and it stays")
        }
    }
}
