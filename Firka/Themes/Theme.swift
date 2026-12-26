import SwiftUI

// How Firka looks: one of four themes, picked in Személyre szabás › Téma. A theme is its values (ThemeStyle, here) and how it
// draws a few parts (Slots.swift; Kihegyezve's in a file of its own). What is shown, said by VoiceOver and done by a
// tap is the same in all of them.

enum AppTheme: String, CaseIterable, Identifiable {
    case kihegyezve, kockas, plakat, negyvenot
    var id: String { rawValue }
    var title: String {
        switch self {
        case .kihegyezve: "Kihegyezve"
        case .kockas: "Kockás füzet"
        case .plakat: "Plakát"
        case .negyvenot: "Negyvenöt"
        }
    }
    var style: ThemeStyle {
        switch self {
        case .kihegyezve: .kihegyezve
        case .kockas: .kockas
        case .plakat: .plakat
        case .negyvenot: .negyvenot
        }
    }
}

struct ThemeStyle {
    var background: Color
    var card: Color
    /// The second level of text: darker than iOS's own, which has about 3.4:1 on white.
    var second: Color
    /// Selected and current things, switches, links. What stands on it takes the system background's colour.
    var accent: Color
    /// The row of the lesson that is on.
    var now: Color
    /// A neutral tile: a hidden grade, a lesson's number, a count of nothing.
    var tile: Color
    /// The lesson card and its text; the substitute on it.
    var hero: Color, onHero: Color
    var chip: Color, onChip: Color
    var face: ThemeFont
    /// The lines between a list's rows.
    var separators = true
    /// Rows' own typeface, where they don't name one; nil: iOS's.
    var row: (size: CGFloat, weight: UIFont.Weight)?
    /// The text on the week strip's own ground (`StripGroundSlot`); nil: it stands on the list's.
    var onStrip: Color?
    /// Home's and Jegyek's large title in the toolbar's line instead of under it.
    var inlineTitle = false
    var chart = ChartLook()
    /// Rows straight on the ground, from the lists' titles to the screen's margin: no cards. `card` is for what is raised.
    var bare = false
    /// A section's title, the week's over its days, and a page's own in its bar.
    var section: (size: CGFloat, weight: UIFont.Weight) = (19, .bold)
    var week: (size: CGFloat, weight: UIFont.Weight) = (16.5, .bold)
    var bar: CGFloat = 17
    /// The large title's letters closer, in points.
    var tightTitle: CGFloat = 0
    /// The name that leads a row.
    var name = Font.Weight.medium
    /// A row's number on its right.
    var value: CGFloat = 16

    /// What a list's rows stand on.
    var rows: Color { bare ? background : card }
    /// The margin of a row that brings its own insets: bare rows start at the screen's edge, others at their card's.
    var edge: CGFloat { bare ? 20 : 0 }
    /// The first line of a row whose name has iOS's weight in the other themes.
    var lead: Font.Weight? { bare ? name : nil }

