import Foundation
import Testing
@testable import Firka

/// Logic pulled out of views, the widget and the Live Activity.

@Suite("Month grid")
struct MonthGridTests {
    @Test("blank cells before the 1st, Monday first", arguments: [
        (budapest(2026, 11, 1), 6, 30),  // starts on a Sunday
        (budapest(2027, 2, 1), 0, 28),   // starts on a Monday
        (budapest(2028, 2, 1), 1, 29),   // leap year, Tuesday
        (budapest(2026, 3, 1), 6, 31),   // clocks go forward on the 29th
    ])
    func grid(_ month: Date, _ blanks: Int, _ count: Int) {
        #expect(TimetableNav.leadingBlanks(month: month) == blanks)
        let days = TimetableNav.monthDays(month)
        #expect(days.count == count)
        #expect(days.allSatisfy { $0 == $0.startOfDay }, "every cell is a midnight, also after the DST change")
    }
}

@Suite("Attachments")
struct AttachmentTests {
    @Test("file names can't leave the attachment's folder", arguments: [
        ("dolgozat.pdf", "dolgozat.pdf"),
        ("a/b:c.pdf", "a_b_c.pdf"),
        ("", "fajl"),
        (".", "fajl"),
        ("..", "fajl"),
        ("../titok", ".._titok"),
    ])
    func safeName(_ name: String, _ expected: String) {
        #expect(Attachment(id: "1", name: name, url: URL(string: "https://x.test/1")!).safeFileName == expected)
    }
}

@Suite("Widget and Live Activity")
struct WidgetScheduleTests {
    let day = budapest(2026, 11, 23)
    var lessons: [WidgetLesson] {
        [widgetLesson("Matek", day.addingTimeInterval(8 * 3600)),
         widgetLesson("Töri", day.addingTimeInterval(9 * 3600), cancelled: true),
         widgetLesson("Angol", day.addingTimeInterval(10 * 3600)),
         widgetLesson("Fizika", day.adding(days: 1).addingTimeInterval(8 * 3600))]
    }

    @Test("in a lesson: it's current, the rest of today (not cancelled) is upcoming")
    func inLesson() {
        let v = lessons.widgetView(at: day.addingTimeInterval(8 * 3600 + 60))
        #expect(v.current?.subject == "Matek")
        #expect(v.upcoming.map(\.subject) == ["Angol"])
    }

    @Test("a shorter overlapping class which has already ended is not the next class")
    func endedOverlap() {
        var long = widgetLesson("A", day)
        long.end = day.addingTimeInterval(180 * 60)
        let short = widgetLesson("B", day.addingTimeInterval(30 * 60))
        let future = widgetLesson("C", day.addingTimeInterval(240 * 60))
        let state = LessonActivityAttributes.ContentState(lessons: [long, short, future], now: day.addingTimeInterval(120 * 60))
        #expect(state?.next?.subject == "C")
    }

    @Test("before school nothing is current, the day is upcoming")
    func beforeSchool() {
        let v = lessons.widgetView(at: day.addingTimeInterval(7 * 3600))
        #expect(v.current == nil)
        #expect(v.upcoming.map(\.subject) == ["Matek", "Angol"])
    }

    @Test("after the last lesson: tomorrow's first, alone")
    func afterSchool() {
        let v = lessons.widgetView(at: day.addingTimeInterval(12 * 3600))
        #expect(v.current == nil)
        #expect(v.upcoming.map(\.subject) == ["Fizika"])
        #expect(lessons.widgetView(at: day.adding(days: 2)).upcoming.isEmpty)
    }

    @Test("timeline: every future start and end once, in order")
    func changeTimes() {
        let now = day.addingTimeInterval(8 * 3600 + 60)
        let t = lessons.changeTimes(after: now)
        #expect(t.first == day.addingTimeInterval(8 * 3600 + 45 * 60))
        #expect(t == t.sorted() && Set(t).count == t.count && t.allSatisfy { $0 > now })
        #expect(t.count == 7)  // Matek end + 3 lessons × 2
    }

    @Test("Live Activity: one started early, which iOS would end (8 hours) before the last lesson, is restarted when that gains time")
    func liveActivityRestart() {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let end = at(15)  // the last lesson ends at 15:00
        #expect(LessonLive.needsRestart(started: at(6.25), lastEnd: end, now: at(9)), "started 6:15: iOS would end it at 14:15")
        #expect(!LessonLive.needsRestart(started: at(7.5), lastEnd: end, now: at(9)), "lasts till 15:30: fine")
        #expect(!LessonLive.needsRestart(started: at(6.25), lastEnd: end, now: at(6.5)), "a restart now gains under half an hour")
        #expect(!LessonLive.needsRestart(started: nil, lastEnd: end, now: at(9)), "started by an older build: unknown")
    }

