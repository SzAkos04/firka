import SwiftUI

/// Big tests against small grades, in one arena: they run into each other, and the better one pushes the line away.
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
            RecapBPage(spoken: "\(spoken) \(RecapCopy.line(.pressure, recap))") {
                if let p = recap.pressure {
                    VStack(spacing: 18) {
                        Text("Bírod a nyomást?").font(.recapTitle).lineLimit(2).minimumScaleFactor(0.5)
                        arena(p, on)
                        RecapBLine(.pressure, recap, on: on, after: 1.6)
                    }
                }
            }
        }
    }

    private func arena(_ p: YearRecap.Pressure, _ on: Bool) -> some View {
        let share = on ? RecapB.share(big: p.big, small: p.small) : 0.5
        let shove: Animation? = on ? .spring(duration: 0.7, bounce: 0.45).delay(0.75) : nil
        return GeometryReader { geo in
            let h = geo.size.height, w = geo.size.width
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.black.opacity(0.32))
                // a tie lights both halves
                RecapBHalf(share: share, top: true).fill(.white).opacity(on && gap >= 0 ? 1 : 0).animation(shove, value: on)
                RecapBHalf(share: share, top: false).fill(.white).opacity(on && gap <= 0 ? 1 : 0).animation(shove, value: on)
                side("Nagydolgozatok", p.big, won: gap > 0, lit: gap >= 0, on, shove) {
                    Image(systemName: "scalemass.fill").font(.system(size: 92))
                }
                .frame(height: h * share - 14)
                .offset(x: on ? 0 : -w)
                .animation(on ? .easeIn(duration: 0.45).delay(0.2) : nil, value: on)
                .animation(shove, value: share)
                side("Kis jegyek", p.small, won: gap < 0, lit: gap <= 0, on, shove) {
                    Image(systemName: "paperplane.fill").font(.system(size: 42)).padding(.trailing, 22)
                }
                .frame(height: h * (1 - share) - 14)
                .offset(x: on ? 0 : w, y: h * share + 14)
                .animation(on ? .easeIn(duration: 0.45).delay(0.2) : nil, value: on)
                .animation(shove, value: share)
                Text(gap == 0 ? "=" : "+\((abs(gap) / 100).hu2)").font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(RecapB.ink).padding(.horizontal, 14).frame(height: 44)
                    .background(RecapB.yellow, in: Capsule())
                    .rotationEffect(.degrees(-7))
                    .scaleEffect(on ? 1 : 0)
                    .animation(on ? .spring(duration: 0.4, bounce: 0.5).delay(1.15) : nil, value: on)
                    .position(x: w * 0.5, y: h * share)
                    .animation(shove, value: share)
            }
        }
        .frame(minHeight: 330, idealHeight: 330, maxHeight: 520)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
    }

    private func side(_ name: String, _ average: Double, won: Bool, lit: Bool, _ on: Bool, _ shove: Animation?, icon: () -> some View) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(name).font(.recapBody).lineLimit(1).minimumScaleFactor(0.5)
                    if won {
                        Image(systemName: "crown.fill").font(.system(size: 20)).foregroundStyle(Color(hex: 0xB45309))
                            .scaleEffect(on ? 1 : 0).animation(on ? .spring(duration: 0.4, bounce: 0.6).delay(1.25) : nil, value: on)
                    }
                }
                Text(average.hu2).font(.system(size: 84, weight: .black, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .frame(height: 80)
                    .scaleEffect(on && !lit ? 0.7 : 1, anchor: .leading)
                    .animation(shove, value: on)
            }
            Spacer(minLength: 0)
            icon()
        }
        .foregroundStyle(on && lit ? RecapB.ink : .white)
        .animation(shove, value: on)
        .padding(.horizontal, 22)
        .frame(maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)  // a label beside an 84-point number
    }
}

/// One side of the arena's slanted line.
private struct RecapBHalf: Shape {
    var share: Double
    let top: Bool
    nonisolated var animatableData: Double { get { share } set { share = newValue } }
    func path(in r: CGRect) -> Path {
        let y = r.height * share, edge = top ? r.minY : r.maxY, gap: CGFloat = top ? -2 : 2
        return Path { $0.addLines([CGPoint(x: 0, y: edge), CGPoint(x: 0, y: y + 18 + gap), CGPoint(x: r.width, y: y - 18 + gap), CGPoint(x: r.width, y: edge)]) }
    }
}
