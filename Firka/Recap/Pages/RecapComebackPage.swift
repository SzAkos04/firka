import SwiftUI

/// The subject that climbed most, as a mountain: its line climbs from the lowest point, and the number rides on its tip.
struct RecapComebackPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var spoken: String {
        guard let c = recap.comeback else { return "" }
        return "Az év fordítása: \(c.subject.name). Az átlagod a mélyponton \(c.from.hu2) volt, a végén \(c.to.hu2)."
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapBPage(spoken: "\(spoken) \(RecapCopy.line(.comeback, recap))", sides: 0) {
                if let c = recap.comeback {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Az év fordítása").font(.recapBody).padding(.horizontal, 24)
                        RecapBName(c.subject.name, size: 40).padding(.horizontal, 24)
                        RecapBClimb(line: c.line.count > 1 ? c.line : [c.from, c.to], on: on, t: on ? 1 : 0)
                            .animation(on ? .easeInOut(duration: 1.5).delay(0.15) : nil, value: on)
                        VStack(alignment: .leading, spacing: 18) {
                            Label("Mélypont: \(c.from.hu2)", systemImage: "arrow.up.left").labelStyle(RecapBAfter())
                            RecapBLine(.comeback, recap, on: on, after: 1.7)
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                    }
                    .multilineTextAlignment(.leading)
                }
            }
        }
    }
}

/// "Mélypont: 2,67" with its arrow in front, towards the line's first point above it.
private struct RecapBAfter: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.fontWeight(.black)
            configuration.title
        }
        .font(.system(.headline, design: .rounded, weight: .heavy))
    }
}

/// The number and the mountain under it, drawn as far as `t`, so that the two always agree.
private struct RecapBClimb: View, Animatable {
    let line: [Double]
    let on: Bool
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(RecapB.value(line, at: t).hu2).font(.system(size: 116, weight: .black, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 20).frame(height: 116)
            GeometryReader { geo in
                let all = RecapB.points(line, in: CGRect(x: 28, y: 62, width: max(geo.size.width - 28 - 66, 1), height: max(geo.size.height - 62 - 14, 1)))
                let drawn = RecapB.path(all, to: t)
                if let first = drawn.first, let tip = drawn.last {
                    // down past the frame: the ground under the page's last lines too
                    Path { p in
                        p.move(to: CGPoint(x: -400, y: first.y + 6))
                        p.addLine(to: CGPoint(x: 0, y: first.y + 6))
                        p.addLines(drawn)
                        p.addLine(to: CGPoint(x: tip.x + (geo.size.width + 400 - tip.x) * t, y: tip.y + 14))
                        p.addLine(to: CGPoint(x: tip.x + (geo.size.width + 400 - tip.x) * t, y: 3000))
                        p.addLine(to: CGPoint(x: -400, y: 3000))
                    }
                    .fill(.black.opacity(0.28))
                    Path { $0.addLines(drawn) }.stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                    RecapBFlag().frame(width: 40, height: 58)
                        .scaleEffect(on ? 1 : 0, anchor: .bottomLeading)
                        .animation(on ? .spring(duration: 0.45, bounce: 0.5).delay(1.55) : nil, value: on)
                        .position(x: tip.x + 18, y: tip.y - 29)
                    Circle().fill(.white).frame(width: 26, height: 26).position(tip)
                }
            }
            .frame(minHeight: 170, idealHeight: 170, maxHeight: .infinity)
        }
    }
}

private struct RecapBFlag: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Path { p in p.addLines([CGPoint(x: 4, y: 2), CGPoint(x: w, y: h * 0.24), CGPoint(x: 4, y: h * 0.48)]) }.fill(RecapB.yellow)
            Path { p in p.addLines([CGPoint(x: 2, y: 2), CGPoint(x: 2, y: h)]) }.stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
    }
}

// MARK: - What these five pages share

/// A page as tall as the screen, or one that scrolls when its text needs more. One element for VoiceOver.
struct RecapBPage<Content: View>: View {
    let spoken: String
    var sides: CGFloat = 20
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            page
            ScrollView { page }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private var page: some View {
        content().padding(.horizontal, sides).padding(.vertical, 8).frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
    }
}

/// The page's joke, once the rest has landed.
struct RecapBLine: View {
    let text: String, on: Bool, after: Double
    init(_ page: RecapPage, _ recap: YearRecap, on: Bool, after: Double) {
        (text, self.on, self.after) = (RecapCopy.line(page, recap), on, after)
    }
    var body: some View {
        Text(text).font(.recapBody).fixedSize(horizontal: false, vertical: true)
            .opacity(on ? 1 : 0).offset(y: on ? 0 : 14)
            .animation(on ? .easeOut(duration: 0.45).delay(after) : nil, value: on)
    }
}

/// A subject's name as large as it fits, never broken inside a word.
struct RecapBName: View {
    let name: String
    let width: Font.Width, design: Font.Design
    @ScaledMetric private var size: CGFloat
    init(_ name: String, size: CGFloat, width: Font.Width = .standard, design: Font.Design = .rounded) {
        (self.name, self.width, self.design) = (RecapB.lines(name), width, design)
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }
    var body: some View {
        Text(name).font(.system(size: size, weight: .black, design: design).width(width))
            .lineLimit(name.contains("\n") ? 2 : 1).minimumScaleFactor(0.2)
    }
}

/// The logic behind the drawings.
enum RecapB {
    static let ink = Color(hex: 0x1A1033), yellow = Color(hex: 0xFFD23F)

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

    /// The part of the arena the big tests take: half at a tie, more the more they won by.
    static func share(big: Double, small: Double) -> Double {
        let gap = (big - small).hundredths / 100
        return gap == 0 ? 0.5 : 0.5 + (gap < 0 ? -1 : 1) * (0.05 + 0.08 * min(abs(gap), 1))
    }

    /// `n` round holes (at most 400) scattered over `size`, each in a cell of its own so that none meets another.
    static func holes(_ n: Int, in size: CGSize) -> [CGRect] {
        let n = min(n, 400)
        guard n > 0, size.width > 0, size.height > 0 else { return [] }
        let cols = Int((Double(n) * size.width / size.height).squareRoot().rounded(.up)), rows = (n + cols - 1) / cols
        let cell = CGSize(width: size.width / Double(cols), height: size.height / Double(rows)), side = min(cell.width, cell.height, 76)
        func random(_ i: Int, _ salt: Double) -> Double { abs((sin(Double(i) * 12.9898 + salt) * 43758.5453).truncatingRemainder(dividingBy: 1)) }
        return (0..<n).map { i in
            let at = i * cols * rows / n, r = side * (0.24 + 0.2 * random(i, 1))
            let x = (Double(at % cols) + 0.5) * cell.width + (random(i, 2) - 0.5) * (cell.width - 2 * r) * 0.9
            let y = (Double(at / cols) + 0.5) * cell.height + (random(i, 3) - 0.5) * (cell.height - 2 * r) * 0.9
            return CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
        }
    }
}