    static let kihegyezve = ThemeStyle(
        background: Color(.systemGroupedBackground), card: Color(.secondarySystemGroupedBackground), second: Color(light: 0x5F5F66, dark: 0xA3A3AA),
        accent: .firkaGreen, now: Color(light: 0xEDF5E6, dark: 0x262D15), tile: Color(light: 0xEAEAEF, dark: 0x36363A),
        hero: .firkaGreen, onHero: Color(light: 0xFFFFFF, dark: 0x101800), chip: Color(light: 0xFFE7CC, dark: 0x3A2100), onChip: Color(light: 0x8A3F00, dark: 0xFFB65C),
        face: .expanded)
    static let kockas = ThemeStyle(
        background: Color(light: 0xE9F0EE, dark: 0x10201A), card: Color(light: 0xFFFFFF, dark: 0x1C322A), second: Color(light: 0x52635B, dark: 0xA9BDB2),
        accent: .firkaGreen, now: Color(light: 0xF1F8CF, dark: 0x22381C), tile: Color(light: 0xE6EDEA, dark: 0x2B453A),
        hero: .firkaGreen, onHero: Color(light: 0xFFFFFF, dark: 0x0E1B10), chip: Color(light: 0xFCE9D6, dark: 0x4A3820), onChip: Color(light: 0x8A3F00, dark: 0xFFB04A),
        face: .lexend)
    static let plakat = ThemeStyle(
        background: Color(light: 0xF1F2EE, dark: 0x000000), card: Color(light: 0xFFFFFF, dark: 0x1B1C1A), second: Color(light: 0x5E6158, dark: 0xA6A99F),
        accent: .firkaGreen, now: Color(light: 0xFFF3C4, dark: 0x3A3210), tile: Color(light: 0xE9EBE4, dark: 0x34362F),
        hero: Color(light: 0x0E5C38, dark: 0x0B4229), onHero: .white, chip: Color(hex: 0xFFB067), onChip: Color(hex: 0x4A2000),
        face: .rounded)
    static let negyvenot = ThemeStyle(
        background: Color(light: 0xE3E7E4, dark: 0x000000), card: Color(light: 0xF4F6F4, dark: 0x161A17), second: Color(light: 0x4F5752, dark: 0x9FA9A2),
        accent: Color(light: 0x2F6B0A, dark: 0xB9F227), now: Color(light: 0xDDEBCB, dark: 0x27331A), tile: Color(light: 0xE0E5E1, dark: 0x2A312C),
        hero: Color(light: 0x0B0E0C, dark: 0x1B211D), onHero: Color(hex: 0xF5F8F5), chip: Color(hex: 0x3A2A10), onChip: Color(hex: 0xFFB04A),
        face: .geologica, chart: ChartLook(fill: false, ink: .primary, ruler: Color(light: 0xA3ABA5, dark: 0x56605A), grades: true, core: true, average: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5])),
        bare: true, section: (21, .medium), week: (21, .medium), bar: 20, tightTitle: 1.1, name: .semibold, value: 20)
}

/// How an average's chart is drawn.
struct ChartLook {
    var line: CGFloat = 3.5
    /// A wide stroke in the grade's colour under the line; 0: none.
    var halo: CGFloat = 0
    /// The area under the line in the grades' colours, fading down.
    var fill = true
    /// One colour for the line; nil: by the grade it is at.
    var ink: Color?
    /// Squared paper behind it, in place of the plot's grid lines.
    var squares: Color?
    /// Ticks along the bottom, as on a ruler.
    var ruler: Color?
    /// Each grade as a small tile at its value (a subject's chart).
    var grades = false
    /// Where there are none to show: the line wider, with its grades' colours inside it.
    var core = false
    /// The class average's line.
    var average = StrokeStyle(lineWidth: 1, dash: [4, 3])
}

/// The typeface of titles, names and numbers. Second lines stay San Francisco.
enum ThemeFont {
    case expanded, lexend, rounded, geologica

    /// The bundled files (Firka/Fonts, UIAppFonts), lightest first.
    static let lexendFiles = ["Lexend-Regular", "Lexend-Medium", "Lexend-SemiBold", "Lexend-ExtraBold"]
    static let geologicaFiles = ["GeologicaSharp-Light", "GeologicaSharp-Medium", "GeologicaSharp-Bold", "GeologicaSharp-Black"]

    private func file(_ w: UIFont.Weight) -> String? {
        switch self {
        case .expanded, .rounded: nil
        case .lexend: Self.lexendFiles[w >= .bold ? 3 : w >= .semibold ? 2 : w >= .medium ? 1 : 0]
        case .geologica: Self.geologicaFiles[w >= .heavy ? 3 : w >= .semibold ? 2 : w >= .medium ? 1 : 0]
        }
    }

    func ui(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        if let f = file(weight).flatMap({ UIFont(name: $0, size: size) }) { return f }
        if self == .expanded { return .systemFont(ofSize: size, weight: weight, width: .expanded) }
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        return system.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? system
    }
}

