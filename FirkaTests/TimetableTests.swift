import Foundation
import Testing
@testable import Firka

@Suite("Timetable: week ranges, hidden lessons, the current lesson")
struct TimetableTests {
    let monday = budapest(2026, 11, 23)

    @Test("a Monday all-day event stays in its week")
    func weekKeepsMondayMidnight() {
        let week = budapest(2026, 10, 26)  // autumn break, the week right after the DST change
        let next = budapest(2026, 11, 2)
        let event: Ora = try! decode(#"{"Uid":"e","Datum":"2026-10-25T23:00:00Z","KezdetIdopont":"2026-10-25T23:00:00Z","VegIdopont":"2026-10-25T23:00:00Z","Tipus":{"Nev":"TanevRendjeEsemeny"}}"#)
        let sunday: Ora = try! decode(lessonJSON("s", start: budapest(2026, 10, 25, 8)))
        let nextMonday: Ora = try! decode(lessonJSON("n", start: budapest(2026, 11, 2, 8)))
        #expect(Ora.keep([sunday, event, nextMonday], from: week, to: next).map(\.uid) == ["e"])
    }

    @Test func hideOnce() {
        let l = lesson("a", day: monday, from: 8 * 60, number: 2)
        var nextWeek = lesson("b", day: budapest(2026, 11, 30), from: 8 * 60, number: 2)
        #expect(HideRule(.once, for: l).matches(l))
        #expect(!HideRule(.once, for: l).matches(nextWeek))
        nextWeek.start = l.start
        #expect(HideRule(.once, for: l).matches(nextWeek), "a planned lesson's KRÉTA id changes once it's logged")
    }

    @Test func hideWeekly() {
        let l = lesson("a", day: monday, from: 8 * 60, number: 2)
        #expect(HideRule(.weekly, for: l).matches(lesson("b", day: budapest(2026, 11, 30), from: 8 * 60, number: 2)))
        #expect(!HideRule(.weekly, for: l).matches(lesson("c", day: budapest(2026, 11, 30), from: 9 * 60, number: 3)))
        #expect(!HideRule(.weekly, for: l).matches(lesson("d", day: budapest(2026, 12, 1), from: 8 * 60, number: 2)))
        #expect(!HideRule(.weekly, for: l).matches(lesson("e", day: budapest(2026, 11, 30), from: 8 * 60, number: 2, subject: "fizika")))
    }

    @Test("without a lesson number the start time is the slot")
    func hideWithoutNumber() {
        let l = lesson("a", day: monday, from: 8 * 60, number: nil)
        #expect(HideRule(.weekly, for: l).slot == "08:00")
        #expect(HideRule(.weekly, for: l).matches(lesson("b", day: budapest(2026, 11, 30), from: 8 * 60, number: nil)))
    }

    @Test("whole subject; school events are never hidden")
    func hideSubject() {
        let l = lesson("a", day: monday, from: 8 * 60)
        #expect(HideRule(.subject, for: l).matches(lesson("b", day: budapest(2027, 2, 1), from: 13 * 60, number: 7)))
        var event = lesson("e", day: monday, from: 0, event: true)
        event.name = "matematika"
        #expect(!HideRule(.subject, for: l).matches(event))
    }

    @Test("rules survive encoding (they're stored as JSON)")
    func ruleCodable() throws {
        let rules = [HideRule(.once, for: lesson("a", day: monday, from: 480)), HideRule(.weekly, for: lesson("b", day: monday, from: 600, number: 3))]
        #expect(try JSONDecoder().decode([HideRule].self, from: JSONEncoder().encode(rules)) == rules)
    }

    // MARK: headline (widget + Live Activity)

    var day: [WidgetLesson] {
        [widgetLesson("A", budapest(2026, 11, 23, 8)), widgetLesson("B", budapest(2026, 11, 23, 8, 55), cancelled: true),
         widgetLesson("C", budapest(2026, 11, 23, 9, 50))]
    }

    @Test func headlineInLesson() {
        let h = day.headline(at: budapest(2026, 11, 23, 8, 10))
        #expect(h?.index == 0 && h?.inProgress == true)
    }

    @Test("during a break the next lesson; cancelled ones are skipped")
    func headlineBreak() {
        let h = day.headline(at: budapest(2026, 11, 23, 8, 50))
        #expect(h?.index == 2 && h?.inProgress == false)
    }

    @Test func headlineAfterLastLesson() {
        #expect(day.headline(at: budapest(2026, 11, 23, 11)) == nil)
        #expect([WidgetLesson]().headline(at: .now) == nil)
    }

    @Test("Live Activity: counts down to the lesson end, or to the next start in a break")
    func liveActivityState() {
        let inLesson = LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 10))!
        #expect(inLesson.inLesson && inLesson.staleDate == budapest(2026, 11, 23, 8, 45))
        let inBreak = LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 50))!
        #expect(!inBreak.inLesson && inBreak.focused.subject == "C" && inBreak.staleDate == budapest(2026, 11, 23, 9, 50))
        #expect(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 12)) == nil)
        #expect(inLesson.sameContent(as: LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 20))!))
        let cStarted = LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 9, 55))!
        #expect(cStarted.focus == inBreak.focus && !inBreak.sameContent(as: cStarted), "the break before C ending in C is an update")
    }

    @Test("Live Activity: next lesson and breaks")
    func liveActivityNextAndBreak() {
        let at = { (h: Int, m: Int) in LessonActivityAttributes.ContentState(lessons: self.day, now: budapest(2026, 11, 23, h, m))! }
        #expect(at(8, 10).next?.subject == "C", "after A comes C: B is cancelled")
        #expect(!at(8, 10).inBreak, "in a lesson")
        #expect(at(8, 50).inBreak && at(8, 50).focused.subject == "C", "A is over: a break before C")
        #expect(at(8, 50).next == nil, "C is the last one")
        #expect(!at(7, 30).inBreak && at(7, 30).focused.subject == "A", "before the first lesson it isn't a break")
        let lateStart = [widgetLesson("X", budapest(2026, 11, 23, 8), cancelled: true), widgetLesson("Y", budapest(2026, 11, 23, 8, 55))]
        #expect(!LessonActivityAttributes.ContentState(lessons: lateStart, now: budapest(2026, 11, 23, 8, 30))!.inBreak,
                "a cancelled first lesson doesn't make the morning a break")
    }

    @Test("Live Activity carries the phone's light/dark mode")
    func liveActivityAppearance() {
        let now = budapest(2026, 11, 23, 8, 10)
        let light = LessonActivityAttributes.ContentState(lessons: day, now: now, light: true)!
        let dark = LessonActivityAttributes.ContentState(lessons: day, now: now, light: false)!
        #expect(light.light && !dark.light)
        #expect(!light.sameContent(as: dark), "switching the mode redraws the activity")
    }

    @Test("passive Live Activity: short subject names the way students say them", arguments: [
        ("Matematika", "Matek"), ("Történelem", "Töri"), ("Földrajz", "Föci"), ("Biológia", "Biosz"),
        ("Testnevelés", "Tesi"), ("Informatika", "Infó"), ("Ének-zene", "Ének"), ("Vizuális kultúra", "Rajz"),
        ("Osztályfőnöki", "Ofő"), ("Digitális kultúra", "Digi"), ("Természettudomány", "Termtud"),
        ("Magyar nyelv és irodalom", "Magyar"), ("Magyar nyelv", "Nyelvtan"), ("Irodalom", "Irodalom"),
        ("Fizika", "Fizika"), ("Német 2", "Német 2"), ("Angol nyelv", "Angol"),  // short enough: as it is; else the first word
        ("Matek", "Matek"), ("Kommunikáció", "Kommun."), ("", ""),  // an own rename; a long unknown one is cut with a dot
    ])
    func shortSubject(_ name: String, _ short: String) {
        #expect(widgetLesson(name, .now).shortSubject == short)
    }

    @Test("passive Live Activity: the held lessons give the day's span and count")
    func passiveHeld() {
        let s = LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 10))!
        #expect(s.held.map(\.subject) == ["A", "C"], "B is cancelled")
    }

    @Test func nextLessonChange() {
        #expect(LessonLive.nextChange(day, after: budapest(2026, 11, 23, 8, 10)) == budapest(2026, 11, 23, 8, 45))
        #expect(LessonLive.nextChange(day, after: budapest(2026, 11, 23, 23)) == nil)
    }
}

