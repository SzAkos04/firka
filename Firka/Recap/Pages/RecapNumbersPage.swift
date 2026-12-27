import SwiftUI

/// A tile for every grade of the year. All alike: the next page asks which there were the most of, and answers it in colour.
struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.numbers, recap), on: on) {
                if recap.gradeCount > 0 {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("1 kocka = 1 jegy").font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft).rises(on, after: 0.6)
                        RecapTiles(count: recap.gradeCount, drawn: on ? Double(recap.gradeCount) : 0)
                            .animation(on ? .easeOut(duration: 1.6).delay(0.8) : nil, value: on)
                            .frame(minHeight: 130, idealHeight: 190, maxHeight: 340)
                    }
                }
            }
        }
    }
}

private struct RecapTiles: View, Animatable {
    let count: Int
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        Canvas { context, size in
            let grid = RecapGrid(count, in: size, largest: 42), side = grid.side * 0.82
            for i in 0..<min(count, Int(drawn)) {
                let at = CGPoint(x: Double(i % grid.columns) * grid.side, y: Double(i / grid.columns) * grid.side)
                context.fill(Path(roundedRect: CGRect(origin: at, size: CGSize(width: side, height: side)), cornerRadius: side * 0.28, style: .continuous),
                             with: .color(RecapLook.go))
            }
        }
    }
}
