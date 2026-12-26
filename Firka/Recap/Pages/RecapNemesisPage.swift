import SwiftUI

/// The hardest subject. The better its average, the meeker the opponent.
struct RecapNemesisPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var spoken: String {
        guard let n = recap.nemesis else { return "" }
        return "Az év ellenfele: \(n.subject.name). Az átlagod \(n.average.hu2)."
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: spoken, line: RecapCopy.line(.nemesis, recap), on: on, after: 1.5) {
                if let n = recap.nemesis {
                    Text("Az év ellenfele").font(.recapTitle)
                    RecapEmoji(emoji: Self.face(n.average), size: 160, on: on).padding(.vertical, 8)
                    RecapName(n.subject.name, size: 92)
                    RecapCounter(value: n.average, decimals: 2, on: on).font(.recapHero(150)).foregroundStyle(Plakat.yellow).lineLimit(1).padding(.vertical, -18)
                }
            }
        }
    }

    /// The bands the page's jokes have (RecapCopy).
    static func face(_ average: Double) -> String { average.hundredths >= 450 ? "🐹" : average.hundredths >= 350 ? "😼" : "👹" }
}
