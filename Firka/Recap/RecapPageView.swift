import SwiftUI

/// One page of the story, whichever it is. Every page draws on the whole screen under the player's bars, and scrolls when its
/// text doesn't fit.
struct RecapPageView: View {
    let page: RecapPage
    let recap: YearRecap
    let motion: RecapMotion
    /// `guess` and `persona`: the student answered, the clock may go on.
    let answered: () -> Void
    /// `summary`: the story from the start.
    let again: () -> Void
    /// The grade guessed, kept for when the student comes back to the page; `known`: the page was answered before.
    var guess = Binding<Int?>.constant(nil)
    var known = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(RecapLook.fg)
            .multilineTextAlignment(.leading)
            .background { RecapGround() }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .intro: RecapIntroPage(recap: recap, motion: motion)
        case .numbers: RecapNumbersPage(recap: recap, motion: motion)
        case .guess: RecapGuessPage(recap: recap, motion: motion, answered: answered, guess: guess)
        case .top: RecapTopPage(recap: recap, motion: motion)
        case .streak: RecapStreakPage(recap: recap, motion: motion)
        case .comeback: RecapComebackPage(recap: recap, motion: motion)
        case .rhythm: RecapRhythmPage(recap: recap, motion: motion)
        case .pressure: RecapPressurePage(recap: recap, motion: motion)
        case .duel: RecapDuelPage(recap: recap, motion: motion)
        case .missed: RecapMissedPage(recap: recap, motion: motion)
        case .nemesis: RecapNemesisPage(recap: recap, motion: motion)
        case .reportCard: RecapReportCardPage(recap: recap, motion: motion)
        case .persona: RecapPersonaPage(recap: recap, motion: motion, answered: answered, turned: known)
        case .summary: RecapSummaryPage(recap: recap, motion: motion, again: again)
        }
    }
}