extension ThemeStyle {
    /// A size at a text size setting, grown as `style` grows, at most to `limit` times itself.
    static func scaled(_ size: CGFloat, _ style: UIFont.TextStyle, _ type: DynamicTypeSize, limit: CGFloat = 1.4) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))
        return min(UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits), size * limit)
    }

    /// The navigation bar's large title: as wide as "Személyre szabás" may be on a 375 pt phone.
    func largeTitle(_ type: DynamicTypeSize) -> UIFont {
        let size: CGFloat = switch face { case .expanded: 30; case .lexend: 32; case .rounded: 34; case .geologica: 38 }
        return face.ui(Self.scaled(size, .largeTitle, type), face == .geologica ? .light : face == .rounded ? .black : .heavy)
    }
    func barTitle(_ type: DynamicTypeSize) -> UIFont { face.ui(Self.scaled(bar, .headline, type, limit: 1.25), .bold) }
}

// MARK: - The theme in the views

extension EnvironmentValues {
    /// The theme drawn: the chosen one, set at the root (`personalized`); its own in the picker's previews.
    @Entry var theme = AppTheme.kihegyezve
    /// A chart on a coloured ground: its line, numbers and grid in this colour.
    @Entry var chartInk: Color?
}

private struct ThemeFontModifier: ViewModifier {
    let size: CGFloat, weight: UIFont.Weight, relative: UIFont.TextStyle, limit: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        content.font(Font(theme.style.face.ui(ThemeStyle.scaled(size, relative, type, limit: limit), weight)))
    }
}

extension View {
    /// The theme's own typeface, growing with the text size; `limit`: for big numbers, which would push out the rest.
    func themeFont(_ size: CGFloat, _ weight: UIFont.Weight, as relative: UIFont.TextStyle = .body, limit: CGFloat = 4) -> some View {
        modifier(ThemeFontModifier(size: size, weight: weight, relative: relative, limit: limit))
    }
}

/// A section's title in a list, in the theme's typeface.
struct SectionTitle: View {
    let text: String
    nonisolated init(_ text: String) { self.text = text }

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.theme) private var theme

    var body: some View {
        Text(text).themeFont(theme.style.section.size, theme.style.section.weight, as: .title3, limit: 1.7).foregroundStyle(Color.primary).textCase(nil)
            .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)  // a long day beside its summary: smaller, not broken
            .padding(.bottom, theme.style.bare ? -7 : 0)  // nearer to its rows than to the ones before
    }
}

/// `Section("Téma") { … }` with the theme's title: a String title meets this one before SwiftUI's own (iOS's grey header).
extension Section where Parent == SectionTitle, Content: View, Footer == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SectionTitle(title) }
    }
}

/// The second level of text, in the theme's colour: `.foregroundStyle(.second)` in place of `.secondary`.
struct SecondText: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color { environment.theme.style.second }
}
extension ShapeStyle where Self == SecondText { static var second: SecondText { SecondText() } }

/// A list row's symbol and words; where rows are bare, in line with the lessons' numbers and names.
struct RowLabelStyle: LabelStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        if theme.style.bare {
            HStack(spacing: 14) { configuration.icon.frame(minWidth: 34); configuration.title }
        } else {
            Label(configuration)
        }
    }
}

/// A list row's button that deletes or resets: iOS's red has under 3 : 1 on a bare ground.
struct DestructiveLabel: View {
    let title: String
    @Environment(\.theme) private var theme
    init(_ title: String) { self.title = title }
    var body: some View { if theme.style.bare { Text(title).foregroundStyle(Color.unjustified) } else { Text(title) } }
}

/// A section's footer.
struct Note<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Group { content }.foregroundStyle(.second) }
}

/// Every LabeledContent's value (`personalized` sets it app-wide): iOS's own layout, the theme's second text.
struct ThemedLabeledContent: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent { configuration.content.foregroundStyle(.second) } label: { configuration.label }.labeledContentStyle(.automatic)
    }
}

/// `List` in the theme's look, for every list: its ground, cards and typeface. Rows with a background of their own keep it.
struct ThemeList<Content: View>: View {
    var spacing = ListSectionSpacing.default
    @ViewBuilder let content: Content
    var body: some View { List { ThemedRows { content } }.modifier(ThemedGround(spacing: spacing)) }
}

/// `Form`, the same way.
struct ThemeForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Form { ThemedRows { content } }.modifier(ThemedGround()) }
}

