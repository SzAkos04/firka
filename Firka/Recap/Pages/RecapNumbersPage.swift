import SwiftUI

/// How many grades there were: a number that grows, stops as if that were all, and grows on, so that its size is felt.
struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        let growth = RecapGrowth(recap.gradeCount)
        RecapStage(motion: motion) { on in
            // its own element for VoiceOver: the title doesn't say the number
            RecapTold(story: RecapCopy.story(.numbers, recap), on: on, whole: false, saysAfter: recap.gradeCount > 0 ? 0.5 + growth.duration : 0.35) {
                if recap.gradeCount > 0 {
                    RecapGrowing(growth: growth, t: on ? growth.duration : 0)
                        .animation(on ? .linear(duration: growth.duration).delay(0.5) : nil, value: on)
                        .frame(minHeight: 190, idealHeight: 260, maxHeight: 400)
                        .accessibilityElement()
                        .accessibilityLabel(Self.spoken(recap))
                }
            }
        }
    }

    static func spoken(_ r: YearRecap) -> String { "\(r.gradeCount) jegy" }
}

/// The number's way up: where it is `t` seconds in, and what stands under it.
struct RecapGrowth: Equatable {
    let count: Int
    /// The round numbers it pretends to end at.
    let stops: [Int]
    private static let climb = 0.8, stand = 0.9, last = 1.4

    init(_ count: Int) {
        (self.count, stops) = (count, [5, 10, 25, 50, 100, 200, 400, 800].filter { Double($0) <= Double(count) * 0.75 }.suffix(3))
    }

    var duration: Double { Double(stops.count) * (Self.climb + Self.stand) + Self.last + 0.35 }  // with the last landing

    /// `landed`: seconds since it stopped; nil while it climbs.
    func at(_ t: Double) -> (value: Double, says: String?, landed: Double?) {
        var from = 0.0, t = max(t, 0)
        for (i, stop) in stops.enumerated() {
            if t < Self.climb { return (from + (Double(stop) - from) * Self.eased(t / Self.climb), nil, nil) }
            t -= Self.climb
            if t < Self.stand { return (Double(stop), ["Ennyi.", "Vagyis ennyi.", "Na jó, ennyi."][i], t) }
            t -= Self.stand
            from = Double(stop)
        }
        if t < Self.last - 0.001 { return (from + (Double(count) - from) * Self.eased(t / Self.last), nil, nil) }
        return (Double(count), stops.isEmpty ? nil : "Most már tényleg ennyi.", t - Self.last)
    }

    /// Slow, fast, slow: it comes to rest at each stop as if it were the end.
    private static func eased(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}

/// A disc as large as the number is, against the real one: its area, not its width.
private struct RecapGrowing: View, Animatable {
    let growth: RecapGrowth
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        let now = growth.at(t), size = (now.value / Double(growth.count)).squareRoot()
        VStack(spacing: 14) {
            GeometryReader { room in
                let full = min(room.size.width, room.size.height)
                ZStack {
                    Circle().fill(RecapLook.go)
                    VStack(spacing: 0) {
                        Text("\(Int(now.value))").font(.recap(full * 0.3)).tracking(-full * 0.012).lineLimit(1).minimumScaleFactor(0.5)
                        Text("jegy").font(.system(size: full * 0.09, weight: .semibold))
                    }
                    .padding(.horizontal, full * 0.08)
                    .foregroundStyle(RecapLook.onGo)
                }
                .frame(width: full, height: full)
                .scaleEffect(size * bump(now.landed))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(now.says ?? " ").font(.system(.title3, weight: .bold)).foregroundStyle(RecapLook.fg)
                .opacity(min((now.landed ?? 0) / 0.15, 1))
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// A short swell on landing.
    private func bump(_ landed: Double?) -> Double {
        guard let landed, landed < 0.3 else { return 1 }
        return 1 + 0.05 * sin(landed / 0.3 * .pi)
    }
}