    @Test("Live Activity hands itself over to end at the last lesson, once that is within iOS's 4 hours for an ended one")
    func liveActivityRemoval() {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let end = at(14.25)  // the last lesson ends at 14:15
        #expect(LessonLive.removal(lastEnd: end, now: at(10.25)) == end, "exactly 4 hours before")
        #expect(LessonLive.removal(lastEnd: end, now: at(13.5)) == end, "in the last lesson")
        #expect(LessonLive.removal(lastEnd: end, now: at(10)) == nil, "earlier: iOS would take it away at 14:00, so it stays live")
    }

    @Test("Live Activity handed over (ended) early can't change any more: it shows the self-filling day, not a headline frozen at 0:00")
    func handedOverContent() throws {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let day = [widgetLesson("Irodalom", at(9.75)), widgetLesson("Német", at(10.75)), widgetLesson("Tesi", at(11.75))]
        let third = try #require(LessonActivityAttributes.ContentState(lessons: day, now: at(10)))
        #expect(!third.passive, "live, the app still updates it")
        #expect(LessonLive.handOver(third, goes: at(12.5)).passive, "in the 1st lesson: the headline would be wrong after 10:30")
        let gap = try #require(LessonActivityAttributes.ContentState(lessons: day, now: at(11.6)))
        #expect(LessonLive.handOver(gap, goes: at(12.5)).passive, "in the break before the last lesson")
        let last = try #require(LessonActivityAttributes.ContentState(lessons: day, now: at(12)))
        #expect(!LessonLive.handOver(last, goes: at(12.5)).passive, "in the last lesson: right until it goes at its end")
        #expect(!LessonLive.handOver(third, goes: at(12.5)).sameContent(as: third), "an ended one is replaced once the app can show more")
    }

    @Test("Live Activity still live (the day's end over 4 hours away) shows the self-filling day too: iOS doesn't mark it stale, so a headline would stick at 0:00")
    func liveContent() throws {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let day = [8, 9, 10, 11, 12, 13].map { widgetLesson("Óra", at(Double($0))) }  // the last one ends at 13:45
        let first = try #require(LessonActivityAttributes.ContentState(lessons: day, now: at(8.25)))
        let live = LessonLive.plan(first, now: at(8.25))
        #expect(live.goes == nil, "stays live: iOS would take an ended one away at 12:15")
        #expect(live.shown.passive, "in the 1st lesson: the headline would be wrong after 8:45")
        let last = try #require(LessonActivityAttributes.ContentState(lessons: day, now: at(13.25)))
        let ending = LessonLive.plan(last, now: at(13.25))
        #expect(ending.goes == at(13.75) && !ending.shown.passive, "the last lesson: its headline, gone at its end")
    }

    @Test("Live Activity keeps a headline only if it stays right until the activity goes: not one that ends before an overlapping lesson")
    func overlappingHeadline() throws {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let a = widgetLesson("A", at(9), minutes: 60), b = widgetLesson("B", at(9.5), minutes: 90)  // 9:00–10:00, 9:30–11:00
        let s = try #require(LessonActivityAttributes.ContentState(lessons: [a, b], now: at(9.75)))
        #expect(s.focused == a && s.inLesson && s.next == nil, "A in the headline; B already started, so not \"Utána\"")
        let p = LessonLive.plan(s, now: at(9.75))
        #expect(p.goes == at(11), "it goes when B ends")
        #expect(p.shown.passive, "A's headline would read 0:00 from 10:00 to 11:00")

        // the real last lesson keeps it, a cancelled one after it changes nothing
        let late = widgetLesson("C", at(10.5), cancelled: true)
        let last = try #require(LessonActivityAttributes.ContentState(lessons: [a, late], now: at(9.75)))
        let q = LessonLive.plan(last, now: at(9.75))
        #expect(q.goes == at(10) && !q.shown.passive, "A ends as the activity goes")
        // B in the headline once A ended: the last to end, so it keeps it
        let later = try #require(LessonActivityAttributes.ContentState(lessons: [a, b], now: at(10.25)))
        #expect(later.focused == b && !LessonLive.plan(later, now: at(10.25)).shown.passive)
    }

