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
    var stateShort: String {
        switch state {
        case .excused: "Igazolt"
        case .unexcused: "Igazolatlan"
        case .pending: "Igazolandó"
        }
    }
    var stateColor: Color {
        switch state {
        case .excused: .justified
        case .unexcused: .unjustified
        case .pending: .pending
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
    /// Its text without the spaces around it; nil when that leaves nothing.
    var meaningful: String? { trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
    /// The same with single spaces: what two names are compared by.
    var spaced: String? { split(whereSeparator: \.isWhitespace).joined(separator: " ").nilIfEmpty }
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
