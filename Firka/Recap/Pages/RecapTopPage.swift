import SwiftUI

/// The best subject is told; the next ones stand under it.
struct RecapTopPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    /// Over the ones after the first.
    static func heading(_ top: [YearRecap.Score]) -> String {
        top.allSatisfy { $0.average.hundredths >= 350 } ? "Ezekben is erős voltál" : "Utána ezek jöttek"
    }

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.top, recap), on: on, pictured: RecapCopy.pictured(.top, recap)) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Self.heading(recap.top)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(RecapLook.soft).padding(.bottom, 10)
                        .rises(on, after: 1.6)
                    ForEach(Array(recap.top.dropFirst().enumerated()), id: \.offset) { i, s in
                        VStack(spacing: 0) {
                            Rectangle().fill(RecapLook.rail).frame(height: 1)
                            HStack(spacing: 12) {
                                Text(s.subject.name).font(.system(.title3, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                                RecapPill(text: s.average.hu2, grade: Rounding().grade(s.average))
                            }
                            .padding(.vertical, 11)
                        }
                        .rises(on, after: 1.8 + 0.12 * Double(i))
                    }
                }
            }
        }
    }
}
