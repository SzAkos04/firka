import SwiftUI

// What the recap's pages share: colours, type, how a page tells its story, and the parts several of them draw.

/// The story's colours: Firka's lime with a forest green, on a light page or, in dark mode, on the forest green itself.
enum RecapLook {
    static let fg = Color(light: 0x10261A, dark: 0xFFFFFF)
    static let soft = Color(light: 0x4F6153, dark: 0xC6D6C4)
    static let card = Color(light: 0xFFFFFF, dark: 0x21432F)
    /// Thin lines, empty bars, what isn't the point of a chart.
    static let rail = Color(light: 0xE1EACF, dark: 0x3A5747)
    static let dim = Color(light: 0xB9C6A8, dark: 0x5B7466)
    /// The button that goes on.
    static let go = Color(hex: 0xA7DC22), onGo = Color(hex: 0x10261A)
    /// What is drawn on the page itself: a chart's line; tally marks, the fifth in its own colour.
    static let line = Color(light: 0x14492F, dark: 0xEAF5DC), fifth = Color(light: 0x5A9A0C, dark: 0xA7DC22)
    /// The ground from top to bottom.
    static let ground = [Color(light: 0xF0F8DC, dark: 0x14492F), Color(light: 0xF8FBEF, dark: 0x0C2E1E), Color(light: 0xFCFDF8, dark: 0x081A12)]
}

struct RecapGround: View {
    var body: some View { LinearGradient(colors: RecapLook.ground, startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
}

extension Font {
    /// Firka's wide type.
    static func recap(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font { .system(size: size, weight: weight).width(.expanded) }
    static func recap(_ style: Font.TextStyle, _ weight: Font.Weight = .heavy) -> Font { .system(style, weight: weight).width(.expanded) }
}

extension View {
    /// `Font.recap(size)` that grows with the text size (a picture's text size is fixed): beside words that do.
    func recapFont(_ size: CGFloat) -> some View { modifier(RecapGrownFont(size: size)) }
}

private struct RecapGrownFont: ViewModifier {
    let size: CGFloat
    @ScaledMetric(relativeTo: .title) private var scale = 1.0
    func body(content: Content) -> some View { content.font(.recap(size * max(scale, 1))) }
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
    var after = 0.0

    var body: some View {
        Counting(value: on ? value : 0, decimals: decimals).enters(on, after: after, .easeOut(duration: 1.4))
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

extension EnvironmentValues {
    /// The page is drawn for a small phone: its picture takes less room.
    @Entry var recapSmall = false
}

/// A page: it tells its story on top, sentence after sentence, over the picture that goes with it. As tall as the screen, or it
/// scrolls when its text needs more. `whole`: one element for VoiceOver; else the picture has something to tap.
struct RecapTold<Picture: View>: View {
    let story: RecapStory
    let on: Bool
    var whole = true
    /// What the picture shows beyond the words, read out after them (`RecapCopy.pictured`).
    var pictured = ""
    /// For a page whose story changes: the new words come in as at a page's start, in place of the old ones.
    var changes: RecapMotion?
    /// When the sentences begin: later where the picture has something to tell first.
    var saysAfter = 0.35
    @ViewBuilder let picture: Picture

    var body: some View {
        ViewThatFits(in: .vertical) {
            sheet(small: false)
            sheet(small: true)
            ScrollView { sheet(small: true) }.scrollBounceBehavior(.basedOnSize)
        }
    }

    /// `small`: a small phone's.
    private func sheet(small: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let changes {
                    RecapStage(motion: changes) { RecapWords(story: story, on: on && $0, small: small, after: saysAfter) }
                        .id(story).transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.15))))
                } else {
                    RecapWords(story: story, on: on, small: small, after: saysAfter)
                }
            }
            Spacer(minLength: small ? 12 : 18)
            picture.environment(\.recapSmall, small).frame(maxWidth: .infinity)
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 24).padding(.vertical, 8).frame(maxWidth: 560, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)  // a line stays easy to read on an open iPhone Duo
        .dynamicTypeSize(...DynamicTypeSize.accessibility4)  // at the largest a long word is wider than the phone
        .accessibilityElement(children: whole ? .ignore : .contain)
        .accessibilityLabel(whole ? [story.spoken, pictured].filter { !$0.isEmpty }.joined(separator: " ") : "")
    }
}

