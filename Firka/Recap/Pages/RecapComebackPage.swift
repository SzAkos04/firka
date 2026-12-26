import SwiftUI

/// The subject that climbed most: its average's line from the lowest point, and the number that climbs with it.
struct RecapComebackPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var spoken: String {
        guard let c = recap.comeback else { return "" }
        return "Az év fordítása: \(c.subject.name). Az átlagod a mélyponton \(c.from.hu2) volt, a végén \(c.to.hu2)."
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: spoken, line: RecapCopy.line(.comeback, recap), on: on, after: 1.7) {
                if let c = recap.comeback {
                    Text("Az év fordítása").font(.recapTitle)
                    RecapName(c.subject.name, size: 68)
                    RecapClimb(line: c.line.count > 1 ? c.line : [c.from, c.to], t: on ? 1 : 0)
                        .animation(on ? .easeInOut(duration: 1.5).delay(0.15) : nil, value: on)
                    Text("Mélypont: \(c.from.hu2)").font(.recapBody).padding(.top, 10)
                }
            }
        }
    }
}

/// The number and the line under it, drawn as far as `t`, so that the two always agree.
private struct RecapClimb: View, Animatable {
    let line: [Double]
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(RecapB.value(line, at: t).hu2).font(.recapHero(170)).monospacedDigit().foregroundStyle(Plakat.yellow)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, -20)
            GeometryReader { geo in
                let drawn = RecapB.path(RecapB.points(line, in: CGRect(origin: .zero, size: geo.size).insetBy(dx: 9, dy: 9)), to: t)
                if let first = drawn.first, let tip = drawn.last {
                    Path { $0.addLines(drawn) }.stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    Circle().fill(.white).frame(width: 18, height: 18).position(first)
                    Circle().fill(Plakat.yellow).frame(width: 18, height: 18).position(tip)
                }
            }
            .frame(minHeight: 130, idealHeight: 130, maxHeight: 260)
        }
    }
}
