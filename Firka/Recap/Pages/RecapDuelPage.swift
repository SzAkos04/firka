import SwiftUI

/// The student against the class average: the subjects each was better in.
struct RecapDuelPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.duel, recap), on: on) {
                if let d = recap.duel {
                    HStack(spacing: 14) {
                        side("Te", d.won, won: d.won > d.lost, on).rises(on, after: 0.7)
                        side("Osztály", d.lost, won: d.lost > d.won, on).rises(on, after: 0.9)
                    }
                }
            }
        }
    }

    private func side(_ name: String, _ score: Int, won: Bool, _ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.system(.title3, weight: .semibold)).opacity(0.8)
            RecapCounter(value: Double(score), on: on).font(.recap(score < 10 ? 104 : 72)).tracking(-4).lineLimit(1).minimumScaleFactor(0.4).frame(height: 104)
        }
        .foregroundStyle(won ? Color.onGrade(5) : RecapLook.fg)
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(Ground(won: won))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)  // a word beside a 104-point number
    }

    private struct Ground: ViewModifier {
        let won: Bool
        func body(content: Content) -> some View {
            if won { content.background(Color.grade(5), in: .rect(cornerRadius: 28, style: .continuous)).environment(\.colorScheme, .light) }
            else { content.modifier(RecapCardGround()) }
        }
    }
}