/// A page's title and its sentences, one after the other.
private struct RecapWords: View {
    let story: RecapStory
    let on: Bool, small: Bool, after: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 8 : 12) {
            Text(story.title).font(.recap(small ? .title2 : .title)).tracking(-0.6).lineLimit(typeSize > .large ? nil : 4).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // wide type: a long word would break
                .opacity(on ? 1 : 0).offset(y: on ? 0 : 20).enters(on, after: 0.05)
            RecapSays(says: story.says, style: small ? .callout : .title3, t: on ? Double(story.says.count) : 0)
                .animation(on ? .linear(duration: 0.75 * Double(story.says.count)).delay(after) : nil, value: on)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(story.spoken)
    }
}

/// The sentences as one text; `t`: how many of them are there yet, the next one fading in.
struct RecapSays: View, Animatable {
    let says: [String]
    var style = Font.TextStyle.title3
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }

    private var text: AttributedString {
        var all = AttributedString()
        for (i, s) in says.enumerated() {
            let shown = min(max(t - Double(i), 0), 1)
            for (n, part) in s.components(separatedBy: "**").enumerated() where !part.isEmpty {
                var run = AttributedString(part)
                let strong = n % 2 == 1
                run.foregroundColor = (strong ? RecapLook.fg : RecapLook.soft).opacity(shown)
                run.font = .system(style, weight: strong ? .bold : .medium)
                all += run
            }
            if i < says.count - 1 { all += AttributedString(" ") }
        }
        return all
    }
}

extension View {
    /// Moves to its place `after` seconds once `on`; back at once.
    func enters(_ on: Bool, after: Double, _ animation: Animation = .snappy(duration: 0.5)) -> some View {
        self.animation(on ? animation.delay(after) : nil, value: on)
    }
    /// Comes up from a little lower, as one piece: what moves inside it by itself (a bar, a number) stays in its place in it.
    func rises(_ on: Bool, after: Double) -> some View { geometryGroup().opacity(on ? 1 : 0).offset(y: on ? 0 : 26).enters(on, after: after) }
}

/// A grade on its own light colour, whichever mode the phone is in; as large as its frame.
struct RecapGradeTile: View {
    let grade: Int
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.42, style: .continuous).fill(Color.grade(grade))
            .overlay { Text("\(grade)").font(.recap(size)).foregroundStyle(Color.onGrade(grade)) }
            .environment(\.colorScheme, .light)
    }
}

/// An average or a final grade on its grade's colour. `grade` nil: a text one, on grey.
struct RecapPill: View {
    let text: String, grade: Int?
    var size: CGFloat = 17

    var body: some View {
        Text(text).font(.recap(size)).tracking(-0.3).lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(grade.map { Color.onGrade($0) } ?? RecapLook.fg)
            .padding(.horizontal, size * 0.55).padding(.vertical, size * 0.3)
            .background(grade.map { Color.grade($0) } ?? RecapLook.rail, in: .rect(cornerRadius: size * 0.6, style: .continuous))
            .environment(\.colorScheme, grade == nil ? scheme : .light)
    }
    @Environment(\.colorScheme) private var scheme
}

/// Columns with their numbers on top, each growing to its share of the largest.
struct RecapColumns: View {
    struct Column { var label: String; var count: Int; var grade: Int? }
    let columns: [Column]
    let on: Bool
    var after = 0.3

    var body: some View {
        let most = max(columns.map(\.count).max() ?? 0, 1)
        GeometryReader { room in
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, c in
                    VStack(spacing: 7) {
                        Text("\(c.count)").font(.recap(20)).foregroundStyle(RecapLook.fg).lineLimit(1).minimumScaleFactor(0.5)
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(c.grade.map { Color.grade($0) } ?? RecapLook.dim)
                            .environment(\.colorScheme, c.grade == nil ? scheme : .light)
                            .frame(height: 10 + max(room.size.height - 66, 0) * (on ? Double(c.count) / Double(most) : 0))
                        Text(c.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(RecapLook.soft).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .enters(on, after: after, .easeOut(duration: 1))
    }
    @Environment(\.colorScheme) private var scheme
}

/// A raised part of a page.
struct RecapCardGround: ViewModifier {
    func body(content: Content) -> some View {
        content.background(RecapLook.card, in: .rect(cornerRadius: 28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(RecapLook.rail.opacity(0.7), lineWidth: 1) }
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

/// The logic behind the comeback's line.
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


    /// The points passed by `t`, and the tip.
    static func path(_ points: [CGPoint], to t: Double) -> [CGPoint] {
        guard points.count > 1 else { return points }
        let (i, rest) = place(t, points.count), a = points[i], b = points[i + 1]
        if rest == 0 { return Array(points[...i]) }
        return points[...i] + [rest == 1 ? b : CGPoint(x: a.x + (b.x - a.x) * rest, y: a.y + (b.y - a.y) * rest)]
    }

}