    @Test("Live Activity starts only within 2 hours of the first held lesson")
    func liveActivityStart() {
        #expect(!LessonLive.shouldStart(lessons, now: day.addingTimeInterval(5 * 3600)))
        #expect(LessonLive.shouldStart(lessons, now: day.addingTimeInterval(6.5 * 3600)))
        #expect(LessonLive.shouldStart(lessons, now: day.addingTimeInterval(8.5 * 3600)), "also mid-lesson")
        #expect(!LessonLive.shouldStart([widgetLesson("X", day.addingTimeInterval(8 * 3600), cancelled: true)],
                                        now: day.addingTimeInterval(7.5 * 3600)), "all cancelled")
        #expect(!LessonLive.shouldStart([], now: day))
    }
}

@Suite("Concentric corners")
struct ConcentricTests {
    @Test("an inset surface's corner is the outer one less the gap; where the gap is wider, it keeps its own")
    func radius() {
        #expect(Concentric.radius(outer: 26, inset: 16) == 10)
        #expect(Concentric.radius(outer: 26, inset: 26) == nil)
        #expect(Concentric.radius(outer: 10, inset: 16) == nil, "iOS 18's small card corner: nothing to follow")
    }
}

@Suite("Surprise grades")
struct SurpriseTests {
    @Test("unseen grades are hidden, oldest first; off or before the first sync nothing is")
    func hidden() throws {
        let g = try grades(gradeJSON("a", 5, 100, date: "2025-10-03T08:00:00Z"),
                           gradeJSON("b", 4, 100, date: "2025-10-01T08:00:00Z"),
                           gradeJSON("c", 3, 100, date: "2025-10-02T08:00:00Z"))
        #expect(AppStore.surprises(g, seen: ["b"], on: true).map(\.id) == ["c", "a"])
        #expect(AppStore.surprises(g, seen: ["b"], on: false).isEmpty)
        #expect(AppStore.surprises(g, seen: nil, on: true).isEmpty)
    }
}

@Suite("Refresh fallbacks")
struct SoftFetchTests {
    struct Flaky: Error {}

    @Test("a failing optional endpoint keeps the cached list")
    func keepsCache() async throws {
        #expect(try await Snapshot.soft("x", [1, 2]) { throw Flaky() } == [1, 2])
        #expect(try await Snapshot.soft("x", nil as [Int]?) { throw Flaky() } == nil)
        #expect(try await Snapshot.soft("x", [1]) { [3] } == [3])
    }

    @Test("an expired login and a cancel still stop the refresh")
    func stopsRefresh() async {
        await #expect(throws: KretaError.self) { try await Snapshot.soft("x", [1]) { throw KretaError.reauth } }
        await #expect(throws: CancellationError.self) { try await Snapshot.soft("x", [1]) { throw URLError(.cancelled) } }
    }
}

@Suite("Neptun address")
struct NeptunAddressTests {
    @Test("a typed address: trimmed, https:// added when it has none; not a web address is nil, before any lookup", arguments: [
        ("https://neptun.egyetem.hu/hallgato/", "https://neptun.egyetem.hu/hallgato/"),
        ("  https://neptun.egyetem.hu/hallgato/ \n", "https://neptun.egyetem.hu/hallgato/"),
        ("neptun.egyetem.hu/hallgato/", "https://neptun.egyetem.hu/hallgato/"),
        ("", nil), ("   ", nil),
        ("https://[", nil), ("https://", nil), ("https://neptun..hu/", nil), ("neptun egyetem", nil),
        ("ftp://neptun.egyetem.hu/", nil), ("javascript:alert(1)", nil),
    ] as [(String, String?)])
    func address(_ typed: String, _ expected: String?) {
        #expect(Institution.address(typed)?.absoluteString == expected)
    }
}

@Suite("University terms")
struct TermNewGradesTests {
    @Test("the new grades (the current term's) show on the current term only")
    func newGradesOnCurrentTerm() {
        #expect(TermState.showsNewGrades(picked: "t2", current: "t2"))
        #expect(!TermState.showsNewGrades(picked: "t1", current: "t2"))
        #expect(TermState.showsNewGrades(picked: nil, current: nil), "no terms known yet: as before")
    }
}

/// Run in another time zone as well (scripts/test.sh runs the unit tests with TEST_RUNNER_TZ=America/Los_Angeles).
@Suite("School days are Budapest's, whatever the phone's time zone")
struct SchoolDayTests {
    let lessonStart = budapest(2026, 12, 2, 8)  // Wednesday 08:00 in Budapest: 23:00 on Tuesday in Los Angeles

