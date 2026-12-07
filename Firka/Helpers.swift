import SwiftUI

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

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
        let kind = late ? "késés (\(lateMinutes ?? 0) perc)" : "hiányzás"
        return "\(stateShort) \(kind)"
    }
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
