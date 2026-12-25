import SwiftUI

// STUB, package 5.

struct RecapMissedPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("missed").font(.recapTitle)
                Text(RecapCopy.line(.missed, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
