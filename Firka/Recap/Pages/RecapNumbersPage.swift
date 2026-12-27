import SwiftUI

/// How many grades there were: a number that grows with a tally mark for each, stops as if that were all, and grows on, so that its size is felt.
struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let growth = RecapGrowth(recap.gradeCount)
        RecapStage(motion: motion) { on in
            // its own element for VoiceOver: the title doesn't say the number
            RecapTold(story: RecapCopy.story(.numbers, recap), on: on, whole: false, saysAfter: Self.saysAfter(recap.gradeCount, large: typeSize.isAccessibilitySize)) {
                if recap.gradeCount > 0 {
                    RecapGrowing(growth: growth, t: on ? growth.duration : 0)
                        .animation(on ? .linear(duration: growth.duration).delay(0.5) : nil, value: on)
                        .frame(minHeight: 240, idealHeight: 300, maxHeight: 460)
                        .accessibilityElement()
                        .accessibilityLabel(Self.spoken(recap))
                }
            }
        }
    }

    /// The sentences come when the number has stopped; `large`: at once, as the number is under them, off the screen.
    static func saysAfter(_ count: Int, large: Bool) -> Double { count > 0 && !large ? 0.5 + RecapGrowth(count).duration : 0.35 }

    static func spoken(_ r: YearRecap) -> String { "\(r.gradeCount) jegy" }
}

/// The number's way up. It says nothing at its stops: standing still is enough to be believed.
struct RecapGrowth: Equatable {
    let count: Int
    /// The round numbers it pretends to end at.
    let stops: [Int]
    private static let climb = 0.8, stand = 0.9, last = 1.4

    init(_ count: Int) {
        (self.count, stops) = (count, [5, 10, 25, 50, 100, 200, 400, 800].filter { Double($0) <= Double(count) * 0.75 }.suffix(3))
    }

    var duration: Double { Double(stops.count) * (Self.climb + Self.stand) + Self.last + 0.35 }  // with the last landing

    /// Where it is `t` seconds in; `landed`: seconds since it stopped, nil while it climbs.
    func at(_ t: Double) -> (value: Double, landed: Double?) {
        var from = 0.0, t = max(t, 0)
        for stop in stops {
            if t < Self.climb { return (from + (Double(stop) - from) * Self.eased(t / Self.climb), nil) }
            t -= Self.climb
            if t < Self.stand { return (Double(stop), t) }
            t -= Self.stand
            from = Double(stop)
        }
        if t < Self.last - 0.001 { return (from + (Double(count) - from) * Self.eased(t / Self.last), nil) }
        return (Double(count), t - Self.last)
    }

    /// Slow, fast, slow: it comes to rest at each stop as if it were the end.
    private static func eased(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}

/// The marks of a hand counting grades: which there are, and the line of each. A little different every time, always the same.
enum RecapTally {
    /// `bundle`: the five it is in; `across`: the fifth, over the other four; `drawn`: how much of it the pen has done.
    struct Mark: Equatable { var bundle: Int; var across: Bool; var drawn: Double }

    static func marks(_ value: Double) -> [Mark] {
        (0..<Int(value.rounded(.up))).map { Mark(bundle: $0 / 5, across: $0 % 5 == 4, drawn: min(value - Double($0), 1)) }
    }

    /// Mark `i` in its bundle's square.
    static func path(_ i: Int, drawn: Double, side: Double) -> Path {
        /// -1…1, by the mark alone.
        func hand(_ salt: Int) -> Double { sin(Double(i * 37 + salt * 101) * 12.9898) }
        let from, to: CGPoint
        if i % 5 == 4 {
            (from, to) = (CGPoint(x: 0.08, y: 0.68 + 0.04 * hand(1)), CGPoint(x: 0.88, y: 0.3 + 0.05 * hand(2)))
        } else {
            let x = 0.2 + 0.18 * Double(i % 5)
            (from, to) = (CGPoint(x: x + 0.025 * hand(1), y: 0.14 + 0.03 * hand(2)), CGPoint(x: x - 0.02 + 0.025 * hand(3), y: 0.84 + 0.04 * hand(4)))
        }
        let end = CGPoint(x: from.x + (to.x - from.x) * drawn, y: from.y + (to.y - from.y) * drawn)
        let middle = CGPoint(x: (from.x + end.x) / 2 + 0.025 * hand(5) * drawn, y: (from.y + end.y) / 2 + 0.02 * hand(6) * drawn)
        return Path { $0.move(to: from); $0.addQuadCurve(to: end, control: middle) }.applying(.init(scaleX: side, y: side))
    }
}

/// The number on its way, and a tally mark for each grade.
private struct RecapGrowing: View, Animatable {
    let growth: RecapGrowth
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }
    @Environment(\.recapSmall) private var small

    var body: some View {
        let now = growth.at(t)
        VStack(alignment: .leading, spacing: small ? 8 : 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(Int(now.value))").font(.recap(small ? 60 : 88)).tracking(-2.5).lineLimit(1).minimumScaleFactor(0.5)
                    .scaleEffect(bump(now.landed), anchor: .bottomLeading)
                Text("jegy").font(.recap(small ? 20 : 26)).foregroundStyle(RecapLook.soft)
            }
            Canvas { context, size in
                let bundles = RecapGrid((growth.count + 4) / 5, in: size, largest: 74)
                for (i, mark) in RecapTally.marks(now.value).enumerated() {
                    var pen = context
                    pen.translateBy(x: Double(mark.bundle % bundles.columns) * bundles.side, y: Double(mark.bundle / bundles.columns) * bundles.side)
                    pen.stroke(RecapTally.path(i, drawn: mark.drawn, side: bundles.side), with: .color(mark.across ? RecapLook.fifth : RecapLook.line),
                               style: StrokeStyle(lineWidth: max(bundles.side * 0.075, 1), lineCap: .round))
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// A short swell on landing.
    private func bump(_ landed: Double?) -> Double {
        guard let landed, landed < 0.3 else { return 1 }
        return 1 + 0.06 * sin(landed / 0.3 * .pi)
    }
}
