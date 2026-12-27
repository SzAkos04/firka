import SwiftUI

/// Big tests against small grades: two averages, each with its bar from 1 to 5.
struct RecapPressurePage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.pressure, recap), on: on) {
                if let p = recap.pressure {
                    VStack(alignment: .leading, spacing: 22) {
                        side("Nagydolgozatok", p.big, best: p.big.hundredths >= p.small.hundredths, on, 0.7)
                        side("Kis jegyek", p.small, best: p.small.hundredths >= p.big.hundredths, on, 0.9)
                    }
                }
            }
        }
    }

    private func side(_ name: String, _ average: Double, best: Bool, _ on: Bool, _ delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(name).font(.system(.title3, weight: .semibold)).foregroundStyle(RecapLook.soft)
            RecapCounter(value: average, decimals: 2, on: on, after: delay).font(.recap(52)).tracking(-1.8).lineLimit(1)
            GeometryReader { geo in
                Capsule().fill(RecapLook.rail)
                Capsule().fill(best ? Color.grade(5) : RecapLook.dim).environment(\.colorScheme, best ? .light : scheme)
                    .frame(width: on ? geo.size.width * min(max((average - 1) / 4, 0.03), 1) : 12).enters(on, after: delay, .easeOut(duration: 1.4))
            }
            .frame(height: 12)
        }
        .rises(on, after: delay - 0.2)
    }
}
