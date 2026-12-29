import SwiftUI

// How Firka looks: one of four themes, picked in Személyre szabás › Téma. A theme is its values (ThemeStyle, here) and how it
// draws a few parts (Slots.swift; Kihegyezve's in a file of its own). What is shown, said by VoiceOver and done by a
// tap is the same in all of them.

enum AppTheme: String, CaseIterable, Identifiable {
    case kihegyezve, kockas, plakat, negyvenot, merleg
    var id: String { rawValue }
    var title: String {
        switch self {
        case .kihegyezve: "Kihegyezve"
        case .kockas: "Kockás füzet"
        case .plakat: "Plakát"
        case .negyvenot: "Negyvenöt"
        case .merleg: "Mérleg"
        }
    }
    var style: ThemeStyle {
        switch self {
        case .kihegyezve: .kihegyezve
        case .kockas: .kockas
        case .plakat: .plakat
        case .negyvenot: .negyvenot
        case .merleg: .merleg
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
    /// Of titles and names; nil: iOS's label colour.
    var ink: Color?
    var titleKern: CGFloat = 0
    /// The side margin of a list, the margins of its rows, headers and footers, and a row's least height; nil: iOS's.
    var margin: CGFloat?, rowInsets: EdgeInsets?, headerInsets: EdgeInsets?, noteInsets: EdgeInsets?, rowHeight: CGFloat?
    var sectionSpacing = ListSectionSpacing.default
    /// The lesson card and lesson rows reach their row's edges, with margins of their own.
    var fullRows = false
    /// iOS's chevron on lesson and grade rows.
    var rowChevrons = true
    var sectionTitle: (size: CGFloat, weight: UIFont.Weight) = (19, .bold)
    /// The largest text size its lists follow: past it a wide typeface breaks words into letters.
    var largestText = DynamicTypeSize.accessibility5
    /// Behind a section's title and footer, to cover what the ground has there.
    var noteGround: Color?
    /// The corners of a grade in a subject's strip.
    var chipCorner: CGFloat = 5
    /// Rows straight on the ground, from the lists' titles to the screen's margin: no cards. `card` is for what is raised.
    var bare = false
    /// The week's title over its days, and a page's own in its bar.
    var week: (size: CGFloat, weight: UIFont.Weight) = (16.5, .bold)
    var bar: CGFloat = 17, barWeight = UIFont.Weight.bold
    /// The name that leads a row (`rowName`), and a row's number on its right.
    var name = Font.Weight.medium
    var value: CGFloat = 16

    /// `rowName` in `row`'s typeface.
    var nameWeight = UIFont.Weight.medium
    /// How much larger than 17 pt the grades in a subject's strip are.
    var chipScale: CGFloat = 1
    /// The tab bar's colour on Órarend; nil: the accent.
    var timetable: Color?

    /// A heavy line over each group of a list.
    var ruled = false
    /// A switch that is on; nil: the accent.
    var toggle: Color?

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
        face: .lexend, separators: false, row: (16.5, .regular),
        chart: ChartLook(line: 3, halo: 13, fill: false, ink: Kockas.pen, squares: Kockas.cell, average: StrokeStyle(lineWidth: 1.7, dash: [5, 5])),
        ink: Kockas.ink, titleKern: -0.8,
        margin: 16, rowInsets: EdgeInsets(top: 11.5, leading: 16, bottom: 11.5, trailing: 16), headerInsets: EdgeInsets(top: 8, leading: 6, bottom: 9, trailing: 6),
        noteInsets: EdgeInsets(top: 9, leading: 0, bottom: 0, trailing: 0), rowHeight: 49, sectionSpacing: .custom(14), fullRows: true, rowChevrons: false, sectionTitle: (16, .semibold), largestText: .accessibility3, noteGround: Color(light: 0xE9F0EE, dark: 0x10201A), chipCorner: 9)
    static let plakat = ThemeStyle(
        background: Color(light: 0xF1F2EE, dark: 0x000000), card: Color(light: 0xFFFFFF, dark: 0x1B1C1A), second: Color(light: 0x5E6158, dark: 0xA6A99F),
        accent: .firkaGreen, now: Color(light: 0xFFF3C4, dark: 0x3A3210), tile: Color(light: 0xE9EBE4, dark: 0x34362F),
        hero: Color(light: 0x0E5C38, dark: 0x0B4229), onHero: .white, chip: Color(hex: 0xFFB067), onChip: Color(hex: 0x4A2000),
        face: .rounded, row: (17, .semibold), onStrip: .white, inlineTitle: true,
        chart: ChartLook(line: 7, fill: false, average: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]), ring: true), ink: Color(light: 0x14160F, dark: 0xFFFFFF),
        margin: 16, rowInsets: EdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18), headerInsets: EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6),
        noteInsets: EdgeInsets(top: 9, leading: 14, bottom: 0, trailing: 14), rowHeight: 48, sectionSpacing: .custom(12), fullRows: true, rowChevrons: false, sectionTitle: (22, .black),
        chipCorner: 6, week: (22, .black), bar: 20, barWeight: .black, value: 20, nameWeight: .bold, chipScale: 1.18, timetable: Color(light: 0x2347D9, dark: 0x93A9FF))
    static let negyvenot = ThemeStyle(
        background: Color(light: 0xE3E7E4, dark: 0x000000), card: Color(light: 0xF4F6F4, dark: 0x161A17), second: Color(light: 0x4F5752, dark: 0x9FA9A2),
        accent: Color(light: 0x2F6B0A, dark: 0xB9F227), now: Color(light: 0xDDEBCB, dark: 0x27331A), tile: Color(light: 0xE0E5E1, dark: 0x2A312C),
        hero: Color(light: 0x0B0E0C, dark: 0x1B211D), onHero: Color(hex: 0xF5F8F5), chip: Color(hex: 0x3A2A10), onChip: Color(hex: 0xFFB04A),
        face: .geologica, chart: ChartLook(fill: false, ink: .primary, ruler: Color(light: 0xA3ABA5, dark: 0x56605A), average: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]), grades: true, core: true),
        titleKern: -1.1, margin: 0, rowInsets: EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20), headerInsets: EdgeInsets(top: 10, leading: 20, bottom: 3, trailing: 20),
        noteInsets: EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20), rowHeight: 50, sectionSpacing: .custom(9), rowChevrons: false, sectionTitle: (21, .medium),
        bare: true, week: (21, .medium), bar: 20, name: .semibold, value: 20, chipScale: 1.1)
    static let merleg = ThemeStyle(
        background: Color(light: 0xF2F2EF, dark: 0x000000), card: Color(light: 0xFFFFFF, dark: 0x1C1C1E), second: Color(light: 0x5A5A58, dark: 0xA8A8AA),
        accent: Merleg.ink, now: Color(light: 0xEAEAE6, dark: 0x262628), tile: Color(light: 0xE0E0DB, dark: 0x303033),
        hero: Merleg.ink, onHero: Merleg.onInk, chip: Merleg.ink, onChip: Merleg.substituteOnInk,
        face: .plain, chart: ChartLook(line: 4, fill: false, ink: Merleg.ink), ink: Merleg.ink, titleKern: -1.3,
        margin: 0, rowInsets: EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20), headerInsets: EdgeInsets(top: 12, leading: 20, bottom: 6, trailing: 20),
        noteInsets: EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 20), rowHeight: 50, sectionSpacing: .custom(12), rowChevrons: false, sectionTitle: (21, .heavy),
        chipCorner: 8.5, bare: true, week: (20, .heavy), bar: 19, barWeight: .heavy, name: .semibold, value: 20, ruled: true, toggle: Color(light: 0x131313, dark: 0x8A8A8E))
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
    /// The class average's line.
    var average = StrokeStyle(lineWidth: 1, dash: [4, 3])
    /// Each grade as a small tile at its value (a subject's chart).
    var grades = false
    /// The last average is a ring, not a dot.
    var ring = false
    /// Where there are none to show: the line wider, with its grades' colours inside it.
    var core = false
}

