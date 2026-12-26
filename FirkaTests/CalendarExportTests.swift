import EventKit
import Foundation
import Testing
@testable import Firka

/// A calendar database of the tests' own: what EventKit would do, and where it can fail.
@MainActor final class FakeCalendars: CalendarBackend {
    var access = CalendarAccess.full
    var grant = true
    var sources = [CalendarSource(id: "icloud", title: "iCloud"), CalendarSource(id: "local", title: "Ezen az iPhone-on")]
    var defaultSource: String? = "icloud"
    var calendars: [String: (title: String, source: String)] = [:]
    var events: [String: [CalendarPlan.Event]] = [:]  // by calendar
    var failCreate = false, failApply = false
    /// Access taken away in Settings: EventKit then reads nothing and writes nothing.
    var lost = false
    var applied = 0, created = 0
    /// Runs between the export's read and its write: the user editing the calendar meanwhile.
    var beforeApply: (() -> Void)?
    private var next = 0

    func requestAccess() async -> Bool { if grant { access = .full }; return grant }
    func calendarExists(_ id: String) -> Bool { calendars[id] != nil }
    func source(of calendar: String) -> String? { calendars[calendar]?.source }
    func calendars(titled title: String) -> [String] { calendars.filter { $0.value.title == title }.map(\.key).sorted() }
    func createCalendar(title: String, source: String) throws -> String {
        if failCreate { throw CocoaError(.featureUnsupported) }
        created += 1
        next += 1
        calendars["cal\(next)"] = (title, source)
        return "cal\(next)"
    }
    func events(in calendar: String, from: Date, to: Date) throws -> [CalendarPlan.Event] {
        if lost { throw CocoaError(.fileReadNoPermission) }
        return (events[calendar] ?? []).filter { $0.start >= from && $0.start < to }
    }
    /// As EventKit: access is checked first (an empty plan too), and only an event still in this calendar with the
    /// expected marker is changed or removed.
    func apply(_ plan: CalendarPlan.Plan, to calendar: String) throws -> CalendarPlan.Applied {
        beforeApply?()
        if lost || access != .full { throw CocoaError(.fileWriteNoPermission) }
        guard !plan.isEmpty else { return .init() }
        if failApply { throw CocoaError(.fileWriteUnknown) }  // nothing saved: all or nothing
        applied += 1
        var list = events[calendar] ?? [], done = CalendarPlan.Applied()
        func add(_ w: CalendarPlan.Want) {
            next += 1
            list.append(.init(id: "ev\(next)", key: w.key, title: w.title, start: w.start, end: w.end, room: w.room))
            done.added += 1
        }
        func mine(_ id: String, _ key: String) -> Int? { list.firstIndex { $0.id == id && $0.key == key } }
        for r in plan.remove {
            guard let i = mine(r.id, r.key) else { continue }
            list.remove(at: i)
            done.removed += 1
        }
        for u in plan.update {
            if let i = mine(u.event, u.to.key) {
                list[i] = .init(id: u.event, key: u.to.key, title: u.to.title, start: u.to.start, end: u.to.end, room: u.to.room)
                done.updated += 1
            } else { add(u.to) }
        }
        plan.add.forEach(add)
        events[calendar] = list
        return done
    }
}

@MainActor @Suite("Calendar export")
struct CalendarExportTests {
    let monday = budapest(2026, 12, 7)
    let cal = FakeCalendars()
    let defaults = UserDefaults(suiteName: "calendar-\(UUID())")!  // its own: no global state
    var export: CalendarExport { CalendarExport(backend: cal, defaults: defaults) }
    func week(_ n: Int, _ lessons: [Lesson], loaded: Bool = true) -> CalendarExport.Week {
        .init(start: monday.adding(days: 7 * n), lessons: lessons, loaded: loaded)
    }
    func math(_ id: String, week n: Int = 0, room: String = "107") -> Lesson {
        var l = lesson(id, day: monday.adding(days: 7 * n + 1), from: 480)
        l.room = room
        return l
    }
    var ours: [CalendarPlan.Event] { cal.events.values.flatMap { $0 }.filter { $0.key != nil } }

    @Test("without full access nothing is read or written")
    func noAccess() {
        cal.access = .writeOnly
        let r = export.refresh([week(0, [math("a")])])
        #expect(r.error != nil && cal.created == 0 && cal.applied == 0)
    }

    @Test("the first refresh makes the calendar in the chosen account; the next ones reuse it")
    func createsOnce() {
        let e = export
        e.source = "local"
        #expect(e.refresh([week(0, [math("a")])]).added == 1)
        #expect(cal.calendars.values.map(\.source) == ["local"] && cal.calendars.values.map(\.title) == [CalendarExport.title])
        #expect(e.refresh([week(0, [math("a")])]).changed == 0, "the same again: nothing to do")
        #expect(cal.created == 1 && ours.count == 1)
        #expect(CalendarExport(backend: cal, defaults: defaults).refresh([week(0, [math("a")])]).changed == 0, "after a restart too")
    }

