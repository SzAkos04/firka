import CryptoKit
import Foundation

/// Beállítások › Naptár, the part without EventKit: which events a refresh adds, changes and removes in the
/// dedicated calendar. Firka's events carry an opaque key (`marker`) in their URL field; an event without a
/// well-formed one is the user's own and is never touched. Two with the same key can't be told apart (the user's copy
/// of Firka's event carries its marker too), so neither is touched. The backend checks again at the write that each
/// event it changes is still in the calendar with the key planned (`Ref`).
enum CalendarPlan {
    /// An event in the dedicated calendar. `key`: Firka's occurrence key, read back from its URL (nil: the user's own).
    struct Event: Equatable { var id: String; var key: String?; var title: String; var start: Date; var end: Date; var room: String? }
    /// A lesson as exported: only subject, start, end and room.
    struct Want: Equatable { var key: String; var title: String; var start: Date; var end: Date; var room: String? }
    struct Plan: Equatable {
        var add: [Want] = []
        var update: [Update] = []
        var remove: [Ref] = []
        /// Events left alone because another one carries the same key.
        var ambiguous = 0
        var isEmpty: Bool { add.isEmpty && update.isEmpty && remove.isEmpty }
    }
    /// Firka's event `event`, if it still carries `to.key` when written.
    struct Update: Equatable { var event: String; var to: Want }
    /// An event to remove, if it still carries `key` when removed.
    struct Ref: Equatable { var id: String; var key: String }
    /// What a write actually did: an event the user deleted meanwhile isn't removed again, one to update is made again.
    struct Applied: Equatable { var added = 0, updated = 0, removed = 0 }

