import CryptoKit
import Foundation

/// Órarend › Apple Naptár, the part without EventKit: which events a refresh adds, changes and removes in the
/// dedicated calendar. Firka's events carry an opaque key (`marker`) in their URL field; an event without one is the
/// user's own and is never touched.
enum CalendarPlan {
    /// An event in the dedicated calendar. `key`: Firka's occurrence key, read back from its URL (nil: the user's own).
    struct Event: Equatable { var id: String; var key: String?; var title: String; var start: Date; var end: Date; var room: String? }
    /// A lesson as exported: only subject, start, end and room.
    struct Want: Equatable { var key: String; var title: String; var start: Date; var end: Date; var room: String? }
    struct Plan: Equatable {
        var add: [Want] = []
        var update: [Update] = []
        var remove: [String] = []
        var isEmpty: Bool { add.isEmpty && update.isEmpty && remove.isEmpty }
    }
    struct Update: Equatable { var event: String; var to: Want }

    /// One per lesson occurrence: its id on its school day (a time change that day updates the event; another day is
    /// another occurrence). Hashed: the school system's ids stay out of the calendar.
    static func key(_ l: Lesson) -> String {
        let digest = SHA256.hash(data: Data("\(l.id)|\(l.start.startOfDay.timeIntervalSince1970)".utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    static func marker(_ key: String) -> URL { URL(string: "firka-orarend:\(key)")! }
    static func key(from url: URL?) -> String? {
        guard let url, url.scheme == "firka-orarend" else { return nil }
        return url.absoluteString.dropFirst("firka-orarend:".count).description
    }

    /// The timetable's lessons as the calendar shows them: no school-calendar entries, no cancelled or hidden lessons.
    static func wanted(_ lessons: [Lesson], hidden: (Lesson) -> Bool = { _ in false }) -> [Want] {
        lessons.filter { !$0.isEvent && !$0.cancelled && !hidden($0) }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
            .map { Want(key: key($0), title: $0.title, start: $0.start, end: $0.end, room: $0.room) }
    }

    /// Only within `verified` (the weeks that loaded): a week that didn't keeps its events as they are.
    static func plan(want: [Want], have: [Event], verified: [DateInterval]) -> Plan {
        func inside(_ d: Date) -> Bool { verified.contains { $0.start <= d && d < $0.end } }
        var plan = Plan()
        var ours = Dictionary(grouping: have.filter { $0.key != nil && inside($0.start) }) { $0.key! }
        for w in want where inside(w.start) {
            guard let found = ours.removeValue(forKey: w.key) else { plan.add.append(w); continue }
            let e = found[0]
            if (e.title, e.start, e.end, e.room) != (w.title, w.start, w.end, w.room) { plan.update.append(Update(event: e.id, to: w)) }
            plan.remove += found.dropFirst().map(\.id)  // an interrupted export's second copy
        }
        plan.remove += ours.values.flatMap { $0 }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map(\.id)
        return plan
    }
}

enum CalendarAccess { case notAsked, denied, writeOnly, full }
struct CalendarSource: Hashable, Identifiable { let id: String; let title: String }

/// What the export needs from the calendar database (EventKit; a fake in the tests). Every read and write is of one
/// calendar, the dedicated one.
protocol CalendarBackend: AnyObject {
    var access: CalendarAccess { get }
    func requestAccess() async -> Bool
    /// Accounts that take a new calendar.
    var sources: [CalendarSource] { get }
    var defaultSource: String? { get }
    func calendarExists(_ id: String) -> Bool
    func source(of calendar: String) -> String?
    func calendars(titled: String) -> [String]
    func createCalendar(title: String, source: String) throws -> String
    func removeCalendar(_ id: String) throws
    func events(in calendar: String, from: Date, to: Date) -> [CalendarPlan.Event]
    /// All or nothing: a failure leaves the calendar as it was.
    func apply(_ plan: CalendarPlan.Plan, to calendar: String) throws
}

/// Beállítások › Naptár: the manual "Naptár frissítése" into the "Firka – Órarend" calendar, and its removal.
@MainActor final class CalendarExport {
    static let title = "Firka – Órarend"
    struct Week { var start: Date; var lessons: [Lesson]; var loaded: Bool }
    struct Outcome: Equatable {
        var error: String?
        var added = 0, updated = 0, removed = 0
        var range: DateInterval?
        var skipped: [Date] = []
        var changed: Int { added + updated + removed }
        /// Settings' line after a refresh: what changed, the dates covered, and the weeks left as they were.
        var text: String {
            if let error { return error }
            var t = changed == 0 ? "Kész, nem volt változás." : "Kész: \(added) új, \(updated) módosult, \(removed) törölve."
            if let range { t += " \(range.start.hu("MMMd")) – \(range.end.adding(days: -1).hu("MMMd"))" }
            if !skipped.isEmpty {
                t += " Nem töltött be: \(skipped.map { $0.hu("MMMd") }.joined(separator: ", ")) hete, ott nem változott semmi."
            }
            return t
        }
    }

    let backend: CalendarBackend
    let defaults: UserDefaults
    init(backend: CalendarBackend, defaults: UserDefaults = .standard) { self.backend = backend; self.defaults = defaults }

    /// The account a new calendar goes to: the one picked, else the default calendar's, else the first.
    var source: String? {
        get {
            let ids = backend.sources.map(\.id)
            return [defaults.string(forKey: Pref.calendarSource), backend.defaultSource].compactMap { $0 }.first(where: ids.contains) ?? ids.first
        }
        set { defaults.set(newValue, forKey: Pref.calendarSource) }
    }

    /// The dedicated calendar: by its identifier, else by its name (a full sync can lose the identifier).
    var calendar: String? {
        if let id = defaults.string(forKey: Pref.calendarID), backend.calendarExists(id) { return id }
        let found = backend.calendars(titled: Self.title).first
        defaults.set(found, forKey: Pref.calendarID)
        return found
    }

    /// The weeks' lessons into the calendar; only the weeks that loaded are reconciled.
    func refresh(_ weeks: [Week], hidden: (Lesson) -> Bool = { _ in false }) -> Outcome {
        guard backend.access == .full else { return Outcome(error: Self.noAccess) }
        guard let first = weeks.map(\.start).min(), let last = weeks.map(\.start).max() else { return Outcome() }
        var out = Outcome(range: DateInterval(start: first, end: last.adding(days: 7)), skipped: weeks.filter { !$0.loaded }.map(\.start))
        let id: String
        if let c = calendar { id = c } else {
            guard let source, let made = try? backend.createCalendar(title: Self.title, source: source) else {
                out.error = "Nem sikerült létrehozni a „\(Self.title)” naptárat. A többi naptáradhoz nem nyúlt a Firka."
                return out
            }
            id = made
            defaults.set(id, forKey: Pref.calendarID)
        }
        let loaded = weeks.filter(\.loaded)
        let plan = CalendarPlan.plan(want: CalendarPlan.wanted(loaded.flatMap(\.lessons), hidden: hidden),
                                     have: backend.events(in: id, from: out.range!.start, to: out.range!.end),
                                     verified: loaded.map { DateInterval(start: $0.start, end: $0.start.adding(days: 7)) })
        do { try backend.apply(plan, to: id) } catch {
            out.error = "A naptár frissítése nem sikerült, nem változott semmi. Próbáld újra."
            return out
        }
        (out.added, out.updated, out.removed) = (plan.add.count, plan.update.count, plan.remove.count)
        return out
    }

    /// Firka's events out of the calendar (two years each way); the calendar too, unless the user's own events are in it.
    /// - Returns: what went wrong, nil when done.
    func remove() -> String? {
        guard backend.access == .full else { return Self.noAccess }
        if let id = calendar {
            let now = Date(), span = DateInterval(start: now.adding(days: -730), end: now.adding(days: 730))
            let all = backend.events(in: id, from: span.start, to: span.end)
            do {
                try backend.apply(CalendarPlan.Plan(remove: all.filter { $0.key != nil }.map(\.id)), to: id)
                if all.allSatisfy({ $0.key != nil }) { try backend.removeCalendar(id) }
            } catch { return "Nem sikerült törölni, próbáld újra." }
        }
        defaults.removeObject(forKey: Pref.calendarID)
        defaults.set(false, forKey: Pref.calendarSync)
        return nil
    }

    static let noAccess = "A Firkának nincs teljes hozzáférése a naptáradhoz (Beállítások › Adatvédelem › Naptárak)."
}
