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
        #expect(contrast(.substituted, card, style) >= 4.5, "a substituted lesson's name")
        #expect(contrast(.liveCancelled, card, style) >= 4.5, "a cancelled lesson's \"elmarad\"")
    }

    @Test("grade badges: the number reads on its colour", arguments: [UIUserInterfaceStyle.light, .dark])
    func gradeBadges(_ style: UIUserInterfaceStyle) {
        for g in 1...5 { #expect(contrast(.onGrade(g), .grade(g), style) >= 4.5, "grade \(g)") }
    }

    @Test("#245 #247 on a school break's band: the day's number, and every theme's circle and outline", arguments: [UIUserInterfaceStyle.light, .dark])
    func breakBand(_ style: UIUserInterfaceStyle) {
        #expect(contrast(.primary, .breakBand, style) >= 4.5)
        #expect(contrast(.breakBand, Color(.secondarySystemGroupedBackground), style) >= 1.1, "seen on the card")
        for c in AppTheme.allCases.map(\.style.accent) { #expect(contrast(c, .breakBand, style) >= 3, "the outline of today") }
    }

    @Test("the login's button: its white text reads, and it stands out from every theme's ground", arguments: [UIUserInterfaceStyle.light, .dark])
    func loginButton(_ style: UIUserInterfaceStyle) {
        #expect(contrast(.white, .callToAction, style) >= 4.5)
        for t in AppTheme.allCases { #expect(contrast(.callToAction, t.style.background, style) >= 3, "\(t)") }
    }

    @Test("the recap's text reads on its whole ground and on its cards", arguments: [UIUserInterfaceStyle.light, .dark])
    func recapText(_ style: UIUserInterfaceStyle) {
        for ground in RecapLook.ground + [RecapLook.card] { for text in [RecapLook.fg, RecapLook.soft] { #expect(contrast(text, ground, style) >= 4.5) } }
        #expect(contrast(RecapLook.onGo, RecapLook.go, style) >= 4.5 && contrast(RecapLook.fg, RecapLook.rail, style) >= 4.5)
        for ground in RecapLook.ground { for mark in [RecapLook.line, RecapLook.fifth] { #expect(contrast(mark, ground, style) >= 3, "every mark counts a grade") } }
    }

    @Test("absence states read on the list and on the counters", arguments: [UIUserInterfaceStyle.light, .dark])
    func absenceStatesAndLessonChanges(_ style: UIUserInterfaceStyle) {
        for c in [Color.justified, .unjustified, .pending, .substituted, .cancelled] {
            #expect(contrast(c, Color(.systemBackground), style) >= 4.5)
            #expect(contrast(c, Color(.secondarySystemGroupedBackground), style) >= 4.5)
        }
    }

    @Test("the app's global accent is neutral: AccentColor (UIKit's and any untinted control's) is the label colour",
          arguments: [UIUserInterfaceStyle.light, .dark])
    func neutralGlobalAccent(_ style: UIUserInterfaceStyle) throws {
        let trait = UITraitCollection(userInterfaceStyle: style)
        let asset = try #require(UIColor(named: "AccentColor")).resolvedColor(with: trait)
        #expect(asset == UIColor.label.resolvedColor(with: trait), "a cancel button or toolbar item must not turn green")
    }

    @Test("Firka green keeps exactly its values, now that it isn't the asset", arguments: [UIUserInterfaceStyle.light, .dark])
    func firkaGreen(_ style: UIUserInterfaceStyle) {
        let want = Color(hex: style == .light ? 0x3A7A0C : 0xA7DC22)
        #expect(contrast(.firkaGreen, want, style) < 1.01, "the same green as before, in \(style == .light ? "light" : "dark")")
    }

    @Test("an absence state reads on its own capsule, which is the same in every theme", arguments: [UIUserInterfaceStyle.light, .dark])
    func absenceCapsule(_ style: UIUserInterfaceStyle) {
        let trait = UITraitCollection(userInterfaceStyle: style)
        /// `top` as it looks laid on `ground`.
        func over(_ top: Color, _ ground: Color) -> Color {
            var (r, g, b, a, x, y, z, w): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0, 0, 0, 0, 0)
            UIColor(top).resolvedColor(with: trait).getRed(&r, green: &g, blue: &b, alpha: &a)
            UIColor(ground).resolvedColor(with: trait).getRed(&x, green: &y, blue: &z, alpha: &w)
            return Color(red: r * a + x * (1 - a), green: g * a + y * (1 - a), blue: b * a + z * (1 - a))
        }
        for state in [Absence.State.excused, .unexcused, .pending] {
            #expect(contrast(state.color, over(state.capsule, Absence.State.capsuleGround), style) >= 4.5, "\(state)")
        }
    }
}
