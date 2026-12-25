import SwiftUI

// STUB, package 3: the story's player.

struct RecapPlayer: View {
    let recap: YearRecap
    @State private var page: RecapPage
    let close: () -> Void

    init(recap: YearRecap, start: RecapPage = .intro, close: @escaping () -> Void) {
        (self.recap, self.close) = (recap, close)
        _page = State(initialValue: start)
    }

    /// FIRKA_RECAP_STILL=1: no autoplay and no animation (screenshots, UI tests).
    static var still: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FIRKA_RECAP_STILL"] != nil
        #else
        false
        #endif
    }

    var body: some View {
        let pages = recap.pages
        RecapPageView(page: page, recap: recap, motion: Self.still ? .still : .playing, answered: {}, again: { page = pages[0] })
            .id(page)
            .contentShape(Rectangle())
            .onTapGesture {
                if let i = pages.firstIndex(of: page), i + 1 < pages.count { page = pages[i + 1] } else { close() }
            }
    }
}
