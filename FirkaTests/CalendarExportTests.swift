import Foundation
import Testing
@testable import Firka

/// A calendar database of the tests' own: what EventKit would do, and where it can fail.
final class FakeCalendars: CalendarBackend {
    var access = CalendarAccess.full
    var grant = true
    var sources = [CalendarSource(id: "icloud", title: "iCloud"), CalendarSource(id: "local", title: "Ezen az iPhone-on")]
    var defaultSource: String? = "icloud"
    var calendars: [String: (title: String, source: String)] = [:]
    var events: [String: [CalendarPlan.Event]] = [:]  // by calendar
    var failCreate = false, failApply = false
    var applied = 0, created = 0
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
    func removeCalendar(_ id: String) throws { calendars[id] = nil; events[id] = nil }
    func events(in calendar: String, from: Date, to: Date) -> [CalendarPlan.Event] {
        (events[calendar] ?? []).filter { $0.start >= from && $0.start < to }
    }
    func apply(_ plan: CalendarPlan.Plan, to calendar: String) throws {
        if failApply { throw CocoaError(.fileWriteUnknown) }  // nothing saved: all or nothing
        applied += 1
        var list = events[calendar] ?? []
        list.removeAll { plan.remove.contains($0.id) }
        for u in plan.update {
            if let i = list.firstIndex(where: { $0.id == u.event }) {
                list[i] = .init(id: u.event, key: u.to.key, title: u.to.title, start: u.to.start, end: u.to.end, room: u.to.room)
            }
        }
        for w in plan.add {
            next += 1
            list.append(.init(id: "ev\(next)", key: w.key, title: w.title, start: w.start, end: w.end, room: w.room))
        }
        events[calendar] = list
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

    @Test("a calendar deleted in the Calendar app is made again; one found by name after a resync is reused")
    func calendarGone() {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let first = cal.calendars.keys.first!
        cal.calendars[first] = nil
        cal.events[first] = nil
        #expect(e.refresh([week(0, [math("a")])]).added == 1 && cal.created == 2)
        // a full sync lost its identifier: the calendar is still there by name
        defaults.set("lost", forKey: Pref.calendarID)
        #expect(e.refresh([week(0, [math("a")])]).changed == 0 && cal.created == 2, "no second calendar")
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

    @Test("removing: Firka's events go, the user's stay, the calendar goes only when empty")
    func remove() {
        let e = export
        _ = e.refresh([week(0, [math("a")])])
        let id = cal.calendars.keys.first!
        cal.events[id]!.append(.init(id: "u", key: nil, title: "Edzés", start: monday, end: monday.adding(days: 1), room: nil))
        #expect(e.remove() == nil)
        #expect(cal.events[id]?.map(\.id) == ["u"] && cal.calendars[id] != nil, "the user's event and so its calendar stay")
        cal.events[id] = []
        _ = e.refresh([week(0, [math("a")])])
        #expect(e.remove() == nil && cal.calendars.isEmpty, "empty: the calendar goes")
        #expect(defaults.string(forKey: Pref.calendarID) == nil && !defaults.bool(forKey: Pref.calendarSync))
    }

    @Test("what Settings says after a refresh")
    func text() {
        let range = DateInterval(start: monday, end: monday.adding(days: 28))
        #expect(CalendarExport.Outcome(added: 12, updated: 3, removed: 1, range: range).text
                == "Kész: 12 új, 3 módosult, 1 törölve. dec. 7. – jan. 3.")
        #expect(CalendarExport.Outcome(range: range, skipped: [monday.adding(days: 21)]).text
                == "Kész, nem volt változás. dec. 7. – jan. 3. Nem töltött be: dec. 28. hete, ott nem változott semmi.")
        #expect(CalendarExport.Outcome(error: "Hiba.").text == "Hiba.")
    }

    @Test("the account offered: the default calendar's, unless one was picked")
    func source() {
        #expect(export.source == "icloud")
        cal.defaultSource = nil
        #expect(export.source == "icloud", "no default: the first that takes calendars")
    }
}

import EventKit

/// The EventKit adapter against the simulator's own calendar database, in a disposable calendar it removes again.
/// Runs only where calendar access was granted beforehand (`xcrun simctl privacy <sim> grant calendar <bundle id>`):
/// never on a phone, never in the owner's calendars.
@MainActor @Suite("EventKit adapter", .enabled(if: EKEventStore.authorizationStatus(for: .event) == .fullAccess))
struct EventKitCalendarsTests {
    @Test("add, read back, update, remove, and nothing outside its calendar")
    func roundTrip() throws {
        let ek = EventKitCalendars()
        let source = try #require(ek.sources.first?.id)
        let title = "Firka teszt \(UUID().uuidString.prefix(8))"
        let id = try ek.createCalendar(title: title, source: source)
        defer { try? ek.removeCalendar(id) }
        #expect(ek.calendars(titled: title) == [id])

        let monday = Date().startOfWeek, verified = [DateInterval(start: monday, end: monday.adding(days: 7))]
        var a = lesson("a", day: monday.adding(days: 1), from: 480)
        a.room = "107"
        let want = CalendarPlan.wanted([a, lesson("b", day: monday.adding(days: 2), from: 600)])
        try ek.apply(CalendarPlan.plan(want: want, have: [], verified: verified), to: id)
        let have = ek.events(in: id, from: monday, to: monday.adding(days: 7))
        #expect(Set(have.compactMap(\.key)) == Set(want.map(\.key)), "the key survives in the URL")
        #expect(have.first { $0.key == want[0].key }?.room == "107")
        #expect(CalendarPlan.plan(want: want, have: have, verified: verified).isEmpty, "read back as written")

        a.room = "214"
        try ek.apply(CalendarPlan.plan(want: CalendarPlan.wanted([a]), have: have, verified: verified), to: id)
        let after = ek.events(in: id, from: monday, to: monday.adding(days: 7))
        #expect(after.map(\.room) == ["214"] && after.count == 1, "updated in place, the other one removed")
    }
}
