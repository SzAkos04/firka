import SwiftUI

// STUB, package 6.

struct RecapPersonaPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("persona").font(.recapTitle)
                Text(RecapCopy.line(.persona, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
