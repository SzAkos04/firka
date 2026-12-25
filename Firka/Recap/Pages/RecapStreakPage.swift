import SwiftUI

// STUB, package 4.

struct RecapStreakPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("streak").font(.recapTitle)
                Text(RecapCopy.line(.streak, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