    @Test("an account that refuses a new calendar: another one is suggested, if there is one")
    func createRefused() {
        cal.failCreate = true
        let text = "Nem sikerült létrehozni a „Firka – Órarend” naptárat. A többi naptárad nem változott."
        #expect(export.refresh([week(0, [math("a")])]).error == text + " Válassz másik fiókot.")
        cal.sources.removeLast()
        #expect(export.refresh([week(0, [math("a")])]).error == text)
    }

    @Test("a calendar deleted in the Calendar app is made again")
    func calendarGone() throws {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let first = try cal.calendars.keys.at(0)
        cal.calendars[first] = nil
        cal.events[first] = nil
        #expect(e.refresh([week(0, [math("a")])]).added == 1 && cal.created == 2)
    }

    /// A personal event 800 days back: outside any window Firka reads.
    var personal: CalendarPlan.Event {
        .init(id: "u", key: nil, title: "Szülinap", start: monday.adding(days: -800), end: monday.adding(days: -799), room: nil)
    }

    @Test("a calendar with Firka's name it didn't make (or lost the identifier of) is never written or removed")
    func sameNameIsNotOurs() {
        cal.calendars["users"] = (CalendarExport.title, "icloud")
        cal.events["users"] = [personal]
        for saved in [nil, "lost"] {  // never saved; saved, then gone after a resync
            if let saved { defaults.set(saved, forKey: Pref.calendarID) } else { defaults.removeObject(forKey: Pref.calendarID) }
            let r = export.refresh([week(0, [math("a")])])
            #expect(r.error != nil && r.changed == 0, "a recovery state, said")
            defaults.set(true, forKey: Pref.calendarSync)
            #expect(export.remove() != nil, "nothing of Firka's found: said, not \"removed\"")
            #expect(!defaults.bool(forKey: Pref.calendarSync), "and the export is off, as asked")
            #expect(cal.calendars["users"] != nil && cal.events["users"] == [personal] && cal.applied == 0 && cal.created == 0)
        }
    }

    @Test("two calendars of the same name in two accounts: only the one Firka made is touched")
    func sameNameElsewhere() throws {
        let e = export
        e.source = "local"
        _ = e.refresh([week(0, [math("a")])])
        let ours = try #require(defaults.string(forKey: Pref.calendarID))
        let copied = CalendarPlan.Event(id: "c", key: CalendarPlan.key(math("a")), title: "Matek", start: monday, end: monday, room: nil)
        cal.calendars["google"] = (CalendarExport.title, "icloud")
        cal.events["google"] = [personal, copied]
        #expect(e.refresh([week(0, [math("a", room: "214")])]).updated == 1)
        #expect(e.remove() == nil)
        #expect(cal.events["google"] == [personal, copied], "the other calendar, Firka-looking events included, as it was")
        #expect(cal.events[ours] == [])
    }

    @Test("a renamed Firka calendar is still Firka's: reused, not made again")
    func renamed() throws {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        cal.calendars[id]?.title = "Suli"
        #expect(e.refresh([week(0, [math("a", room: "214")])]).updated == 1 && cal.created == 1)
        #expect(e.remove() == nil && cal.events[id] == [])
    }

    @Test("the calendar can't be made: said, and no other calendar is written")
    func cannotCreate() {
        cal.failCreate = true
        cal.calendars["users"] = ("Munka", "icloud")
        let r = export.refresh([week(0, [math("a")])])
        #expect(r.error != nil && cal.applied == 0 && cal.events.isEmpty)
    }

    @Test("a failed save is said, and the next refresh finishes the job")
    func applyFails() {
        let e = export
        cal.failApply = true
        #expect(e.refresh([week(0, [math("a")])]).error != nil)
        cal.failApply = false
        #expect(e.refresh([week(0, [math("a")])]).added == 1)
    }

    @Test("a week that didn't load is left as it was, and the range says so")
    func partial() {
        let e = export
        _ = e.refresh([week(0, [math("a")]), week(1, [math("b", week: 1)])])
        let r = e.refresh([week(0, [math("a", room: "214")]), week(1, [], loaded: false)])
        #expect(r.updated == 1 && r.removed == 0 && r.skipped == [monday.adding(days: 7)])
        #expect(Set(ours.map(\.room)) == ["214", "107"], "week 2's lesson stays")
        #expect(r.range == DateInterval(start: monday, end: monday.adding(days: 14)))
    }

    @Test("removing: Firka's events go; the user's and the calendar stay, as an empty read can't prove it empty")
    func remove() throws {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let id = try cal.calendars.keys.at(0)
        cal.events[id]?.append(personal)
        #expect(e.remove() == nil)
        #expect(cal.events[id] == [personal] && cal.calendars[id] != nil, "800 days back, outside any query: still there")
        #expect(!defaults.bool(forKey: Pref.calendarSync))
        cal.events[id] = []
        _ = e.refresh([week(0, [math("a")])])
        #expect(e.remove() == nil && cal.calendars[id] != nil && cal.events[id] == [], "even when it looks empty")
        #expect(e.refresh([week(0, [math("a")])]).added == 1 && cal.created == 1, "turned on again: the same calendar")
    }

