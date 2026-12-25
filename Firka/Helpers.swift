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
}

extension Absence {
    var stateLabel: String {
        // a lateness without its minutes is of unknown length, not 0 (#170)
        let kind = late ? Absence.validLateMinutes(lateMinutes).map { "késés (\($0) perc)" } ?? "késés" : "hiányzás"
        return "\(stateShort) \(kind)"
    }
    /// "5 perc késés", or "késés, ismeretlen időtartam" when KRÉTA gave no minutes (#170).
    var lateText: String { Absence.validLateMinutes(lateMinutes).map { "\($0) perc késés" } ?? "késés, ismeretlen időtartam" }
    var stateShort: String { state.name }
    var stateColor: Color { state.color }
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
    /// The same with single spaces: what two names are compared by.
    var spaced: String? { split(whereSeparator: \.isWhitespace).joined(separator: " ").nilIfEmpty }
}

extension String {
    /// #246 A room said as one: "7-es terem", "F9-es terem"; a building's code whole ("IB.025 terem", "204/A terem"); a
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
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.headline).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }
            }
    }
}
