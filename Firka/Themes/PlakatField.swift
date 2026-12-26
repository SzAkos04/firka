import SwiftUI

// Plakát's coloured field: from the top edge of the screen, behind the bars, down to the poster's end, or under the title of
// a page that has none. It scrolls away with the list and stretches when that is pulled down.

/// What a page of Plakát has at its top; set in the page's own view, nothing to the other themes.
struct PosterTop {
    /// Behind the bars and the title; nil: the poster's own colour, or no field.
    var color: Color?
    /// The list starts with a poster.
    var poster = false
    /// The field doesn't scroll: it is the week strip's (`StripGround`).
    var fixed = false
    /// The title's colour; nil: white while the field is behind it.
    var ink: Color?
    /// The large title's size.
    var title: CGFloat = 40
}

extension EnvironmentValues {
    /// A page without a word of it has the plain ground; nil: not a page, a picture of one (the theme picker's).
    @Entry var posterTop: PosterTop? = PosterTop()
    @Entry fileprivate var posterScroll: Plakat.Scroll?
}

extension Plakat {
    static let home = Color(light: 0x0E5C38, dark: 0x0B4229), plan = Color(light: 0x2347D9, dark: 0x1B3396)
    static let absences = Color(light: 0xA3195B, dark: 0x6E1140), more = Color(light: 0x1D1B4B, dark: 0x23215A)

    /// Where the list is, for what is drawn behind it.
    @Observable final class Scroll {
        /// The field under a title, as much of it as is seen.
        private(set) var strip: CGFloat = 146
        /// The list's first row, from the top of the screen.
        @ObservationIgnored private var top: CGFloat = 130
        /// The poster's end in the list, when it has one.
        @ObservationIgnored private var poster: CGFloat?
        /// The field still reaches under the bar: its texts are white.
        private(set) var covered = true

        func moved(to y: CGFloat) {
            top = y
            let seen = max(0, y + Plakat.titleField)
            if strip != seen { strip = seen }
            look()
        }
        /// nil: the list has none any more.
        func poster(endsAt end: CGFloat?) { if poster != end { poster = end; look() } }
        private func look() {
            let now = Plakat.covers(top: top, poster: poster)
            if covered != now { covered = now }
        }
    }

    /// The room between the bar and the list's first section, and how much of it the field under a title takes.
    static let titleRoom: CGFloat = 28, titleField: CGFloat = 16
    /// The bar is on the field while that ends under the middle of the bar.
    static func covers(top: CGFloat, poster: CGFloat?) -> Bool { top + max(poster ?? 0, titleField) > 74 }

    /// For every list and form (`ThemedGround`): the room for the field, and where it is scrolled. A `ScrollView` counts its
    /// margin into its offset, a list doesn't.
    struct Page: ViewModifier {
        var list = true
        @Environment(\.theme) private var theme
        @Environment(\.posterTop) private var top
        @State private var scroll = Scroll()

        func body(content: Content) -> some View {
            let on = theme == .plakat, poster = top?.poster == true
            let colored = on && top?.color != nil && top?.fixed == false
            content
                // no edges elsewhere: a margin set outside stays
                .contentMargins(colored || on && poster ? .top : [], poster ? 0 : list ? Plakat.titleRoom : 12, for: .scrollContent)
                .onScrollGeometryChange(for: CGFloat?.self) {
                    // a new list has no insets in its first moment, and would tell it is scrolled under the bar
                    $0.contentInsets.top == 0 ? nil : colored ? -$0.contentOffset.y - (list ? 0 : 12) : 0
                } action: { _, y in
                    if colored, let y { scroll.moved(to: y) }
                }
                .onChange(of: poster) { if !poster { scroll.poster(endsAt: nil) } }
                .environment(\.posterScroll, scroll)
        }
    }

    struct Ground: View {
        @Environment(\.theme) private var theme
        @Environment(\.posterTop) private var top
        @Environment(\.posterScroll) private var scroll

        var body: some View {
            ZStack(alignment: .top) {
                // nothing under a field: while the timetable's views fade into each other it would shine through
                if let color = top?.color, top?.fixed == false, let scroll { Strip(color: color, scroll: scroll, ground: theme.style.background) }
                else { theme.style.background.padding(.top, top?.fixed == true ? 150 : 0) }
                if let top { Bar(top: top, covered: scroll?.covered != false) }
            }
            .preference(key: BarCovered.self, value: top?.color != nil && scroll?.covered != false)
        }

