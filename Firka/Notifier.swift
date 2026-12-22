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
        /// The one message, test or homework it's about: its own page (a list of several: the list).
        var target: String? = nil
    }

    /// One change: its notification alone (`title`, `body`), or its line among several of a kind (`line`).
    struct Item { var title: String; var body: [String]; var line: String; var target: String? = nil }

    /// "Hétfő, 3. óra · 09:50–10:35": a lesson's day and time; the number only when KRÉTA gives one.
    static func lessonWhen(_ l: Lesson) -> String {
        "\(l.start.hu("EEEE").capitalizedFirst)\(l.number.map { ", \($0). óra" } ?? "") · \(l.start.time)–\(l.end.time)"
    }
    /// "Kedd, jan. 19.": a date, with its weekday, that stays right whenever it's read.
    static func dayText(_ d: Date) -> String { "\(d.hu("EEEE").capitalizedFirst), \(d.hu("MMMd"))" }
    /// A test's time: its lesson's number and time only when that lesson is certain and current (`HomeLogic.confirmedLesson`),
    /// else KRÉTA's own number for it; `verified`: the weeks this sync downloaded.
    static func testWhen(_ t: AnnouncedTest, lessons: [Lesson], verified: Set<Date>) -> String {
        guard let l = HomeLogic.confirmedLesson(of: t, in: lessons, verified: verified) else { return dayText(t.date) + (t.lessonNumber.map { ", \($0). óra" } ?? "") }
        let n = l.number.map { ", \($0). óra" } ?? ""
        return dayText(t.date) + n + (l.cancelled ? " · az óra elmarad" : " · \(l.start.time)–\(l.end.time)")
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
        /// One change says the most in its own words; several of a kind are a count and a line each.
        func add(_ id: String, _ items: [Item], many: (Int) -> String, day: Date? = nil) {
            guard let first = items.first else { return }
            out.append(items.count == 1 ? Alert(id: id, title: first.title, lines: first.body, day: day, target: first.target)
                                        : Alert(id: id, title: many(items.count), lines: items.prefix(5).map(\.line), day: day))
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
                add("cancelled", ls.map { Item(title: "Elmarad: \($0.title)", body: [lessonWhen($0)], line: "\($0.title) · \(lessonWhen($0).lowercased())") },
                    many: { "\($0) elmaradt óra" }, day: day)
            }
            for (day, ls) in byDay(future.filter { !$0.cancelled && $0.substitute != nil && wasSubst[occurrence($0)] != $0.substitute }) {
                add("substituted", ls.map { l in
                    let who = l.substitute?.renamedTeacher ?? ""
                    return Item(title: "Helyettesítés: \(l.title)", body: [lessonWhen(l) + (l.room?.meaningful.map { " · \($0)" } ?? ""), "Helyettesít: \(who)"],
                                line: "\(l.title) · \(l.start.hu("EEEE")) \(l.start.time): \(who)")
                }, many: { "\($0) helyettesítés" }, day: day)
            }
        }
        if enabled("notifyHomework") {
            add("homework", diff("homework", old.homework, new.homework).map { h in
                Item(title: "Új házi feladat: \(h.subject.name)", body: ["Határidő: \(dayText(h.due).lowercased())"],
                     line: "\(h.subject.name) · határidő: \(h.due.hu("MMMd"))", target: h.id)
            }, many: { "\($0) új házi feladat" })
            add("tests", diff("tests", old.tests, new.tests).map { t in
                Item(title: "Új számonkérés: \(t.subject.name)", body: [t.line, testWhen(t, lessons: new.lessons, verified: new.syncedWeeks)],
                     line: [t.subject.name, t.topic?.meaningful ?? t.mode?.meaningful].compactMap { $0 }.joined(separator: ": ")  // #204
                         + " · \(dayText(t.date).lowercased())", target: t.id)
            }, many: { "\($0) új számonkérés" })
        }
        if enabled("notifyAbsences") {
            // "Jan. 18., 1. óra": the day and lesson an absence is for
            let at = { (a: Absence) in a.date.hu("MMMd").capitalizedFirst + (a.lessonNumber.map { ", \($0). óra" } ?? "") }
            add("absences", diff("absences", old.absences, new.absences).map { a in
                let minutes = a.late ? Absence.validLateMinutes(a.lateMinutes).map { "\($0) perc · " } ?? "" : ""
                return Item(title: "\(a.late ? "Új késés" : "Új hiányzás"): \(a.subject.name)", body: ["\(at(a)) · \(minutes)\(a.stateShort.lowercased())"],
                            line: "\(a.subject.name): \(a.stateLabel)")
            }, many: { "\($0) új hiányzás/késés" })
            // KRÉTA keeps the absence and changes its state; unexcused is the one that matters
            let wasUnexcused = Dictionary(old.absences.map { ($0.id, $0.state == .unexcused) }, uniquingKeysWith: { a, _ in a })
            add("unexcused", new.absences.filter { $0.state == .unexcused && wasUnexcused[$0.id] == false }.map { a in
                Item(title: "Igazolatlan lett: \(a.subject.name)", body: ["\(at(a)) · \(a.late ? "késés" : "hiányzás")"],
                     line: "\(a.subject.name): \(a.stateLabel)")
            }, many: { "\($0) mulasztás igazolatlan lett" })
        }
        if enabled("notifyMessages") {
            // A source's first list (e.g. the first sync with teacher messages) would otherwise announce years of them.
            let baseline = old.messages + new.messages.filter { !old.messageSources.contains($0.source) }
            // who and what (#186: never the text); the sender as renamed, without the role
            let sender = Dictionary(new.messageList.map { ($0.id, $0.author?.renamedTeacher) }, uniquingKeysWith: { a, _ in a })
            add("messages", diff("messages", baseline, new.messages).map { m in
                let who = sender[m.id] ?? nil
                return Item(title: who.map { "Új üzenet: \($0)" } ?? "Új üzenet", body: [m.title], line: who.map { "\($0): \(m.title)" } ?? m.title, target: m.id)
            }, many: { "\($0) új üzenet" })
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
        if let thread = threads[a.id] { c.threadIdentifier = thread }  // iOS stacks them by topic
        return c
    }

    /// Notifications stack by topic: grades, timetable, tests, homework, absences, messages.
    static let threads = ["grades": "grades", "edited": "grades", "cancelled": "timetable", "substituted": "timetable", "tests": "tests",
                          "homework": "homework", "absences": "absences", "unexcused": "absences", "messages": "messages"]

    /// Where a tap opens Firka, as the server's notifications do (poll.mjs `tabs`, #177): a timetable change on its day,
    /// the others their list.
    static func link(_ a: Alert) -> URL? {
        if let day = a.day { return AppTab.timetable(day: day) }
        let lists = ["grades": "grades", "edited": "grades", "absences": "absences", "unexcused": "absences",
                     "homework": "more/homework", "tests": "more/tests", "messages": "more/messages"]
        guard let list = lists[a.id], let url = URL(string: "firka://\(list)") else { return nil }
        // one message, test or homework: its own page (the app checks it's still there, else opens the list)
        if let target = a.target, list.hasPrefix("more/") { return url.appendingPathComponent(target) }
        return url
    }
}
