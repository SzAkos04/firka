import SwiftUI

struct GradeBadge: View {
    let text: String
    let grade: Int?  // nil: neutral gray (text grades, no average)
    var size: CGFloat = 36
    var corner: CGFloat? = nil  // a card's header badge follows the card's corner; on its own: a quarter of the size
    @ScaledMetric private var scale = 1.0  // grows with the text size setting

    var body: some View {
        let size = size * scale
        Text(text)
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded).monospacedDigit())
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .padding(.horizontal, 3)
            .foregroundStyle(grade.map(Color.onGrade) ?? .secondary)
            .frame(width: size, height: size)
            .background(grade.map(Color.grade) ?? Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: corner ?? size * 0.25))
    }
}

struct AverageBadge: View {
    let value: Double?
    var size: CGFloat = 36
    var corner: CGFloat? = nil
    @Environment(AppStore.self) private var store

    var body: some View {
        if let value {
            GradeBadge(text: value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "hu_HU"))),
                       grade: store.rounding.grade(value), size: size, corner: corner)
        } else {
            GradeBadge(text: "–", grade: nil, size: size, corner: corner)
        }
    }
}


/// Corners that follow an outer one: an inset surface's radius is the outer radius less the gap between them.
enum Concentric {
    /// An inset-grouped card's corner: about 26 pt from iOS 26 (measured on its screenshots), 10 before.
    static var card: CGFloat { if #available(iOS 26, *) { 26 } else { 10 } }
    /// The gap a card's header badge keeps from the card's top edge (its row's top inset, set where it's used).
    static let headerInset: CGFloat = 16

    /// nil where the gap is as wide as the outer corner: nothing to follow, the surface keeps its own geometry.
    static func radius(outer: CGFloat, inset: CGFloat) -> CGFloat? { outer > inset ? outer - inset : nil }
    /// A header badge's corner, in the card's top-leading corner.
    static var header: CGFloat? { radius(outer: card, inset: headerInset) }
}

extension View {
    /// The row of a card's header badge: a known gap above and below, which the badge's corner is measured against.
    @ViewBuilder func headerBadgeRow() -> some View {
        if #available(iOS 26, *) { listRowInsets(.vertical, Concentric.headerInset) } else { self }
    }
}
