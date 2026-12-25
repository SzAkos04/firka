import SwiftUI

// What the recap's pages share: colours, type, the counter and the way a page starts.

/// A page's background: white text reads anywhere on it (ColorTests), in light and dark mode alike.
enum RecapGradient: CaseIterable {
    case violet, ocean, ember, forest, night, berry, gold, steel, lime, coral, teal, plum, rose, ink

    private var pair: (UInt32, UInt32) {
        switch self {
        case .violet: (0x6D28D9, 0xBE185D)
        case .ocean: (0x1D4ED8, 0x0F766E)
        case .ember: (0xB91C1C, 0xB45309)
        case .forest: (0x166534, 0x0F766E)
        case .night: (0x1E1B4B, 0x6D28D9)
        case .berry: (0x9D174D, 0x5B21B6)
        case .gold: (0x92400E, 0xB91C1C)
        case .steel: (0x1E3A8A, 0x334155)
        case .lime: (0x3F6212, 0x166534)
        case .coral: (0xC2410C, 0xBE185D)
        case .teal: (0x155E75, 0x1D4ED8)
        case .plum: (0x701A75, 0x312E81)
        case .rose: (0xBE123C, 0x7E22CE)
        case .ink: (0x0F172A, 0x9D174D)
        }
    }
    var from: UInt32 { pair.0 }
    var to: UInt32 { pair.1 }
    var fill: LinearGradient {
        LinearGradient(colors: [Color(hex: from), Color(hex: to)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension RecapPage {
    var gradient: RecapGradient {
        switch self {
        case .intro: .night
        case .numbers: .violet
        case .guess: .ocean
        case .top: .rose
        case .streak: .ember
        case .comeback: .forest
        case .rhythm: .plum
        case .pressure: .coral
        case .duel: .teal
        case .missed: .steel
        case .nemesis: .ink
        case .reportCard: .berry
        case .persona: .gold
        case .summary: .lime
        }
    }
}

extension Font {
    /// The page's one huge number or word; give it `lineLimit` and `minimumScaleFactor`, subject names can be long.
    static let recapHero = Font.system(size: 96, weight: .black, design: .rounded)
    static let recapTitle = Font.system(.largeTitle, design: .rounded, weight: .heavy)
    static let recapBody = Font.system(.title3, design: .rounded, weight: .semibold)
}

/// A page's one switch, `on`: false before its turn, then true, so that `.animation(_:value: on)` moves things in; true
/// from the start for a still picture.
struct RecapStage<Content: View>: View {
    let motion: RecapMotion
    @ViewBuilder let content: (Bool) -> Content
    @State private var started = false

    var body: some View {
        content(motion == .still || started)
            .task(id: motion) { started = motion == .playing }  // after the first frame: there is something to move from
    }
}

/// A number counting up to `value`, in Hungarian ("4,06").
struct RecapCounter: View {
    let value: Double
    var decimals = 0
    let on: Bool

    var body: some View {
        Counting(value: on ? value : 0, decimals: decimals).animation(on ? .easeOut(duration: 1.4) : nil, value: on)
            .accessibilityElement()
            .accessibilityLabel(Counting.text(value, decimals))  // not the numbers on the way
    }

    private struct Counting: View, Animatable {
        nonisolated var value: Double
        let decimals: Int
        nonisolated var animatableData: Double { get { value } set { value = newValue } }
        static func text(_ v: Double, _ decimals: Int) -> String {
            decimals == 2 ? v.hu2 : v.formatted(.number.precision(.fractionLength(decimals)).locale(Locale(identifier: "hu_HU")))
        }
        var body: some View { Text(Self.text(value, decimals)).monospacedDigit() }
    }
}
