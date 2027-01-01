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
    func liveActivityState() throws {
        let inLesson = try #require(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 10)))
        #expect(inLesson.inLesson && inLesson.staleDate == budapest(2026, 11, 23, 8, 45))
        let inBreak = try #require(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 50)))
        #expect(!inBreak.inLesson && inBreak.focused.subject == "C" && inBreak.staleDate == budapest(2026, 11, 23, 9, 50))
        #expect(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 12)) == nil)
        #expect(inLesson.sameContent(as: try #require(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 20)))))
        let cStarted = try #require(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 9, 55)))
        #expect(cStarted.focus == inBreak.focus && !inBreak.sameContent(as: cStarted), "the break before C ending in C is an update")
    }

    @Test("Live Activity: next lesson and breaks")
    func liveActivityNextAndBreak() throws {
        let at = { (h: Int, m: Int) in try #require(LessonActivityAttributes.ContentState(lessons: self.day, now: budapest(2026, 11, 23, h, m))) }
        #expect(try at(8, 10).next?.subject == "C", "after A comes C: B is cancelled")
        #expect(try !at(8, 10).inBreak, "in a lesson")
        #expect(try at(8, 50).inBreak && at(8, 50).focused.subject == "C", "A is over: a break before C")
        #expect(try at(8, 50).next == nil, "C is the last one")
        #expect(try !at(7, 30).inBreak && at(7, 30).focused.subject == "A", "before the first lesson it isn't a break")
        let lateStart = [widgetLesson("X", budapest(2026, 11, 23, 8), cancelled: true), widgetLesson("Y", budapest(2026, 11, 23, 8, 55))]
        #expect(try !#require(LessonActivityAttributes.ContentState(lessons: lateStart, now: budapest(2026, 11, 23, 8, 30))).inBreak,
                "a cancelled first lesson doesn't make the morning a break")
    }

    @Test("Live Activity carries the phone's light/dark mode")
    func liveActivityAppearance() throws {
        let now = budapest(2026, 11, 23, 8, 10)
        let light = try #require(LessonActivityAttributes.ContentState(lessons: day, now: now, light: true))
        let dark = try #require(LessonActivityAttributes.ContentState(lessons: day, now: now, light: false))
        #expect(light.light && !dark.light)
        #expect(!light.sameContent(as: dark), "switching the mode redraws the activity")
    }

    @Test("passive Live Activity: short subject names the way students say them", arguments: [
        ("Matematika", "Matek"), ("Történelem", "Töri"), ("Földrajz", "Föci"), ("Biológia", "Biosz"),
        ("Testnevelés", "Tesi"), ("Informatika", "Infó"), ("Ének-zene", "Ének"), ("Vizuális kultúra", "Rajz"),
        ("Osztályfőnöki", "Ofő"), ("Digitális kultúra", "Digi"), ("Természettudomány", "Termtud"),
        ("Magyar nyelv és irodalom", "Magyar"), ("Magyar nyelv", "Nyelvtan"), ("Irodalom", "Irodalom"),
        ("Fizika", "Fizika"), ("Német 2", "Német 2"), ("Angol nyelv", "Angol"),  // short enough: as it is; else the first word
        ("1. idegen nyelv", "Idegen"), ("II. idegen nyelv", "Idegen"), ("A munka világa", "Munka"),  // not "1.", "A" or "Az"
        ("Az ételkészítés alapjai", "Ételké."), ("a matematika alapjai", "Matek"), ("IKT projektmunka I.", "IKT"),
        ("Matek", "Matek"), ("Kommunikáció", "Kommun."), ("", ""),  // an own rename; a long unknown one is cut with a dot
    ])
    func shortSubject(_ name: String, _ short: String) {
        #expect(widgetLesson(name, .now).shortSubject == short)
    }

    @Test("passive Live Activity: the held lessons give the day's span and count")
    func passiveHeld() throws {
        let s = try #require(LessonActivityAttributes.ContentState(lessons: day, now: budapest(2026, 11, 23, 8, 10)))
        #expect(s.held.map(\.subject) == ["A", "C"], "B is cancelled")
    }

    @Test func nextLessonChange() {
        #expect(LessonLive.nextChange(day, after: budapest(2026, 11, 23, 8, 10)) == budapest(2026, 11, 23, 8, 45))
        #expect(LessonLive.nextChange(day, after: budapest(2026, 11, 23, 23)) == nil)
    }

    @Test("#12 a stored weekly rule with an impossible weekday reads without a crash")
    func oddWeekday() throws {
        let rules = try JSONDecoder().decode([HideRule].self, from: Data(#"[{"kind":"weekly","subject":"Matek","weekday":0,"slot":"2"}]"#.utf8))
        #expect(try rules.at(0).summary.contains("2. óra"))
    }
}

@Suite("Widget and Live Activity at the edges (Budapest time)")
struct WidgetEdgeTests {
    let today = Date().startOfDay
    /// Today's (or `day`'s) lesson `n` at h:m, 45 minutes long, in room "1n".
    func w(_ n: Int, _ h: Int, _ m: Int, free: Bool? = nil, cancelled: Bool = false, on day: Date? = nil) -> WidgetLesson {
        let s = (day ?? today).addingTimeInterval(Double(h * 3600 + m * 60))
        return WidgetLesson(subject: "Óra \(n)", room: "1\(n)", start: s, end: s.addingTimeInterval(2700), number: n, cancelled: cancelled,
                            substituted: false, freeBefore: free)
    }
    /// Today's lesson between two times, in minutes after midnight.
    func w(_ s: String, _ from: Int, _ to: Int, cancelled: Bool = false) -> WidgetLesson {
        widgetLesson(s, today.addingTimeInterval(Double(from * 60)), minutes: to - from, cancelled: cancelled)
    }

    @Test("at the exact start a lesson is on; at its exact end the next one is the headline")
    func exactEdges() throws {
        let a = widgetLesson("A", budapest(2026, 12, 1, 8)), b = widgetLesson("B", budapest(2026, 12, 1, 8, 55))
        #expect(try #require([a, b].headline(at: a.start)) == (0, true))
        #expect(try #require([a, b].headline(at: a.end)) == (1, false))
    }

    @Test("overlapping lessons: the other one running isn't dropped from the widget")
    func overlapping() {
        let a = widgetLesson("A", budapest(2026, 12, 1, 8), minutes: 90), b = widgetLesson("B", budapest(2026, 12, 1, 9))
        let v = [a, b].widgetView(at: budapest(2026, 12, 1, 9, 10))
        #expect(v.current?.subject == "A" && v.upcoming.map(\.subject) == ["B"])
    }

    @Test("only cancelled lessons: no headline, no Live Activity")
    func onlyCancelled() {
        let day = [widgetLesson("A", budapest(2026, 12, 1, 8), cancelled: true), widgetLesson("B", budapest(2026, 12, 1, 9), cancelled: true)]
        #expect(day.headline(at: budapest(2026, 12, 1, 7)) == nil)
        #expect(!LessonLive.shouldStart(day, now: budapest(2026, 12, 1, 7)))
    }

    @Test("widget says 'Nincs több óra' only when known")
    func widgetKnowsWhatItShows() throws {
        let now = budapest(2026, 12, 2, 18), week = now.startOfWeek, next = week.adding(days: 7)
        let tomorrow = widgetLesson("Fizika", budapest(2026, 12, 3, 8))
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        func shown(_ data: Data?) -> WidgetData.Shown { WidgetData.decode(data).shown(at: now) }
        func file(_ lessons: [WidgetLesson], synced: Set<Date>, updated: Date?) -> Data? {
            WidgetData(lessons: lessons, syncedWeeks: synced, updated: updated).encoded()
        }
        #expect(shown(nil) == .unknown, "missing file")
        #expect(shown(Data("{broken".utf8)) == .unknown, "corrupt file")
        #expect(shown(file([], synced: [week, next], updated: budapest(2026, 12, 2, 9))) == .noMore, "confirmed empty: loaded today, both weeks")
        #expect(shown(file([], synced: [week], updated: budapest(2026, 12, 2, 9))) == .unknown, "next week failed to load")
        #expect(shown(file([], synced: [week, next], updated: budapest(2026, 12, 1, 9))) == .unknown, "stale: loaded yesterday")
        #expect(shown(file([tomorrow], synced: [], updated: budapest(2026, 11, 20, 9))) == .lessons(current: nil, upcoming: [tomorrow]),
                "a known upcoming lesson shows, stale or partial")
        let old = try e.encode([tomorrow])  // a build before this one wrote the lessons alone
        #expect(shown(old) == .lessons(current: nil, upcoming: [tomorrow]), "an old lessons-only cache still shows its lessons")
        #expect(shown(try e.encode([WidgetLesson]())) == .unknown, "an old empty cache: coverage unknown")
        var snap = Snapshot()
        snap.syncedWeeks = [week, next]; snap.updated = budapest(2026, 12, 2, 9)
        #expect(shown(snap.widgetData.encoded()) == .noMore, "the app shares how far its timetable is known")
        snap.syncedWeeks = [week]
        #expect(shown(snap.widgetData.encoded()) == .unknown)
    }

    @Test("a working Saturday is a school day like any other")
    func workingSaturday() {
        let sat = widgetLesson("A", budapest(2026, 12, 12, 8))
        #expect([sat].widgetView(at: budapest(2026, 12, 12, 7)).upcoming.map(\.subject) == ["A"])
        #expect(LessonLive.shouldStart([sat], now: budapest(2026, 12, 12, 7)))
    }

    @Test("Friday to Monday across the clock change")
    func acrossClockChange() {
        let fri = widgetLesson("P", budapest(2026, 10, 23, 13)), mon = widgetLesson("H", budapest(2026, 10, 26, 8))
        #expect([fri, mon].changeTimes(after: fri.end) == [mon.start, mon.end])
        #expect(Calendar.hu.component(.hour, from: mon.start) == 8, "8:00 local after the change")
        #expect([fri, mon].widgetView(at: budapest(2026, 10, 25, 22)).upcoming.map(\.subject) == ["H"], "Sunday night shows Monday")
    }

    @Test("the widget's entries: every midnight up to the last lesson, so a day without a sync doesn't leave \"Holnap\" on the lesson's own day")
    func entryAtEveryMidnight() throws {
        let days = [11, 12, 13].map { widgetLesson("Matek", budapest(2027, 1, $0, 8)) }, now = budapest(2027, 1, 11, 7)
        let data = WidgetData(lessons: days, syncedWeeks: [now.startOfWeek], updated: now)
        let times = data.entryTimes(after: now)
        let shown = try #require(times.last { $0 <= budapest(2027, 1, 13, 7, 30) })
        #expect(WidgetHeadline(WidgetEntryData(data, at: shown))?.kind == .firstOfDay, "\(shown)")
        #expect(times == times.sorted() && Set(times).count == times.count && times.last == days[2].end)
        #expect(WidgetData(lessons: [], syncedWeeks: [], updated: nil).entryTimes(after: now) == [budapest(2027, 1, 12, 0)], "no lessons: the next midnight")
        let many = (0..<60).map { widgetLesson("Matek", now.adding(days: $0 * 30)) }
        let capped = WidgetData(lessons: many, syncedWeeks: [], updated: now).entryTimes(after: now)
        #expect(capped.count == 40 && capped.contains(budapest(2027, 1, 12, 0)))
    }

    @Test("widget: the headline says lesson, break, free period, first lesson or a later day, as Home does")
    func widgetHeadlines() {
        let day = today
        let lessons = [w(1, 8, 0), w(2, 8, 55), w(3, 9, 50, cancelled: true), w(4, 10, 45, free: true), w(1, 8, 0, on: day.adding(days: 1))]
        let data = WidgetData(lessons: lessons, syncedWeeks: [day.startOfWeek, day.startOfWeek.adding(days: 7)], updated: day.addingTimeInterval(7 * 3600))
        let kind = { (h: Int, m: Int) in WidgetHeadline(WidgetEntryData(data, at: day.addingTimeInterval(Double(h * 3600 + m * 60))))?.kind }
        #expect(kind(7, 40) == .firstOfDay && kind(8, 20) == .now && kind(8, 50) == .breakTime && kind(10, 5) == .freePeriod && kind(12, 0) == .laterDay)
        #expect(WidgetEntryData(data, at: day.addingTimeInterval(36000)).stale == false)
        // an older file without the new fields still reads
        let old = #"{"lessons":[{"subject":"Matek","start":"2027-01-18T07:00:00Z","end":"2027-01-18T07:45:00Z","cancelled":false,"substituted":false}],"syncedWeeks":[]}"#
        #expect(WidgetData.decode(Data(old.utf8)).lessons.first?.subject == "Matek")
    }

    @Test("#188 a week the sync failed: its cached lessons stay, marked from before, claiming nothing they can't know")
    func widgetCoverage() {
        let day = today, week = day.startOfWeek
        let lessons = [w(1, 8, 0), w(2, 8, 55), w(3, 9, 50, cancelled: true), w(4, 10, 45, free: true)]
        func entry(_ weeks: Set<Date>, _ h: Int, _ m: Int, _ ls: [WidgetLesson]? = nil) -> WidgetEntryData {
            WidgetEntryData(WidgetData(lessons: ls ?? lessons, syncedWeeks: weeks, updated: day.addingTimeInterval(7 * 3600)),
                            at: day.addingTimeInterval(Double(h * 3600 + m * 60)))
        }
        let both: Set<Date> = [week, week.adding(days: 7)], onlyNext: Set<Date> = [week.adding(days: 7)]
        #expect(!entry(both, 10, 5).stale && WidgetHeadline(entry(both, 10, 5))?.kind == .freePeriod, "genuinely fresh")
        #expect(WidgetHeadline(entry(both, 11, 0))?.last == true)
        // this week failed, the rest of today's sync came: its cached lessons still show, as from before
        #expect(entry(onlyNext, 10, 5).stale, "the sync's time is no proof this week came")
        #expect(WidgetHeadline(entry(onlyNext, 10, 5))?.lesson.number == 4, "offline still useful")
        #expect(WidgetHeadline(entry(onlyNext, 10, 5))?.kind == .breakTime, "no free period claimed")
        #expect(WidgetHeadline(entry(onlyNext, 11, 0))?.last == false, "nor the last lesson")
        #expect(!entry([week], 10, 5).stale, "only next week failed: today's lessons are current")
        #expect(entry([week], 10, 5, [w(1, 8, 0, on: week.adding(days: 7))]).stale, "next week's lesson, that week failed")
        let legacy = #"[{"subject":"Matek","start":"2030-01-07T07:00:00Z","end":"2030-01-07T07:45:00Z","cancelled":false,"substituted":false}]"#
        #expect(WidgetEntryData(WidgetData.decode(Data(legacy.utf8)), at: day).stale, "an older file without weeks")
    }

    @Test("#188 the Live Activity doesn't call a cached week's lesson the last one")
    func activityLast() {
        let d = Date().startOfDay
        var l = WidgetLesson(subject: "A", room: nil, start: d.addingTimeInterval(8 * 3600), end: d.addingTimeInterval(8 * 3600 + 2700), number: 1,
                             cancelled: false, substituted: false)
        let now = d.addingTimeInterval(8 * 3600 + 600)
        #expect(LessonActivityAttributes.ContentState(lessons: [l], now: now)?.last == true)
        l.unconfirmed = true
        #expect(LessonActivityAttributes.ContentState(lessons: [l], now: now)?.last == false)
    }

    @Test("#194 the widget's next lesson is Home's and the Live Activity's: an overlapping later lesson counts, a cancelled one doesn't")
    func widgetNext() {
        let d = today
        let a = w("A", 480, 570), b = w("B", 540, 585), x = w("X", 590, 635, cancelled: true), c = w("C", 600, 645)
        let data = WidgetData(lessons: [a, b, x, c], syncedWeeks: [d.startOfWeek, d.startOfWeek.adding(days: 7)], updated: d.addingTimeInterval(7 * 3600))
        let head = { (min: Int) in WidgetHeadline(WidgetEntryData(data, at: d.addingTimeInterval(Double(min * 60)))) }
        #expect(head(530)?.lesson == a && head(530)?.after == b && head(530)?.last == false, "in A at 8:50: B starts before A ends")
        #expect(LessonActivityAttributes.ContentState(lessons: data.lessons, now: d.addingTimeInterval(530 * 60))?.next == b)
        #expect(head(470)?.after == b, "before school")
        #expect(head(575)?.after == c, "in B: the cancelled X skipped")
        #expect(head(587)?.lesson == c && head(587)?.after == nil, "a break before the last")
    }

    @Test("#194a two lessons at the same time: \"Utána\" is the one after both, before school, in a lesson, in a break")
    func sameStartNext() {
        let d = today
        let p = w("P", 480, 525), q = w("Q", 480, 525), r = w("R", 535, 580), x = w("X", 590, 635, cancelled: true)
        let data = WidgetData(lessons: [p, q, r, x], syncedWeeks: [d.startOfWeek, d.startOfWeek.adding(days: 7)], updated: d.addingTimeInterval(6 * 3600))
        let head = { (min: Int) in WidgetHeadline(WidgetEntryData(data, at: d.addingTimeInterval(Double(min * 60)))) }
        let activity = { (min: Int) in LessonActivityAttributes.ContentState(lessons: data.lessons, now: d.addingTimeInterval(Double(min * 60)))?.next }
        #expect(head(470)?.lesson == p && head(470)?.after == r && activity(470) == r, "before school: not Q at the same 8:00")
        #expect(head(490)?.after == r && activity(490) == r, "during P")
        #expect(head(530)?.lesson == r && head(530)?.after == nil && activity(530) == nil, "a break before the last: the cancelled X isn't next")
    }

    @Test("AUD-027 the widget's last known day stays in one piece")
    func widgetKnownDay() {
        let monday = budapest(2026, 12, 14)
        var e = WidgetEntryData(date: monday, shown: .unknown)
        #expect(e.knownLine == nil)
        e.knownUntil = budapest(2027, 1, 3)
        #expect(e.knownLine == "Az órarended jan.\u{A0}3\u{2011}ig ismert.")
    }

    @Test("the Lock Screen's rectangle says the last known day short enough to fit")
    func lockScreenKnownDay() {
        var e = WidgetEntryData(date: budapest(2026, 12, 14), shown: .unknown)
        #expect(e.knownShortLine == nil)
        e.knownUntil = budapest(2027, 1, 10)
        #expect(e.knownShortLine == "Órarend: jan.\u{A0}10\u{2011}ig")
    }

    @Test("the next day's first lesson: its time without a suffix, which would change with the number")
    func nextDayLineTime() {
        var e = WidgetEntryData(date: budapest(2026, 12, 14), shown: .unknown)
        #expect(e.nextDayLine == nil)
        let start = budapest(2026, 12, 15).addingTimeInterval(12 * 3600 + 49 * 60)
        e.nextDayFirst = WidgetLesson(subject: "fizika", room: "128", start: start, end: start.addingTimeInterval(2700), number: 6,
                                      cancelled: false, substituted: false)
        #expect(e.nextDayLine == "Holnap 12:49 · fizika · 128")
    }
}

