import SwiftUI

// STUB, package 5.

struct RecapDuelPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("duel").font(.recapTitle)
                Text(RecapCopy.line(.duel, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