    @Test("access lost while removing: said, and nothing is forgotten")
    func removeWithoutAccess() {
        let e = export
        defaults.set(true, forKey: Pref.calendarSync)
        _ = e.refresh([week(0, [math("a")])])
        cal.lost = true  // EventKit still says .full until the app is restarted
        #expect(e.remove() != nil)
        #expect(ours.count == 1 && defaults.string(forKey: Pref.calendarID) != nil && defaults.bool(forKey: Pref.calendarSync))
        #expect(e.refresh([week(0, [math("b")])]).error != nil && ours.count == 1, "a refresh neither")
    }

    @Test("the same occurrence twice is one event; conflicting copies resolve the same whatever their order")
    func duplicates() {
        let a = math("a"), moved = { var l = a; l.room = "214"; return l }()
        #expect(export.refresh([week(0, [a, a])]).added == 1 && ours.count == 1)
        #expect(CalendarPlan.wanted([a, moved]) == CalendarPlan.wanted([moved, a]) && CalendarPlan.wanted([a, moved]).count == 1)
        #expect(CalendarPlan.wanted([moved, a]).first?.room == "107", "the earliest, then by title and room: a fixed rule")
    }

    @Test("a lesson ending before it starts is left out, the others still go in")
    func invalidDuration() {
        var bad = math("bad"), zero = math("zero")
        bad.end = bad.start.addingTimeInterval(-60)
        zero.end = zero.start
        let r = export.refresh([week(0, [bad, zero, math("a")])])
        #expect(r.error == nil && r.added == 1 && ours.count == 1)
    }

    @Test("a time change on the same day moves the event, a restart and a repeat change nothing")
    func timeChange() {
        _ = export.refresh([week(0, [math("a")])])
        var later = math("a")
        later.start = later.start.addingTimeInterval(3600)
        later.end = later.end.addingTimeInterval(3600)
        #expect(export.refresh([week(0, [later])]).updated == 1)
        #expect(ours.map(\.start) == [later.start] && export.refresh([week(0, [later])]).changed == 0)
    }

    @Test("a copied marker: neither copy is changed or removed, nothing is added, and Settings says so")
    func copiedMarker() throws {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        var copy = try #require(cal.events[id]?.first)
        copy.id = "copy"
        copy.room = "a saját jegyzetem"
        cal.events[id]?.append(copy)
        let r = e.refresh([week(0, [math("a", room: "214")])])
        #expect(r.changed == 0 && r.ambiguous == 2 && r.text.contains("2 bejegyzés"), "\(r.text)")
        #expect(Set((cal.events[id] ?? []).map(\.room)) == ["107", "a saját jegyzetem"])
        #expect(e.remove()?.contains("2 bejegyzés") == true && cal.events[id]!.count == 2, "not removed either")
    }

    /// Between the read and the write the user moves Firka's event to another calendar, or edits its marker: the write
    /// changes neither (the moved one is made again in Firka's calendar), and a user's event is never taken for one.
    @Test("an event moved away or re-marked between the read and the write isn't changed or removed")
    func ownershipAtTheWrite() throws {
        let e = export
        _ = e.refresh([week(0, [math("a"), math("b", week: 0, room: "1"), math("c", week: 0, room: "2")])])
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        cal.calendars["users"] = ("Munka", "icloud")
        let key = { (l: Lesson) in CalendarPlan.key(l) }
        cal.beforeApply = {
            let i = self.cal.events[id]!.firstIndex { $0.key == key(self.math("a")) }!
            self.cal.events["users", default: []].append(self.cal.events[id]!.remove(at: i))  // moved to "Munka"
            let j = self.cal.events[id]!.firstIndex { $0.key == key(self.math("b")) }!
            self.cal.events[id]?[j].key = "f" + String(repeating: "0", count: 31)  // re-marked: no longer this lesson's
        }
        // a's room changed (update), b and c gone (removals)
        let r = e.refresh([week(0, [math("a", room: "214")])])
        #expect(r.added == 1 && r.updated == 0 && r.removed == 1, "\(r)")
        #expect(cal.events["users"]!.map(\.room) == ["107"], "the moved one, as the user left it")
        #expect((cal.events[id] ?? []).contains { $0.room == "1" }, "the re-marked one stays")
        #expect((cal.events[id] ?? []).contains { $0.key == key(math("a")) && $0.room == "214" }, "a made again in Firka's calendar")
    }

