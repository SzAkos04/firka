import SwiftUI

/// Személyre szabás › Téma.
struct ThemePicker: View {
    var body: some View {
        ScrollView { ThemeGrid().padding(20) }
            .themedPage()
            .navigationTitle("Téma")
    }
}

/// Each theme as it looks, a small lesson card and row drawn by the theme itself; a tap picks it. The tutorial's first page too.
struct ThemeGrid: View {
    @Environment(\.dynamicTypeSize) private var type

    /// The whole screen fades into the new look at once. Animated as a change of the views, it would be a cut here, and the
    /// other tabs would go through it at their next visit.
    private func pick(_ t: AppTheme) {
        let window = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let window, t != Personalization.shared.theme else { return }
        UIView.transition(with: window, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            Personalization.shared.theme = t
            window.layoutIfNeeded()
        }
    }

    var body: some View {
        let p = Personalization.shared
        // two side by side; under each other at the largest text, where the names need the width
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: type.isAccessibilitySize ? 1 : 2), spacing: 20) {
            ForEach(AppTheme.allCases) { t in
                let on = p.theme == t
                Button { pick(t) } label: {
                    VStack(spacing: 8) {
                        ThemePreview(theme: t)
                            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(on ? Color.accent : .primary.opacity(0.15), lineWidth: on ? 3 : 1) }
                        HStack(spacing: 6) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.accent : .secondary)
                            Text(t.title).fontWeight(.semibold)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("theme-\(t.rawValue)")
            }
        }
    }
}

/// Made-up lessons for the pictures of the app: 22 December 2026, 10:00 in Budapest.
enum SampleDay {
    static let now = Date(timeIntervalSince1970: 1_797_930_000)
    static let current = lesson(3, "Informatika", "121", -10), next = lesson(4, "Testnevelés", "128", 45), last = lesson(5, "Matematika", "135", 100)

    static func lesson(_ number: Int, _ name: String, _ room: String, _ from: Double, now: Date = now) -> Lesson {
        Lesson(id: name, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval((from + 45) * 60), name: name, number: number, teacher: "Kiss Dóra", room: room)
    }
}

/// The lesson card and two rows, small, with made-up lessons.
private struct ThemePreview: View {
    let theme: AppTheme
    private static let size = CGSize(width: 366, height: 400), scale = 0.45  // as wide as on a phone

    var body: some View {
        let s = theme.style, now = SampleDay.now, current = SampleDay.current, next = SampleDay.next
        let row = { (l: Lesson, active: Bool) in LessonRow(lesson: l, active: active).padding(.horizontal, s.fullRows ? 0 : 18).padding(.vertical, s.fullRows ? 0 : s.bare ? 7 : 11) }
        VStack(spacing: s.bare ? 6 : 14) {
            NowCard(card: .init(kind: .lesson, lesson: current, then: theme == .merleg ? nil : next), now: now)  // its beam takes all the room
                .padding(.horizontal, s.fullRows || s.bare ? 0 : 18).padding(.vertical, s.fullRows ? 0 : 10)  // a bare theme's card reaches over its row
                .background { NowGroundSlot() }.clipShape(RoundedRectangle(cornerRadius: s.bare ? 0 : 26))
            if theme != .merleg {
                VStack(spacing: 0) { row(current, true); row(next, false) }
                    .background { CardSlot() }.clipShape(RoundedRectangle(cornerRadius: 26))
            }
        }
        .padding(theme == .merleg ? 30 : 14)  // no card round its text: clear of the picture's round corners
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background { GroundSlot() }
        .environment(\.theme, theme)
        .environment(\.pictured, true)
        .dynamicTypeSize(.large)  // a picture: it doesn't grow with the text
        .scaledDown(from: Self.size, most: Self.scale)
        .frame(maxWidth: .infinity)
        .background(s.background)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

private extension View {
    /// A picture of this size at `most` of it, or as small as the width there is asks for: two side by side on a zoomed (320 pt) phone.
    func scaledDown(from size: CGSize, most: CGFloat) -> some View {
        Color.clear.frame(maxWidth: size.width * most).aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { g in scaleEffect(g.size.width / size.width, anchor: .topLeading) }
            }
    }
}
