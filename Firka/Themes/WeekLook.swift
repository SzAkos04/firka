import SwiftUI

// The whole week on one screen, upright and sideways, in each theme: the values its lessons, its hours and its days are
// drawn with (WeekLandscape.swift). The layout is the same in all of them.

/// A lesson in the week.
struct BlockLook {
    enum State: CaseIterable { case ahead, now, over, cancelled, substituted }

    var fill: Color, ink: Color
    /// Its room.
    var second: Color
    var radius: CGFloat = 12
    /// A line down its left edge.
    var edge: Color?
    /// How much of the lesson on now is over, from its top: over all its width, or in the edge.
    var passed: Color?
    /// Its name under the marker.
    var marked = false
}

/// The hours, the time now and today.
struct WeekLook {
    /// The lines of the hours; clear: the ground has its own.
    var line: Color
    var hour: UIFont.Weight
    /// The time now: its chip, what is written on it, and its line in today's column.
    var chip: Color, onChip: Color, now: Color
    /// Behind today's column.
    var today: Color?
    /// Ticks down the hours, five minutes each, those over in another colour.
    var ruler = false
}

extension AppTheme {
    func block(_ state: BlockLook.State) -> BlockLook {
        let s = style
        switch self {
        case .kihegyezve:
            let plain = BlockLook(fill: s.card, ink: .primary, second: s.second)
            switch state {
            case .ahead, .over: return plain
            case .now: return BlockLook(fill: s.hero, ink: s.onHero, second: s.onHero, passed: .black.opacity(0.22))
            case .cancelled: return BlockLook(fill: s.card, ink: .cancelled, second: .cancelled)
            case .substituted: return BlockLook(fill: s.chip, ink: s.onChip, second: s.onChip)
            }
        case .kockas:
            var look = BlockLook(fill: s.card, ink: Kockas.ink, second: s.second, radius: 5, edge: Kockas.margin)
            switch state {
            case .ahead, .over: break
            case .now: (look.passed, look.marked) = (Kockas.pen, true)
            case .cancelled: (look.fill, look.ink, look.second) = (Kockas.cancelledWash, .cancelled, .cancelled)
            case .substituted: (look.fill, look.ink, look.second) = (Kockas.changedWash, Kockas.changed, Kockas.changed)
            }
            return look
        case .plakat:
            switch state {
            case .ahead, .over: return BlockLook(fill: s.card, ink: s.ink ?? .primary, second: s.second, radius: 14)
            case .now: return BlockLook(fill: Plakat.yellow, ink: Plakat.onYellow, second: Plakat.secondOnYellow, radius: 14, passed: Color(hex: 0xF2BE1C))
            case .cancelled: return BlockLook(fill: Color(light: 0xE9EBE4, dark: 0x2B2D28), ink: .cancelled, second: .cancelled, radius: 14)
            case .substituted: return BlockLook(fill: s.chip, ink: s.onChip, second: s.onChip, radius: 14)
            }
        case .negyvenot:
            switch state {
            case .ahead: return BlockLook(fill: s.card, ink: .primary, second: s.second)
            case .now: return BlockLook(fill: s.hero, ink: Negyvenot.live, second: Negyvenot.quiet, edge: Negyvenot.out, passed: Negyvenot.live)
            // the ground itself: the line of the time now goes under it, not through its name
            case .over: return BlockLook(fill: s.background, ink: s.second, second: s.second)
            case .cancelled: return BlockLook(fill: s.background, ink: .cancelled, second: .cancelled)
            case .substituted: return BlockLook(fill: s.card, ink: Negyvenot.substitute, second: Negyvenot.substitute)
            }
        case .merleg:
            switch state {
            case .ahead: return BlockLook(fill: s.card, ink: Merleg.ink, second: s.second, radius: 0)
            case .now: return BlockLook(fill: Merleg.ink, ink: Merleg.onInk, second: Merleg.onInk, radius: 0)
            case .over: return BlockLook(fill: s.background, ink: s.second, second: s.second, radius: 0)
            case .cancelled: return BlockLook(fill: s.background, ink: .cancelled, second: .cancelled, radius: 0)
            case .substituted: return BlockLook(fill: s.card, ink: Merleg.substitute, second: Merleg.substitute, radius: 0)
            }
        }
    }

    var week: WeekLook {
        let s = style
        return switch self {
        case .kihegyezve: WeekLook(line: Color(.separator), hour: .semibold, chip: s.accent, onChip: Color(.systemBackground), now: s.accent, today: s.accent.opacity(0.1))
        case .kockas: WeekLook(line: .clear, hour: .medium, chip: Kockas.marker, onChip: Kockas.onMarker, now: Kockas.pen)
        case .plakat: WeekLook(line: s.tile, hour: .bold, chip: Plakat.yellow, onChip: Plakat.onYellow, now: Plakat.yellow)
        case .negyvenot: WeekLook(line: .clear, hour: .medium, chip: s.hero, onChip: Negyvenot.live, now: s.accent, ruler: true)
        case .merleg: WeekLook(line: Color(.separator), hour: .bold, chip: Merleg.ink, onChip: Merleg.onInk, now: Merleg.ink)
        }
    }
}

/// A day over its column sideways, where there is only a line for it: today with the theme's own mark. Upright it is the
/// week strip's (`DaySlot`).
struct WeekDayLine: View {
    let day: Date
    let today: Bool
    /// A weekend day with lessons.
    let working: Bool
    @ScaledMetric(relativeTo: .subheadline) private var dot = 28.0
    @Environment(\.theme) private var theme

    var body: some View {
        let s = theme.style, second = s.onStrip ?? s.second
        let letter = Text(day.dayLetter).font(.caption.weight(s.onStrip == nil ? .regular : .semibold)).foregroundStyle(second).lineLimit(1).fixedSize()
        let label = Text("munkanap").font(.caption2).foregroundStyle(second).lineLimit(1).fixedSize()
        // large text in a narrow column: the letter, then "munkanap" give way; the date always shows
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { letter; number; if working { label } }
            HStack(spacing: 5) { letter; number }
            number
        }
        .padding(.vertical, 4)
    }

    private var number: some View {
        let s = theme.style
        let text = Text(day.hu("d")).themeFont(16, today ? .heavy : .semibold, as: .subheadline).monospacedDigit().lineLimit(1).fixedSize()
        return Group {
            switch theme {
            case .kihegyezve: text.foregroundStyle(today ? Color(.systemBackground) : .primary)
            case .kockas: if today { text.marked(reach: 7) } else { text.foregroundStyle(Kockas.ink) }
            case .plakat: text.foregroundStyle(today ? Plakat.onYellow : .white)
            case .negyvenot: text.foregroundStyle(today ? Negyvenot.live : .primary)
            case .merleg: text.foregroundStyle(today ? Merleg.onInk : Merleg.ink)
            }
        }
        .frame(minWidth: dot, minHeight: dot)  // grows with the digits: they stay inside today's mark
        .background {
            if today {
                switch theme {
                case .kihegyezve: Circle().fill(s.accent)
                case .kockas: EmptyView()
                case .plakat: RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Plakat.yellow).rotationEffect(.degrees(-3))
                case .negyvenot: RoundedRectangle(cornerRadius: 9).fill(s.hero)
                case .merleg: Merleg.ink
                }
            }
        }
    }
}
