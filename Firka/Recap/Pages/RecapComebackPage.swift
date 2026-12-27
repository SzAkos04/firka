import SwiftUI

/// The subject that climbed most: its average's line, from the lowest point to the end.
struct RecapComebackPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.comeback, recap), on: on) {
                if let c = recap.comeback {
                    RecapClimb(line: c.line.count > 1 ? c.line : [c.from, c.to], t: on ? 1 : 0)
                        .animation(on ? .easeInOut(duration: 1.6).delay(0.6) : nil, value: on)
                        .frame(minHeight: 170, idealHeight: 220, maxHeight: 320)
                }
            }
        }
    }
}

/// The line drawn as far as `t`, its two ends with their averages.
private struct RecapClimb: View, Animatable {
    let line: [Double]
    nonisolated var t: Double
    nonisolated var animatableData: Double { get { t } set { t = newValue } }

    var body: some View {
        GeometryReader { geo in
            let points = RecapB.points(line, in: CGRect(origin: .zero, size: geo.size).insetBy(dx: 12, dy: 34)), drawn = RecapB.path(points, to: t)
            if let first = points.first, let last = points.last, let tip = drawn.last {
                Path { $0.addLines(drawn) }.stroke(RecapLook.line, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                dot(line[0]).position(first)
                dot(line[line.count - 1]).position(tip)
                RecapPill(text: line[0].hu2, grade: Rounding().grade(line[0]), size: 15).fixedSize().position(x: first.x + 20, y: first.y + 24)
                RecapPill(text: line[line.count - 1].hu2, grade: Rounding().grade(line[line.count - 1]), size: 15).fixedSize()
                    .position(x: last.x - 20, y: last.y - 24).opacity(max(0, t * 5 - 4))
            }
        }
    }

    private func dot(_ average: Double) -> some View {
        Circle().fill(Color.grade(Rounding().grade(average))).environment(\.colorScheme, .light)
            .overlay { Circle().strokeBorder(RecapLook.fg, lineWidth: 3.5) }.frame(width: 21, height: 21)
    }
}
