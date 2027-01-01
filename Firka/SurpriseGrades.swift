import SwiftUI
import UIKit

// New grades wait behind a "?" on top of Home and Jegyek; a tap reveals one and shows what it did to the subject's
// average.

struct NewGradesSection: View {
    @Environment(AppStore.self) private var store
    @State private var expanded = false
    @State private var revealingAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// More than this many new grades: the rest behind one row, so they don't push the day out of view.
    static let shown = 3
    /// Opens a revealed grade's page; nil where there is none (a university's).
    var open: ((Grade) -> Void)?

    /// How many rows show before "További …": `shown`, and up to the first still hidden one (revealed rows stay, oldest first).
    static func count(hidden: [Bool]) -> Int { min(hidden.count, max(shown, (hidden.firstIndex(of: true) ?? -1) + 1)) }

    var body: some View {
        let rows = store.newGradeRows
        let hidden = store.hiddenGrades.count
        if !rows.isEmpty {
            let count = Self.count(hidden: rows.map(store.isHidden))
            Section {
                ForEach(expanded ? rows : Array(rows.prefix(count))) { g in
                    NewGradeRow(grade: g, hidden: store.isHidden(g), note: store.revealNotes[g.id], onReveal: { reveal(g) }, onOpen: open.map { open in { open(g) } })
                }
                if !expanded, rows.count > count {
                    Button("További \(rows.count - count) új jegy") { withAnimation { expanded = true } }
                        .accentAction()
                        .accessibilityIdentifier("moreNewGrades")
                }
            } header: {
                HStack {
                    SectionTitle(hidden == 0 ? "Új jegyek" : "\(hidden) új jegy").contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    Spacer()
                    if hidden > 1 {
                        Button("Mind felfedése") { revealAll() }
                            .accentAction()
                            .disabled(revealingAll)  // a second tap doesn't start another run over this one
                            .headerSide(.semibold)
                            .textCase(nil)
                    }
                }
                .headerRow()
            }
        }
    }

    private func reveal(_ g: Grade) {
        withAnimation(reduceMotion ? nil : .snappy) { store.reveal(g) }
        RevealFeel.of([g])?.play()
    }

    /// Oldest first, slightly staggered, so each average change builds on the previous one; one buzz at the end.
    private func revealAll() {
        guard !revealingAll else { return }
        let all = store.hiddenGrades
        revealingAll = true
        withAnimation(reduceMotion ? nil : .snappy) { expanded = true }  // the ones behind "További …" flip in view too
        Task {
            for g in all {
                withAnimation(reduceMotion ? nil : .snappy) { store.reveal(g) }  // skips one a sync took away meanwhile
                if !reduceMotion { try? await Task.sleep(for: .milliseconds(180)) }  // Reduce Motion: all at once
            }
            RevealFeel.of(all)?.play()
            revealingAll = false
        }
    }
}

/// The haptic for revealing grades: one, however many at once.
enum RevealFeel: Equatable {
    case success, light
    static func of(_ grades: [Grade]) -> RevealFeel? {
        grades.isEmpty ? nil : grades.contains { ($0.level ?? 0) >= 4 } ? .success : .light
    }

