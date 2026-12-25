import SwiftUI

// STUB, package 4.

struct RecapTopPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("top").font(.recapTitle)
                Text(RecapCopy.line(.top, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
