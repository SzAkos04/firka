import SwiftUI
import Testing
@testable import Firka

/// Our own colour pairs, measured in light and dark mode: a colour tuned on one background vanishes on the other
/// (the Live Activity can't be reached by UI tests, so this is its only check).
@Suite("Colours in light and dark mode")
struct ColorTests {
    /// WCAG contrast ratio of two colours as they look in `style`.
    func contrast(_ a: Color, _ b: Color, _ style: UIUserInterfaceStyle) -> Double {
        func luminance(_ c: Color) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, al: CGFloat = 0
            UIColor(c).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &bl, alpha: &al)
            let lin = { (v: CGFloat) -> Double in let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(bl)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test("Live Activity: green labels and bar tracks are readable", arguments: [UIUserInterfaceStyle.light, .dark])
    func liveActivity(_ style: UIUserInterfaceStyle) {
        let card = Color.liveCard(light: style == .light)
        #expect(contrast(.liveAccent, card, style) >= 4.5, "MOST / SZÜNET text")
        #expect(contrast(.liveTrack, card, style) >= 1.5, "an empty bar must not melt into the card")
        #expect(contrast(.liveSubstituted, card, style) >= 4.5, "a substituted lesson's name")
    }

    /// `top` at `alpha` over `bottom`, as drawn (also for colours with their own alpha, like the secondary label).
    func over(_ top: Color, _ alpha: Double, _ bottom: Color, _ style: UIUserInterfaceStyle) -> Color {
        func rgba(_ c: Color) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(c).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b, a]
        }
        let a = rgba(top), b = rgba(bottom), k = alpha * a[3]
        return Color(red: a[0] * k + b[0] * (1 - k), green: a[1] * k + b[1] * (1 - k), blue: a[2] * k + b[2] * (1 - k))
    }

    @Test("time grid: a block's text reads on its tint", arguments: [UIUserInterfaceStyle.light, .dark])
    func timelineBlocks(_ style: UIUserInterfaceStyle) {
        let day = budapest(2026, 12, 7)
        for l in [lesson("a", day: day, from: 480), lesson("s", day: day, from: 480, substitute: "Fekete Lili"),
                  lesson("c", day: day, from: 480, cancelled: true)] {
            let block = over(DayTimeline.tint(l), DayTimeline.tintOpacity, Color(.secondarySystemGroupedBackground), style)
            #expect(contrast(DayTimeline.titleColour(l), block, style) >= 4.5, "\(l.id): the subject")
            #expect(contrast(over(DayTimeline.detailColour, 1, block, style), block, style) >= 4.5, "\(l.id): time and room")
        }
        let pill = over(DayTimeline.pillFill, 1, Color(.secondarySystemGroupedBackground), style)
        #expect(contrast(over(DayTimeline.detailColour, 1, pill, style), pill, style) >= 4.5, "the free-time pill")
    }

    @Test("grade badges: the number reads on its colour", arguments: [UIUserInterfaceStyle.light, .dark])
    func gradeBadges(_ style: UIUserInterfaceStyle) {
        for g in 1...5 { #expect(contrast(.onGrade(g), .grade(g), style) >= 4.5, "grade \(g)") }
    }

    @Test("absence states read on the list and on the counters", arguments: [UIUserInterfaceStyle.light, .dark])
    func absenceStatesAndLessonChanges(_ style: UIUserInterfaceStyle) {
        for c in [Color.justified, .unjustified, .pending, .substituted, .cancelled] {
            #expect(contrast(c, Color(.systemBackground), style) >= 4.5)
            #expect(contrast(c, Color(.secondarySystemGroupedBackground), style) >= 4.5)
        }
    }
}