extension Global {
    /// Hidden lessons are app-wide state (HiddenLessons.shared): these run one at a time and put the rules back.
    @MainActor @Suite("Widget and Live Activity: hidden lessons, missing weeks, the gallery", .serialized)
    final class WidgetLessonTests {
        @Test("Home, the widget and the Live Activity agree on a free period: a cancelled lesson yes, a hidden one no")
        func freePeriodAgreement() {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            let day = budapest(2027, 1, 18), now = day.addingTimeInterval(600 * 60)
            let second = lesson("2", day: day, from: 535, number: 2), fourth = lesson("4", day: day, from: 645, number: 4)
            var third = lesson("3", day: day, from: 590, number: 3, subject: "történelem")
            // #193 hidden and cancelled at once: a hidden lesson is no visible evidence, cancelled or not
            for (hide, cancel) in [(false, true), (true, false), (true, true)] {
                third.cancelled = cancel
                HiddenLessons.shared.rules = hide ? [HideRule(.subject, for: third)] : []
                var s = Snapshot()
                s.syncedWeeks = [day.startOfWeek, day.startOfWeek.adding(days: 7)]
                s.updated = day.addingTimeInterval(7 * 3600)
                s.lessons = [second, third, fourth]
                let widget = s.widgetLessons.first { $0.number == 4 }?.freeBefore == true
                let shown = HomeLogic.today(s.lessons, now: now, isHidden: HiddenLessons.shared.isHidden).lessons
                let home = HomeLogic.card(shown, now: now, hidden: hide ? [third] : [])?.kind == .free
                let activity = LessonActivityAttributes.ContentState(lessons: s.widgetLessons, now: now)?.freePeriod == true
                #expect(widget == home && home == activity && home == !hide, "hidden: \(hide), cancelled: \(cancel)")
            }
        }

