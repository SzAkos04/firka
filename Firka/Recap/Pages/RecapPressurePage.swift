import SwiftUI

/// Big tests against small grades: two averages, each with its bar from 1 to 5.
struct RecapPressurePage: View {
    let recap: YearRecap
    let motion: RecapMotion

    private var gap: Double { recap.pressure.map { ($0.big - $0.small).hundredths } ?? 0 }

    var spoken: String {
        guard let p = recap.pressure else { return "" }
        return "A nagydolgozataid átlaga \(p.big.hu2), a kis jegyeidé \(p.small.hu2). "
            + (gap == 0 ? "Döntetlen." : gap > 0 ? "A nagydolgozatok nyertek." : "A kis jegyek nyertek.")
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: spoken, line: RecapCopy.line(.pressure, recap), on: on, after: 1.5) {
                if let p = recap.pressure {
                    Text("Bírod a nyomást?").font(.recapTitle).lineLimit(2).minimumScaleFactor(0.5)
                    side("Nagydolgozatok", p.big, best: gap >= 0, on, 0.1).padding(.top, 20)
                    side("Kis jegyek", p.small, best: gap <= 0, on, 0.3).padding(.top, 20)
                    Text(gap == 0 ? "Döntetlen" : "\((abs(gap) / 100).hu2) a különbség").font(.recapBody).padding(.top, 16)
                        .opacity(on ? 1 : 0).enters(on, after: 1.2)
                }
            }
        }
    }

    /// An average, and its place between 1 and 5. The better one in yellow, both at a tie.
    private func side(_ name: String, _ average: Double, best: Bool, _ on: Bool, _ delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.recapBody)
            RecapCounter(value: average, decimals: 2, on: on).font(.recapHero(120)).lineLimit(1).padding(.top, -14)  // the comma hangs low: clear of the bar
            GeometryReader { geo in
                Rectangle().fill(.white.opacity(0.25))
                Rectangle().frame(width: on ? geo.size.width * min(max((average - 1) / 4, 0), 1) : 0).enters(on, after: delay, .easeOut(duration: 1))
            }
            .frame(height: 12)
        }
        .foregroundStyle(best ? Plakat.yellow : .white)
    }
}