    @MainActor func play() {
        switch self {
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

struct NewGradeRow: View {
    let grade: Grade
    let hidden: Bool
    let note: RevealNote?
    let onReveal: () -> Void
    /// Once revealed, a tap opens it. The same row all along, not a link in its place, which would lose the reveal's animation.
    var onOpen: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    private var good: Bool { (grade.level ?? 0) >= 4 }

    var body: some View {
        let large = typeSize.isAccessibilitySize
        // hidden: neutral "?" so neither the number nor the color gives it away
        let badge = TurningBadge(text: grade.badge, grade: grade.level, size: 42, turn: hidden ? 0 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: hidden)
            .geometryGroup()  // it moves with its row, at the row's pace
            .accessibilityHidden(hidden)
            // a short pop as the grade comes round, bigger for good ones; none with Reduce Motion
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? false : hidden) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(good ? 1.18 : 1.05, duration: 0.25)
                    SpringKeyframe(1.0, duration: 0.3)
                }
            }
        // what belongs to the "?" goes first, what the grade brings comes once there is room for it: they'd lie over each other
        let gone = AnyTransition.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.1))
        let late = AnyTransition.opacity.animation(reduceMotion ? nil : .easeOut(duration: 0.2).delay(0.25))
        let action = Text("Felfedés").font(.subheadline).foregroundStyle(.second)
        let sparkle = Group {
            if !hidden && good {
                Image(systemName: "sparkle")
                    .font(.footnote)
                    .foregroundStyle(Color.accent)
                    .transition(.scale.combined(with: .opacity).animation(reduceMotion ? nil : .bouncy(duration: 0.35).delay(0.25)))
            }
        }
        let opens = !hidden && onOpen != nil
        // The row is as high from the start as with what the grade brings: a list's row grows at once, and the ones under it would
        // jump. So "Felfedés" keeps its room beside the name, whose lines stay as they are, and the note has its line, whatever it will say.
        let words = VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(grade.subject.name).rowName()
                        .overlay(alignment: .trailing) { if !large { sparkle.fixedSize().frame(width: 0, alignment: .leading).offset(x: 4) } }  // in the room of "Felfedés"
                    if !grade.details.isEmpty { Text(grade.details).font(.subheadline).foregroundStyle(.second).lineLimit(large ? nil : 1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !large { action.hidden() }
            }
            ZStack(alignment: .topLeading) {
                Text("Átlag 0,00 → 0,00 ▲").hidden()  // the usual one's length: on two lines at the largest text
                if !hidden, let note {
                    // a low grade's is longer: a little smaller before it takes another line
                    ViewThatFits(in: .horizontal) { Text(note.text).lineLimit(1); Text(note.text).font(.caption2).lineLimit(1); Text(note.text) }
                        .foregroundStyle(note.good ? Color.firkaGreen : theme.style.second)  // "better": Firka green, whatever the accent
                        .transition(late)
                }
            }
            .font(.caption)
            .padding(.trailing, large ? 0 : 20)  // clear of the chevron
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        HStack(spacing: 12) {
            if large {
                // as in a grade's row: the name gets the row's width, the action goes by the badge
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) { badge; if hidden { action.transition(gone) }; sparkle }
                    words
                }
                if onOpen != nil { Disclosure().hidden() }
            } else {
                HStack(spacing: 12) { badge; words }
            }
        }
        .overlay(alignment: .trailing) {
            if hidden, !large { action.transition(gone) }
            if opens { Disclosure().transition(late) }
        }
        .padding(.vertical, large || theme.style.rowInsets != nil ? 0 : -4)  // the badge fills the row: iOS's own margins would be too much around it
        .contentShape(Rectangle())
        .onTapGesture { if hidden { onReveal() } else { onOpen?() } }
        .accessibilityElement(children: hidden ? .ignore : .combine)
        // hidden: no value said; flipped: the subject and the grade (an empty label here read out nothing)
        .accessibilityLabel(Self.spoken(grade, hidden: hidden, note: note))
        .accessibilityAddTraits(hidden || opens ? .isButton : [])
        .accessibilityAction { if hidden { onReveal() } else { onOpen?() } }
        .accessibilityIdentifier("newGradeRow")
    }

    /// hidden: no value, but what the row shows of it. Revealed: also what it did to the average.
    static func spoken(_ g: Grade, hidden: Bool, note: RevealNote? = nil) -> String {
        [hidden ? "Új \(g.subject.name) jegy, rejtve" : "\(g.subject.name): \(g.said)", g.details.nilIfEmpty, hidden ? nil : note?.text].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A new grade's badge: a card with "?" on its face and the grade on its back, turned over by the reveal. Both are there all
/// along, in one place: the themes draw them in different shapes, which would else cross-fade beside each other.
struct TurningBadge: View, Animatable {
    let text: String, grade: Int?
    let size: CGFloat
    @Environment(\.theme) private var theme
    /// 0: the "?", 1: the grade.
    nonisolated var turn: Double
    nonisolated var animatableData: Double { get { turn } set { turn = newValue } }

    /// Which side shows at a moment of the turn, and its angle: edge-on in the middle, flat at both ends.
    nonisolated static func side(_ turn: Double) -> (back: Bool, angle: Double) { turn < 0.5 ? (false, 180 * turn) : (true, 180 * (turn - 1)) }

    var body: some View {
        let side = Self.side(turn)
        ZStack {
            BadgeSlot(content: .init(text: "?", grade: nil, size: size, kind: .hidden)).opacity(side.back ? 0 : 1)
            BadgeSlot(content: .init(text: text, grade: grade, size: size, kind: .grade)).opacity(side.back ? 1 : 0)
        }
        .rotation3DEffect(.degrees(side.angle), axis: (0, 1, 0), perspective: theme == .merleg ? 0.12 : 0.5)  // a square's edges would splay
    }
}
