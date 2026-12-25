import SwiftUI

// STUB, package 5.

struct RecapNemesisPage: View {
    let recap: YearRecap
    let motion: RecapMotion

    var body: some View {
        RecapStage(motion: motion) { on in
            VStack(spacing: 16) {
                Text("nemesis").font(.recapTitle)
                Text(RecapCopy.line(.nemesis, recap)).font(.recapBody).opacity(on ? 1 : 0).animation(.easeOut, value: on)
            }
        }
    }
}
