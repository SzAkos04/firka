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

    @Test("a real file under another known kind's extension is still the file", arguments: [
        ("png.jpg", [0x89, 0x50, 0x4E, 0x47, 0x0D]),
        ("webp.jpg", Array("RIFF\0\0\0\0WEBP".utf8)),
        ("heic.jpg", [0, 0, 0, 0x18] + Array("ftypheic".utf8)),
        ("rtf.doc", Array("{\\rtf1\\ansi".utf8)),
        ("docx.doc", [0x50, 0x4B, 0x03, 0x04]),
        ("pdf.doc", Array("%PDF-1.7".utf8)),
        ("jelszavas.docx", [0xD0, 0xCF, 0x11, 0xE0]),  // password-protected: in an OLE container
    ] as [(String, [UInt8])])
    func otherKnownKind(_ name: String, _ bytes: [UInt8]) {
        #expect(Attachment.isFile(Data(bytes), name: name))
    }

    @Test("an error, a page or nothing is no file, whatever its extension", arguments: [
        ("a.jpg", #"{"error":1}"#),
        ("a.doc", "<!DOCTYPE html><html><body>Hiba</body></html>"),
        ("a.jpg", ""), ("a.doc", ""),
        ("a.pdf", "RIFF\0\0\0\0WEBP"),  // the PDF rule stays
    ])
    func notAFile(_ name: String, _ answer: String) {
        #expect(!Attachment.isFile(Data(answer.utf8), name: name))
    }

    @Test("#49 HTML behind comments, a BOM or other markup isn't the file; real files and HTML/text attachments are")
    func attachmentContent() {
        let html = ["<!-- proxy --><html><body>Oops</body></html>", "\u{FEFF}<!DOCTYPE html><html></html>",
                    "<?xml version=\"1.0\"?><!DOCTYPE html><html></html>", "  <HEAD><title>Error</title></HEAD>",
                    "<body>Session expired</body>", "{\"error\":\"not found\"}"]
        for h in html { #expect(!Attachment.isFile(Data(h.utf8), name: "file.pdf"), "\(h)") }
        #expect(!Attachment.isFile(Data("<!-- x --><html></html>".utf8), name: "notes.txt"))
        #expect(!Attachment.isFile(Data("hello".utf8), name: "notes.txt", type: "text/html; charset=utf-8"), "an HTML answer for a text file")
        #expect(Attachment.isFile(Data("%PDF-1.7\n...".utf8), name: "file.pdf"))
        #expect(Attachment.isFile(Data([0x50, 0x4B, 0x03, 0x04, 0, 0]), name: "beadando.docx"))
        #expect(Attachment.isFile(Data([0xFF, 0xD8, 0xFF, 0xE0]), name: "kep.JPG"))
        #expect(Attachment.isFile(Data("<html><body>Feladat</body></html>".utf8), name: "feladat.html", type: "text/html"))
        #expect(Attachment.isFile(Data("Házi feladat: 12. oldal".utf8), name: "notes.txt", type: "text/plain"))
        #expect(Attachment.isFile(Data([1, 2, 3]), name: "ismeretlen.xyz"), "an unknown kind is trusted unless it looks like HTML")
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

    @Test("Live Activity restarts when that keeps it longer")
    func liveActivityRestart() {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let end = at(15)  // the last lesson ends at 15:00
        #expect(LessonLive.needsRestart(started: at(6.25), lastEnd: end, now: at(9)), "started 6:15: iOS would end it at 14:15")
        #expect(!LessonLive.needsRestart(started: at(7.5), lastEnd: end, now: at(9)), "lasts till 15:30: fine")
        #expect(!LessonLive.needsRestart(started: at(6.25), lastEnd: end, now: at(6.5)), "a restart now gains under half an hour")
        #expect(!LessonLive.needsRestart(started: nil, lastEnd: end, now: at(9)), "started by an older build: unknown")
    }

    @Test("Live Activity ends itself at the last lesson")
    func liveActivityRemoval() {
        let at = { (h: Double) in self.day.addingTimeInterval(h * 3600) }
        let end = at(14.25)  // the last lesson ends at 14:15
        #expect(LessonLive.removal(lastEnd: end, now: at(10.25)) == end, "exactly 4 hours before")
        #expect(LessonLive.removal(lastEnd: end, now: at(13.5)) == end, "in the last lesson")
        #expect(LessonLive.removal(lastEnd: end, now: at(10)) == nil, "earlier: iOS would take it away at 14:00, so it stays live")
    }

    @Test("an ended Live Activity shows the self-filling day")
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

    @Test("a live Live Activity far from the end shows the day too")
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

    @Test("the headline is kept only while it stays right")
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

    @MainActor @Test("The new grades' rows: at most three at first, and as many as it takes to keep a hidden one in view")
    func newGradeRowsInView() {
        #expect(NewGradesSection.count(hidden: [false, false, false, true]) == 4, "a newer grade after three revealed")
        #expect(NewGradesSection.count(hidden: Array(repeating: true, count: 8)) == 3)
        #expect(NewGradesSection.count(hidden: [false, true, true, true]) == 3)
        #expect(NewGradesSection.count(hidden: [true, true]) == 2)
    }
}

@Suite("Refresh fallbacks")
struct SoftFetchTests {
    struct Flaky: Error {}

    @Test("a failing optional endpoint has no answer: the cached list stays")
    func keepsCache() async throws {
        #expect(try await Snapshot.soft("x") { () -> [Int] in throw Flaky() } == nil)
        #expect(try await Snapshot.soft("x") { [3] } == [3])
    }

    @Test("an expired login and a cancel still stop the refresh")
    func stopsRefresh() async {
        await #expect(throws: KretaError.reauth) { try await Snapshot.soft("x") { () -> [Int] in throw KretaError.reauth } }
        await #expect(throws: CancellationError.self) { try await Snapshot.soft("x") { () -> [Int] in throw URLError(.cancelled) } }
    }
}

@Suite("Neptun address")
struct NeptunAddressTests {
    @Test("typed Neptun address normalization", arguments: [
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

/// Run in another time zone as well (scripts/test.sh runs the unit tests with TEST_RUNNER_TZ=America/Los_Angeles).
@Suite("School days are Budapest's, whatever the phone's time zone")
struct SchoolDayTests {
    let lessonStart = budapest(2026, 12, 2, 8)  // Wednesday 08:00 in Budapest: 23:00 on Tuesday in Los Angeles

    @Test("days, weeks and months are Budapest's")
    func days() {
        #expect(lessonStart.startOfDay == budapest(2026, 12, 2))
        #expect(lessonStart.startOfWeek == budapest(2026, 11, 30))
        #expect(budapest(2026, 12, 6, 23, 30).startOfWeek == budapest(2026, 11, 30), "Sunday night: still that week")
        #expect(budapest(2026, 12, 7, 0, 30).startOfWeek == budapest(2026, 12, 7), "Monday 00:30: the next week")
        #expect(budapest(2026, 12, 1, 0, 30).startOfMonth == budapest(2026, 12, 1))
        #expect(budapest(2026, 12, 2, 0, 10).startOfDay == budapest(2026, 12, 2), "just after midnight")
        #expect(TimetableNav.leadingBlanks(month: budapest(2026, 12, 1)) == 1, "December 2026 starts on a Tuesday")
    }

    @Test("the starts kept for each hour are the calendar's own, on both sides of every hour, asked in any order and twice")
    func keptStarts() {
        let first = budapest(2024, 1, 1).timeIntervalSince1970
        var dates = (0..<26_304).flatMap { h in [-0.001, 0, 1799.5].map { Date(timeIntervalSince1970: first + Double(h) * 3600 + $0) } }  // three years
        dates += [Date(timeIntervalSince1970: 0), .distantPast, .distantFuture, budapest(1990, 7, 1, 23, 59), budapest(2099, 12, 31, 23)]
        for round in [dates, dates.reversed()] {
            let wrong = round.first { $0.startOfDay != Calendar.hu.startOfDay(for: $0) || $0.startOfWeek != Calendar.hu.dateInterval(of: .weekOfYear, for: $0)!.start }
            #expect(wrong == nil)
        }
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

    @Test("#209 the widget's coverage end in Hungarian: \"aug. 1-jéig\", \"aug. 2-ig\"; the app's long form unchanged")
    func untilSuffix() {
        #expect(budapest(2027, 8, 1).until(month: "MMM") == "aug. 1-jéig")
        #expect([2, 15, 27].map { budapest(2027, 8, $0).until(month: "MMM") } == ["aug. 2-ig", "aug. 15-ig", "aug. 27-ig"])
        #expect(TimetableNav.untilText(budapest(2027, 8, 1)) == "augusztus 1-jéig" && TimetableNav.untilText(budapest(2026, 12, 27)) == "december 27-ig")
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

    @Test("a cancelled newest load ends its spinner")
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

    @Test("an older cancelled load leaves the newer spinner")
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

    @Test("a load for a day no longer shown is dropped")
    func notShownAnymore() async {
        let screen = TimetableLoad()
        await screen.load(held(openGate(), ["shown"]), stillShown: { true })
        #expect(await screen.load(held(openGate(), ["gone"]), stillShown: { false }) == nil)
        #expect(!screen.loading && screen.lessons.map(\.id) == ["shown"])
    }

    func openGate() -> Gate { let g = Gate(); g.release(); return g }
}

/// MonthLoad: the month view's weeks, each landing as it answers (one cached, one fast, one held back).
@MainActor @Suite("Month view loading")
struct MonthLoadTests {
    let month = budapest(2026, 12, 1)
    var a: Date { month.startOfWeek }               // cached
    var b: Date { a.adding(days: 7) }                // answers at once
    var c: Date { a.adding(days: 14) }               // held until its gate opens
    func ls(_ id: String, _ week: Date) -> [Lesson] { [lesson(id, day: week.adding(days: 1), from: 480)] }

    /// Fetches by week: `held` weeks wait for their gate (outside the main actor, like a download).
    func fetch(_ answers: [Date: [Lesson]], held: [Date: Gate] = [:]) -> @Sendable (Date) async -> [Lesson] {
        { w in
            if let g = held[w] { await Task.detached { await g.wait() }.value }
            return answers[w] ?? []
        }
    }

    @Test("cached weeks show at once and a fast week lands while another is held")
    func progressive() async {
        let screen = MonthLoad(), gate = Gate()
        let load = Task {
            await screen.load(month: month, weeks: [a, b, c], seed: { $0 == self.a ? self.ls("cached", self.a) : [] },
                              fetch: fetch([a: ls("cached", a), b: ls("fast", b), c: ls("slow", c)], held: [c: gate]),
                              stillShown: { true })
        }
        await until { screen.byWeek[b] != nil }
        #expect(screen.byWeek[a]?.map(\.id) == ["cached"], "the cache, before the held week answers")
        #expect(screen.byWeek[b]?.map(\.id) == ["fast"], "the fast week on its own")
        #expect(screen.isLoading(week: c) && !screen.isLoading(week: a) && !screen.isLoading(week: b))
        #expect(screen.byWeek[c]?.isEmpty != false, "nothing made up for the held week")
        gate.release()
        await load.value
        #expect(screen.byWeek[c]?.map(\.id) == ["slow"] && !screen.loading)
        #expect(Set(screen.lessons.map(\.id)) == ["cached", "fast", "slow"])
    }

    @Test("paged on: the previous month's late week never lands")
    func monthChanged() async {
        let screen = MonthLoad(), gate = Gate()
        var shown = month
        let first = Task {
            await screen.load(month: month, weeks: [c], seed: { _ in [] }, fetch: fetch([c: ls("december", c)], held: [c: gate]),
                              stillShown: { shown == self.month })
        }
        await until { screen.isLoading(week: c) }
        let next = budapest(2027, 1, 1), jan = next.startOfWeek.adding(days: 7)
        shown = next
        await screen.load(month: next, weeks: [jan], seed: { _ in [] }, fetch: fetch([jan: ls("january", jan)]), stillShown: { shown == next })
        gate.release()
        await first.value
        #expect(screen.lessons.map(\.id) == ["january"] && !screen.loading)
    }

    @Test("a reload (pull to refresh, a sync) keeps what shows; only its own answers land")
    func reloadWhileLoading() async {
        let screen = MonthLoad(), g1 = Gate(), g2 = Gate()
        await screen.load(month: month, weeks: [c], seed: { _ in [] }, fetch: fetch([c: ls("shown", c)]), stillShown: { true })
        let first = Task {
            await screen.load(month: month, asOf: Date(timeIntervalSince1970: 1), weeks: [c], seed: { _ in [] },
                              fetch: fetch([c: ls("older", c)], held: [c: g1]), stillShown: { true })
        }
        await until { screen.isLoading(week: c) }
        let second = Task {
            await screen.load(month: month, asOf: Date(timeIntervalSince1970: 2), weeks: [c], seed: { _ in [] },
                              fetch: fetch([c: ls("newer", c)], held: [c: g2]), stillShown: { true })
        }
        await Task.yield()
        g1.release()
        await first.value
        #expect(screen.byWeek[c]?.map(\.id) == ["shown"] && screen.isLoading(week: c), "the older answer doesn't land")
        g2.release()
        await second.value
        #expect(screen.byWeek[c]?.map(\.id) == ["newer"] && !screen.loading)
    }

    /// A pull to refresh reloads, and so does the sync it ran (`data.updated` changed): one download per week, and the
    /// pull's spinner still lasts until the month is in.
    @Test("the same month on the same data asked twice: joined, not downloaded twice")
    func sameDataJoins() async {
        let screen = MonthLoad(), gate = Gate(), synced = Date(timeIntervalSince1970: 5)
        let calls = Counter()
        let fetch: @Sendable (Date) async -> [Lesson] = { w in
            await calls.add()
            await Task.detached { await gate.wait() }.value
            return []
        }
        let first = Task { await screen.load(month: month, asOf: synced, weeks: [b, c], seed: { _ in [] }, fetch: fetch, stillShown: { true }) }
        await until { screen.loading }
        var secondDone = false
        let second = Task {
            await screen.load(month: month, asOf: synced, weeks: [b, c], seed: { _ in [] }, fetch: fetch, stillShown: { true })
            secondDone = true
        }
        await Task.yield()
        #expect(!secondDone, "waits for the month, like the pull's spinner")
        gate.release()
        await first.value
        await second.value
        #expect(await calls.n == 2, "one download per week")
        await screen.load(month: month, asOf: Date(timeIntervalSince1970: 6), weeks: [b, c], seed: { _ in [] }, fetch: fetch, stillShown: { true })
        #expect(await calls.n == 4, "newer data (another sync) loads again")
    }

    /// Leaving the month and coming straight back: the new load joins the one just cancelled, which lands nothing.
    @Test("joined to a cancelled load: loads the month itself")
    func joinedACancelledLoad() async {
        let screen = MonthLoad(), gate = Gate()
        let load = { await screen.load(month: self.month, weeks: [self.c], seed: { _ in [] },
                                       fetch: self.fetch([self.c: self.ls("december", self.c)], held: [self.c: gate]), stillShown: { true }) }
        let first = Task { await load() }
        await until { screen.loading }
        let second = Task { await load() }
        await Task.yield()
        first.cancel()
        gate.release()
        await first.value
        await second.value
        #expect(screen.byWeek[c]?.map(\.id) == ["december"] && !screen.loading)
    }

    actor Counter { var n = 0; func add() { n += 1 } }

    @Test("logged out or another account meanwhile: nothing pending lands")
    func accountReplaced() async {
        let screen = MonthLoad(), gate = Gate()
        var account = "A"
        let load = Task {
            await screen.load(month: month, weeks: [a, c], seed: { _ in [] }, fetch: fetch([a: ls("a", a), c: ls("old account", c)], held: [c: gate]),
                              stillShown: { account == "A" })
        }
        await until { screen.byWeek[a] != nil }
        account = "B"
        gate.release()
        await load.value
        #expect(!screen.lessons.contains { $0.id == "old account" })
    }

    @Test("a failed week keeps what was cached; an empty one is empty, not loading")
    func failedAndEmpty() async {
        let screen = MonthLoad()
        // the store answers a failed week with its cached lessons (here none), a free one with []
        await screen.load(month: month, weeks: [a, b], seed: { $0 == self.a ? self.ls("cached", self.a) : [] },
                          fetch: fetch([a: ls("cached", a), b: []]), stillShown: { true })
        #expect(screen.byWeek[a]?.map(\.id) == ["cached"] && screen.byWeek[b] == [] && !screen.loading)
    }
}