/// The typeface of titles, names and numbers. Second lines stay San Francisco.
enum ThemeFont {
    case expanded, lexend, rounded, geologica, plain

    /// The bundled files (Firka/Fonts, UIAppFonts), lightest first.
    static let lexendFiles = ["Lexend-Regular", "Lexend-Medium", "Lexend-SemiBold", "Lexend-ExtraBold"]
    static let geologicaFiles = ["GeologicaSharp-Light", "GeologicaSharp-Medium", "GeologicaSharp-Bold", "GeologicaSharp-Black"]

    private func file(_ w: UIFont.Weight) -> String? {
        switch self {
        case .expanded, .rounded, .plain: nil
        case .lexend: Self.lexendFiles[w >= .bold ? 3 : w >= .semibold ? 2 : w >= .medium ? 1 : 0]
        case .geologica: Self.geologicaFiles[w >= .heavy ? 3 : w >= .semibold ? 2 : w >= .medium ? 1 : 0]
        }
    }

    private struct Key: Hashable { let face: ThemeFont, size: CGFloat, weight: CGFloat }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [Key: UIFont] = [:]  // only under `lock`; a few dozen, one for each text style

    /// Made once: every text on every redraw asks for its font, and a descriptor with a width or a design is slow to resolve.
    func ui(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let key = Key(face: self, size: size, weight: weight.rawValue)
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let f = Self.made[key] { return f }
        let f = make(size, weight)
        Self.made[key] = f
        return f
    }