    @Test("access lost between the read and the write, with changes to make or none: said, nothing written")
    func accessLostBeforeTheWrite() {
        for change in [true, false] {
            let e = CalendarExport(backend: cal, defaults: defaults)
            cal.access = .full
            cal.lost = false
            _ = e.refresh([week(0, [math("a")])])
            cal.beforeApply = { self.cal.access = .denied }
            let r = e.refresh([week(0, [math("a", room: change ? "214" : "107")])])
            cal.beforeApply = nil
            #expect(r.error == CalendarExport.noAccess && r.changed == 0, "change \(change): \(r.text)")
            #expect(r.text == CalendarExport.noAccess)
            #expect(ours.map(\.room) == ["107"])
        }
    }

    @Test("a failed week keeps its events while a week that loaded empty loses them")
    func failedBesideEmpty() {
        _ = export.refresh([week(0, [math("a")]), week(1, [math("b", week: 1)])])
        let r = export.refresh([week(0, [], loaded: false), week(1, [])])
        #expect(r.removed == 1 && r.skipped == [monday] && ours.map(\.start) == [math("a").start])
    }

    @Test("what Settings reports is what was written, not what was planned")
    func reportsApplied() throws {
        _ = export.refresh([week(0, [math("a"), math("b", week: 0, room: "1")])])
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        cal.beforeApply = { self.cal.events[id]?.removeAll { $0.key == CalendarPlan.key(math("b")) } }  // deleted by hand meanwhile
        let r = export.refresh([week(0, [math("a", room: "214")])])
        #expect(r.updated == 1 && r.removed == 0, "the deleted one wasn't removed by Firka")
    }

    /// Holds a refresh at one step (the timetable sync before it, or a week's download) until released. Both waits give
    /// up (`Gate`): a refresh that never gets there, or never ends, fails its test instead of hanging the run.
    @MainActor final class Hold {
        private let arrived = Gate(), go = Gate()
        func here() async { arrived.release(); await go.wait() }
        func reached() async { await arrived.wait(); #expect(arrived.isOpen, "the refresh never got here") }
        func release() { go.release() }
    }
    /// The school account as Settings sees it: nil when logged out.
    @MainActor final class Account { var id: String? = "A" }

    func run(_ e: CalendarExport, _ lessons: [Lesson], account: Account = Account(), prepare: Hold? = nil,
             load: Hold? = nil) -> Task<CalendarExport.Outcome?, Never> {
        Task {
            await e.refresh(starts: [monday], account: { account.id }, prepare: { await prepare?.here() },
                            load: { _ in await load?.here() }, current: { .init(start: $0, lessons: lessons, loaded: true) })
        }
    }

    @Test("logged out (the store then says \"loaded\" and empty) or another account while it downloads: nothing written")
    func accountChanged() async {
        for next in [nil, "B"] as [String?] {
            let account = Account(), hold = Hold()
            let task = run(export, [], account: account, load: hold)
            await hold.reached()
            account.id = next
            hold.release()
            #expect(await task.value == nil && cal.applied == 0 && cal.created == 0)
        }
        let account = Account()
        account.id = nil
        #expect(await run(export, [math("a")], account: account).value == nil, "not even started logged out")
    }

    @Test("turned off and on again while it downloads, also from a reopened Settings: nothing written; a new tap writes")
    func offOnCycle() async {
        let e = export, hold = Hold()
        e.enabled = true
        let task = run(e, [math("a")], load: hold)
        await hold.reached()
        let reopened = CalendarExport(backend: cal, defaults: defaults)
        reopened.enabled = false
        reopened.enabled = true
        hold.release()
        #expect(await task.value == nil && cal.applied == 0 && cal.created == 0)
        #expect(await run(reopened, [math("a")]).value?.added == 1 && ours.count == 1)
    }

    @Test("cycled while the timetable syncs before the export: nothing written")
    func cycledWhilePreparing() async {
        let e = export, hold = Hold()
        e.enabled = true
        let task = run(e, [math("a")], prepare: hold)
        await hold.reached()
        e.enabled = false
        e.enabled = true
        hold.release()
        #expect(await task.value == nil && cal.applied == 0)
    }

    @Test("Firka's events removed while a refresh downloads: they don't come back")
    func removedWhileLoading() async {
        let e = export, hold = Hold()
        e.enabled = true
        _ = e.refresh([week(0, [math("a")])])
        let task = run(e, [math("a"), math("b")], load: hold)
        await hold.reached()
        #expect(e.remove() == nil && ours.isEmpty)
        hold.release()
        #expect(await task.value == nil && ours.isEmpty)
    }

    @Test("an older refresh answering after a newer one writes nothing, also from another Settings instance")
    func overtaken() async {
        let first = Hold(), second = Hold()
        let old = run(export, [math("a")], load: first)
        await first.reached()
        let new = run(CalendarExport(backend: cal, defaults: defaults), [math("a", room: "214")], load: second)
        await second.reached()
        second.release()
        #expect(await new.value?.added == 1)
        first.release()
        #expect(await old.value == nil && ours.map(\.room) == ["214"])
    }

