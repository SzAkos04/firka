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
    }

    @Test("grade badges: the number reads on its colour", arguments: [UIUserInterfaceStyle.light, .dark])
    func gradeBadges(_ style: UIUserInterfaceStyle) {
        for g in 1...5 { #expect(contrast(.onGrade(g), .grade(g), style) >= 4.5, "grade \(g)") }
    }

    @Test("#245 #247 on a school break's band: the day's number, and any accent's circle and outline", arguments: [UIUserInterfaceStyle.light, .dark])
    func breakBand(_ style: UIUserInterfaceStyle) {
        #expect(contrast(.primary, .breakBand, style) >= 4.5)
        #expect(contrast(.breakBand, Color(.secondarySystemGroupedBackground), style) >= 1.1, "seen on the card")
        for c in [Color.firkaGreen] + Self.picked.map({ AccentColor.color($0) }) { #expect(contrast(c, .breakBand, style) >= 3, "the outline of today") }
    }

    @Test("the recap's white text reads anywhere on every gradient", arguments: RecapGradient.allCases)
    func recapGradients(_ g: RecapGradient) {
        for i in 0...10 {
            let t = Double(i) / 10
            let mix = { (shift: UInt32) -> UInt32 in
                UInt32((Double((g.from >> shift) & 0xFF) * (1 - t) + Double((g.to >> shift) & 0xFF) * t).rounded()) << shift
            }
            #expect(contrast(.white, Color(hex: mix(16) | mix(8) | mix(0)), .light) >= 4.5, "\(g) at \(t)")
        }
    }

    @Test("absence states read on the list and on the counters", arguments: [UIUserInterfaceStyle.light, .dark])
    func absenceStatesAndLessonChanges(_ style: UIUserInterfaceStyle) {
        for c in [Color.justified, .unjustified, .pending, .substituted, .cancelled] {
            #expect(contrast(c, Color(.systemBackground), style) >= 4.5)
            #expect(contrast(c, Color(.secondarySystemGroupedBackground), style) >= 4.5)
        }
    }

    /// Colours a student might pick: too light, too dark, white, black, grey, and readable ones in between.
    static let picked: [UInt32] = [0xFFD60A, 0xFFFFFF, 0x000000, 0x808080, 0x1D2B64, 0xE0457B, 0x00FF00, 0x0A5FCC, 0x00727A,
                                   0x7440CC, 0xC0185C, 0xA94A00, 0xC4281C, 0x4A4A4F]

    @Test("#119 accents: Firka green and any picked colour read as text on the screen, and the screen's colour on them",
          arguments: [UIUserInterfaceStyle.light, .dark])
    func accents(_ style: UIUserInterfaceStyle) {
        for (name, c) in [("Firka green", Color.firkaGreen)] + Self.picked.map({ (String($0, radix: 16), AccentColor.color($0)) }) {
            for bg in [Color(.systemBackground), Color(.secondarySystemGroupedBackground), Color(.systemGroupedBackground)] {
                #expect(contrast(c, bg, style) >= 4.5, "\(name) in \(style == .light ? "light" : "dark") mode")
            }
        }
    }

    @Test("#119 a picked colour keeps its hue: only as much lighter or darker as it needs, a readable one as picked")
    func readableKeepsTheColour() {
        #expect(AccentColor.readable(0x0A5FCC, dark: false) == 0x0A5FCC, "blue reads on white as it is")
        #expect(AccentColor.readable(0x3A7A0C, dark: false) == 0x3A7A0C)
        func hue(_ rgb: UInt32) -> CGFloat {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(Color(hex: rgb)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return h
        }
        for rgb: UInt32 in [0xFFD60A, 0xE0457B, 0x1D2B64] {
            for dark in [false, true] { #expect(abs(hue(AccentColor.readable(rgb, dark: dark)) - hue(rgb)) < 0.03, "\(String(rgb, radix: 16))") }
        }
        #expect(AccentColor.readable(0xFFD60A, dark: false) != 0xFFD60A, "yellow is darkened on white")
        #expect(AccentColor.readable(0xFFD60A, dark: true) == 0xFFD60A, "and stays as picked on black")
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
}
