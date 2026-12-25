import SwiftUI

// STUB, package 4.

struct RecapGuessPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("guess").font(.recapTitle)
                Text(RecapCopy.line(.guess, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