    @Test("no room, whether missing or empty, is one value in either order; read back empty, it is no change")
    func emptyRoom() throws {
        var none = math("a"), blank = math("a")
        none.room = nil
        blank.room = ""
        #expect(CalendarPlan.wanted([none, blank]) == CalendarPlan.wanted([blank, none]))
        #expect(CalendarPlan.wanted([blank]).first?.room == nil, "no room: nil, not \"\"")
        #expect(export.refresh([week(0, [blank])]).added == 1)
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        try #require(cal.events[id]?.isEmpty == false)
        cal.events[id]?[0].room = ""  // as a calendar may hand an empty location back
        #expect(export.refresh([week(0, [none])]).changed == 0 && export.refresh([week(0, [blank])]).changed == 0)
    }

    // MARK: After a sync

    /// The export on, its calendar made by a first tap on the button with `lessons`.
    func exporting(_ lessons: [Lesson]) -> CalendarExport {
        let e = export
        e.enabled = true
        _ = e.refresh([week(0, lessons)])
        return e
    }
    /// Lets `hours` later's sync refresh the calendar; returns how many weeks it downloaded.
    @discardableResult func synced(_ e: CalendarExport, _ lessons: [Lesson], hours: Double = 0, loaded: Bool = true,
                                   account: Account = Account(), load: Hold? = nil) async -> Int {
        var loads = 0
        await e.refreshAfterSync(starts: [monday], account: { account.id }, load: { _ in loads += 1; await load?.here() },
                                 current: { .init(start: $0, lessons: lessons, loaded: loaded) },
                                 now: monday.addingTimeInterval(hours * 3600))
        return loads
    }

    @Test("after a sync: a changed timetable is written once, at most hourly; an unchanged one isn't")
    func autoChanged() async {
        let e = exporting([math("a")])
        await synced(e, [math("a")])
        #expect(cal.applied == 1, "as last exported")
        await synced(e, [math("a", room: "214")])
        #expect(cal.applied == 2 && ours.map(\.room) == ["214"] && e.state.refreshed == monday)
        #expect(await synced(e, [math("a", room: "1")], hours: 0.9) == 0, "within the hour: nothing downloaded either")
        #expect(cal.applied == 2)
        await synced(e, [math("a", room: "214")], hours: 2)
        #expect(cal.applied == 2 && e.state.refreshed == monday)
        await synced(e, [math("a", room: "1")], hours: 2)
        #expect(cal.applied == 3 && ours.map(\.room) == ["1"] && e.state.refreshed == monday.addingTimeInterval(7200))
    }

    @Test("after a sync: an unchanged timetable's further weeks are looked for once an hour, a change seen meanwhile is still written")
    func autoLooksHourly() async {
        let e = exporting([math("a")])
        #expect(await synced(e, [math("a")]) == 1 && cal.applied == 1)
        #expect(await synced(e, [math("a")], hours: 0.2) == 0, "every opening of the app syncs: no download each time")
        #expect(await synced(e, [math("a", room: "214")], hours: 0.4) == 1 && ours.map(\.room) == ["214"], "a change the sync itself brought")
        #expect(await synced(e, [math("a", room: "214")], hours: 1.6) == 1 && cal.applied == 2, "an hour later it looks again")
    }

    @Test("after a sync: nothing when off, without full access, or before the button ever made the calendar")
    func autoNotAllowed() async {
        let e = export
        #expect(await synced(e, [math("a")]) == 0, "off")
        e.enabled = true
        #expect(await synced(e, [math("a")]) == 0 && cal.created == 0, "no calendar yet: the account is the student's to pick")
        _ = e.refresh([week(0, [math("a")])])
        for access in [CalendarAccess.notAsked, .denied, .writeOnly] {
            cal.access = access
            #expect(await synced(e, [math("b")]) == 0 && cal.applied == 1)
        }
        cal.access = .full
        e.enabled = false
        #expect(await synced(e, [math("b")]) == 0 && cal.applied == 1)
    }

    @Test("after a sync: turned off and on again, the next one restores what was removed")
    func autoAfterRemoval() async {
        let e = exporting([math("a")])
        _ = e.remove()
        e.enabled = true
        await synced(e, [math("a")])
        #expect(ours.count == 1)
    }

    @Test("after a sync: logged out, another account or switched off while it downloads: nothing written")
    func autoAccountChanged() async {
        let e = exporting([math("a")])
        for next in [nil, "B"] as [String?] {
            let account = Account(), hold = Hold()
            let task = Task { await synced(e, [math("b")], account: account, load: hold) }
            await hold.reached()
            account.id = next
            hold.release()
            _ = await task.value
            #expect(cal.applied == 1 && e.state.tried == nil)
        }
        let hold = Hold()
        let task = Task { await synced(e, [math("b")], load: hold) }
        await hold.reached()
        e.enabled = false
        hold.release()
        _ = await task.value
        #expect(cal.applied == 1)
    }

