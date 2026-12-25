import SwiftUI

// STUB, package 4.

struct RecapNumbersPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("numbers").font(.recapTitle)
                Text(RecapCopy.line(.numbers, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
