import SwiftUI

extension Lesson {
    var title: String { Renames.shared.subject((subject?.raw ?? name ?? "Óra").capitalizedFirst) }
}

extension Grade {
    var display: String {
        if value == .grade, let n = number { return "\(n)" }
        if value == .percent, let n = number { return "\(n)%" }
        return shortText ?? text ?? "–"
    }
    /// The same where it is said, not drawn on a badge: KRÉTA shortens some results in words to a dash, which says nothing.
    var said: String { display.trimmingCharacters(in: CharacterSet(charactersIn: " -–—")).isEmpty ? text ?? display : display }
    /// On a badge: the same for a result short enough for it.
    var badge: String { words == nil ? said : display }
    /// A result in words too long for a badge ("Jól megfelelt", not "KM").
    var words: String? { level == nil && said.count > 3 ? text ?? said : nil }
}

extension Absence {
    var stateLabel: String {
        // a lateness without its minutes is of unknown length, not 0
        let kind = late ? Absence.validLateMinutes(lateMinutes).map { "késés (\($0) perc)" } ?? "késés" : "hiányzás"
        return "\(state.name) \(kind)"
    }
    /// "5 perc késés", or "késés, ismeretlen időtartam" when KRÉTA gave no minutes.
    var lateText: String { Absence.validLateMinutes(lateMinutes).map { "\($0) perc késés" } ?? "késés, ismeretlen időtartam" }
}

extension Absence.State {
    var name: String {
        switch self {
        case .excused: "Igazolt"
        case .unexcused: "Igazolatlan"
        case .pending: "Igazolandó"
        }
    }
    var color: Color {
        switch self {
        case .excused: .justified
        case .unexcused: .unjustified
        case .pending: .pending
        }
    }
}

extension Sequence where Element: Identifiable {
    /// By id; of two under one id, the first.
    var byID: [Element.ID: Element] { Dictionary(map { ($0.id, $0) }) { a, _ in a } }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
    /// Its text without the spaces around it; nil when that leaves nothing.
    var meaningful: String? { trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
    /// As it is, or nil when there is nothing in it.
    var unlessBlank: String? { meaningful == nil ? nil : self }
    /// The same with single spaces: what two names are compared by.
    var spaced: String? { split(whereSeparator: \.isWhitespace).joined(separator: " ").nilIfEmpty }
}

extension String {
    /// A room said as one: "7-es terem", "F9-es terem"; a building's code whole ("IB.025 terem", "204/A terem"); a
    /// named one ("Fizika labor", "Tornaterem 2.") as it is.
    var roomLabel: String {
        let r = spaced ?? self
        if r.split(whereSeparator: { !$0.isLetter }).contains(where: { $0.count > 3 }) { return r }  // a word: a name
        let digits = String(r.reversed().prefix { ("0"..."9").contains($0) }.reversed())
        let wing = r.dropLast(digits.count)
        if !digits.isEmpty, wing.filter({ $0 != " " }).count <= 1 { return wing + digits.roomName }
        return r.contains(where: \.isNumber) || r.count == 1 ? "\(r) terem" : r
    }
}

extension String {
    /// How wide it is on one line in a system font at a text size.
    func width(_ style: UIFont.TextStyle, _ size: DynamicTypeSize) -> CGFloat {
        let font = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        return (self as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}

extension View {
    /// A title that can be long (a subject's name): wrapped on two lines instead of cut short as a large title.
    func fullTitle(_ title: String) -> some View {
        modifier(FullTitle(title: title))
    }
}

private struct FullTitle: ViewModifier {
    let title: String
    @Environment(\.theme) private var theme
    @Environment(\.posterTop) private var top
    @State private var onField = false

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    BarTitle(title: title, color: theme == .plakat ? top?.ink ?? (onField ? .white : .primary) : .primary)
                }
            }
            .onPreferenceChange(Plakat.BarCovered.self) { on in MainActor.assumeIsolated { onField = on } }
    }
}

private struct BarTitle: View {
    let title: String, color: Color
    @Environment(\.theme) private var theme
    var body: some View {
        Text(title).themeFont(theme.style.bar, theme.style.barWeight, as: .headline, limit: 1.4).foregroundStyle(color).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)  // the bar offers one line's height: the second would never come
    }
}

extension View {
    /// For a list under a search field: the keyboard covers its end, which scrolls above it. By itself iOS cuts the list at
    /// the keyboard as the search closes, and animates that twice, by UIKit and by SwiftUI: the rows and the large title
    /// sink half a keyboard, over the search field, then snap back (iOS 26, 27).
    /// `editing`: a field in a row has the keyboard; iOS brings it above the keyboard only its own way.
    func keyboardOverList(editing: Bool = false) -> some View { modifier(KeyboardOverList(editing: editing)) }
}

private struct KeyboardOverList: ViewModifier {
    let editing: Bool
    @State private var whole: CGFloat = 0
    @State private var free: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, editing ? 0 : max(0, whole - free), for: .scrollContent)
            .ignoresSafeArea(.keyboard, edges: editing ? [] : .bottom)
            // the room without and with the keyboard: what it covers beyond the tab bar
            .background { Color.clear.onGeometryChange(for: CGFloat.self, of: \.size.height) { whole = $0 }.ignoresSafeArea(.keyboard) }
            .background { Color.clear.onGeometryChange(for: CGFloat.self, of: \.size.height) { free = $0 } }
    }
}
