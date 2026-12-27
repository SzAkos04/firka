import SwiftUI

/// Which grade was given most often: the student taps one, then the five grow and the page tells it.
struct RecapGuessPage: View {
    let recap: YearRecap
    let motion: RecapMotion
    let answered: () -> Void
    /// The grade tapped.
    @State var guess: Int?

    var body: some View {
        if let guess {
            // its own stage: put in place first, then it moves
            RecapStage(motion: motion) { on in
                RecapTold(story: RecapCopy.story(.guess, recap, guess: guess), on: on) {
                    RecapColumns(columns: recap.counts.enumerated().map { .init(label: ["1-es", "2-es", "3-as", "4-es", "5-ös"][$0], count: $1, grade: $0 + 1) },
                                 on: on, after: 0.4)
                        .frame(minHeight: 190, idealHeight: 240, maxHeight: 330)
                }
            }
        } else {
            RecapStage(motion: motion) { on in
                RecapTold(story: RecapCopy.story(.guess, recap), on: on, whole: false) {
                    HStack(spacing: 10) { ForEach(1...5, id: \.self) { n in button(n, on) } }.frame(minHeight: 190)
                }
            }
        }
    }

    private func button(_ n: Int, _ on: Bool) -> some View {
        Button { choose(n) } label: { RecapGradeTile(grade: n, size: 34).frame(height: 84).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(["Egyes", "Kettes", "Hármas", "Négyes", "Ötös"][n - 1])
            .accessibilityIdentifier("recapGuess\(n)")
            .rises(on, after: 0.6 + 0.07 * Double(n))
    }

    private func choose(_ n: Int) {
        guard guess == nil else { return }
        guess = n
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        answered()
        // not `accessibilityFocused`: with it ImageRenderer draws nothing of the page
        AccessibilityNotification.Announcement(RecapCopy.story(.guess, recap, guess: n).spoken).post()
    }
}
