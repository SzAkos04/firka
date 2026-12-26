import Foundation
import Testing
@testable import Firka

/// Órarend › Apple Naptár: what a refresh adds, changes and removes in the dedicated calendar, from synthetic data
/// only (no EventKit here).
@Suite("Calendar export plan")
struct CalendarPlanTests {
    let week = budapest(2026, 12, 7)
    var verified: [DateInterval] { [DateInterval(start: week, end: week.adding(days: 7))] }
    func l(_ id: String, day: Int = 1, from: Int = 480, room: String? = "107", cancelled: Bool = false) -> Lesson {
        var x = lesson(id, day: week.adding(days: day), from: from, cancelled: cancelled)
        x.room = room
        return x
    }
    /// What the calendar holds after an export of `lessons`: ids "e0", "e1"… as EventKit would give.
    func exported(_ lessons: [Lesson]) -> [CalendarPlan.Event] {
        CalendarPlan.wanted(lessons).enumerated().map { i, w in
            CalendarPlan.Event(id: "e\(i)", key: w.key, title: w.title, start: w.start, end: w.end, room: w.room)
        }
    }

    @Test("a first export adds every lesson: subject, start, end, room")
    func first() {
        let p = CalendarPlan.plan(want: CalendarPlan.wanted([l("a"), l("b", from: 540)]), have: [], verified: verified)
        #expect(p.add.map(\.title) == ["Matematika", "Matematika"] && p.add.map(\.room) == ["107", "107"])
        #expect(p.update.isEmpty && p.remove.isEmpty)
    }

    @Test("exporting again, or after a restart, changes nothing")
    func repeated() {
        let lessons = [l("a"), l("b", from: 540)]
        #expect(CalendarPlan.plan(want: CalendarPlan.wanted(lessons), have: exported(lessons), verified: verified).isEmpty)
    }

    @Test("a changed room or time updates the same event")
    func changed() {
        let have = exported([l("a"), l("b", from: 540)])
        let p = CalendarPlan.plan(want: CalendarPlan.wanted([l("a", room: "214"), l("b", from: 600)]), have: have, verified: verified)
        #expect(p.update.map(\.event) == ["e0", "e1"] && p.update.map(\.to.room) == ["214", "107"])
        #expect(p.add.isEmpty && p.remove.isEmpty)
    }

    @Test("#252 a room of only dashes is no place; an event exported with one gets it cleared, once", arguments: ["-", "–", " - "])
    func roomOfDashes(none: String) throws {
        let want = CalendarPlan.wanted([l("a", room: none)])
        #expect(want.map(\.room) == [nil])
        var have = exported([l("a", room: nil)])
        try #require(want.count == 1 && have.count == 1)
        have[0].room = none
        #expect(CalendarPlan.plan(want: want, have: have, verified: verified) == CalendarPlan.Plan(update: [.init(event: "e0", to: want[0])]))
        for cleared in [nil, ""] {
            have[0].room = cleared
            #expect(CalendarPlan.plan(want: want, have: have, verified: verified).isEmpty)
        }
    }

    @Test("a cancelled or hidden lesson is removed; one gone from the timetable too")
    func removed() {
        let have = exported([l("a"), l("b", from: 540), l("c", from: 600)])
        let want = CalendarPlan.wanted([l("a"), l("b", from: 540, cancelled: true)], hidden: { $0.id == "a" })
        #expect(CalendarPlan.plan(want: want, have: have, verified: verified).remove.map(\.id) == ["e0", "e1", "e2"])
    }

    @Test("the user's own events in the calendar are never touched")
    func usersOwn() {
        let mine = CalendarPlan.Event(id: "u", key: nil, title: "Edzés", start: week.adding(days: 1), end: week.adding(days: 2), room: nil)
        #expect(CalendarPlan.plan(want: [], have: [mine], verified: verified).isEmpty)
    }

