import SwiftUI
import Testing
@testable import Firka

extension Global {
    @MainActor @Suite("The bar over a list, in every theme", .serialized) struct ThemeBarTests {
        @MainActor @Observable final class Shown { var theme = AppTheme.kihegyezve; var tab = 0 }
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
                            .toolbarTitleDisplayMode(.inlineLarge)  // as beside an open page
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

        /// The bar's right half between the title and the button, small.
        func band(_ window: UIWindow, _ bar: UINavigationBar) throws -> [UInt8] {
            let r = CGRect(x: window.bounds.width * 0.66, y: 0, width: window.bounds.width * 0.14, height: bar.convert(bar.bounds, to: window).maxY - 14)
            let format = UIGraphicsImageRendererFormat(); (format.scale, format.preferredRange) = (1, .standard)
            let image = UIGraphicsImageRenderer(size: r.size, format: format).image { _ in
                window.drawHierarchy(in: CGRect(origin: CGPoint(x: -r.minX, y: -r.minY), size: window.bounds.size), afterScreenUpdates: true)
            }
            return Array(try #require(image.cgImage?.dataProvider?.data) as Data)
        }

        @Test("scrolled, the bar keeps its page's own ground: the paper's squares, a bare theme's plain colour", arguments: [AppTheme.kockas, .negyvenot, .merleg])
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
            let color = UIColor(theme.style.background).resolvedColor(with: UITraitCollection(userInterfaceStyle: window.traitCollection.userInterfaceStyle))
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

        @Test("an open page's title is in the theme's typeface, also in the themes picked after another")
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
            for t in [AppTheme.negyvenot, .merleg, .negyvenot, .kockas, .merleg, .kihegyezve] {
                (Personalization.shared.theme, shown.theme) = (t, t)
                ThemeBars.apply(t, .large)
                try await comes { title()?.font.fontName == font(t) }
                #expect(try #require(title()).font.fontName == font(t), "\(t)")
            }

            // picked on another tab: this one's bar isn't in the window then
            for t in [AppTheme.merleg, .kockas, .kihegyezve] {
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
