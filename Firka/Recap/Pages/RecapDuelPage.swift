import SwiftUI

/// The student against the class average: the subjects each was better in.
struct RecapDuelPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    /// The subject with the largest lead, if there is a lead to be seen (0,003 would be "+0,00").
    var lead: (subject: Subject, by: Double)? {
        recap.duel.flatMap { $0.lead.hundredths > 0 ? ($0.best, $0.lead) : nil }
    }

    var spoken: String {
        guard let d = recap.duel else { return "" }
        return "Te az osztályátlag ellen: \(d.won) tárgyban jobb voltál, \(d.lost) tárgyban gyengébb."
            + (lead.map { " A legnagyobb előnyöd: \($0.subject.name), \($0.by.hu2)." } ?? "")
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapPoster(spoken: spoken, line: RecapCopy.line(.duel, recap), on: on, after: 1.6) {
                if let d = recap.duel {
                    HStack(alignment: .top, spacing: 16) {
                        side("Te", d.won, best: d.won >= d.lost, on)
                        side("Osztályátlag", d.lost, best: d.lost >= d.won, on)
                    }
                    if let lead {
                        VStack(alignment: .leading, spacing: 0) {
                            Rectangle().fill(.white.opacity(0.3)).frame(height: 1).padding(.vertical, 16)
                            Text("A legnagyobb előnyöd").font(.recapBody)
                            RecapName(lead.subject.name, size: 60)
                            Text("+\(lead.by.hu2)").font(.recapHero(60)).foregroundStyle(Plakat.yellow)
                        }
                        .opacity(on ? 1 : 0).enters(on, after: 1.2)
                    }
                }
            }
        }
    }

    private func side(_ name: String, _ score: Int, best: Bool, _ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.recapBody).lineLimit(1).minimumScaleFactor(0.5)
            RecapCounter(value: Double(score), on: on).font(.recapHero(210)).lineLimit(1).minimumScaleFactor(0.3).padding(.vertical, -24)
            Text("tárgyban jobb").font(.recapBody).lineLimit(1).minimumScaleFactor(0.5)
        }
        .foregroundStyle(best ? Plakat.yellow : .white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