        /// A view of its own: it alone is drawn again while the list scrolls.
        private struct Strip: View {
            let color: Color, scroll: Scroll, ground: Color
            var body: some View {
                ZStack(alignment: .top) {
                    ground.padding(.top, max(0, scroll.strip - 40))  // the field's round corners stand on it
                    Edge().fill(color).frame(height: scroll.strip)
                }
            }
        }
    }

    /// A field's shape: its lower corners round.
    struct Edge: Shape {
        func path(in r: CGRect) -> Path { UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40, style: .continuous).path(in: r) }
    }

    /// The week's title and days stay on top: their field doesn't scroll.
    struct StripGround: View {
        var body: some View { Edge().fill(plan) }
    }

    /// The field is under the bar: for a title that is a view of its own (`fullTitle`).
    struct BarCovered: PreferenceKey {
        static let defaultValue = false
        static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
    }

    /// The page's title in the bar, in the field's text colour while that is behind it. SwiftUI's own way
    /// (`toolbarColorScheme`) would take the theme's typeface off it.
    struct Bar: UIViewRepresentable {
        let top: PosterTop, covered: Bool
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.colorScheme) private var scheme

        func makeUIView(context: Context) -> Probe { Probe() }
        func updateUIView(_ v: Probe, context: Context) {
            let inline = top.title < 40
            let large = AppTheme.plakat.style.face.ui(ThemeStyle.scaled(top.title, .largeTitle, type, limit: inline ? 1.25 : 1.1), .black)
            v.look = { page in
                let ink = top.ink.map { UIColor($0) }, onField = top.color != nil && covered
                for (scrolled, key) in [(false, \UINavigationItem.scrollEdgeAppearance), (true, \.standardAppearance)] {
                    let a = UINavigationBarAppearance()
                    if !scrolled { a.configureWithTransparentBackground() }
                    a.largeTitleTextAttributes = [.font: large, .kern: inline ? -0.5 : -1.2, .foregroundColor: ink ?? (top.color == nil ? .label : .white)]
                    a.titleTextAttributes = [.font: AppTheme.plakat.style.barTitle(type), .foregroundColor: ink ?? (onField ? .white : .label)]
                    page.navigationItem[keyPath: key] = a
                }
                guard let bar = page.navigationController?.navigationBar else { return }
                // the buttons' colour, always said: taken back it would stay the last one. The bar is all pages' own: a swipe back
                // that is given up gives it back
                if let nav = page.navigationController { Self.colorsStatusBar(nav) }
                defer { page.setNeedsStatusBarAppearanceUpdate() }
                let style: UIUserInterfaceStyle = onField || scheme == .dark ? .dark : .light, before = bar.overrideUserInterfaceStyle
                guard before != style else { return }
                bar.overrideUserInterfaceStyle = style
                page.transitionCoordinator?.animate(alongsideTransition: nil) { if $0.isCancelled { bar.overrideUserInterfaceStyle = before } }
            }
            v.apply()
        }
        static func dismantleUIView(_ v: Probe, coordinator: ()) { v.reset() }

        /// Another theme is picked: its bars at once, also on the tabs that aren't shown. Left to their next visit, they'd
        /// show Plakát's colours there for a moment.
        static func undress(_ stack: UINavigationController) {
            for page in stack.viewControllers where page.navigationItem.standardAppearance != nil { (page.navigationItem.scrollEdgeAppearance, page.navigationItem.standardAppearance) = (nil, nil) }
            if stack.navigationBar.window == nil { stack.navigationBar.overrideUserInterfaceStyle = .unspecified }  // on the screen: `reset`, in steps
        }

        /// White status bar texts with a bar made dark. SwiftUI has no way to say so, and iOS, which picks the colour by what is
        /// under them, is seconds late or doesn't: SwiftUI's own navigation controller gets the answer it leaves to UIKit's.
        private static func colorsStatusBar(_ nav: UINavigationController) {
            guard let own = object_getClass(nav), own != UINavigationController.self else { return }
            let style: @convention(block) (UINavigationController) -> Int = { ($0.navigationBar.overrideUserInterfaceStyle == .dark ? UIStatusBarStyle.lightContent : .default).rawValue }
            let answer = imp_implementationWithBlock(style)
            if !class_addMethod(own, #selector(getter: UIViewController.preferredStatusBarStyle), answer, "q@:") { imp_removeBlock(answer) }  // it has one: the first time's
        }

        final class Probe: UIView {
            var look: ((UIViewController) -> Void)?
            private weak var page: UIViewController?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                apply()
                // again once the page is in its place: until then the status bar asks the one before it
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.apply() }
            }

            func apply() {
                guard window != nil, Personalization.shared.theme == .plakat else { return }
                page = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first { $0.parent is UINavigationController }
                if let page { look?(page) }
            }

            /// Another theme: the bar as it was. In this one the next view of the page has dressed it by now.
            func reset() {
                guard let page, Personalization.shared.theme != .plakat else { return }
                (page.navigationItem.scrollEdgeAppearance, page.navigationItem.standardAppearance) = (nil, nil)
                guard let nav = page.navigationController else { return }
                // the app's own first, seen by the bar, then none: straight to none it would stay as it was. The page may be on a tab
                // that isn't shown, so the app's is the window's, whichever is there
                let window = nav.view.window ?? UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
                nav.navigationBar.overrideUserInterfaceStyle = window?.traitCollection.userInterfaceStyle ?? .light
                nav.setNeedsStatusBarAppearanceUpdate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if Personalization.shared.theme != .plakat { nav.navigationBar.overrideUserInterfaceStyle = .unspecified } }
            }
        }
    }

    /// Behind the poster's row. A row can't draw outside its cell: the field is a view of the list itself, behind its rows, so
    /// it moves and stretches with them.
    struct PosterGround: UIViewRepresentable {
        let color: Color, ink: Color
        @Environment(\.posterTop) private var top
        @Environment(\.posterScroll) private var scroll

        func makeUIView(context: Context) -> Probe { Probe() }
        func updateUIView(_ v: Probe, context: Context) { v.show(UIColor(color), ink: UIColor(ink), leads: top?.poster == true, scroll) }

        final class Probe: UIView {
            private let field = UIView()
            private weak var list: UICollectionView?
            private var watching: [NSKeyValueObservation] = []
            private var color = UIColor.clear, ink: UIColor?, leads = false
            private var scroll: Scroll?

            func show(_ color: UIColor, ink: UIColor, leads: Bool, _ scroll: Scroll?) {
                (self.color, self.ink, self.leads, self.scroll) = (color, ink, leads, scroll)
                attach()
            }

            override func didMoveToWindow() { super.didMoveToWindow(); attach() }
            override func layoutSubviews() { super.layoutSubviews(); place() }

            private func attach() {
                // with another theme picked on another tab, the list still has this row when it is shown again
                let found = window == nil || !leads || Personalization.shared.theme != .plakat ? nil : sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UICollectionView }.first
                // not first in its list, or in the theme picker's preview: a card of its own
                backgroundColor = found == nil ? color : .clear
                field.backgroundColor = color
                found?.refreshControl?.tintColor = ink
                guard found !== list else { return place() }
                list?.refreshControl?.tintColor = nil
                (list, watching) = (found, [])
                guard let found else { field.removeFromSuperview(); return }
                field.layer.cornerRadius = 40
                field.layer.cornerCurve = .continuous
                field.layer.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                field.layer.zPosition = -1
                field.isUserInteractionEnabled = false
                found.insertSubview(field, at: 0)
                // a row coming above it moves it without a layout of its own
                watching = [found.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.place() } },
                            found.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.place() } }]
                place()
            }

            private func place() {
                guard let list, window != nil else { return }
                // scrolled away, its cell may already have a later row's place and size, and this view still its own
                guard let cell = sequence(first: self as UIView, next: \.superview).lazy.compactMap({ $0 as? UICollectionViewCell }).first,
                      abs(cell.bounds.height - bounds.height) < 1 else { return }
                let end = cell.frame.maxY, above: CGFloat = 1500
                let frame = CGRect(x: list.bounds.minX, y: -above, width: list.bounds.width, height: above + end)
                if field.frame != frame { field.frame = frame }
                scroll?.poster(endsAt: end)
            }
        }
    }

    /// Hét and Hónap in the bar: iOS's own picker has no white part on a colour there, whatever it is told.
    struct ViewSwitch: View {
        @Binding var month: Bool

        var body: some View {
            HStack(spacing: 0) { part("Hét", false); part("Hónap", true) }
                .padding(5)
                .background(.primary.opacity(0.13), in: Capsule())
                .overlay { Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 1) }
                .dynamicTypeSize(...DynamicTypeSize.large)  // as the bar's other controls
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Nézet")
        }

        private func part(_ title: String, _ value: Bool) -> some View {
            let on = month == value
            return Button { month = value } label: {
                Text(title).themeFont(15, .semibold, as: .subheadline)
                    .foregroundStyle(on ? Color(hex: 0x14160F) : .primary)
                    .frame(width: 80, height: 34)
                    .background { if on { Capsule().fill(.white) } }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
