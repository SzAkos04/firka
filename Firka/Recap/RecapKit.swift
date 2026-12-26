import SwiftUI

// What the recap's pages share: colours, type, the counter and the way a page starts.

/// A page's one flat colour, those of the poster theme's tabs and a red: white and `Plakat.yellow` read on each (ColorTests),
/// in light and dark mode alike.
enum RecapColor: UInt32, CaseIterable {
    case green = 0x0E5C38, blue = 0x2347D9, berry = 0xA3195B, navy = 0x1D1B4B, red = 0xA82A1B
    var fill: Color { Color(hex: rawValue) }
}

extension RecapPage {
    var color: RecapColor {
        switch self {
        case .intro, .top, .pressure, .summary: .green
        case .numbers, .streak, .duel, .persona: .navy
        case .guess, .comeback, .reportCard: .blue
        case .rhythm, .missed: .berry
        case .nemesis: .red
        }
    }
}

extension Font {
    /// The page's huge number or word; give a name `lineLimit` and `minimumScaleFactor`, it can be long.
    static func recapHero(_ size: CGFloat) -> Font { .system(size: size, weight: .black).width(.compressed) }
    static let recapTitle = Font.system(.title, weight: .heavy)
    static let recapBody = Font.system(.title3, weight: .semibold)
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

/// A page: what it tells, its joke under it. As tall as the screen, or it scrolls when its text needs more. One element for
/// VoiceOver.
struct RecapPoster<Content: View>: View {
    let spoken: String, line: String, on: Bool
    /// When the joke comes: after everything else has landed.
    let after: Double
    @ViewBuilder let content: Content

    var body: some View {
        RecapSheet {
            VStack(alignment: .leading, spacing: 0) {
                content
                RecapPunchline(text: line, on: on, after: after).padding(.top, 28)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(spoken) \(line)")
        }
    }
}

/// The content over the whole page; it scrolls only when it doesn't fit, as ImageRenderer draws no ScrollView.
struct RecapSheet<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            sheet
            ScrollView { sheet }.scrollBounceBehavior(.basedOnSize)
        }
    }
    private var sheet: some View {
        content.padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word ("következetes") is wider than the phone
    }
}

struct RecapPunchline: View {
    let text: String
    let on: Bool
    let after: Double

    var body: some View {
        Text(text).font(.recapBody).fixedSize(horizontal: false, vertical: true)
            .opacity(on ? 1 : 0).enters(on, after: after, .easeOut(duration: 0.4))
    }
}

/// A subject's name as large as it fits, never broken inside a word.
struct RecapName: View {
    let name: String
    @ScaledMetric private var size: CGFloat
    init(_ name: String, size: CGFloat, broken: Bool = true) {
        self.name = broken ? RecapB.lines(name) : name
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }
    var body: some View { Text(name).font(.recapHero(size)).setSolid().lineLimit(name.contains("\n") ? 2 : 1).minimumScaleFactor(0.2) }
}

/// One of Apple's own pictures, where a page has a character or a thing to show.
struct RecapEmoji: View {
    let emoji: String, size: CGFloat, on: Bool
    var body: some View {
        Text(emoji).font(.system(size: size)).scaleEffect(on ? 1 : 0.3, anchor: .leading).opacity(on ? 1 : 0).enters(on, after: 0.1)
    }
}

extension View {
    /// Two lines of a huge name close together: the font's own height leaves a gap between them.
    @ViewBuilder func setSolid() -> some View { if #available(iOS 26, *) { lineHeight(.multiple(factor: 0.98)) } else { self } }
    /// Moves to its place `after` seconds once `on`; back at once.
    func enters(_ on: Bool, after: Double, _ animation: Animation = .snappy(duration: 0.45)) -> some View {
        self.animation(on ? animation.delay(after) : nil, value: on)
    }
}

/// A grade on its own light colour, whichever mode the phone is in; as large as its frame.
struct RecapGradeTile: View {
    let grade: Int
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4).fill(Color.grade(grade))
            .overlay { Text("\(grade)").font(.system(size: size, weight: .black)).foregroundStyle(Color.onGrade(grade)) }
            .environment(\.colorScheme, .light)
    }
}

/// `count` equal squares in rows, as large as `room` allows.
struct RecapGrid: Equatable {
    let columns: Int
    let side: Double

    init(columns: Int, side: Double) { (self.columns, self.side) = (columns, side) }
    init(_ count: Int, in room: CGSize, largest: Double) {
        var best = RecapGrid(columns: 1, side: 0)
        for columns in 1...max(count, 1) {
            let rows = (count + columns - 1) / columns
            let side = min(largest, room.width / Double(columns), room.height / Double(max(rows, 1)))
            if side >= best.side, side > 0 { best = RecapGrid(columns: columns, side: side) }  // as large: the longer rows
        }
        self = best
    }
}

/// The logic behind the comeback's line and the long names.
enum RecapB {
    /// The line in `box`, lowest value at the bottom. A rise under 0,3 (the smallest comeback) stays a small one.
    static func points(_ line: [Double], in box: CGRect) -> [CGPoint] {
        guard let low = line.min(), let high = line.max() else { return [] }
        let span = max(high - low, 0.3), steps = max(line.count - 1, 1)
        return line.enumerated().map { i, v in
            CGPoint(x: box.minX + box.width * Double(i) / Double(steps), y: box.maxY - box.height * (v - low) / span)
        }
    }

    /// Where `t` (0…1) is among `count` points: the one before it, and how far towards the next.
    private static func place(_ t: Double, _ count: Int) -> (index: Int, rest: Double) {
        let at = min(max(t, 0), 1) * Double(count - 1), i = min(Int(at), max(count - 2, 0))
        return (i, at - Double(i))
    }

    static func value(_ line: [Double], at t: Double) -> Double {
        guard line.count > 1 else { return line.first ?? 0 }
        let (i, rest) = place(t, line.count)
        return rest == 1 ? line[i + 1] : line[i] + (line[i + 1] - line[i]) * rest
    }

    /// The points passed by `t`, and the tip.
    static func path(_ points: [CGPoint], to t: Double) -> [CGPoint] {
        guard points.count > 1 else { return points }
        let (i, rest) = place(t, points.count), a = points[i], b = points[i + 1]
        if rest == 0 { return Array(points[...i]) }
        return points[...i] + [rest == 1 ? b : CGPoint(x: a.x + (b.x - a.x) * rest, y: a.y + (b.y - a.y) * rest)]
    }

    /// A long name in two lines, broken at the space that leaves the shorter longest line.
    static func lines(_ name: String) -> String {
        guard name.count > 14 else { return name }
        let breaks = name.indices.filter { name[$0] == " " }
        guard let best = breaks.min(by: { longest(name, $0) < longest(name, $1) }) else { return name }
        return name[..<best] + "\n" + name[name.index(after: best)...]
    }
    private static func longest(_ name: String, _ i: String.Index) -> Int {
        max(name.distance(from: name.startIndex, to: i), name.distance(from: i, to: name.endIndex) - 1)
    }
}
