import SwiftUI

/// An empty chair for every lesson missed; a year without any gets a medal.
struct RecapMissedPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.missed, recap), on: on) {
                if recap.missed.lessons > 0 {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1 szék = 1 óra, amikor hiányoztál").font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft).rises(on, after: 0.6)
                        RecapChairs(count: recap.missed.lessons, drawn: on ? Double(recap.missed.lessons) : 0)
                            .animation(on ? .easeOut(duration: 1.4).delay(0.7) : nil, value: on)
                            .frame(minHeight: 110, idealHeight: 150, maxHeight: 280)
                    }
                } else {
                    Text(recap.missed.lates > 0 ? "⏰" : "🏅").font(.system(size: 150)).scaleEffect(on ? 1 : 0.5).rises(on, after: 0.6)
                }
            }
        }
    }
}

private struct RecapChairs: View, Animatable {
    let count: Int
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let grid = RecapGrid(count, in: size, largest: 52)
            let chair = context.resolve(Text("🪑").font(.system(size: grid.side * 0.78)))
            for i in 0..<min(count, Int(drawn)) {
                context.draw(chair, at: CGPoint(x: (Double(i % grid.columns) + 0.5) * grid.side, y: (Double(i / grid.columns) + 0.5) * grid.side))
            }
        }
    }
}