    @Test("a lesson's day, week and month are Budapest's, also at the Sunday/Monday and month boundaries")
    func days() {
        #expect(lessonStart.startOfDay == budapest(2026, 12, 2))
        #expect(lessonStart.startOfWeek == budapest(2026, 11, 30))
        #expect(budapest(2026, 12, 6, 23, 30).startOfWeek == budapest(2026, 11, 30), "Sunday night: still that week")
        #expect(budapest(2026, 12, 7, 0, 30).startOfWeek == budapest(2026, 12, 7), "Monday 00:30: the next week")
        #expect(budapest(2026, 12, 1, 0, 30).startOfMonth == budapest(2026, 12, 1))
        #expect(budapest(2026, 12, 2, 0, 10).startOfDay == budapest(2026, 12, 2), "just after midnight")
        #expect(TimetableNav.leadingBlanks(month: budapest(2026, 12, 1)) == 1, "December 2026 starts on a Tuesday")
    }

    @Test("the clock change days are whole days", arguments: [(2027, 3, 28), (2026, 10, 25)])
    func daylightSaving(_ y: Int, _ m: Int, _ d: Int) {
        #expect(budapest(y, m, d, 12).startOfDay == budapest(y, m, d))
        #expect(budapest(y, m, d).adding(days: 1) == budapest(y, m, d + 1))
        #expect(budapest(y, m, d + 1, 8).startOfWeek == budapest(y, m, d + 1), "the Monday after")
    }

    @Test("times, labels, stored keys and links read as in Budapest")
    func labelsAndKeys() {
        #expect(lessonStart.time == "8:00")
        #expect(lessonStart.hu("MMMMd EEEE") == "december 2., szerda")
        let l = lesson("x", day: budapest(2026, 12, 2), from: 8 * 60, number: nil)
        #expect(l.dayKey == "2026-12-02" && l.slotKey == "08:00")
        #expect(Calendar.hu.component(.weekday, from: l.start) == 4, "Wednesday")
        #expect(AppTab.timetable(day: budapest(2026, 12, 2)).absoluteString == "firka://timetable/2026-12-02")
        #expect(AppTab.day(URL(string: "firka://timetable/2026-12-02")!) == budapest(2026, 12, 2))
    }

    @Test("KRÉTA's times without a zone are Budapest's")
    func kretaLocalTime() {
        #expect(Kreta.parseDate("2026-12-02T08:00:00") == lessonStart)
        #expect(Kreta.parseDate("2026-12-02") == budapest(2026, 12, 2))
    }
}

/// TimetableLoad: the timetable screens' loads (the overlapping ones through the store: Sync.overlappingScreenLoads).
@MainActor @Suite("Timetable screen loading")
struct TimetableLoadTests {
    let day = budapest(2026, 11, 23)
    /// A fetch held until its gate opens; cancelling the load doesn't end it early (a download that was already out).
    func held(_ gate: Gate, _ ids: [String]) -> () async -> [Lesson] {
        let ls = ids.map { lesson($0, day: day, from: 480) }
        return { await Task.detached { await gate.wait() }.value; return ls }
    }

    @Test("the newest load cancelled with no other after it ends its spinner and keeps the list")
    func cancelledNewest() async {
        let screen = TimetableLoad()
        await screen.load(held(openGate(), ["old"]), stillShown: { true })
        let g = Gate()
        let load = Task { await screen.load(held(g, ["new"]), stillShown: { true }) }
        await Task.yield()
        #expect(screen.loading)
        load.cancel(); g.release()
        #expect(await load.value == nil)
        #expect(!screen.loading && screen.lessons.map(\.id) == ["old"])
    }

    @Test("an older load cancelled while a newer one is out doesn't end the newer one's spinner")
    func cancelledOlder() async {
        let screen = TimetableLoad()
        let ga = Gate(), gb = Gate()
        let a = Task { await screen.load(held(ga, ["a"]), stillShown: { true }) }
        await Task.yield()
        let b = Task { await screen.load(held(gb, ["b"]), stillShown: { true }) }
        await Task.yield()
        a.cancel(); ga.release()
        #expect(await a.value == nil)
        #expect(screen.loading && screen.lessons.isEmpty)
        gb.release()
        #expect(await b.value?.map(\.id) == ["b"])
        #expect(!screen.loading && screen.lessons.map(\.id) == ["b"])
    }

    @Test("the newest load's date no longer on screen: its answer isn't shown, and it isn't left loading")
    func notShownAnymore() async {
        let screen = TimetableLoad()
        await screen.load(held(openGate(), ["shown"]), stillShown: { true })
        #expect(await screen.load(held(openGate(), ["gone"]), stillShown: { false }) == nil)
        #expect(!screen.loading && screen.lessons.map(\.id) == ["shown"])
    }

    func openGate() -> Gate { let g = Gate(); g.release(); return g }
}