    @Test("after a sync: nothing while the button's refresh runs, which writes as ever; a tap overtakes an automatic one")
    func autoBesideManual() async {
        let e = exporting([math("a")]), hold = Hold()
        let manual = run(CalendarExport(backend: cal, defaults: defaults), [math("a", room: "214")], load: hold)
        await hold.reached()
        #expect(await synced(e, [math("b")]) == 0)
        hold.release()
        #expect(await manual.value?.updated == 1)

        let slow = Hold()
        let auto = Task { await synced(e, [math("b")], hours: 2, load: slow) }
        await slow.reached()
        #expect(await run(e, [math("a", room: "1")]).value?.updated == 1)
        slow.release()
        _ = await auto.value
        #expect(ours.map(\.room) == ["1"])
    }

    @Test("after a sync: a failing calendar is said in the section, and tried again after the hour")
    func autoFails() async {
        let e = exporting([math("a")]), first = e.state.refreshed
        cal.failApply = true
        await synced(e, [math("a", room: "214")])
        #expect(e.state.notice == "Nem sikerült frissíteni a naptárat, semmi sem változott. Próbáld újra." && e.state.refreshed == first)
        cal.failApply = false
        await synced(e, [math("a", room: "214")], hours: 0.5)
        #expect(ours.map(\.room) == ["107"])
        await synced(e, [math("a", room: "214")], hours: 1)
        #expect(ours.map(\.room) == ["214"] && e.state.notice == nil)
    }

    @Test("after a sync: a week that didn't download changes nothing")
    func autoNotLoaded() async {
        let e = exporting([math("a")])
        await synced(e, [], loaded: false)
        #expect(cal.applied == 1 && ours.count == 1 && e.state.notice == nil)
    }

    @Test("after a sync: a further week that didn't download is said though nothing changed, and no more once it's there")
    func autoWeekMissing() async {
        let e = export, next = monday.adding(days: 7)
        e.enabled = true
        _ = e.refresh([week(0, [math("a")]), week(1, [])])
        let look = { (hours: Double, missing: Bool) in
            await e.refreshAfterSync(starts: [self.monday, next], account: { "A" }, load: { _ in },
                                     current: { .init(start: $0, lessons: $0 == next ? [] : [math("a")], loaded: $0 != next || !missing) },
                                     now: self.monday.addingTimeInterval(hours * 3600))
        }
        await look(1, true)
        #expect(e.state.notice?.contains("Nem sikerült letölteni, ezért nem változott: dec. 14. – dec. 20.") == true)
        #expect(ours.map(\.room) == ["107"])
        await look(2, false)
        #expect(e.state.notice == nil && ours.count == 1)
    }

    @Test("after a sync: a calendar deleted in the Calendar app isn't made again, and the section says so")
    func autoCalendarGone() async throws {
        let e = exporting([math("a")])
        #expect(e.gone == nil)
        let id = try cal.calendars.keys.at(0)
        cal.calendars[id] = nil
        #expect(await synced(e, [math("b")]) == 0 && cal.created == 1 && cal.applied == 1)
        #expect(e.gone?.contains("nincs meg") == true)
        cal.calendars["users"] = (CalendarExport.title, "icloud")
        #expect(e.gone == CalendarExport.unverifiedText)
        await synced(e, [math("b")])
        #expect(cal.created == 1 && cal.applied == 1)
    }

    @Test("what Settings says after a refresh")
    func text() {
        let range = DateInterval(start: monday, end: monday.adding(days: 28))
        #expect(CalendarExport.Outcome(added: 12, updated: 3, removed: 1, range: range).text
                == "Kész: 12 új, 3 módosított, 1 törölt óra. Időszak: dec. 7. – jan. 3.")
        #expect(CalendarExport.Outcome(range: range, skipped: [monday.adding(days: 21)]).text
                == "Részben frissült: a letöltött hetek naprakészek. Időszak: dec. 7. – jan. 3. Nem sikerült letölteni, ezért nem változott: dec. 28. – jan. 3.",
                "#159 never \"the calendar is current\" with a week left out")
        #expect(CalendarExport.Outcome(added: 2, range: range, skipped: [monday]).text.hasPrefix("Részben frissült: 2 új, 0 módosított, 0 törölt óra."))
        #expect(CalendarExport.Outcome(error: "Hiba.").text == "Hiba.")
    }

    @Test("the account offered: the default calendar's, unless one was picked")
    func source() {
        #expect(export.source == "icloud")
        cal.defaultSource = nil
        #expect(export.source == "icloud", "no default: the first that takes calendars")
    }

    @Test("#17 granting full access turns the export on with no warning; refusing says why")
    func askingForAccess() async {
        cal.access = .notAsked
        let e = CalendarExport(backend: cal, defaults: defaults)
        #expect(await e.askAndEnable() == nil && e.enabled)
        cal.access = .notAsked
        cal.grant = false
        #expect(await e.askAndEnable() == CalendarExport.noAccess && !e.enabled)
    }

    @Test("#38 removal reaches events exported more than two years ago")
    func removeOldEvents() throws {
        let e = CalendarExport(backend: cal, defaults: defaults)
        _ = e.refresh([.init(start: monday, lessons: [lesson("a", day: monday.adding(days: 1), from: 480)], loaded: true)])
        let id = try #require(defaults.string(forKey: Pref.calendarID))
        let old = Date().adding(days: -731)
        cal.events[id]?.append(.init(id: "old", key: String(repeating: "b", count: 32), title: "Régi", start: old, end: old.addingTimeInterval(2700), room: nil))
        #expect(e.remove() == nil)
        #expect(cal.events[id]!.filter { $0.key != nil }.isEmpty, "\(cal.events[id]!)")
    }

    @Test("#159 no week downloaded: no calendar made or changed, and no \"naprakész\"")
    func calendarNothingVerified() {
        let cal = FakeCalendars(), defaults = UserDefaults(suiteName: "audit3-\(UUID())")!
        let monday = budapest(2026, 12, 7)
        let out = CalendarExport(backend: cal, defaults: defaults)
            .refresh((0..<4).map { CalendarExport.Week(start: monday.adding(days: 7 * $0), lessons: [], loaded: false) })
        #expect(cal.created == 0 && cal.applied == 0)
        #expect(out.error != nil && !out.text.contains("naprakész"), "\(out.text)")
    }
}

