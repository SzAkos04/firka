import Foundation

/// The app's tabs, and the links that open them: firka://grades etc. (the server's notifications carry one).
enum AppTab: String {
    case home, timetable, grades, absences, more

    init?(url: URL) {
        guard url.scheme == "firka", let host = url.host() else { return nil }
        self.init(rawValue: host)
    }

    /// firka://more/<list>: the list a notification is about (messages, homework, tests); nil leaves the tab as it is.
    static func page(_ url: URL) -> MoreView.Page? {
        guard AppTab(url: url) == .more, url.pathComponents.count == 2 else { return nil }
        return switch url.pathComponents[1] {
        case "messages": .messages
        case "homework": .homework
        case "tests": .tests
        case "personalization": .personalization
        default: nil
        }
    }

    /// Home's "every section hidden" shortcut: Személyre szabás.
    static let personalization = URL(string: "firka://more/personalization")!

    /// Home's "Összes jegy": the Jegyek tab on Legutóbbiak, the one list of every grade.
    static let recentGrades = URL(string: "firka://grades/recent")!
    static func isRecentGrades(_ url: URL) -> Bool { AppTab(url: url) == .grades && url.pathComponents == ["/", "recent"] }

    /// firka://timetable/<yyyy-MM-dd>: the day a timetable notification is about (the server's `day`).
    static func day(_ url: URL) -> Date? {
        guard AppTab(url: url) == .timetable, url.pathComponents.count == 2 else { return nil }
        return Shared.dayFormat.date(from: url.pathComponents[1])
    }

    /// The link that opens the timetable on `day`, as the server's notifications carry it.
    static func timetable(day: Date) -> URL { Shared.timetableLink(for: day) }
}
