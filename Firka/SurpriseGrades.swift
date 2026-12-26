import SwiftUI
import UIKit

// New grades wait behind a "?" on top of Home and Jegyek; a tap reveals one and shows what it did to the subject's
// average.

struct NewGradesSection: View {
    @Environment(AppStore.self) private var store
    @State private var expanded = false
    @State private var revealingAll = false
    @Environment(\.theme) private var theme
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
                    SectionTitle(hidden == 0 ? "Új jegyek" : "\(hidden) új jegy")
                    Spacer()
                    if hidden > 1 {
                        Button("Mind felfedése") { revealAll() }
                            .accentAction()
                            .disabled(revealingAll)  // a second tap doesn't start another run over this one
                            .font(.subheadline).fontWeight(theme == .plakat ? .bold : nil)
                            .textCase(nil)
                            .padding(.trailing, -theme.style.titleOut)
                    }
                }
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
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var good: Bool { (grade.level ?? 0) >= 4 }

    var body: some View {
        let large = typeSize.isAccessibilitySize
        // hidden: neutral "?" so neither the number nor the color gives it away
        let badge = BadgeSlot(content: .init(text: hidden ? "?" : grade.display, grade: hidden ? nil : grade.level, size: 42, kind: hidden ? .hidden : .grade))
            .accessibilityHidden(hidden)
            // a short pop when revealed, bigger for good grades; none with Reduce Motion
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? false : hidden) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(good ? 1.18 : 1.05, duration: 0.12)
                    SpringKeyframe(1.0, duration: 0.3)
                }
            }
        let words = VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(grade.subject.name).fontWeight(large ? .medium : theme.style.name)  // the wider would break at the largest text
                if !hidden && good {
                    Image(systemName: "sparkle")
                        .font(.footnote)
                        .foregroundStyle(Color.accent)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            if !grade.details.isEmpty { Text(grade.details).font(.subheadline).foregroundStyle(.second).lineLimit(large ? nil : 1) }
            if !hidden, let note {
                Text(note.text)
                    .font(.caption)
                    .foregroundStyle(note.good ? Color.firkaGreen : .secondary)  // "better": Firka green, whatever the accent
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        let action = Text("Felfedés").font(.subheadline).fontWeight(theme == .plakat ? .semibold : nil).foregroundStyle(.second)
        let opens = !hidden && onOpen != nil
        HStack(spacing: 12) {
            if large {
                // as in a grade's row: the name gets the row's width, the action goes by the badge
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) { badge; if hidden { action } }
                    words
                }
            } else {
                HStack(spacing: 12) { badge; words; if hidden { action } }
            }
            if opens { Disclosure() }
        }
        .contentShape(Rectangle())
        .onTapGesture { if hidden { onReveal() } else { onOpen?() } }
        .accessibilityElement(children: hidden ? .ignore : .combine)
        // hidden: no value said; flipped: the subject and the grade (an empty label here read out nothing)
        .accessibilityLabel(Self.spoken(grade, hidden: hidden))
        .accessibilityAddTraits(hidden || opens ? .isButton : [])
        .accessibilityAction { if hidden { onReveal() } else { onOpen?() } }
        .accessibilityIdentifier("newGradeRow")
    }

    /// hidden: no value, but what the row shows of it.
    static func spoken(_ g: Grade, hidden: Bool) -> String {
        [hidden ? "Új \(g.subject.name) jegy, rejtve" : "\(g.subject.name): \(g.display)", g.details.nilIfEmpty].compactMap { $0 }.joined(separator: ", ")
    }
}