// Values, not a `switch`, in these two: another branch would make the lists new when the theme changes, and lose what is
// open on them.
private struct ThemedRows<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder let content: Content
    var body: some View {
        Group { content }
            .listRowBackground(CardSlot())
            .listRowSeparator(theme.style.separators ? .automatic : .hidden)
            .modifier(BareRows(bare: theme.style.bare))
    }
}

/// Bare rows' insets, their sections being as wide as the screen, and the lines between them from edge to edge; nil and the
/// row's own guide leave the others as iOS draws them.
private struct BareRows: ViewModifier {
    let bare: Bool

    func body(content: Content) -> some View {
        let lines = content.listSectionSeparator(bare ? .hidden : .automatic).alignmentGuide(.listRowSeparatorLeading) { [bare] in bare ? $0[.leading] : $0[.listRowSeparatorLeading] }
        if #available(iOS 26, *) {
            lines.listRowInsets(.horizontal, bare ? 20 : nil).listRowInsets(.vertical, bare ? 10 : nil)
        } else {
            lines.listRowInsets(bare ? EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20) : nil)
        }
    }
}

private struct ThemedGround: ViewModifier {
    var spacing = ListSectionSpacing.default
    @Environment(\.defaultMinListRowHeight) private var rowHeight
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .listSectionSpacing(theme.style.bare ? .custom(9) : spacing)
            .contentMargins(.horizontal, theme.style.bare ? 0 : nil, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, theme.style.bare ? 50 : rowHeight)
            .background { GroundSlot().ignoresSafeArea() }
            .fontDesign(theme.style.face == .rounded ? .rounded : nil)
            .font(theme.style.row.map { Font(theme.style.face.ui(ThemeStyle.scaled($0.size, .body, type, limit: 4), $0.weight)) })
    }
}

/// A row's card. A colour alone would lose iOS's highlight under the finger (it is the default background's): this one
/// follows its cell's.
struct CardBackground: UIViewRepresentable {
    /// nil: the theme's card.
    var fill: Color?
    var radius: CGFloat = 0
    @Environment(\.theme) private var theme

    func makeUIView(context: Context) -> Card { Card() }
    func updateUIView(_ card: Card, context: Context) {
        card.backgroundColor = UIColor(fill ?? theme.style.card)
        card.layer.cornerRadius = radius
        card.layer.cornerCurve = .circular
        card.clipsToBounds = radius > 0
    }

    final class Card: UIView {
        private let press = UIView()
        private var watching: [NSKeyValueObservation] = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            press.backgroundColor = .label.withAlphaComponent(0.16)
            press.alpha = 0
            press.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(press)
        }
        required init?(coder: NSCoder) { fatalError("not from a nib") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let cell = sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UICollectionViewCell }.first
            watching = window == nil ? [] : [\UICollectionViewCell.isHighlighted, \.isSelected].compactMap { key in
                cell?.observe(key, options: .initial) { [weak self] cell, _ in MainActor.assumeIsolated { self?.show(cell.isHighlighted || cell.isSelected) } }
            }
        }

        private func show(_ on: Bool) {
            guard press.alpha != (on ? 1 : 0) else { return }
            UIView.animate(withDuration: on ? 0 : 0.3) { self.press.alpha = on ? 1 : 0 }
        }
    }
}

/// The navigation bars' titles. SwiftUI has no font for them: UIKit's appearance for the bars to come, and the ones on screen
/// set by hand.
enum ThemeBars {
    @MainActor static func apply(_ theme: AppTheme, _ type: DynamicTypeSize) {
        let large: [NSAttributedString.Key: Any] = [.font: theme.style.largeTitle(type)].merging(theme.style.tightTitle == 0 ? [:] : [.tracking: -theme.style.tightTitle]) { $1 }, small: [NSAttributedString.Key: Any] = [.font: theme.style.barTitle(type)]
        let new = UINavigationBar.appearance()
        (new.largeTitleTextAttributes, new.titleTextAttributes) = (large, small)
        func bars(_ v: UIView) -> [UINavigationBar] { (v as? UINavigationBar).map { [$0] } ?? v.subviews.flatMap(bars) }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for bar in scene.windows.flatMap(bars) {
                (bar.largeTitleTextAttributes, bar.titleTextAttributes) = (large, small)
                bar.setNeedsLayout()
            }
        }
    }
}
