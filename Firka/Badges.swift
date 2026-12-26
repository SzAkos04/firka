import SwiftUI

struct GradeBadge: View {
    let text: String
    let grade: Int?  // nil: neutral gray (text grades, no average)
    var size: CGFloat = 36

    var body: some View { BadgeSlot(content: BadgeContent(text: text, grade: grade, size: size, kind: .grade)) }
}

struct AverageBadge: View {
    let value: Double?
    var size: CGFloat = 36
    @Environment(AppStore.self) private var store

    var body: some View {
        BadgeSlot(content: BadgeContent(text: value?.hu2 ?? "–", grade: value.map(store.rounding.grade), size: size, kind: .average))
    }
}

/// A card's first row: an average, what it is, and what it is made of.
struct AverageSummary: View {
    let value: Double?
    let title: String
    let note: String?
    var size: CGFloat
    /// There is one, but only behind grades not revealed yet.
    var hidden = false
    @Environment(AppStore.self) private var store

    var body: some View {
        SummarySlot(content: SummaryContent(
            badge: BadgeContent(text: hidden ? "?" : value?.hu2 ?? "–", grade: value.map(store.rounding.grade), size: size, kind: .average), title: title, note: note))
            .headerBadgeRow()
    }
}

extension View {
    /// The row of a card's header badge: the same gap above and below.
    @ViewBuilder func headerBadgeRow() -> some View {
        if #available(iOS 26, *) { listRowInsets(.vertical, 16) } else { self }
    }
}
