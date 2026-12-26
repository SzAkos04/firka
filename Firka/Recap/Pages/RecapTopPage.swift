import SwiftUI

/// The best subjects counted down in the middle of the page, until the first one pushes them aside.
struct RecapTopPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let others = Self.runnersUp(recap.top), count = recap.top.count, winning = Self.delay(rank: 1, of: count) + 0.2
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: Self.spoken(recap.top), line: RecapCopy.line(.top, recap), on: on, after: winning + 0.8) {
                Text("A top \(count) tárgyad").font(.recapTitle)
                if let first = recap.top.first {
                    VStack(alignment: .leading, spacing: 0) {
                        RecapName(first.subject.name, size: 68)
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            RecapCounter(value: first.average, decimals: 2, on: on).font(.recapHero(120)).foregroundStyle(Plakat.yellow).lineLimit(1)
                            if first.fives > 0 { Text("\(first.fives) ötös").font(.recapTitle) }
                        }
                        .padding(.vertical, -14)
                    }
                    .opacity(on ? 1 : 0).offset(y: on ? 0 : 30).enters(on, after: winning)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(others, id: \.rank) { other in
                        VStack(spacing: 0) {
                            Rectangle().fill(.white.opacity(0.3)).frame(height: 1)
                            row(other.rank, other.score).padding(.vertical, 6)
                        }
                        .opacity(on ? 1 : 0).enters(on, after: Self.delay(rank: other.rank, of: count))
                    }
                }
                .padding(.top, 10)
            }
        }
    }

    @ViewBuilder private func row(_ rank: Int, _ s: YearRecap.Score) -> some View {
        let name = Text(s.subject.name), average = Text(s.average.hu2).monospacedDigit()
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { Text("\(rank). \(name)").fixedSize(horizontal: false, vertical: true); average }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(rank).").monospacedDigit()
                    name.lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    average
                }
            }
        }
        .font(.system(.headline, weight: .bold))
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
