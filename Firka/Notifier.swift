import SwiftUI
import UserNotifications

// MARK: - Notifications (old vs new snapshot, like firka's NotificationDiffService)

enum Notifier {
    static let kinds: [(key: String, label: String)] = [
        ("notifyGrades", "Új jegyek"),
        ("notifyLessons", "Elmaradt órák, helyettesítések"),
        ("notifyHomework", "Házi feladatok, számonkérések"),
        ("notifyAbsences", "Hiányzások, késések"),
        ("notifyMessages", "Üzenetek, feljegyzések"),
    ]

    static func enabled(_ key: String) -> Bool { Pref.on(key) }

    /// What stops notifications from arriving at all, in words for the settings screen; nil if nothing does.
    static func blocker(auth: UNAuthorizationStatus, refresh: UIBackgroundRefreshStatus, lowPower: Bool) -> String? {
        if auth == .denied { return "Az értesítések ki vannak kapcsolva a Firkának az iOS Beállításokban." }
        if auth == .notDetermined { return "A Firka még nem kapott engedélyt értesítések küldésére." }
        if refresh != .available { return "A Háttérben frissítés ki van kapcsolva, így a Firka csak megnyitva keres új jegyeket." }
        if lowPower { return "Alacsony fogyasztású módban az iOS nem frissíti az appokat a háttérben." }
        return nil
    }

    struct Alert: Equatable {
        var id: String
        var title: String
        var lines: [String]
        /// A timetable change's day: tapping the notification opens the timetable there (the others open their list).
        var day: Date? = nil
    }

    #if DEBUG
    /// Tests: the alerts handed to iOS, in order.
    nonisolated(unsafe) static var sent: [Alert] = []
    #endif

    /// Background refresh only: in the foreground the user sees the changes on screen.
    static func post(old: Snapshot, new: Snapshot, server: Bool) {
        // Meglepetésjegyek alone decides what a grade alert says (Notifier.changes); nothing else masks it
        for a in toPost(old: old, new: new, server: server, enabled: enabled, surprise: Pref.on(Pref.surpriseGrades),
                        isHidden: HiddenLessons.shared.isHidden) {
            send(a)
        }
    }

    /// What the phone itself announces: nothing while the owner's server sends the notifications (ServerPush).
    static func toPost(old: Snapshot, new: Snapshot, server: Bool, enabled: (String) -> Bool, surprise: Bool,
                       isHidden: (Lesson) -> Bool) -> [Alert] {
        server ? [] : changes(old: old, new: new, now: Date(), enabled: enabled, surprise: surprise, isHidden: isHidden)
    }