    private func make(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        if let f = file(weight).flatMap({ UIFont(name: $0, size: size) }) { return f }
        if self == .expanded { return .systemFont(ofSize: size, weight: weight, width: .expanded) }
        let system = UIFont.systemFont(ofSize: size, weight: weight)
        if self == .plain { return system }
        return system.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? system
    }
}

extension ThemeStyle {
    /// How far `row` grows: "Mozgóképkultúra" whole on a 375 pt phone at the largest text.
    static let nameLimit: CGFloat = 2

    /// A size at a text size setting, grown as `style` grows, at most to `limit` times itself.
    static func scaled(_ size: CGFloat, _ style: UIFont.TextStyle, _ type: DynamicTypeSize, limit: CGFloat = 1.4) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))
        return min(UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits), size * limit)
    }

    /// The navigation bar's large title: as wide as "Személyre szabás" may be on a 375 pt phone; on a zoomed one, 320 pt wide, smaller.
    func largeTitle(_ type: DynamicTypeSize, in width: CGFloat = 375) -> UIFont {
        let usual: CGFloat = switch face { case .expanded: 30; case .lexend: 32; case .rounded: 34; case .plain: 36; case .geologica: 38 }
        let size = width > 0 && width < 375 ? (usual * (width - 32) / 343).rounded(.down) : usual
        return face.ui(Self.scaled(size, .largeTitle, type), face == .geologica ? .light : face == .rounded ? .black : .heavy)
    }
    func largeTitleText(_ type: DynamicTypeSize, in width: CGFloat = 375) -> [NSAttributedString.Key: Any] {
        [.font: largeTitle(type, in: width)].merging(titleKern == 0 ? [:] : [.kern: titleKern]) { $1 }  // a kern of 0 is one: it'd switch the font's own off
    }
    /// Whether a large title is whole on a screen this wide, between iOS's margins.
    func largeTitleFits(_ text: String, _ type: DynamicTypeSize, in width: CGFloat) -> Bool {
        (text as NSString).size(withAttributes: largeTitleText(type, in: width)).width <= width - (width < 414 ? 32 : 40)
    }
    func barTitle(_ type: DynamicTypeSize) -> UIFont { face.ui(Self.scaled(bar, .headline, type, limit: 1.25), barWeight) }
}

// MARK: - The theme in the views

