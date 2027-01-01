import SwiftUI
import UserNotifications

// MARK: - Notifications: what changed between two syncs

enum Notifier {
    static let kinds: [(key: String, label: String)] = [
        ("notifyGrades", "Új jegyek"),
        ("notifyLessons", "Órarendi változások"),
        ("notifyHomework", "Házi feladatok, számonkérések"),
        ("notifyAbsences", "Hiányzások, késések"),
        ("notifyMessages", "Üzenetek, feljegyzések"),
    ]

    /// Those an account can send: Neptun has no homework, announced tests or absences.
    static func kinds(university: Bool) -> [(key: String, label: String)] {
        university ? kinds.filter { !["notifyHomework", "notifyAbsences"].contains($0.key) } : kinds
    }

    static func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// What stops notifications from arriving at all, in words for the settings screen; nil if nothing does.
    static func blocker(auth: UNAuthorizationStatus, refresh: UIBackgroundRefreshStatus, lowPower: Bool) -> String? {
        if auth == .denied { return "A Firka értesítései ki vannak kapcsolva az iOS Beállításokban." }
        if auth == .notDetermined { return "A Firka még nem kapott engedélyt értesítések küldésére." }
        if refresh != .available { return "Az Appfrissítés a háttérben ki van kapcsolva, ezért a Firka csak megnyitva frissül." }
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

    /// "Hétfő, 3. óra · 9:50–10:35": a lesson's day and time; the number only when KRÉTA gives one.
    static func lessonWhen(_ l: Lesson, now: Date) -> String {
        "\(weekday(l.start, now: now).capitalizedFirst)\(l.number.map { ", \($0). óra" } ?? "") · \(l.span)"
    }
    /// "hétfő", or "hétfő, jan. 25." outside `now`'s week: a bare weekday reads as this week's.
    static func weekday(_ d: Date, now: Date) -> String {
        d.startOfWeek == now.startOfWeek ? d.hu("EEEE") : "\(d.hu("EEEE")), \(d.hu("MMMd"))"
    }
    /// "Kedd, jan. 19.": a date, with its weekday, that stays right whenever it's read.
    static func dayText(_ d: Date) -> String { "\(d.hu("EEEE").capitalizedFirst), \(d.hu("MMMd"))" }
    /// A test's time: its lesson's number and time only when that lesson is certain and current (`HomeLogic.confirmedLesson`),
    /// else KRÉTA's own number for it; `verified`: the weeks this sync downloaded.
    static func testWhen(_ t: AnnouncedTest, lessons: [Lesson], verified: Set<Date>) -> String {
        let (number, time) = testPlace(t, lessons: lessons, verified: verified)
        return dayText(t.date) + (number.map { ", \($0)" } ?? "") + (time.map { " · \($0)" } ?? "")
    }
    /// A lesson the test's own number contradicts (a link the timetable hasn't moved yet) proves nothing; when that
    /// number is what changed (`renumbered`), neither does one without a number.
    private static func testPlace(_ t: AnnouncedTest, lessons: [Lesson], verified: Set<Date>, renumbered: Bool = false) -> (number: String?, time: String?) {
        guard let l = HomeLogic.confirmedLesson(of: t, in: lessons, verified: verified),
              t.lessonNumber == nil || l.number == t.lessonNumber || (l.number == nil && !renumbered) else { return (t.lessonNumber.map { "\($0). óra" }, nil) }
        return (l.number.map { "\($0). óra" }, l.testTime)
    }

    /// A lesson still ahead against what was known of it.
    struct LessonNews {
        var lesson: Lesson
        /// The same lesson as last known, for sure; nil: new, or not known to be the same.
        var was: Lesson?
        /// At another time than it was.
        var moved = false
        /// "112 → 204"
        var room: String?

        func path(now: Date) -> String {
            guard let a = was?.start else { return "" }
            let b = lesson.start, dates = a.startOfWeek != b.startOfWeek || b.startOfWeek != now.startOfWeek
            func at(_ d: Date) -> String { "\(d.hu("EEEE"))\(dates ? ", \(d.hu("MMMd"))" : ""), \(d.time)" }
            return a.startOfDay == b.startOfDay ? "\(at(a)) → \(b.time)" : "\(at(a)) → \(at(b))"
        }
    }

    /// The timetable's lessons matched with the known ones: by id and time; a moved one only when KRÉTA kept its id and
    /// nothing else can explain it (one lesson of that id and subject before and now, between weeks known both times). The
    /// ambiguous ones `certain` leaves out still count there: the id isn't at one place only. One under a new id is
    /// the known one only at the same time, with nothing else it could be.
    static func lessonNews(old: Snapshot, new: Snapshot, now: Date, isHidden: (Lesson) -> Bool) -> [LessonNews] {
        let known = old.compared.lessons.filter { !$0.isEvent }, current = Lesson.certain(new.lessons).filter { !$0.isEvent }
        func places(_ ls: [Lesson]) -> [String: Set<Date>] {
            Dictionary(grouping: ls.filter { !$0.isEvent }, by: \.id).mapValues { Set($0.map(\.start)) }
        }
        let knownBy = Dictionary(grouping: known, by: \.id), were = places(old.lessons + known), are = places(new.lessons)
        let knownWeeks = old.syncedWeeks.union(known.map(\.start.startOfWeek)), weeks = Set(current.map(\.start.startOfWeek)).intersection(new.syncedWeeks)
        return current.filter { $0.end > now && !isHidden($0) }.compactMap { l in
            let before = knownBy[l.id] ?? [], day = l.start.startOfDay, was = were[l.id] ?? [], nowAt = are[l.id] ?? []
            var n = LessonNews(lesson: l, was: before.first { $0.start == l.start })
            if n.was == nil, !new.university {
                func onDay(_ ds: Set<Date>) -> Int { ds.count { $0.startOfDay == day } }
                var one: Lesson?
                if onDay(was) == 1, onDay(nowAt) == 1 {
                    one = before.first { $0.start.startOfDay == day }
                } else if was.count == 1, nowAt.count == 1, before.count == 1, before[0].start >= now.startOfDay, weeks.contains(before[0].start.startOfWeek),
                          weeks.contains(l.start.startOfWeek), knownWeeks.contains(l.start.startOfWeek) {
                    one = before[0]
                }
                if let one, let s = one.subject?.id.meaningful, s == l.subject?.id.meaningful {
                    if isHidden(one) { return nil }
                    (n.was, n.moved) = (one, true)
                }
                // logged by the teacher, a planned lesson gets a new id: the same one if it's the subject's only lesson at
                // that time before and now (ambiguous rows count too), and the old id is gone from there
                if n.was == nil, let s = l.subject?.id.meaningful {
                    func ids(_ ls: [Lesson]) -> Set<String> {
                        Set(ls.filter { !$0.isEvent && $0.start == l.start && $0.subject?.id.meaningful == s }.map(\.id))
                    }
                    let then = ids(old.lessons + known)
                    if then.count == 1, let id = then.first, ids(new.lessons).count == 1, are[id]?.contains(l.start) != true {
                        n.was = known.first { $0.id == id && $0.start == l.start }
                    }
                }
            }
            // a room is its subject's: another subject under the same id didn't move from it
            if !new.university, let w = n.was, let whose = w.roomOwner, whose == l.roomOwner,
               let a = w.room?.knownRoom?.spaced, let b = l.room?.knownRoom?.spaced, a.lowercased() != b.lowercased() { n.room = "\(a) → \(b)" }
            return n
        }
    }

    /// What changed on a known test, by its own record only; nil: nothing, or it's over.
    private static func edited(_ t: AnnouncedTest, was: AnnouncedTest, new: Snapshot, now: Date) -> Item? {
        func differ(_ a: String?, _ b: String?) -> Bool {
            guard let a = a?.spaced, let b = b?.spaced else { return false }
            return a.lowercased() != b.lowercased()
        }
        let date = t.date.startOfDay != was.date.startOfDay
        let number = t.lessonNumber != nil && was.lessonNumber != nil && t.lessonNumber != was.lessonNumber
        let news = [differ(was.topic, t.topic) ? "Új témakör: \(t.topic?.meaningful ?? "")" : nil, differ(was.mode, t.mode) ? "Új típus: \(t.mode?.meaningful ?? "")" : nil].compactMap { $0 }
        guard t.date.startOfDay >= now.startOfDay, date || number || !news.isEmpty else { return nil }
        let (lessons, verified) = new.testLessons
        let place = testPlace(t, lessons: lessons, verified: verified, renumbered: number), type = t.mode?.lowercased() ?? ""
        let word = ["dolgozat", "témazáró", "felelet"].first(where: type.contains) ?? "számonkérés"
        let from = was.date.hu("MMMd"), to = t.date.hu("MMMd"), numbers = "\(was.lessonNumber ?? 0). óra → \(t.lessonNumber ?? 0). óra"
        let at: [String?] = date ? ["\(from.capitalizedFirst) → \(to)", [place.number, place.time].compactMap { $0 }.joined(separator: " · ").nilIfEmpty]
            : number ? ["\(dayText(t.date)) · \(numbers)", place.time] : [testWhen(t, lessons: lessons, verified: verified)]
        let line = date ? "\(from) → \(to)" : number ? "\(to), \(numbers)" : news.joined(separator: " · ").replacingOccurrences(of: "Ú", with: "ú", options: .anchored)
        return Item(title: "Módosult a \(word)\(date || number ? " időpontja" : ""): \(t.subject.name)", body: at.compactMap { $0 } + news,
                    line: "\(t.subject.name) · \(line)", target: t.id)
    }

    /// A known homework's deadline on another day; nil: the same, over, or the homework is done.
    private static func edited(_ h: Homework, was: Homework, now: Date) -> Item? {
        guard let days = Calendar.hu.dateComponents([.day], from: was.due.startOfDay, to: h.due.startOfDay).day, days != 0,
              h.due.startOfDay >= now.startOfDay, h.done != true else { return nil }
        let path = "\(was.due.hu("MMMd")) → \(h.due.hu("MMMd"))"
        return Item(title: "Módosult a határidő: \(h.subject.name)", body: ["\(path.capitalizedFirst) (\(abs(days)) nappal \(days < 0 ? "korábban" : "később"))"],
                    line: "\(h.subject.name) · \(path)", target: h.id)
    }

    #if DEBUG
    /// Tests: the alerts handed to iOS, in order.
    nonisolated(unsafe) static var sent: [Alert] = []
    #endif

    /// Only for what is downloaded with the app left: in front the user sees the changes on screen.
    static func post(old: Snapshot, new: Snapshot, server: Bool) {
        // Meglepetésjegyek alone decides what a grade alert says (Notifier.changes); nothing else masks it
        for a in toPost(old: old, new: new, server: server, enabled: Pref.on, surprise: Pref.on(Pref.surpriseGrades),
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
        // An empty name: the profile failed in that sync, the rest of it is still what to compare with.
        guard old.updated != nil, old.studentName.isEmpty || old.studentName == new.studentName else { return [] }
        var out: [Alert] = []
        func add(_ id: String, _ one: String, _ many: (Int) -> String, _ lines: [String]) {
            if !lines.isEmpty { out.append(Alert(id: id, title: lines.count == 1 ? one : many(lines.count), lines: Array(lines.prefix(5)))) }
        }
        /// One change says the most in its own words; several of a kind are a count and a line each.
        func add(_ id: String, _ items: [Item], many: (Int) -> String, day: Date? = nil) {
            guard let first = items.first else { return }
            out.append(items.count == 1 ? Alert(id: id, title: first.title, lines: first.body, day: day, target: first.target)
                                        : Alert(id: id, title: many(items.count), lines: items.prefix(5).map(\.line), day: day))
        }
        /// One notification per day, so its tap has one day to open.
        /// `once`: a weekly lesson's change that says exactly the same a week later is told once; another room or substitute
        /// there is its own news.
        func addByDay(_ id: String, _ news: [LessonNews], once: Bool = false, many: (Int) -> String, item: (LessonNews, _ now: Date) -> Item) {
            var told = news
            if once {
                var seen: Set<[String]> = []
                // compared without its date: as if said in its own week
                told = news.sorted { $0.lesson.start < $1.lesson.start }.filter {
                    let i = item($0, $0.lesson.start)
                    return seen.insert([i.title, i.line] + i.body).inserted
                }
            }
            let all = told.map { (day: $0.lesson.start.startOfDay, item: item($0, now)) }
            for (day, ls) in Dictionary(grouping: all, by: \.day).sorted(by: { $0.key < $1.key }) { add(id, ls.map(\.item), many: many, day: day) }
        }

        // a kind that came back empty after a stale session is compared with the ids it had (knownIDs; messages also
        // by source, "messages.p"); a list that never loaded has no baseline yet: its first download is one
        func diff<T: Identifiable>(_ kind: String, _ a: [T], _ b: [T]) -> [T] where T.ID == String {
            if ["grades", "absences", "homework", "tests"].contains(kind) && !old.loadedHistory.contains(kind) { return [] }
            let known = (old.knownIDs ?? [:]).filter { $0.key == kind || $0.key.hasPrefix(kind + ".") }.values.joined()
            let seen = Set(a.map(\.id)).union(known)
            return b.filter { !seen.contains($0.id) }
        }

        if enabled("notifyGrades") {
            // with surprise grades on, don't spoil the value in the notification
            add("grades", "Új jegy érkezett", { "\($0) új jegy érkezett" },
                diff("grades", old.grades, new.grades).map { "\($0.subject.name): \(surprise ? "új jegy" : $0.said)" })
            // the same grade with another value: the teacher corrected it
            let was = Dictionary(old.grades.map { ($0.id, $0.said) }, uniquingKeysWith: { a, _ in a })
            add("edited", "Módosult egy jegy", { "\($0) jegy módosult" }, new.grades.compactMap { g in
                guard let before = was[g.id], before.spaced != g.said.spaced else { return nil }
                return "\(g.subject.name): \(surprise ? "módosult" : "\(before) → \(g.said)")"
            })
        }
        if enabled("notifyLessons"), !old.lessons.isEmpty {
            // one alert per lesson: a cancellation says it all, a new time names the room and the substitute too, a substitution the room
            let ahead = lessonNews(old: old, new: new, now: now, isHidden: isHidden), on = ahead.filter { !$0.lesson.cancelled }
            func substituted(_ n: LessonNews) -> Bool { n.lesson.substitute != nil && n.was?.substitute != n.lesson.substitute }
            func who(_ n: LessonNews) -> String { n.lesson.substitute?.renamedTeacher ?? "" }
            addByDay("cancelled", ahead.filter { $0.lesson.cancelled && $0.was?.cancelled != true }, many: { "\($0) elmaradt óra" }) { n, now in
                Item(title: "Elmarad: \(n.lesson.title)", body: [lessonWhen(n.lesson, now: now)], line: "\(n.lesson.title) · \(lessonWhen(n.lesson, now: now).lowercased())")
            }
            addByDay("moved", on.filter(\.moved), once: true, many: { "\($0) áthelyezett óra" }) { n, now in
                let path = n.path(now: now)
                return Item(title: "Áthelyezett óra: \(n.lesson.title)",
                     body: [path.capitalizedFirst, (n.room ?? n.lesson.room?.knownRoom?.spaced).map { "Terem: \($0)" }, substituted(n) ? "Helyettesít: \(who(n))" : nil].compactMap { $0 },
                     line: "\(n.lesson.title) · \(path)")
            }
            addByDay("substituted", on.filter { !$0.moved && substituted($0) }, many: { "\($0) helyettesítés" }) { n, now in
                let l = n.lesson
                return Item(title: "Helyettesítés: \(l.title)",
                            body: [lessonWhen(l, now: now) + (n.room == nil ? l.room?.knownRoom?.meaningful.map { " · \($0)" } ?? "" : ""), "Helyettesít: \(who(n))"] + (n.room.map { ["Terem: \($0)"] } ?? []),
                            line: "\(l.title) · \(weekday(l.start, now: now)) \(l.start.time): \(who(n))" + (n.room.map { " · terem: \($0)" } ?? ""))
            }
            addByDay("room", on.filter { !$0.moved && !substituted($0) && $0.room != nil }, once: true, many: { "\($0) teremváltozás" }) { n, now in
                Item(title: "Teremváltozás: \(n.lesson.title)", body: [lessonWhen(n.lesson, now: now), n.room ?? ""],
                     line: "\(n.lesson.title) · \(weekday(n.lesson.start, now: now)) \(n.lesson.start.time): \(n.room ?? "")")
            }
        }
        if enabled("notifyHomework") {
            add("homework", diff("homework", old.homework, new.homework).map { h in
                Item(title: "Új házi feladat: \(h.subject.name)", body: ["Határidő: \(dayText(h.due).lowercased())"],
                     line: "\(h.subject.name) · határidő: \(h.due.hu("MMMd"))", target: h.id)
            }, many: { "\($0) új házi feladat" })
            let known = old.compared
            let dues = known.homework.byID
            add("homeworkEdited", new.homework.compactMap { h in dues[h.id].flatMap { edited(h, was: $0, now: now) } }, many: { "\($0) határidő módosult" })
            let (lessons, verified) = new.testLessons
            add("tests", diff("tests", old.tests, new.tests).map { t in
                Item(title: "Új számonkérés: \(t.subject.name)", body: [t.line, testWhen(t, lessons: lessons, verified: verified)],
                     line: [t.subject.name, t.topic?.meaningful ?? t.mode?.meaningful].compactMap { $0 }.joined(separator: ": ")
                         + " · \(dayText(t.date).lowercased())", target: t.id)
            }, many: { "\($0) új számonkérés" })
            let tests = known.tests.byID
            add("testsEdited", new.tests.compactMap { t in tests[t.id].flatMap { edited(t, was: $0, new: new, now: now) } }, many: { "\($0) számonkérés módosult" })
        }
        if enabled("notifyAbsences") {
            // "Jan. 18., 1. óra": the day and lesson an absence is for
            let at = { (a: Absence) in a.date.hu("MMMd").capitalizedFirst + (a.lessonNumber.map { ", \($0). óra" } ?? "") }
            add("absences", diff("absences", old.absences, new.absences).map { a in
                let minutes = a.late ? Absence.validLateMinutes(a.lateMinutes).map { "\($0) perc · " } ?? "" : ""
                return Item(title: "\(a.late ? "Új késés" : "Új hiányzás"): \(a.subject.name)", body: ["\(at(a)) · \(minutes)\(a.state.name.lowercased())"],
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
            // who and what (never the text); the sender as renamed, without the role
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
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(a.id)-\(UUID().uuidString)", content: content(a), trigger: nil)) { error in
            if let error { log.error("notification not shown: \(logSummary(error), privacy: .public)") }
        }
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
    static let threads = ["grades": "grades", "edited": "grades", "cancelled": "timetable", "moved": "timetable", "substituted": "timetable",
                          "room": "timetable", "tests": "tests", "testsEdited": "tests", "homework": "homework", "homeworkEdited": "homework",
                          "absences": "absences", "unexcused": "absences", "messages": "messages"]

    /// Where a tap opens Firka, as the server's notifications do (poll.mjs `tabs`): a timetable change on its day,
    /// the others their list.
    static func link(_ a: Alert) -> URL? {
        if let day = a.day { return AppTab.timetable(day: day) }
        guard let thread = threads[a.id] else { return nil }
        switch thread {
        case "grades", "absences": return AppTab(rawValue: thread)?.url
        case "homework", "tests", "messages":
            let list = URL(string: "firka://more/\(thread)")
            // one message, test or homework: its own page (the app checks it's still there, else opens the list)
            return a.target.flatMap { list?.appendingPathComponent($0) } ?? list
        default: return nil
        }
    }
}
