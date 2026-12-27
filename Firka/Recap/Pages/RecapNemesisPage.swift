import SwiftUI

/// The hardest subject and its average.
struct RecapNemesisPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            RecapTold(story: RecapCopy.story(.nemesis, recap), on: on) {
                if let n = recap.nemesis {
                    VStack(spacing: 14) {
                        Text(RecapCopy.emoji(n.subject)).font(.system(size: 128)).scaleEffect(on ? 1 : 0.5).rises(on, after: 0.6)
                        RecapPill(text: n.average.hu2, grade: Rounding().grade(n.average), size: 32).rises(on, after: 0.9)
                    }
                }
            }
        }
    }
}