@Suite("Widget and Live Activity at the edges (Budapest time)")
struct WidgetEdgeTests {
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        Calendar.hu.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    func l(_ name: String, _ start: Date, minutes: Int = 45, cancelled: Bool = false) -> WidgetLesson {
        WidgetLesson(subject: name, room: nil, start: start, end: start.addingTimeInterval(Double(minutes) * 60), number: nil,
                     cancelled: cancelled, substituted: false)
    }

    @Test("at the exact start a lesson is on; at its exact end the next one is the headline")
    func exactEdges() {
        let a = l("A", at(2026, 12, 1, 8)), b = l("B", at(2026, 12, 1, 8, 55))
        #expect([a, b].headline(at: a.start)! == (0, true))
        #expect([a, b].headline(at: a.end)! == (1, false))
    }

    @Test("overlapping lessons: the other one running isn't dropped from the widget")
    func overlapping() {
        let a = l("A", at(2026, 12, 1, 8), minutes: 90), b = l("B", at(2026, 12, 1, 9))
        let v = [a, b].widgetView(at: at(2026, 12, 1, 9, 10))
        #expect(v.current?.subject == "A" && v.upcoming.map(\.subject) == ["B"])
    }

    @Test("only cancelled lessons: no headline, no Live Activity")
    func onlyCancelled() {
        let day = [l("A", at(2026, 12, 1, 8), cancelled: true), l("B", at(2026, 12, 1, 9), cancelled: true)]
        #expect(day.headline(at: at(2026, 12, 1, 7)) == nil)
        #expect(!LessonLive.shouldStart(day, now: at(2026, 12, 1, 7)))
    }