extension Global {
    /// The store's own sync, against the fake KRÉTA.
    @MainActor @Suite("Calendar after a sync", .serialized)
    final class CalendarSync {
        private let saved = SavedAppState()

        @Test("a sync refreshes the calendar without being waited for; a failed one doesn't")
        func wiring() async throws {
            let cal = FakeCalendars(), defaults = UserDefaults(suiteName: "calendar-\(UUID())")!
            let before = CalendarExport.automaticSetup
            CalendarExport.automaticSetup = (defaults, { cal })
            defer { CalendarExport.automaticSetup = before }
            let export = CalendarExport(backend: cal, defaults: defaults)
            export.enabled = true
            _ = export.refresh([.init(start: Date().startOfWeek, lessons: [], loaded: true)])

            let s = store(), p = FakeProvider()
            UserDefaults.standard.set("A", forKey: Pref.account)  // signed in, as after a login
            s.provider = p
            p.fetchError = URLError(.notConnectedToInternet)
            let none = CalendarExport.automatic
            await s.refresh()
            #expect(CalendarExport.automatic == none && export.state.tried == nil)

            let week = Date().startOfWeek
            p.fetchError = nil
            p.snapshot.lessons = [lesson("a", day: week, from: 480)]
            p.snapshot.syncedWeeks = [week, week.adding(days: 7)]
            p.snapshot.updated = Date()
            await s.refresh()
            try await #require(CalendarExport.automatic).value
            #expect(cal.events.values.flatMap { $0 }.count == 1 && export.state.tried != nil && export.state.notice == nil)
            #expect(p.weekCalls.count == 2, "the two weeks the sync doesn't bring")
        }
    }
}

/// The EventKit adapter against the simulator's own calendar database, in a disposable calendar it removes again.
/// Runs only where calendar access was granted beforehand (`xcrun simctl privacy <sim> grant calendar <bundle id>`):
/// never on a phone, never in the owner's calendars.
@MainActor @Suite("EventKit adapter", .enabled(if: EKEventStore.authorizationStatus(for: .event) == .fullAccess))
struct EventKitCalendarsTests {
    /// The disposable calendar goes; the app itself never removes one (`CalendarExport.remove`).
    private func remove(_ id: String, from ek: EventKitCalendars) {
        if let c = ek.store.calendar(withIdentifier: id) { try? ek.store.removeCalendar(c, commit: true) }
    }

