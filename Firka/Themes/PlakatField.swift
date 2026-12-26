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
        /// The list's first row, from the top of the screen.
        var top: CGFloat = 130
        /// The poster's end in the list, when it has one.
        var poster: CGFloat?
        /// The field still reaches under the bar: its texts are white.
        var covered = true
    }

    /// The room between the bar and the list's first section, and how much of it the field under a title takes.
    static let titleRoom: CGFloat = 34, titleField: CGFloat = 16
    /// The bar is on the field while that ends under the middle of the bar.
    static func covers(top: CGFloat, poster: CGFloat?) -> Bool { top + max(poster ?? 0, titleField) > 74 }

    /// For every list and form (`ThemedGround`): the margins, and where it is scrolled.
    struct Page: ViewModifier {
        @Environment(\.theme) private var theme
        @Environment(\.posterTop) private var top
        @State private var scroll = Scroll()

        func body(content: Content) -> some View {
            let on = theme == .plakat, poster = top?.poster == true
            let colored = on && top?.color != nil && top?.fixed == false
            content
                // no edges rather than nil, which would undo a margin set outside
                .contentMargins(on ? .horizontal : [], 16, for: .scrollContent)
                .contentMargins(colored || on && poster ? .top : [], poster ? 0 : Plakat.titleRoom, for: .scrollContent)
                .listSectionSpacing(on ? .custom(16) : .default)
                // not followed any further than it is seen
                .onScrollGeometryChange(for: CGFloat.self) { colored ? max(-$0.contentOffset.y, -600) : 0 } action: { _, y in
                    guard colored else { return }
                    scroll.top = y
                    let covered = Plakat.covers(top: y, poster: scroll.poster)
                    if scroll.covered != covered { scroll.covered = covered }
                }
                .environment(\.posterScroll, scroll)
        }
    }

    struct Ground: View {
        @Environment(\.theme) private var theme
        @Environment(\.posterTop) private var top
        @Environment(\.posterScroll) private var scroll

        var body: some View {
            ZStack(alignment: .top) {
                theme.style.background
                if let color = top?.color, top?.fixed == false, let scroll { Strip(color: color, scroll: scroll) }
                if let top { Bar(top: top, covered: scroll?.covered != false) }
            }
            .preference(key: BarCovered.self, value: top?.color != nil && scroll?.covered != false)
        }

        /// A view of its own: it alone is drawn again while the list scrolls.
        private struct Strip: View {
            let color: Color, scroll: Scroll
            var body: some View { Edge().fill(color).frame(height: max(0, scroll.top + titleField)) }
        }
    }

    /// A field's shape: its lower corners round.
    struct Edge: Shape {
        func path(in r: CGRect) -> Path { UnevenRoundedRectangle(bottomLeadingRadius: 40, bottomTrailingRadius: 40, style: .continuous).path(in: r) }
    }

    /// The week's title and days stay on top: their field doesn't scroll.
    struct StripGround: View {
        var body: some View { Edge().fill(plan).padding(.bottom, -8) }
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
                // Órarend's Hét and Hónap
                func segments(_ v: UIView) -> [UISegmentedControl] { (v as? UISegmentedControl).map { [$0] } ?? v.subviews.flatMap(segments) }
                for s in segments(bar) {
                    s.selectedSegmentTintColor = onField ? .white : nil
                    s.setTitleTextAttributes(onField ? [.foregroundColor: UIColor.white] : nil, for: .normal)
                    s.setTitleTextAttributes(onField ? [.foregroundColor: UIColor.black] : nil, for: .selected)
                }
                // the buttons' colour; the bar is all pages' own: a swipe back that is given up gives it back
                let style: UIUserInterfaceStyle = onField ? .dark : .unspecified, before = bar.overrideUserInterfaceStyle
                guard before != style else { return }
                bar.overrideUserInterfaceStyle = style
                page.transitionCoordinator?.animate(alongsideTransition: nil) { if $0.isCancelled { bar.overrideUserInterfaceStyle = before } }
            }
            v.apply()
        }
        static func dismantleUIView(_ v: Probe, coordinator: ()) { v.reset() }

        final class Probe: UIView {
            var look: ((UIViewController) -> Void)?
            private weak var page: UIViewController?

            override func didMoveToWindow() {
                super.didMoveToWindow()
                apply()
                DispatchQueue.main.async { [weak self] in self?.apply() }  // the bar has its controls by then
            }

            func apply() {
                guard window != nil else { return }
                page = sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first { $0.parent is UINavigationController }
                if let page { look?(page) }
            }

            /// Another theme: the bar as it was.
            func reset() {
                guard let page else { return }
                (page.navigationItem.scrollEdgeAppearance, page.navigationItem.standardAppearance) = (nil, nil)
                guard let bar = page.navigationController?.navigationBar else { return }
                func segments(_ v: UIView) -> [UISegmentedControl] { (v as? UISegmentedControl).map { [$0] } ?? v.subviews.flatMap(segments) }
                for s in segments(bar) {
                    s.selectedSegmentTintColor = nil
                    s.setTitleTextAttributes(nil, for: .normal)
                    s.setTitleTextAttributes(nil, for: .selected)
                }
                bar.overrideUserInterfaceStyle = .unspecified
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
                let found = window == nil || !leads ? nil : sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UICollectionView }.first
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
                let end = convert(bounds, to: list).maxY, above: CGFloat = 1500
                let frame = CGRect(x: list.bounds.minX, y: -above, width: list.bounds.width, height: above + end)
                if field.frame != frame { field.frame = frame }
                if let scroll, scroll.poster != end { scroll.poster = end }
            }
        }
    }

    /// Fills its row's cell to the edges, whatever the row's insets.
    struct CellFill: UIViewRepresentable {
        let color: Color, corner: CGFloat
        func makeUIView(context: Context) -> Fill { Fill() }
        func updateUIView(_ v: Fill, context: Context) {
            v.card.backgroundColor = UIColor(color)
            v.card.layer.cornerRadius = corner
        }

        final class Fill: UIView {
            let card = CardBackground.Card()  // darkens under the finger, as the other rows'

            override init(frame: CGRect) {
                super.init(frame: frame)
                card.clipsToBounds = true
                card.layer.cornerCurve = .continuous
                addSubview(card)
            }
            required init?(coder: NSCoder) { fatalError("not from a nib") }

            override func layoutSubviews() {
                super.layoutSubviews()
                let cell = sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UICollectionViewCell }.first
                // over the line above it too; no cell in the theme picker's preview, which has these margins
                card.frame = cell.map { convert($0.bounds, from: $0).insetBy(dx: 0, dy: -1) } ?? bounds.insetBy(dx: -18, dy: -11)
            }
        }
    }
}