        @Test("#188 a week the last sync couldn't download: its lessons are marked, and claim no free period")
        func widgetLessonsOfAFailedWeek() {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            HiddenLessons.shared.rules = []
            let day = budapest(2027, 1, 18)
            var s = Snapshot()
            s.lessons = [lesson("2", day: day, from: 535, number: 2), lesson("4", day: day, from: 645, number: 4)]
            s.syncedWeeks = [day.startOfWeek.adding(days: 7)]
            s.updated = day.addingTimeInterval(7 * 3600)
            #expect(s.widgetLessons.last?.unconfirmed == true && s.widgetLessons.last?.freeBefore == nil)
            s.syncedWeeks.insert(day.startOfWeek)  // recovery: downloaded later
            #expect(s.widgetLessons.last?.unconfirmed == nil && s.widgetLessons.last?.freeBefore == true)
        }

        @Test("#199 the gallery's states at any hour, past midnight too")
        func galleryAtAnyHour() {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            HiddenLessons.shared.rules = []
            let today = Date().startOfDay
            for (h, m) in [(0, 30), (2, 0), (12, 0), (23, 50)] {
                let clock = today.addingTimeInterval(Double(h * 3600 + m * 60))
                for (state, kind) in [("free", WidgetHeadline.Kind.freePeriod), ("break", .breakTime), ("lesson", .now), ("before", .firstOfDay), ("after", .laterDay)] {
                    let g = WidgetGallery(state: state, clock: clock)
                    #expect(WidgetHeadline(WidgetEntryData(g.data, at: g.now))?.kind == kind, "\(state) at \(h):\(m)")
                }
            }
        }

