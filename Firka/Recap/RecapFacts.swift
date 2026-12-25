import Foundation

// STUB, package 1: counting the year.

extension YearRecap {
    /// nil: there is no recap (a university account, no final grades). `visible`: the revealed grades only.
    static func make(_ data: Snapshot, visible: [Grade]) -> YearRecap? { nil }

    /// The pages with enough data, in the story's order.
    var pages: [RecapPage] { RecapPage.allCases }
}

extension RecapEntry {
    static func state(_ data: Snapshot, hidden: [Grade], now: Date) -> RecapEntry { .none }
}
