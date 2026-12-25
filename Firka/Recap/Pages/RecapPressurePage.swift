import SwiftUI

// STUB, package 5.

struct RecapPressurePage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("pressure").font(.recapTitle)
                Text(RecapCopy.line(.pressure, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
