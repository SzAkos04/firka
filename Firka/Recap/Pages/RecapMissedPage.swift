import SwiftUI

/// A tile for every lesson missed; a year without any gets a medal.
struct RecapMissedPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.missed, recap), on: on) {
                if recap.missed.lessons > 0 {
                    RecapUnits(count: recap.missed.lessons, drawn: on ? Double(recap.missed.lessons) : 0)
                        .animation(on ? .easeOut(duration: 1.4).delay(0.7) : nil, value: on)
                        .frame(minHeight: 110, idealHeight: 150, maxHeight: 260)
                } else {
                    Text(recap.missed.lates > 0 ? "⏰" : "🏅").font(.system(size: 150)).scaleEffect(on ? 1 : 0.5).rises(on, after: 0.6)
                }
            }
        }
    }
}

private struct RecapUnits: View, Animatable {
    let count: Int
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let grid = RecapGrid(count, in: size, largest: 38), side = grid.side * 0.82
            for i in 0..<min(count, Int(drawn)) {
                let tile = CGRect(x: Double(i % grid.columns) * grid.side, y: Double(i / grid.columns) * grid.side, width: side, height: side)
                context.fill(Path(roundedRect: tile, cornerRadius: side * 0.28, style: .continuous), with: .color(RecapLook.dim))
            }
        }
    }
}