    @Test("add, read back, update, remove, and nothing outside its calendar")
    func roundTrip() throws {
        let ek = EventKitCalendars()
        let source = try #require(ek.sources.first?.id)
        let title = "Firka teszt \(UUID().uuidString.prefix(8))"
        let id = try ek.createCalendar(title: title, source: source)
        defer { remove(id, from: ek) }
        #expect(ek.calendars(titled: title) == [id])

        let monday = Date().startOfWeek, verified = [DateInterval(start: monday, end: monday.adding(days: 7))]
        var a = lesson("a", day: monday.adding(days: 1), from: 480)
        a.room = "107"
        var b = lesson("b", day: monday.adding(days: 2), from: 600)
        b.room = ""  // no room: written and read back without a location, and no false update
        let want = CalendarPlan.wanted([a, b])
        try ek.apply(CalendarPlan.plan(want: want, have: [], verified: verified), to: id)
        let have = try ek.events(in: id, from: monday, to: monday.adding(days: 7))
        #expect(Set(have.compactMap(\.key)) == Set(want.map(\.key)), "the key survives in the URL")
        try #require(want.count == 2)
        #expect(have.first { $0.key == want[0].key }?.room == "107")
        #expect(CalendarPlan.plan(want: want, have: have, verified: verified).isEmpty, "read back as written")
        #expect(have.first { $0.key == want[1].key }?.room == nil)

        a.room = "214"
        try ek.apply(CalendarPlan.plan(want: CalendarPlan.wanted([a]), have: have, verified: verified), to: id)
        let after = try ek.events(in: id, from: monday, to: monday.adding(days: 7))
        #expect(after.map(\.room) == ["214"] && after.count == 1, "updated in place, the other one removed")

        // deleted by hand between the read and the write: an update makes it again, a removal isn't counted
        let gone = try CalendarPlan.Ref(id: after.at(0).id, key: #require(after.at(0).key))
        try ek.apply(CalendarPlan.Plan(remove: [gone]), to: id)
        #expect(try ek.apply(CalendarPlan.Plan(remove: [gone]), to: id) == .init())
        #expect(try ek.apply(CalendarPlan.Plan(update: [.init(event: after.at(0).id, to: CalendarPlan.wanted([a]).at(0))]), to: id) == .init(added: 1))
        #expect(try ek.events(in: id, from: monday, to: monday.adding(days: 7)).map(\.room) == ["214"])
    }

    /// The adapter's own check at the write, against the real calendar database: the user's events in Firka's calendar
    /// (no URL, another URL, a malformed marker), Firka's event moved to another calendar, and one whose marker the
    /// user changed, all between the read and the write.
    @Test("at the write, only an event still in Firka's calendar with its expected marker is changed or removed")
    func ownershipAtTheWrite() throws {
        let ek = EventKitCalendars()
        let source = try #require(ek.sources.first?.id)
        let id = try ek.createCalendar(title: "Firka teszt \(UUID().uuidString.prefix(8))", source: source)
        let other = try ek.createCalendar(title: "Firka teszt másik \(UUID().uuidString.prefix(8))", source: source)
        defer { remove(id, from: ek); remove(other, from: ek) }
        let monday = Date().startOfWeek, end = monday.adding(days: 7), verified = [DateInterval(start: monday, end: end)]
        let lessons = ["a", "b", "c"].enumerated().map { i, n in
            var l = lesson(n, day: monday.adding(days: 1), from: 480 + 60 * i)
            l.room = "10\(i)"
            return l
        }
        try ek.apply(CalendarPlan.plan(want: CalendarPlan.wanted(lessons), have: [], verified: verified), to: id)
        let store = ek.store, cal = try #require(store.calendar(withIdentifier: id))
        var users: [String] = []
        for url in [nil, "https://example.com/x", "firka-orarend:\(CalendarPlan.key(lessons[0]))x"] as [String?] {
            let u = EKEvent(eventStore: store)
            u.calendar = cal
            u.title = "Saját"
            u.startDate = monday.adding(days: 2)
            u.endDate = u.startDate.addingTimeInterval(3600)
            u.url = url.flatMap(URL.init(string:))
            try store.save(u, span: .thisEvent, commit: true)
            users.append(u.eventIdentifier)
        }
        let have = try ek.events(in: id, from: monday, to: end)
        #expect(have.filter { $0.key == nil }.count == 3, "the user's: no marker read")
        var changed = lessons
        changed[0].room = "214"
        let plan = CalendarPlan.plan(want: CalendarPlan.wanted([changed[0]]), have: have, verified: verified)
        #expect(plan.update.count == 1 && plan.remove.count == 2 && plan.add.isEmpty)

        // between the read and the write: a moved to the other calendar, b re-marked by the user
        let a = try #require(store.event(withIdentifier: plan.update.at(0).event))
        let elsewhere: EKCalendar = try #require(store.calendar(withIdentifier: other))
        a.calendar = elsewhere
        try store.save(a, span: .thisEvent, commit: true)
        let b = try #require(have.first { $0.key == CalendarPlan.key(lessons[1]) }.flatMap { store.event(withIdentifier: $0.id) })
        b.url = CalendarPlan.marker("f" + String(repeating: "0", count: 31))
        try store.save(b, span: .thisEvent, commit: true)

        let done = try ek.apply(plan, to: id)
        #expect(done == .init(added: 1, updated: 0, removed: 1), "a made again, b left, c removed")
        let moved = store.events(matching: store.predicateForEvents(withStart: monday, end: end, calendars: [store.calendar(withIdentifier: other)!]))
        #expect(moved.map(\.location) == ["100"], "the moved one as the user left it")
        let after = try ek.events(in: id, from: monday, to: end)
        #expect(after.contains { $0.id == b.eventIdentifier }, "the re-marked one stays")
        #expect(after.contains { $0.key == CalendarPlan.key(lessons[0]) && $0.room == "214" })

        // a plan naming a user's event (a forged or stale id) changes nothing of it
        let forged = CalendarPlan.Plan(remove: users.map { CalendarPlan.Ref(id: $0, key: CalendarPlan.key(lessons[0])) })
        #expect(try ek.apply(forged, to: id) == .init())
        #expect(users.allSatisfy { store.event(withIdentifier: $0) != nil }, "the user's events stay")
    }
}
