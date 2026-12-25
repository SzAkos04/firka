import Foundation

/// The app's tabs, and the links that open them: firka://grades etc. (the server's notifications carry one).
enum AppTab: String, CaseIterable {
    case home, timetable, grades, absences, more

    init?(url: URL) {
        guard url.scheme == "firka", let host = url.host() else { return nil }
        self.init(rawValue: host)
    }

    /// As the tab bar names it; a university has exams where a school has absences.
    func title(university: Bool) -> String {
        switch self {
        case .home: "Kezdőlap"
        case .timetable: "Órarend"
        case .grades: "Jegyek"
        case .absences: university ? "Vizsgák" : "Hiányzások"
        case .more: "Egyebek"
        }
    }

    /// The tab Firka opens on (Beállítások › Kezdő fül): Kezdőlap unless a saved one is known.
    static func opening(_ saved: String?) -> AppTab { saved.flatMap(AppTab.init(rawValue:)) ?? .home }
    /// ...and a tapped link's over it.
    static func first(saved: String?, link: URL?) -> AppTab { link.flatMap(AppTab.init(url:)) ?? opening(saved) }

    /// The link that opens it.
    var url: URL { URL(string: "firka://\(rawValue)")! }

    /// firka://more/<list>[/<id>]: the list a notification is about (messages, homework, tests); nil leaves the tab as it is.
    static func page(_ url: URL) -> MoreView.Page? {
        guard AppTab(url: url) == .more, (2...3).contains(url.pathComponents.count) else { return nil }
        return switch url.pathComponents[1] {
        case "messages": .messages
        case "homework": .homework
        case "tests": .tests
        case "personalization": .personalization
        default: nil
        }
    }

    /// firka://more/<list>/<id>: the one message, test or homework a notification is about. The app opens it only if
    /// this account has it now (deleted, another account's: the list).
    static func item(_ url: URL) -> String? {
        guard let page = page(url), [.messages, .tests, .homework].contains(page), url.pathComponents.count == 3 else { return nil }
        return url.pathComponents[2]
    }

    /// Home's "every section hidden" shortcut: Személyre szabás.
    static let personalization = URL(string: "firka://more/personalization")!

    /// The Jegyek tab on Legutóbbiak (Home's "Összes jegy" is its own page).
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