    @Test("widget says 'Nincs több óra' only when known")
    func widgetKnowsWhatItShows() throws {
        let now = at(2026, 12, 2, 18), week = now.startOfWeek, next = week.adding(days: 7)
        let tomorrow = l("Fizika", at(2026, 12, 3, 8))
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        func shown(_ data: Data?) -> WidgetData.Shown { WidgetData.decode(data).shown(at: now) }
        func file(_ lessons: [WidgetLesson], synced: Set<Date>, updated: Date?) -> Data? {
            WidgetData(lessons: lessons, syncedWeeks: synced, updated: updated).encoded()
        }
        #expect(shown(nil) == .unknown, "missing file")
        #expect(shown(Data("{broken".utf8)) == .unknown, "corrupt file")
        #expect(shown(file([], synced: [week, next], updated: at(2026, 12, 2, 9))) == .noMore, "confirmed empty: loaded today, both weeks")
        #expect(shown(file([], synced: [week], updated: at(2026, 12, 2, 9))) == .unknown, "next week failed to load")
        #expect(shown(file([], synced: [week, next], updated: at(2026, 12, 1, 9))) == .unknown, "stale: loaded yesterday")
        #expect(shown(file([tomorrow], synced: [], updated: at(2026, 11, 20, 9))) == .lessons(current: nil, upcoming: [tomorrow]),
                "a known upcoming lesson shows, stale or partial")
        let old = try e.encode([tomorrow])  // a build before this one wrote the lessons alone
        #expect(shown(old) == .lessons(current: nil, upcoming: [tomorrow]), "an old lessons-only cache still shows its lessons")
        #expect(shown(try e.encode([WidgetLesson]())) == .unknown, "an old empty cache: coverage unknown")
        var snap = Snapshot()
        snap.syncedWeeks = [week, next]; snap.updated = at(2026, 12, 2, 9)
        #expect(shown(snap.widgetData.encoded()) == .noMore, "the app shares how far its timetable is known")
        snap.syncedWeeks = [week]
        #expect(shown(snap.widgetData.encoded()) == .unknown)
    }

    @Test("a working Saturday is a school day like any other")
    func workingSaturday() {
        let sat = l("A", at(2026, 12, 12, 8))
        #expect([sat].widgetView(at: at(2026, 12, 12, 7)).upcoming.map(\.subject) == ["A"])
        #expect(LessonLive.shouldStart([sat], now: at(2026, 12, 12, 7)))
    }

    @Test("Friday to Monday across the clock change")
    func acrossClockChange() {
        let fri = l("P", at(2026, 10, 23, 13)), mon = l("H", at(2026, 10, 26, 8))
        #expect([fri, mon].changeTimes(after: fri.end) == [mon.start, mon.end])
        #expect(Calendar.hu.component(.hour, from: mon.start) == 8, "8:00 local after the change")
        #expect([fri, mon].widgetView(at: at(2026, 10, 25, 22)).upcoming.map(\.subject) == ["H"], "Sunday night shows Monday")
    }

    @Test("the widget's entries: every midnight up to the last lesson, so a day without a sync doesn't leave \"Holnap\" on the lesson's own day")
    func entryAtEveryMidnight() throws {
        let days = [11, 12, 13].map { l("Matek", at(2027, 1, $0, 8)) }, now = at(2027, 1, 11, 7)
        let data = WidgetData(lessons: days, syncedWeeks: [now.startOfWeek], updated: now)
        let times = data.entryTimes(after: now)
        let shown = try #require(times.last { $0 <= at(2027, 1, 13, 7, 30) })
        #expect(WidgetHeadline(WidgetEntryData(data, at: shown))?.kind == .firstOfDay, "\(shown)")
        #expect(times == times.sorted() && Set(times).count == times.count && times.last == days[2].end)
        #expect(WidgetData(lessons: [], syncedWeeks: [], updated: nil).entryTimes(after: now) == [at(2027, 1, 12, 0)], "no lessons: the next midnight")
        let many = (0..<60).map { l("Matek", now.adding(days: $0 * 30)) }
        let capped = WidgetData(lessons: many, syncedWeeks: [], updated: now).entryTimes(after: now)
        #expect(capped.count == 40 && capped.contains(at(2027, 1, 12, 0)))
    }

    @Test("widget sample lessons only in the gallery")
    func sampleOnlyInPreview() {
        #expect(WidgetLesson.snapshot([], isPreview: true, now: .now).current != nil)
        #expect(WidgetLesson.snapshot([], isPreview: false, now: .now).current == nil)
        #expect(WidgetLesson.snapshot([], isPreview: false, now: .now).upcoming.isEmpty)
    }
}
