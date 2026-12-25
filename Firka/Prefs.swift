import Foundation

/// Every UserDefaults key the app uses, in one place (the notification toggles are in `Notifier.kinds`).
enum Pref {
    static let demo = "demo"
    static let surpriseGrades = "surpriseGrades"
    static let seenGrades = "seenGrades"
    static let liveActivity = "liveActivity"
    static let hiddenLessons = "hiddenLessons"
    static let renameSubjects = "renameSubjects"
    static let renameTeachers = "renameTeachers"
    // what the student marks on this phone (OwnMarks.swift), the account's
    static let goals = "goals"
    static let doneHomework = "doneHomework"
    static let recapOpened = "recapOpened"
    static let timetableMonth = "timetableMonth"
    /// Beállítások › Naptár: on, the dedicated calendar's identifier, and the account it was made in.
    static let calendarSync = "calendarSync"
    static let calendarID = "calendarID"
    static let calendarSource = "calendarSource"
    /// Bumped by every change of `calendarSync` (a removal too) and by every refresh: a refresh tapped before either
    /// writes nothing (see CalendarExport.refresh).
    static let calendarPeriod = "calendarPeriod"
    static let calendarRun = "calendarRun"
    /// The refresh after a sync: when, what failed, and what was last exported (CalendarExport.State).
    static let calendarAuto = "calendarAuto"
    static let lastBackgroundRun = "lastBackgroundRun"
    static let serverPush = "serverPush"
    /// The KRÉTA account the push server last confirmed it polls (a settings save it took): see ServerPush.active.
    static let serverAccount = "serverAccount"
    /// This app's id and its last settings save's number, for the server to keep the newer of two saves.
    static let serverClient = "serverClient"
    static let serverVersion = "serverVersion"
    /// This phone is to take over writing the server's settings (its switch was turned on), until a save is taken.
    static let serverTakeover = "serverTakeover"
    /// The pending takeover as one operation: the takeover generation it was decided on and its save's number.
    static let serverTakeoverBasis = "serverTakeoverBasis"
    static let serverTakeoverVersion = "serverTakeoverVersion"
    /// ...and the settings it carries, sent again as they were (the server takes a repeated number as already had).
    static let serverTakeoverPrefs = "serverTakeoverPrefs"
    /// The server kept another installation's settings (412): Settings says so.
    static let serverConflict = "serverConflict"
    /// The account whose server is still to be paused (its switch went off here), until the server answers it.
    static let serverPause = "serverPause"
    /// The last settings save got no usable answer: Settings says so.
    static let serverUnsent = "serverUnsent"
    /// Changes on every login (the same account's too) and logout: see AppStore.account.
    static let account = "account"
    /// Whose the settings in `Accounts.keys` are (Accounts.swift): read and written only there.
    static let settingsOwner = "settingsOwner"
    /// "Később" on the expired login's page: it isn't shown again by itself.
    static let loginPostponed = "loginPostponed"
    /// This installation has launched (AppStore.forgetLoginsAfterReinstall).
    static let installed = "installed"
    static func rounding(_ n: Int) -> String { "rounding\(n)" }
    /// The first-use tutorial (see Tutorial), and the tab the app opens on.
    static let tutorial = "tutorialSeen"
    static let startTab = "startTab"

    // Személyre szabás (Personalization.swift), device-wide.
    static let appearance = "appearance"
    static let accent = "accentColor"
    static let customAccent = "customAccent"
    static let homeLayout = "homeLayout"
    static let homeCollapseFinished = "homeCollapseFinished"

    /// A Bool setting that defaults to on.
    static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A setting kept as JSON; nil when it's missing or unreadable.
    static func json<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    /// nil removes it.
    static func setJSON(_ value: (some Encodable)?, _ key: String) {
        UserDefaults.standard.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}
