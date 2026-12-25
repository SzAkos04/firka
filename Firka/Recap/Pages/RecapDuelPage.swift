import SwiftUI

/// The student against the class average, on a gym's flip-over scoreboard.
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
            RecapBPage(spoken: "\(spoken) \(RecapCopy.line(.duel, recap))") {
                if let d = recap.duel {
                    VStack(spacing: 20) {
                        VStack(spacing: 10) {
                            HStack(spacing: 12) {
                                card(d.won, won: d.won > d.lost, on, 0)
                                VStack(spacing: 26) { ForEach(0..<2, id: \.self) { _ in Circle().frame(width: 16, height: 16) } }
                                card(d.lost, won: d.lost > d.won, on, 0.15)
                            }
                            HStack(spacing: 40) { ForEach(["Te", "Osztályátlag"], id: \.self) { Text($0).frame(maxWidth: .infinity) } }
                                .font(.recapBody).lineLimit(1).minimumScaleFactor(0.5)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // both alike under their cards
                        }
                        if let lead {
                            VStack(spacing: 6) {
                                Text("A legnagyobb előnyöd").font(.recapBody)
                                RecapBName(lead.subject.name, size: 38)
                                Text("+\(lead.by.hu2)").font(.system(.title, design: .rounded, weight: .black)).foregroundStyle(RecapB.ink)
                                    .padding(.horizontal, 18).padding(.vertical, 4).background(.white, in: Capsule())
                            }
                            .scaleEffect(on ? 1 : 0.7).opacity(on ? 1 : 0)
                            .animation(on ? .spring(duration: 0.45, bounce: 0.4).delay(1.35) : nil, value: on)
                        }
                        RecapBLine(.duel, recap, on: on, after: 1.85)
                    }
                }
            }
        }
    }

    /// One flip card on its two rings, swinging down from them.
    private func card(_ score: Int, won: Bool, _ on: Bool, _ delay: Double) -> some View {
        RecapCounter(value: Double(score), on: on)
            .font(.system(size: 176, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.3)
            .foregroundStyle(RecapB.ink)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 160, idealHeight: 160, maxHeight: 250)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white)
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(RecapB.yellow).opacity(on && won ? 1 : 0)
                    .animation(on ? .easeOut(duration: 0.3).delay(1.3) : nil, value: on)
            }
            .overlay { Rectangle().fill(Color(hex: 0x155E75)).frame(height: 3) }
            .rotation3DEffect(.degrees(on ? 0 : -95), axis: (1, 0, 0), anchor: .top, perspective: 0.6)
            .animation(on ? .spring(duration: 0.7, bounce: 0.45).delay(delay) : nil, value: on)
            .padding(.top, 14)
            .overlay(alignment: .top) {
                HStack { ring; Spacer(); ring }.padding(.horizontal, 26)
            }
    }

    private var ring: some View {
        Capsule().fill(Color(hex: 0x0B2A3C)).strokeBorder(.white, lineWidth: 3).frame(width: 15, height: 34)
    }
}