    /// What's new between two syncs, as notifications.
    static func changes(old: Snapshot, new: Snapshot, now: Date, enabled: (String) -> Bool, surprise: Bool,
                        isHidden: (Lesson) -> Bool) -> [Alert] {
        // First sync after login: nothing to compare against, don't spam the whole year.
        guard old.updated != nil, old.studentName == new.studentName else { return [] }
        var out: [Alert] = []
        func add(_ id: String, _ one: String, _ many: (Int) -> String, _ lines: [String], day: Date? = nil) {
            if !lines.isEmpty { out.append(Alert(id: id, title: lines.count == 1 ? one : many(lines.count), lines: Array(lines.prefix(5)), day: day)) }
        }
        /// One notification per day, so its tap has one day to open.
        func byDay(_ ls: [Lesson]) -> [(day: Date, lessons: [Lesson])] {
            Dictionary(grouping: ls) { $0.start.startOfDay }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        }

        // a kind that came back empty after a stale session is compared with the ids it had (knownIDs; messages also
        // by source, "messages.p"); a list that never loaded has no baseline yet: its first download is one
        func diff<T: Identifiable>(_ kind: String, _ a: [T], _ b: [T]) -> [T] where T.ID == String {
            if ["absences", "homework", "tests"].contains(kind) && !old.loadedHistory.contains(kind) { return [] }
            let known = (old.knownIDs ?? [:]).filter { $0.key == kind || $0.key.hasPrefix(kind + ".") }.values.joined()
            let seen = Set(a.map(\.id)).union(known)
            return b.filter { !seen.contains($0.id) }
        }

        if enabled("notifyGrades") {
            // with surprise grades on, don't spoil the value in the notification
            add("grades", "Új jegy érkezett", { "\($0) új jegy érkezett" },
                diff("grades", old.grades, new.grades).map { "\($0.subject.name): \(surprise ? "új jegy" : $0.display)" })
            // the same grade with another value: the teacher corrected it
            let was = Dictionary(old.grades.map { ($0.id, $0.display) }, uniquingKeysWith: { a, _ in a })
            add("edited", "Módosult egy jegy", { "\($0) jegy módosult" }, new.grades.compactMap { g in
                guard let before = was[g.id], before != g.display else { return nil }
                return "\(g.subject.name): \(surprise ? "módosult" : "\(before) → \(g.display)")"
            })
        }
        if enabled("notifyLessons"), !old.lessons.isEmpty {
            // by occurrence: KRÉTA can use one id for a lesson on several days
            func occurrence(_ l: Lesson) -> String { "\(l.id)|\(l.start.startOfDay.timeIntervalSince1970)" }
            let wasCancelled = Set(old.lessons.filter(\.cancelled).map(occurrence))
            let wasSubst = Dictionary(old.lessons.map { (occurrence($0), $0.substitute) }, uniquingKeysWith: { a, _ in a })
            let future = new.lessons.filter { !$0.isEvent && $0.end > now && !isHidden($0) }
            for (day, ls) in byDay(future.filter { $0.cancelled && !wasCancelled.contains(occurrence($0)) }) {
                add("cancelled", "Elmaradt óra", { "\($0) elmaradt óra" }, ls.map { "\($0.title) – \($0.start.hu("EEEE HH:mm"))" }, day: day)
            }
            for (day, ls) in byDay(future.filter { !$0.cancelled && $0.substitute != nil && wasSubst[occurrence($0)] != $0.substitute }) {
                add("substituted", "Helyettesítés", { "\($0) helyettesítés" },
                    ls.map { "\($0.title): \($0.substitute?.renamedTeacher ?? "") (\($0.start.hu("EEEE HH:mm")))" }, day: day)
            }
        }
        if enabled("notifyHomework") {
            add("homework", "Új házi feladat", { "\($0) új házi feladat" }, diff("homework", old.homework, new.homework).map { $0.subject.name })
            add("tests", "Új számonkérés", { "\($0) új számonkérés" },
                diff("tests", old.tests, new.tests).map { "\($0.subject.name): \($0.topic ?? $0.mode ?? "")" })
        }
        if enabled("notifyAbsences") {
            add("absences", "Új hiányzás/késés", { "\($0) új hiányzás/késés" },
                diff("absences", old.absences, new.absences).map { "\($0.subject.name): \($0.stateLabel)" })
            // KRÉTA keeps the absence and changes its state; unexcused is the one that matters
            let wasUnexcused = Dictionary(old.absences.map { ($0.id, $0.state == .unexcused) }, uniquingKeysWith: { a, _ in a })
            add("unexcused", "Igazolatlan lett", { "\($0) mulasztás igazolatlan lett" },
                new.absences.filter { $0.state == .unexcused && wasUnexcused[$0.id] == false }
                    .map { "\($0.subject.name): \($0.stateLabel)" })
        }
        if enabled("notifyMessages") {
            // A source's first list (e.g. the first sync with teacher messages) would otherwise announce years of them.
            let baseline = old.messages + new.messages.filter { !old.messageSources.contains($0.source) }
            add("messages", "Új üzenet", { "\($0) új üzenet" }, diff("messages", baseline, new.messages).map(\.title))
        }
        return out
    }

    private static func send(_ a: Alert) {
        #if DEBUG
        sent.append(a)
        #endif
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(a.id)-\(UUID().uuidString)", content: content(a), trigger: nil))
    }

    /// What iOS shows (internal for the tests).
    static func content(_ a: Alert) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = a.title
        c.body = a.lines.joined(separator: "\n")
        c.sound = .default
        if let url = link(a) { c.userInfo = ["url": url.absoluteString] }
        return c
    }

    /// Where a tap opens Firka, as the server's notifications do (poll.mjs `tabs`, #177): a timetable change on its day,
    /// the others their list.
    static func link(_ a: Alert) -> URL? {
        if let day = a.day { return AppTab.timetable(day: day) }
        let lists = ["grades": "grades", "edited": "grades", "absences": "absences", "unexcused": "absences",
                     "homework": "more/homework", "tests": "more/tests", "messages": "more/messages"]
        return lists[a.id].flatMap { URL(string: "firka://\($0)") }
    }
}
