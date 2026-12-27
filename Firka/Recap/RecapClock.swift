import Foundation

/// The story player's logic: which page is up, how long it has been, and why it stands. The view draws it and forwards
/// what happens; time is handed in (`pass`).
struct RecapClock: Equatable {
    /// A page's time; for one that asks, the time left after the answer (the bars have grown some 2 s after the tap).
    static let pageTime: TimeInterval = 8, answeredTime: TimeInterval = 9
    /// The report card's: a dozen subjects or more to read.
    static let reportTime: TimeInterval = 11
    /// A finger held down, something over the player, the app left.
    enum Pause { case held, covered, background }

    let pages: [RecapPage]
    var autoplay: Bool
    private(set) var index = 0
    private(set) var elapsed: TimeInterval = 0
    private(set) var pauses: Set<Pause> = []
    /// The pages answered: one gone back to is as it was left.
    private(set) var answers: Set<RecapPage> = []
    /// Counts the pages shown, the same one shown again too: the view draws the page and its bar anew for each.
    private(set) var visit = 0

    init(pages: [RecapPage], start: RecapPage, autoplay: Bool) {
        (self.pages, self.autoplay, index) = (pages, autoplay, pages.firstIndex(of: start) ?? 0)
    }

    var page: RecapPage { pages[index] }
    var answered: Bool { answers.contains(page) }
    var waiting: Bool { page.asks && !answered }
    private var length: TimeInterval { page.asks ? Self.answeredTime : page == .reportCard ? Self.reportTime : Self.pageTime }
    var left: TimeInterval { length - elapsed }
    var progress: Double { elapsed / length }
    var running: Bool { autoplay && pauses.isEmpty && !waiting && left > 0 }

    /// `largeText`: an accessibility size, where a page is long and has to be scrolled to be read.
    static func autoplays(voiceOver: Bool, reduceMotion: Bool, still: Bool, largeText: Bool) -> Bool { !(voiceOver || reduceMotion || still || largeText) }
    /// Whether a drag closes the story: clearly downwards, and the page under it had nothing to scroll back to.
    static func closes(dx: Double, dy: Double, atTop: Bool) -> Bool { atTop && dy > 100 && dy > 1.5 * abs(dx) }

    /// Goes on by one page at most, however long it was; the last one stays, full.
    mutating func pass(_ time: TimeInterval) {
        guard running else { return }
        elapsed = min(elapsed + time, length)
        guard left < 0.001 else { return }
        if index + 1 < pages.count { show(index + 1) } else { elapsed = length }
    }

    mutating func next() { if index + 1 < pages.count { show(index + 1) } }
    mutating func back() { show(max(index - 1, 0)) }
    mutating func again() {
        answers = []
        show(0)
    }
    /// A tap: the left third goes back, the rest goes on.
    mutating func tap(x: Double, width: Double) { if x < width / 3 { back() } else { next() } }
    /// A swipe across: to the right the page before, to the left the next one; false: it wasn't one.
    @discardableResult mutating func swipe(dx: Double, dy: Double) -> Bool {
        guard abs(dx) > 60, abs(dx) > 1.5 * abs(dy) else { return false }
        if dx > 0 { back() } else { next() }
        return true
    }
    mutating func pause(_ why: Pause) { pauses.insert(why) }
    mutating func resume(_ why: Pause) { pauses.remove(why) }

    mutating func answer() {
        guard waiting else { return }
        answers.insert(page)
        elapsed = 0
    }

    private mutating func show(_ i: Int) {
        (index, elapsed, visit) = (i, 0, visit + 1)
    }
}