extension EnvironmentValues {
    /// The theme drawn: the chosen one, set at the root (`personalized`); its own in the picker's previews.
    @Entry var theme = AppTheme.kihegyezve
    /// A chart on a coloured ground: its line, numbers and grid in this colour.
    @Entry var chartInk: Color?
    /// A section's title beside something else in its header (`headerRow`).
    @Entry var headerPart = false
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

/// A text on as many lines as it needs, at the first of `sizes` that leaves its longest word whole in the room there is (Display Zoom
/// leaves 55 points less than any phone does); the last one if none does. `kern`: between the letters, for each point of size.
struct WholeWords: View {
    let text: String, sizes: [CGFloat]
    var kern: CGFloat = 0
    let font: (CGFloat) -> UIFont

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(sizes, id: \.self) { size in
                let f = font(size), kern = f.pointSize * kern
                let word = text.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: f]).width + CGFloat($0.count) * kern }.max() ?? 0
                Text(text).font(Font(f)).tracking(kern).fixedSize(horizontal: false, vertical: true)
                    .frame(idealWidth: word.rounded(.up) + 1, maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension String {
    /// The first of `sizes` at which its longest word is whole in this width; nil: at none.
    func wholeSize(_ sizes: [CGFloat], across width: CGFloat, _ font: (CGFloat) -> UIFont) -> CGFloat? {
        let words = split(separator: " ").map { String($0) as NSString }
        return sizes.first { size in words.allSatisfy { $0.size(withAttributes: [.font: font(size)]).width <= width } }
    }
}

/// A section's title in a list, in the theme's typeface.
struct SectionTitle: View {
    let text: String
    nonisolated init(_ text: String) { self.text = text }

    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.theme) private var theme
    @Environment(\.headerPart) private var part

    var body: some View {
        let s = theme.style
        let title = Text(text).themeFont(s.sectionTitle.size, s.sectionTitle.weight, as: .title3, limit: 1.7).foregroundStyle(s.ink ?? .primary).textCase(nil)
            .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)  // a long day beside its summary: smaller, not broken
        if part { title } else {
            // the whole header is one element: the ground's lines in it would count as its text in a contrast audit
            title.frame(maxWidth: s.noteGround == nil ? nil : .infinity, alignment: .leading).background(s.noteGround ?? .clear, in: RoundedRectangle(cornerRadius: 4)).headerRow()
        }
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

/// A button that deletes, resets or logs out: iOS's red has 3.6 : 1 on white, and less on the themes' grounds.
struct DestructiveLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).foregroundStyle(Color.unjustified) }
}

/// The header of a group without a title, one that isn't its list's first: without cards only room tells it from the one above.
/// Nothing in the themes that have cards.
struct GroupGap: View {
    @Environment(\.theme) private var theme
    var body: some View {
        if theme.style.bare {
            Color.clear.frame(height: 14).overlay(alignment: .bottom) { if theme.style.ruled { Merleg.ink.frame(height: 3).padding(.horizontal, theme.style.edge) } }
                .listRowInsets(EdgeInsets()).accessibilityHidden(true)
        }
    }
}

/// A section's footer.
struct Note<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme
    var body: some View {
        let s = theme.style
        Group { content }.foregroundStyle(.second)
            .transformEnvironment(\.font) { if s.row != nil { $0 = .footnote } }
            .frame(maxWidth: s.noteGround == nil ? nil : .infinity, alignment: .leading)
            .padding(.horizontal, s.noteGround == nil ? 0 : 8)
            .background(s.noteGround ?? .clear, in: RoundedRectangle(cornerRadius: 4))
            .listRowInsets(s.noteInsets)
    }
}

/// Every LabeledContent's value (`personalized` sets it app-wide): iOS's own layout, the theme's second text.
struct ThemedLabeledContent: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        LabeledContent { configuration.content.foregroundStyle(.second) } label: { configuration.label }.labeledContentStyle(.automatic)
    }
}

extension LabeledContent where Label == Text, Content == Text {
    /// A value in a colour of its own (a state, a substitute): `.foregroundStyle` on the whole reaches only the label.
    init(_ title: String, value: String, color: Color) { self.init { Text(value).foregroundStyle(color) } label: { Text(title) } }
}

/// `List` in the theme's look, for every list: its ground, cards and typeface. Rows with a background of their own keep it.
struct ThemeList<Content: View>: View {
    /// In place of the theme's.
    var spacing: ListSectionSpacing?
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
    @Environment(\.skeletonList) private var skeleton
    @ViewBuilder let content: Content
    var body: some View {
        Group { content }
            .listRowBackground(CardSlot())
            .listRowSeparator(theme.style.separators ? .automatic : .hidden)
            .listRowInsets(theme.style.rowInsets)
            .accessibilityHidden(skeleton)  // its words are nobody's
            .modifier(BareLines(bare: theme.style.bare))
            .dynamicTypeSize(...theme.style.largestText)
    }
}

extension View {
    /// A page that is a `ScrollView`, on the theme's ground as the lists are.
    func themedPage() -> some View { themedGround().modifier(Plakat.Page(list: false)).modifier(BarCover()) }
}

/// Bare rows have no card: no lines round their sections, and those between them from edge to edge. The others' stay iOS's.
private struct BareLines: ViewModifier {
    let bare: Bool