    @Test("a week that didn't load keeps its events")
    func unverified() {
        let next = l("n", day: 8)
        let p = CalendarPlan.plan(want: [], have: exported([next]), verified: verified)
        #expect(p.isEmpty, "only the loaded week is reconciled")
    }

    /// Which one is Firka's can't be told (the user's copy carries the same marker), so neither is changed or removed,
    /// and no third one is added; Settings says so and the user deletes the extra one.
    @Test("two events with one lesson's marker (a copy the user made, or an interrupted export): neither is touched")
    func duplicate() throws {
        var have = exported([l("a")])
        let first = try have.at(0)
        have.append(CalendarPlan.Event(id: "dup", key: first.key, title: first.title, start: first.start, end: first.end, room: "107"))
        for want in [CalendarPlan.wanted([l("a", room: "214")]), []] {
            let p = CalendarPlan.plan(want: want, have: have, verified: verified)
            #expect(p.isEmpty && p.ambiguous == 2, "\(p)")
        }
    }

    /// Format only: a well-formed marker says "perhaps Firka's"; whether it still is gets checked again at the write.
    @Test("only a marker of Firka's exact shape is read as one")
    func markerShape() {
        let k = CalendarPlan.key(l("a"))
        #expect(CalendarPlan.key(from: CalendarPlan.marker(k)) == k)
        for bad in ["firka-orarend:", "firka-orarend:\(k)0", "firka-orarend:\(k.dropLast())", "firka-orarend:\(k.uppercased())",
                    "firka-orarend:\(k)/x", "firka-orarend:\(k)?x=1", "firka-orarend:\(k.dropLast(2))zz", "firka-orarend://\(k)"] {
            #expect(CalendarPlan.key(from: URL(string: bad)) == nil, "\(bad)")
        }
        let mine = CalendarPlan.Event(id: "u", key: CalendarPlan.key(from: URL(string: "firka-orarend:\(k)x")), title: "Saját",
                                      start: week.adding(days: 1), end: week.adding(days: 1).addingTimeInterval(60), room: nil)
        #expect(CalendarPlan.plan(want: [], have: [mine], verified: verified).isEmpty, "a malformed one is the user's")
    }

    @Test("the occurrence key: the same lesson on another day is another event; nothing personal in it")
    func key() {
        let a = l("12345,TanitasiOra", day: 1), moved = l("12345,TanitasiOra", day: 2)
        #expect(CalendarPlan.key(a) != CalendarPlan.key(moved))
        #expect(CalendarPlan.key(a) == CalendarPlan.key(l("12345,TanitasiOra", day: 1, from: 600)), "a time change on the day: the same event")
        #expect(!CalendarPlan.key(a).contains("12345") && CalendarPlan.key(a).count == 32)
        #expect(CalendarPlan.key(from: CalendarPlan.marker(CalendarPlan.key(a))) == CalendarPlan.key(a))
        #expect(CalendarPlan.key(from: URL(string: "https://example.com/x")) == nil, "a URL the user put on their own event")
    }

    @Test("events: school-calendar entries aren't exported")
    func noEvents() {
        #expect(CalendarPlan.wanted([lesson("e", day: week, from: 0, minutes: 1440, event: true)]).isEmpty)
    }

    @Test("#8 a copy is a copy across weeks: one in a failed week still protects the other")
    func copiesAcrossWeeks() {
        let monday = week
        let key = String(repeating: "a", count: 32)
        let a = CalendarPlan.Event(id: "1", key: key, title: "Matek", start: monday.adding(days: 1), end: monday.adding(days: 1).addingTimeInterval(2700), room: nil)
        let b = CalendarPlan.Event(id: "2", key: key, title: "Matek", start: monday.adding(days: 8), end: monday.adding(days: 8).addingTimeInterval(2700), room: nil)
        let p = CalendarPlan.plan(want: [], have: [a, b], verified: [DateInterval(start: monday.adding(days: 7), end: monday.adding(days: 14))])
        #expect(p.remove.isEmpty && p.ambiguous == 2, "\(p)")
    }
}