        @Test("#188a the Live Activity as production plans and draws it: the day's bars until the last lesson; the gallery the same")
        func activityAsShown() throws {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            HiddenLessons.shared.rules = []
            let noon = Date().startOfDay.addingTimeInterval(12 * 3600)
            for state in ["before", "break", "lesson", "free", "subst", "last"] {
                let g = WidgetGallery(state: state, clock: noon)
                let shown = try #require(g.activity(), "\(state)")
                #expect(shown.presentation(isStale: false) == (state == "last" ? .lesson : .day), "\(state): the gallery as production")
            }
            // the real planning: a state not handed over yet still shows the day once iOS marks it out of date
            let day = budapest(2027, 1, 18)
            let ls = [8, 9, 10].map { widgetLesson("Óra", day.addingTimeInterval(Double($0) * 3600)) }
            let raw = try #require(LessonActivityAttributes.ContentState(lessons: ls, now: day.addingTimeInterval(8.25 * 3600)))
            #expect(raw.presentation(isStale: true) == .day, "out of date: no MOST, room, number or Utána left")
            #expect(LessonLive.plan(raw, now: day.addingTimeInterval(8.25 * 3600)).shown.presentation(isStale: false) == .day)
        }

        @Test("#188b the Live Activity claims nothing from yesterday's timetable or a missing week; fresh data and recovery do")
        func activityFreshness() throws {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            HiddenLessons.shared.rules = []
            let day = budapest(2027, 1, 18), week = day.startOfWeek
            var s = Snapshot()
            s.lessons = [lesson("2", day: day, from: 535, number: 2), lesson("4", day: day, from: 645, number: 4)]  // 3. missing: a free period
            s.syncedWeeks = [week, week.adding(days: 7)]
            let last = day.addingTimeInterval(660 * 60), gap = day.addingTimeInterval(600 * 60)
            func activity(_ at: Date) throws -> LessonActivityAttributes.ContentState {
                try #require(LessonActivityAttributes.ContentState(lessons: s.widgetLessons.filter { $0.start.startOfDay == day }, now: at))
            }
            s.updated = day.adding(days: -1).addingTimeInterval(18 * 3600)  // yesterday's sync, an overnight offline launch
            #expect(try !activity(last).last && !activity(gap).freePeriod, "yesterday's: no UTOLSÓ ÓRA, no LYUKASÓRA")
            #expect(try activity(last).focused.number == 4, "still useful: the cached lesson")
            s.updated = day.addingTimeInterval(7 * 3600)
            s.syncedWeeks = [week.adding(days: 7)]
            #expect(try !activity(last).last, "this week missing")
            s.syncedWeeks.insert(week)  // fresh, or recovered
            #expect(try activity(last).last && activity(gap).freePeriod)
        }

        @Test("every lesson of today hidden: the widget doesn't say \"no more lessons\"")
        func widgetAllHidden() {
            let saved = HiddenLessons.shared.rules
            defer { HiddenLessons.shared.rules = saved }
            let today = Date().startOfDay
            let ls = [lesson("1", day: today, from: 23 * 60, minutes: 30), lesson("2", day: today, from: 23 * 60 + 30, minutes: 29)]
            HiddenLessons.shared.rules = [HideRule(.subject, for: ls[0])]
            var s = Snapshot()
            s.lessons = ls
            s.syncedWeeks = [today.startOfWeek, today.startOfWeek.adding(days: 7)]
            s.updated = Date()
            #expect(s.widgetData.shown(at: today.addingTimeInterval(22 * 3600)) == .allHidden(next: nil))
        }
    }
}
