import SwiftUI

/// Every grade of the year as a small tile, from the ones to the fives.
struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.numbers, recap), on: on) {
                if recap.gradeCount > 0 {
                    RecapTiles(counts: recap.counts, drawn: on ? Double(recap.gradeCount) : 0)
                        .animation(on ? .easeOut(duration: 1.6).delay(0.8) : nil, value: on)
                        .frame(minHeight: 130, idealHeight: 190, maxHeight: 340)
                }
            }
        }
    }
}

private struct RecapTiles: View, Animatable {
    let counts: [Int]
    nonisolated var drawn: Double
    nonisolated var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        let grades = counts.enumerated().flatMap { Array(repeating: $0 + 1, count: $1) }
        Canvas { context, size in
            let grid = RecapGrid(grades.count, in: size, largest: 42), side = grid.side * 0.82
            for (i, g) in grades.prefix(Int(drawn)).enumerated() {
                let at = CGPoint(x: Double(i % grid.columns) * grid.side, y: Double(i / grid.columns) * grid.side)
                context.fill(Path(roundedRect: CGRect(origin: at, size: CGSize(width: side, height: side)), cornerRadius: side * 0.28, style: .continuous),
                             with: .color(.grade(g)))
            }
        }
        .environment(\.colorScheme, .light)
    }
}
