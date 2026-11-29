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
    static let timetableMonth = "timetableMonth"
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
    /// The server kept another installation's settings (412): Settings says so.
    static let serverConflict = "serverConflict"
    /// Changes whenever the app's data starts over (a new account's login, logout): see AppStore.account.
    static let account = "account"
    static func rounding(_ n: Int) -> String { "rounding\(n)" }

    /// A Bool setting that defaults to on.
    static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}
