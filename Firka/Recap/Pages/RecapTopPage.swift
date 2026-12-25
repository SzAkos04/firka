import SwiftUI

/// The best subjects counted down in the middle of the page, until the first one pushes them aside.
struct RecapTopPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let line = RecapCopy.line(.top, recap), others = Self.runnersUp(recap.top), count = recap.top.count
        let winning = Self.delay(rank: 1, of: count) + 0.2
        RecapStage(motion: motion) { on in
            RecapSheet {
                VStack(spacing: 10) {
                    Text("A top \(count) tárgyad").font(.system(.title2, design: .rounded, weight: .heavy))
                    if let first = recap.top.first {
                        winner(first, on, after: winning)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(others, id: \.rank) { other in
                            row(other.rank, other.score)
                                .opacity(on ? 1 : 0).scaleEffect(on ? 1 : 0.3).enters(on, after: Self.delay(rank: other.rank, of: count))
                        }
                    }
                    .geometryGroup()  // or the rows would move with their own animations
                    .offset(y: on ? 0 : -210).enters(on, after: winning)
                    RecapPunchline(text: line, on: on, after: winning + 0.8).padding(.top, 8)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Self.spoken(recap.top)) \(line)")
            }
        }
    }

    private func winner(_ s: YearRecap.Score, _ on: Bool, after: Double) -> some View {
        VStack(spacing: 6) {
            RecapBurst().fill(Color(hex: 0xFDE047))
                .rotationEffect(.degrees(on ? 0 : -150))
                .overlay {
                    VStack(spacing: -4) {
                        RecapCounter(value: s.average, decimals: 2, on: on).font(.system(size: 66, weight: .black, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 24)
                        if s.fives > 0 { Text("\(s.fives) ötös").font(.system(size: 24, weight: .heavy, design: .rounded)) }
                    }
                    .foregroundStyle(Color(hex: 0x4C0519))
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(minHeight: 170, idealHeight: 185, maxHeight: 320)
            Text(s.subject.name).font(.system(size: 46, weight: .black, design: .rounded)).lineLimit(2).minimumScaleFactor(0.4)
        }
        .scaleEffect(on ? 1 : 0.05).opacity(on ? 1 : 0).enters(on, after: after)
    }

    @ViewBuilder private func row(_ rank: Int, _ s: YearRecap.Score) -> some View {
        let name = Text(s.subject.name), average = Text(s.average.hu2).monospacedDigit()
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { Text("\(rank). \(name)").fixedSize(horizontal: false, vertical: true); average }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(rank).").monospacedDigit()
                    name.lineLimit(2).minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    average
                }
            }
        }
        .font(.system(.headline, design: .rounded, weight: .bold)).multilineTextAlignment(.leading)
    }

    /// The second to the last, as they stand under the winner.
    static func runnersUp(_ top: [YearRecap.Score]) -> [(rank: Int, score: YearRecap.Score)] {
        top.enumerated().dropFirst().map { ($0.offset + 1, $0.element) }
    }

    /// When a place is called: the last one first.
    static func delay(rank: Int, of count: Int) -> Double { Double(count - rank) * 0.22 }

    static func spoken(_ top: [YearRecap.Score]) -> String {
        guard let first = top.first else { return "" }
        return "A legjobb tárgyad: \(first.subject.name), átlag \(first.average.hu2)\(first.fives > 0 ? ", \(first.fives) ötös" : ""). "
            + runnersUp(top).map { "\($0.rank). \($0.score.subject.name), \($0.score.average.hu2)" }.joined(separator: "; ") + "."
    }
}

/// A price tag's star.
private struct RecapBurst: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let points = 18, r = min(rect.width, rect.height) / 2
        var path = Path()
        for i in 0..<points * 2 {
            let angle = Double(i) * .pi / Double(points), radius = i.isMultiple(of: 2) ? r : r * 0.87
            let p = CGPoint(x: rect.midX + sin(angle) * radius, y: rect.midY - cos(angle) * radius)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}
