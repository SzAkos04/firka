import SwiftUI

/// Személyre szabás › Téma: each theme as it looks, a small lesson card and row drawn by the theme itself.
struct ThemePicker: View {
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let p = Personalization.shared
        ScrollView {
            // two side by side; under each other at the largest text, where the names need the width
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: type.isAccessibilitySize ? 1 : 2), spacing: 20) {
                ForEach(AppTheme.allCases) { t in
                    let on = p.theme == t
                    Button { withAnimation(still ? nil : .snappy) { p.theme = t } } label: {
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
            .padding(20)
        }
        .themedPage()
        .navigationTitle("Téma")
    }
}

/// The lesson card and two rows, small, with made-up lessons.
private struct ThemePreview: View {
    let theme: AppTheme
    private static let size = CGSize(width: 366, height: 400), scale = 0.45  // as wide as on a phone

    var body: some View {
        let s = theme.style, now = Date(timeIntervalSince1970: 1_797_930_000)  // 22 December 2026, 10:00 in Budapest
        let lesson = { (number: Int, name: String, room: String, from: Double) in
            Lesson(id: name, start: now.addingTimeInterval(from * 60), end: now.addingTimeInterval((from + 45) * 60), name: name, number: number, teacher: "Kiss Dóra", room: room)
        }
        let current = lesson(3, "Informatika", "121", -10), next = lesson(4, "Testnevelés", "128", 45)
        let row = { (l: Lesson, active: Bool) in LessonRow(lesson: l, active: active).padding(.horizontal, s.fullRows ? 0 : 18).padding(.vertical, s.fullRows ? 0 : s.bare ? 7 : 11) }
        VStack(spacing: s.bare ? 6 : 14) {
            NowCard(card: .init(kind: .lesson, lesson: current, then: next), now: now)
                .padding(.horizontal, s.fullRows || s.bare ? 0 : 18).padding(.vertical, s.fullRows ? 0 : 10)  // a bare theme's card reaches over its row
                .background { NowGroundSlot() }.clipShape(RoundedRectangle(cornerRadius: s.bare ? 0 : 26))
            VStack(spacing: 0) { row(current, true); row(next, false) }
                .background { CardSlot() }.clipShape(RoundedRectangle(cornerRadius: 26))
        }
        .padding(14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .fontDesign(s.face == .rounded ? .rounded : nil)
        .background { GroundSlot() }
        .environment(\.theme, theme)
        .environment(\.posterTop, nil)
        .dynamicTypeSize(.large)  // a picture: it doesn't grow with the text
        .scaleEffect(Self.scale)
        .frame(width: Self.size.width * Self.scale, height: Self.size.height * Self.scale)
        .frame(maxWidth: .infinity)
        .background(s.background)
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}
