import SwiftUI

// STUB, package 6.

struct RecapReportCardPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("reportCard").font(.recapTitle)
                Text(RecapCopy.line(.reportCard, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
