import SwiftUI

// STUB, package 6.

struct RecapSummaryPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let again: () -> Void

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("summary").font(.recapTitle)
                Text(RecapCopy.line(.summary, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
