import SwiftUI

/// The longest run of fives, laid out one after the other.
struct RecapStreakPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.streak, recap), on: on) {
                if let count = recap.streak?.length {
                    GeometryReader { room in
                        let grid = RecapGrid(count, in: room.size, largest: 72)
                        ForEach(0..<count, id: \.self) { i in
                            RecapGradeTile(grade: 5, size: grid.side * 0.42).frame(width: grid.side * 0.87, height: grid.side * 0.87)
                                .position(x: (Double(i % grid.columns) + 0.5) * grid.side, y: (Double(i / grid.columns) + 0.5) * grid.side)
                                .rises(on, after: 0.6 + Self.delay(i, of: count))
                        }
                    }
                    .frame(minHeight: 130, idealHeight: 170, maxHeight: 300)
                }
            }
        }
    }

    /// When the `i`th five comes: quicker in a long run.
    static func delay(_ i: Int, of count: Int) -> Double { Double(i) * min(0.14, 1.2 / Double(count)) }
}