    /// One per lesson occurrence: its id on its school day (a time change that day updates the event; another day is
    /// another occurrence). Hashed: the school system's ids stay out of the calendar.
    static func key(_ l: Lesson) -> String {
        let digest = SHA256.hash(data: Data("\(l.id)|\(l.start.startOfDay.timeIntervalSince1970)".utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    /// An event's place; missing and blank are both none, so neither is a false change. Not `knownRoom`: a "-" exported by
    /// an earlier version is a change, which clears it.
    static func room(_ r: String?) -> String? { r.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
    static func marker(_ key: String) -> URL { URL(string: "firka-orarend:\(key)")! }
    /// The key of a marker of exactly Firka's shape (32 lowercase hex digits), else nil. Shape only: whether the event
    /// is still Firka's is checked again at the write.
    static func key(from url: URL?) -> String? {
        guard let url, url.scheme == "firka-orarend" else { return nil }
        let k = url.absoluteString.dropFirst("firka-orarend:".count)
        return k.count == 32 && k.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) ? String(k) : nil
    }

    /// The timetable's lessons as the calendar shows them: no school-calendar entries, no cancelled or hidden lessons,
    /// none ending before it starts (EventKit would refuse the whole batch). One per occurrence: of copies that
    /// disagree, the earliest wins, then by title and room, so the order they came in doesn't matter.
    static func wanted(_ lessons: [Lesson], hidden: (Lesson) -> Bool = { _ in false }) -> [Want] {
        func rank(_ w: Want) -> (Date, Date, String, String) { (w.start, w.end, w.title, w.room ?? "") }
        var byKey: [String: Want] = [:]
        for l in lessons where !l.isEvent && !l.cancelled && !hidden(l) && l.end > l.start {
            let w = Want(key: key(l), title: l.title, start: l.start, end: l.end, room: l.room?.knownRoom)
            if let had = byKey[w.key], rank(had) <= rank(w) { continue }
            byKey[w.key] = w
        }
        return byKey.values.sorted { ($0.start, $0.key) < ($1.start, $1.key) }
    }

    /// Only within `verified` (the weeks that loaded): a week that didn't keeps its events as they are. Copies are
    /// found among all of `have`, so a copy outside the verified weeks still protects the one inside.
    static func plan(want: [Want], have: [Event], verified: [DateInterval]) -> Plan {
        func inside(_ d: Date) -> Bool { verified.contains { $0.start <= d && d < $0.end } }
        var plan = Plan()
        let all = Dictionary(grouping: have.filter { $0.key != nil }) { $0.key! }
        let copied = Set(all.filter { $0.value.count > 1 }.keys)  // which one is Firka's can't be told
        plan.ambiguous = copied.reduce(0) { $0 + all[$1]!.count }
        let ours = Dictionary(grouping: have.filter { $0.key != nil && inside($0.start) && !copied.contains($0.key!) }) { $0.key! }
        var left = ours
        for w in want where inside(w.start) && !copied.contains(w.key) {
            guard let e = left.removeValue(forKey: w.key)?.first else { plan.add.append(w); continue }
            if (e.title, e.start, e.end, room(e.room)) != (w.title, w.start, w.end, w.room) { plan.update.append(Update(event: e.id, to: w)) }
        }
        plan.remove += left.values.flatMap { $0 }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.map { Ref(id: $0.id, key: $0.key!) }
        return plan
    }
}

enum CalendarAccess { case notAsked, denied, writeOnly, full }
struct CalendarSource: Hashable, Identifiable { let id: String; let title: String }

/// What the export needs from the calendar database (EventKit; a fake in the tests). Every read and write is of one
/// calendar, the dedicated one. On the main actor, as the export and Settings that use it: one store, never shared
/// across threads.
@MainActor protocol CalendarBackend: AnyObject {
    var access: CalendarAccess { get }
    func requestAccess() async -> Bool
    /// Accounts that take a new calendar.
    var sources: [CalendarSource] { get }
    var defaultSource: String? { get }
    func calendarExists(_ id: String) -> Bool
    func source(of calendar: String) -> String?
    func calendars(titled: String) -> [String]
    func createCalendar(title: String, source: String) throws -> String
    func events(in calendar: String, from: Date, to: Date) throws -> [CalendarPlan.Event]
    /// All or nothing: a failure leaves the calendar as it was. Checks access first, even for an empty plan, and changes
    /// or removes only an event still in `calendar` with the key planned; an update whose event no longer is makes it
    /// again.
    @discardableResult func apply(_ plan: CalendarPlan.Plan, to calendar: String) throws -> CalendarPlan.Applied
}

/// Beállítások › Naptár: the manual "Naptár frissítése" into the "Firka – Órarend" calendar, the refresh after a sync,
/// and the removal.
@MainActor final class CalendarExport {
    static let title = "Firka – Órarend"
    struct Week { var start: Date; var lessons: [Lesson]; var loaded: Bool }
    struct Outcome: Equatable {
        var error: String?
        var added = 0, updated = 0, removed = 0
        var range: DateInterval?
        var skipped: [Date] = []
        var ambiguous = 0
        var changed: Int { added + updated + removed }
        /// Settings' line after a refresh: what changed, the dates covered, and the weeks left as they were.
        var text: String {
            if let error { return error }
            // with weeks left as they were, never "the calendar is current"
            let counts = "\(added) új, \(updated) módosított, \(removed) törölt óra."
            var t = skipped.isEmpty ? (changed == 0 ? "A naptár naprakész." : "Kész: " + counts)
                : (changed == 0 ? "Részben frissült: a letöltött hetek naprakészek." : "Részben frissült: " + counts)
            if let range { t += " Időszak: \(range.start.hu("MMMd")) – \(range.end.adding(days: -1).hu("MMMd"))" }
            if !skipped.isEmpty {
                t += " Nem sikerült letölteni, ezért nem változott: \(skipped.map { "\($0.hu("MMMd")) – \($0.adding(days: 6).hu("MMMd"))" }.joined(separator: ", "))"  // the dates end in their own period
            }
            if ambiguous > 0 { t += " " + CalendarExport.copiesText(ambiguous) }
            return t
        }
    }

    /// What the refresh after a sync remembers, and Settings shows.
    struct State: Codable, Equatable {
        /// The last automatic write, tried or done: the next one is an hour later at the earliest.
        var tried: Date?
        /// The last time the weeks a sync doesn't bring were downloaded to compare: hourly too, a sync comes at every opening.
        var looked: Date?
        /// The last successful refresh, by hand too.
        var refreshed: Date?
        /// What the last automatic one couldn't do.
        var notice: String?
        /// Each week's lessons as last exported (`marks`).
        var weeks: [String: String] = [:]
    }
    var state: State {
        get { defaults.data(forKey: Pref.calendarAuto).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Pref.calendarAuto) }
    }
    /// The button's refreshes now running, by their defaults (Settings' instances share them; a test has its own).
    private static var byHand: [ObjectIdentifier: Int] = [:]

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

    /// The dedicated calendar: only the one Firka made, by the identifier it saved. A name proves nothing (the user's
    /// own calendar can have it), so a lost identifier is not looked up by name: see `unverified`.
    var calendar: String? {
        defaults.string(forKey: Pref.calendarID).flatMap { backend.calendarExists($0) ? $0 : nil }
    }
    /// No calendar of Firka's, but one with its name: perhaps Firka's after a resync lost its identifier, perhaps the
    /// user's. Firka neither writes nor removes it; the user decides in the Calendar app.
    var unverified: Bool { calendar == nil && !backend.calendars(titled: Self.title).isEmpty }
    /// Firka made a calendar and it isn't there now: only the button may make another.
    var gone: String? {
        guard defaults.string(forKey: Pref.calendarID) != nil, calendar == nil else { return nil }
        return unverified ? Self.unverifiedText : Self.goneText
    }
    static let goneText = "A „\(title)” naptár nincs meg, ezért nem frissül magától. Ha újra szeretnéd, koppints a „Naptár frissítése” gombra."
    static let unverifiedText = "Már van „\(title)” nevű naptárad, de a Firka nem tudja biztosan, hogy ő hozta létre, ezért nem módosítja. "
        + "Ha a Firkáé, töröld vagy nevezd át a Naptár appban, majd próbáld újra."

    /// Settings' switch. Each change starts a new period: a refresh tapped in an earlier one writes nothing, even with
    /// the switch back on.
    var enabled: Bool {
        get { defaults.bool(forKey: Pref.calendarSync) }
        set {
            defaults.set(newValue, forKey: Pref.calendarSync)
            defaults.removeObject(forKey: Pref.calendarAuto)  // what was exported before may be removed since
            bump(Pref.calendarPeriod)
        }
    }
    /// After the explanation's "Tovább": iOS's question, the switch set by its answer, and Settings' note for a refusal.
    /// The answer itself decides: the switch's stored value reaches the view later.
    func askAndEnable() async -> String? {
        let account = AppStore.account
        let granted = await backend.requestAccess()
        guard AppStore.account == account else { return nil }  // the switch is another account's by now
        enabled = granted
        return granted ? nil : Self.noAccess
    }

    /// In the defaults, not here: a reopened Settings has its own CalendarExport, and its changes must count too.
    @discardableResult private func bump(_ key: String) -> Int {
        let n = defaults.integer(forKey: key) + 1
        defaults.set(n, forKey: key)
        return n
    }

    /// A tap on "Naptár frissítése": syncs (`prepare`), downloads the weeks (`load`), then writes them (as
    /// `refresh(_:)`), bound to the moment of the tap. It writes only if no newer refresh started, the switch wasn't
    /// changed (not even turned off and on again) and nothing was removed meanwhile, and the school account is the
    /// same one.
    /// - account: the signed-in school account, nil when logged out (the store then says every week "loaded" and
    ///   empty, which would empty the calendar).
    /// - current: a week's lessons and whether they are known, read together and all at the write: a week downloaded
    ///   early may have changed (a sync) while a later one downloaded.
    /// - Returns: nil when the tap no longer stands, and nothing was written.
    func refresh(starts: [Date], account: @MainActor () -> String?, prepare: @MainActor () async -> Void = {},
                 load: @MainActor (Date) async -> Void, current: @MainActor (Date) -> Week,
                 hidden: (Lesson) -> Bool = { _ in false }) async -> Outcome? {
        let key = ObjectIdentifier(defaults)
        Self.byHand[key, default: 0] += 1
        defer { Self.byHand[key, default: 1] -= 1 }
        return await bound(starts: starts, account: account, prepare: prepare, load: load, current: current, hidden: hidden)
    }

    /// After a successful foreground sync: the same refresh, only with the export on, full access, Firka's calendar
    /// there (it never makes one: the account is picked before the first tap, and a deleted one stays deleted), no tap
    /// running, a week's lessons differing from what was last exported, and at most once an hour.
    func refreshAfterSync(starts: [Date], account: @MainActor () -> String?, load: @MainActor (Date) async -> Void,
                          current: @MainActor (Date) -> Week, hidden: (Lesson) -> Bool = { _ in false }, now: Date = Date()) async {
        func hourSince(_ d: Date?) -> Bool { d.map { abs(now.timeIntervalSince($0)) >= 3600 } ?? true }  // a clock set back too
        func due() -> Bool { hourSince(state.tried) }
        func changed(_ weeks: [Week]) -> Bool {
            let seen = state.weeks
            return Self.marks(weeks, hidden: hidden).contains { seen[$0.key] != $0.value }
        }
        guard enabled, backend.access == .full, calendar != nil, Self.byHand[ObjectIdentifier(defaults), default: 0] == 0, due()
        else { return }
        guard changed(starts.map(current)) || hourSince(state.looked) else { return }
        state.looked = now
        let out = await bound(starts: starts, account: account, load: load, current: current, hidden: hidden, now: now) { weeks in
            // unchanged, but a week is missing or was last time: gone through again only for what the section says of it
            guard calendar != nil, due(),
                  changed(weeks) || weeks.contains(where: \.loaded) && (state.notice != nil || weeks.contains { !$0.loaded }) else { return false }
            state.tried = now
            return true
        }
        guard let out else { return }
        state.notice = out.error ?? (out.skipped.isEmpty && out.ambiguous == 0 ? nil : out.text)
    }

    /// A loaded week's lessons as they would be written, hashed, by the week.
    private static func marks(_ weeks: [Week], hidden: (Lesson) -> Bool) -> [String: String] {
        Dictionary(weeks.filter(\.loaded).map { w in
            let text = String(describing: CalendarPlan.wanted(w.lessons, hidden: hidden))
            return (mark(w.start), SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined())
        }) { $1 }
    }
    private static func mark(_ week: Date) -> String { String(Int(week.timeIntervalSince1970)) }

    /// A refresh bound to the moment it started. `write` says, of the weeks as they are then, whether to go on.
    private func bound(starts: [Date], account: @MainActor () -> String?, prepare: @MainActor () async -> Void = {},
                       load: @MainActor (Date) async -> Void, current: @MainActor (Date) -> Week,
                       hidden: (Lesson) -> Bool, now: Date = Date(), write: ([Week]) -> Bool = { _ in true }) async -> Outcome? {
        guard let owner = account() else { return nil }
        let run = bump(Pref.calendarRun), period = defaults.integer(forKey: Pref.calendarPeriod)
        var stands: Bool {
            defaults.integer(forKey: Pref.calendarRun) == run && defaults.integer(forKey: Pref.calendarPeriod) == period
                && account() == owner
        }
        await prepare()
        guard stands else { return nil }
        for s in starts { await load(s) }
        guard stands else { return nil }
        let weeks = starts.map(current)
        guard write(weeks) else { return nil }
        return refresh(weeks, hidden: hidden, now: now)  // synchronous: nothing changes between the read and the write
    }

    /// The weeks' lessons into the calendar; only the weeks that loaded are reconciled.
    func refresh(_ weeks: [Week], hidden: (Lesson) -> Bool = { _ in false }, now: Date = Date()) -> Outcome {
        guard backend.access == .full else { return Outcome(error: Self.noAccess) }
        guard let first = weeks.map(\.start).min(), let last = weeks.map(\.start).max() else { return Outcome() }
        var out = Outcome(range: DateInterval(start: first, end: last.adding(days: 7)), skipped: weeks.filter { !$0.loaded }.map(\.start))
        // no week known: nothing to write, no calendar made for it
        guard weeks.contains(where: \.loaded) else {
            out.error = "Az órarendet nem sikerült letölteni, ezért a naptár nem változott. Próbáld újra."
            return out
        }
        let id: String
        if let c = calendar { id = c } else if unverified { out.error = Self.unverifiedText; return out } else {
            guard let source, let made = try? backend.createCalendar(title: Self.title, source: source) else {
                out.error = "Nem sikerült létrehozni a „\(Self.title)” naptárat. A többi naptárad nem változott."
                    + (backend.sources.count > 1 ? " Válassz másik fiókot." : "")  // some (Google) take no new calendar
                return out
            }
            id = made
            defaults.set(id, forKey: Pref.calendarID)
        }
        let loaded = weeks.filter(\.loaded)
        // an unreadable calendar is not an empty one: everything would be added again
        guard let have = try? backend.events(in: id, from: out.range!.start, to: out.range!.end) else {
            out.error = "Nem sikerült frissíteni a naptárat, semmi sem változott. Próbáld újra."
            return out
        }
        let plan = CalendarPlan.plan(want: CalendarPlan.wanted(loaded.flatMap(\.lessons), hidden: hidden),
                                     have: have,
                                     verified: loaded.map { DateInterval(start: $0.start, end: $0.start.adding(days: 7)) })
        do {
            let done = try backend.apply(plan, to: id)
            (out.added, out.updated, out.removed, out.ambiguous) = (done.added, done.updated, done.removed, plan.ambiguous)
            let exported = Set(weeks.map { Self.mark($0.start) })
            var s = state
            (s.refreshed, s.notice) = (now, nil)
            s.weeks = s.weeks.filter { exported.contains($0.key) }.merging(Self.marks(loaded, hidden: hidden)) { $1 }
            state = s
        } catch {
            out.error = backend.access == .full ? "Nem sikerült frissíteni a naptárat, semmi sem változott. Próbáld újra." : Self.noAccess
        }
        return out
    }

    /// Firka's events (those with its key, but not copies: see `CalendarPlan`) out of its calendar, from 2020 (before
    /// any export) to two years ahead, read a year at a time (EventKit reads at most four years at once), and the
    /// export off. The calendar itself stays: EventKit reads only a window of dates, so an empty read can't prove the user
    /// has nothing in it.
    /// - Returns: what went wrong or was left, nil when done.
    func remove() -> String? {
        guard backend.access == .full else { return Self.noAccess }
        guard let id = calendar else {
            enabled = false
            return unverified ? Self.unverifiedText : nil
        }
        let end = Date().adding(days: 730)
        do {
            var all: [CalendarPlan.Event] = [], from = Self.firstExport
            while from < end {
                let to = min(from.adding(days: 365), end)
                all += try backend.events(in: id, from: from, to: to)
                from = to
            }
            let plan = CalendarPlan.plan(want: [], have: all, verified: [DateInterval(start: .distantPast, end: .distantFuture)])
            try backend.apply(plan, to: id)
            enabled = false  // a refresh still downloading writes nothing back
            return plan.ambiguous > 0 ? "A Firka órái törölve. " + Self.copiesText(plan.ambiguous) : nil
        } catch { return backend.access == .full ? "Nem sikerült törölni. Próbáld újra." : Self.noAccess }
    }

    nonisolated static func copiesText(_ n: Int) -> String {
        "\(n) bejegyzés ugyanazt az órát jelöli, ezeket a Firka nem módosította. A fölöslegeseket töröld a Naptár appban."
    }

    /// Earlier than any event Firka can have written (the export came in 2026).
    static let firstExport = Calendar.hu.date(from: DateComponents(year: 2020, month: 1, day: 1))!

    static let noAccess = "A Firkának nincs teljes hozzáférése a naptáradhoz. Ezt a Beállítások › Adatvédelem és biztonság › Naptárak menüben adhatod meg."
}

extension CalendarExport {
    /// This week and the next three: the sync has two of them, the other two are downloaded.
    static var starts: [Date] { (0..<4).map { Date().startOfWeek.adding(days: 7 * $0) } }

    /// The refresh after a sync's defaults and calendars; tests plug in their own.
    static var automaticSetup: (defaults: UserDefaults, backend: @MainActor () -> CalendarBackend) = (.standard, { EventKitCalendars() })
    /// The last one started (tests wait for it).
    private(set) static var automatic: Task<Void, Never>?

    /// The store's sync succeeded: the calendar follows, on its own time. Not in the demo, nor with the export off.
    static func synced(_ store: AppStore) {
        let (defaults, backend) = automaticSetup
        guard !store.isDemo, defaults.bool(forKey: Pref.calendarSync) else { return }
        automatic = Task {
            await CalendarExport(backend: backend(), defaults: defaults).refreshAfterSync(
                starts: starts, account: { store.loggedIn ? AppStore.account : nil },
                load: { _ = await store.lessons(week: $0, speculative: true) },  // quietly: no failed timetable said
                current: { store.week($0, since: Date().addingTimeInterval(-300)) },
                hidden: HiddenLessons.shared.isHidden)
        }
    }

    /// Settings' "Naptár frissítése" against the app's store: its sync first, then the weeks it doesn't have.
    /// Only weeks downloaded for this tap count as loaded: a sync that fails leaves the last one's weeks, which may be
    /// older than what the calendar has now (`isVerified`; a sync up to 5 minutes old is the one `refreshIfStale` keeps).
    func refresh(store: AppStore, starts: [Date], hidden: (Lesson) -> Bool) async -> Outcome? {
        let since = Date().addingTimeInterval(-300)
        return await refresh(starts: starts, account: { store.loggedIn ? AppStore.account : nil },
                      prepare: { await store.refreshIfStale() },
                      load: { _ = await store.lessons(week: $0) },
                      current: { store.week($0, since: since) },
                      hidden: hidden)
    }
}

private extension AppStore {
    func week(_ start: Date, since: Date) -> CalendarExport.Week {
        .init(start: start, lessons: cachedLessons(week: start), loaded: isVerified(week: start, since: since))
    }
}