    func body(content: Content) -> some View {
        content.listSectionSeparator(bare ? .hidden : .automatic)
            .alignmentGuide(.listRowSeparatorLeading) { [bare] in bare ? $0[.leading] : $0[.listRowSeparatorLeading] }
    }
}

private struct ThemedGround: ViewModifier {
    var spacing: ListSectionSpacing?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.defaultMinListRowHeight) private var least
    @Environment(\.skeletonList) private var skeleton
    @State private var side: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, theme.style.rowHeight ?? least)
            .listSectionSpacing(spacing ?? theme.style.sectionSpacing)
            .contentMargins(theme.style.margin == nil ? [] : .leading, theme.style.margin, for: .scrollContent)
            // from the screen's edge: a card would go on under a bar at the side (iPhone Duo). Plakát's stand in from its field
            .contentMargins(theme.style.margin == nil ? [] : .trailing, theme.style.margin.map { theme == .plakat ? side + $0 : max($0, side) }, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.trailing) { side = $0 }
            .modifier(Wave(on: skeleton))
            .themedGround()
            .fontDesign(theme.style.face == .rounded ? .rounded : nil)
            .font(theme.style.row.map { Font(theme.style.face.ui(ThemeStyle.scaled($0.size, .body, type, limit: ThemeStyle.nameLimit), $0.weight)) })
            .modifier(Plakat.Page())  // its field follows the list; nothing in the other themes
            .modifier(BarCover())
    }
}

/// Behind the bars what the page stands on, over the rows that scroll under them: Kockás füzet's paper, Plakát's field, Negyvenöt's
/// ground (its black card smears through iOS's blur). iOS's own, or its plain band with "Áttetszőség csökkentése", cuts the first two off at a line. The tab bar's band is only there with that.
struct BarCover: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.posterTop) private var top
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.half) private var half
    /// How far the rows are under the bar, at most `Plakat.titleField`. A large title goes first: until it has, this is 0.
    @State private var under: CGFloat = 0
    @State private var bar: CGFloat = 0

    /// How high the cover is, from the screen's top: all of the bar once rows are under it, before that without the large title,
    /// which iOS draws among the rows.
    nonisolated static func height(bar: CGFloat, status: CGFloat, under: CGFloat) -> CGFloat { under > 0 ? bar : min(bar, status + line) }
    /// The bar's line with the buttons.
    nonisolated static let line: CGFloat = { if #available(iOS 26, *) { 54 } else { 44 } }()

    func body(content: Content) -> some View {
        let height = Self.height(bar: bar, status: UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.top ?? 0, under: under)
        // in two halves iOS's blur would end at a line too, where the other half begins
        let field = theme == .plakat && top?.fixed == false ? top?.color : nil, paper = (theme == .kockas || theme.style.bare || half != nil && field == nil) && top != nil
        content
            .modifier(NoEdge(top: paper || field != nil, bottom: paper && solid))
            .onScrollGeometryChange(for: CGFloat.self) { [on = paper || field != nil] in on ? min(max(0, $0.contentOffset.y + $0.contentInsets.top), Plakat.titleField) : 0 } action: { under = $1 }
            .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { bar = $0 }
            .overlay(alignment: .top) {
                Group {
                    if let field {
                        Plakat.Edge().fill(field).frame(height: height + under)
                    } else if paper {
                        ground.mask { fade(.bottom) }.frame(height: height)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top).ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            // no height of its own: it reaches to the screen's edge, where the bar is
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: 0).background(alignment: .bottom) {
                    if paper, solid { ground.mask { fade(.top) }.ignoresSafeArea(.container, edges: .bottom) }
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
    }

    /// Plakát's own ground dresses the bar too: only its colour.
    @ViewBuilder private var ground: some View { if theme == .kockas { Kockas.Ground() } else { theme.style.background } }

    /// Rows fade out under it, over its last points.
    private func fade(_ edge: UnitPoint) -> some View {
        VStack(spacing: 0) {
            if edge == .top { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10) }
            Color.black
            if edge == .bottom { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10) }
        }
    }

    private struct NoEdge: ViewModifier {
        let top: Bool, bottom: Bool
        func body(content: Content) -> some View {
            if #available(iOS 26, *) {
                content.scrollEdgeEffectHidden(top, for: .top).scrollEdgeEffectHidden(bottom, for: .bottom)
            } else {
                content.toolbarBackground(top ? .hidden : .automatic, for: .navigationBar).toolbarBackground(bottom ? .hidden : .automatic, for: .tabBar)
            }
        }
    }
}

extension View {
    /// A lesson's or a grade's row: with iOS's chevron, or without one where the theme leaves the name its width. `full`: the
    /// lesson card and a lesson, which may reach the row's edges (`ThemeStyle.fullRows`).
    func plainRowLink(full: Bool = false) -> some View { modifier(PlainRowLink(full: full)) }
    /// A section's header, where it's more than a title.
    func headerRow() -> some View { modifier(HeaderRow()) }
    /// What stands at the end of a section's header.
    func headerSide(_ weight: UIFont.Weight = .medium) -> some View { modifier(HeaderSide(weight: weight)) }
    /// A row's name, a little heavier than its other text: a bundled font has a file for that, no `.fontWeight`.
    func rowName() -> some View { modifier(RowName()) }
}

private struct PlainRowLink: ViewModifier {
    let full: Bool
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.navigationLinkIndicatorVisibility(theme.style.rowChevrons ? .automatic : .hidden)
            .listRowInsets(full && theme.style.fullRows ? EdgeInsets() : theme.style.rowInsets)
    }
}

private struct HeaderRow: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.environment(\.headerPart, true)
            .padding(.top, theme.style.ruled ? 11 : 0)
            .frame(maxWidth: theme.style.ruled ? .infinity : nil, alignment: .leading)
            .overlay(alignment: .top) { if theme.style.ruled { Merleg.ink.frame(height: 3).accessibilityHidden(true) } }
            .listRowInsets(theme.style.headerInsets)
    }
}

private struct HeaderSide: ViewModifier {
    let weight: UIFont.Weight
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View {
        content.font(theme.style.row == nil ? .subheadline.weight(.semibold) : Font(theme.style.face.ui(ThemeStyle.scaled(14.5, .subheadline, type, limit: 1.7), theme == .plakat ? (weight == .medium ? .semibold : .bold) : weight)))
    }
}

private struct RowName: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View {
        content.fontWeight(theme.style.row == nil ? theme.style.name : nil)
            .transformEnvironment(\.font) { f in
                if let row = theme.style.row { f = Font(theme.style.face.ui(ThemeStyle.scaled(row.size, .body, type, limit: ThemeStyle.nameLimit), theme.style.nameWeight)) }
            }
            .tracking(theme.style.row == nil ? 0 : -0.3)
            .foregroundStyle(theme.style.ink ?? .primary)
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

/// The navigation bars' titles. SwiftUI has no font for them: UIKit's appearance for the bars to come, and those there are
/// set by hand.
enum ThemeBars {
    @MainActor static func apply(_ theme: AppTheme, _ type: DynamicTypeSize) {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        let width = scene.map { s in s.windows.first.map { min($0.bounds.width, $0.bounds.height) } ?? min(s.screen.bounds.width, s.screen.bounds.height) } ?? 375
        var large = theme.style.largeTitleText(type, in: width), small: [NSAttributedString.Key: Any] = [.font: theme.style.barTitle(type)]
        if let ink = theme.style.ink { (large[.foregroundColor], small[.foregroundColor]) = (UIColor(ink), UIColor(ink)) }
        let new = UINavigationBar.appearance()
        (new.largeTitleTextAttributes, new.titleTextAttributes) = (large, small)
        // by the pages, not the views: a tab that isn't shown is in no window
        func stacks(_ page: UIViewController) -> [UINavigationController] {
            let above = page.presentedViewController.map { $0.presentingViewController == page ? [$0] : [] } ?? []
            return ((page as? UINavigationController).map { [$0] } ?? []) + (page.children + above).flatMap(stacks)
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for stack in scene.windows.compactMap(\.rootViewController).flatMap(stacks) {
                let bar = stack.navigationBar
                if theme != .plakat { Plakat.Bar.undress(stack) }
                (bar.largeTitleTextAttributes, bar.titleTextAttributes) = (large, small)
                // a bar that Plakát's pages have dressed (`Plakat.Bar`) reads only this from then on
                let own = bar.standardAppearance
                (own.largeTitleTextAttributes, own.titleTextAttributes) = (large, small)
                bar.standardAppearance = own
                bar.setNeedsLayout()
            }
        }
    }
}
