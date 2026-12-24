import Foundation
import Testing
@testable import Firka

// Package 4 (everyday experience): search, assessment times, refresh status, widgets, Live Activity, notifications.

@Suite("Package 4: pure logic")
@MainActor struct Package4LogicTests {
    let monday = budapest(2027, 1, 18)

    @Test("a free period needs evidence: a cancelled lesson or a missing number, never a lesson the student hid")
    func freePeriodEvidence() {
        let second = lesson("2", day: monday, from: 535, number: 2), third = lesson("3", day: monday, from: 590, number: 3, subject: "történelem")
        let fourth = lesson("4", day: monday, from: 645, number: 4)
        let now = monday.addingTimeInterval(600 * 60)  // 10:00, between 2. and 4.
        let shown = HomeLogic.today([second, third, fourth], now: now, isHidden: { $0.id == "3" }).lessons
        // red with Home's earlier call (no hidden lessons given); Home now hands them over
        #expect(HomeLogic.card(shown, now: now, hidden: [third])?.kind != .free, "the 3rd only hidden here: no evidence it isn't held")
        #expect(HomeLogic.card([second, fourth], now: now)?.kind == .free, "a number missing outright is evidence")
        var cancelled = third
        cancelled.cancelled = true
        #expect(HomeLogic.card([second, cancelled, fourth], now: now)?.kind == .free, "a cancelled lesson is evidence")
    }

    func snapshot(lessons: [Lesson] = [], tests: [AnnouncedTest] = [], homework: [Homework] = [], absences: [Absence] = [],
                  messages: [Message] = []) -> Snapshot {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.lessons = lessons
        s.tests = tests
        s.homework = homework
        s.absences = absences
        s.messageList = messages
        s.messageSources = ["n", "f", "p"]
        s.loadedKinds = ["absences", "homework", "tests"]
        s.syncedWeeks = [monday.startOfWeek, monday.startOfWeek.adding(days: 7)]
        s.updated = monday
        return s
    }

    func changes(_ old: Snapshot, _ new: Snapshot) -> [Notifier.Alert] {
        Notifier.changes(old: old, new: new, now: monday.addingTimeInterval(7 * 3600), enabled: { _ in true }, surprise: true, isHidden: { _ in false })
    }

    @Test("notifications: the subject in the title, the day, lesson and time in the text; grouped by topic; a message's sender and subject only")
    func notificationWording() throws {
        let tuesday = monday.adding(days: 1)
        var hist = lesson("t", day: tuesday, from: 535, number: 2, subject: "történelem")
        hist.room = "214"
        let cancelledBefore = lesson("c", day: monday, from: 590, number: 3, subject: "történelem")
        var cancelled = cancelledBefore
        cancelled.cancelled = true
        let lessons = { (c: Lesson) in [c, hist] }
        // a cancelled lesson
        let off = try #require(changes(snapshot(lessons: lessons(cancelledBefore)), snapshot(lessons: lessons(cancelled))).first)
        #expect(off.title == "Elmarad: Történelem" && off.lines == ["Hétfő, 3. óra · 9:50–10:35"], "\(off)")
        #expect(Notifier.content(off).threadIdentifier == "timetable")
        // a new test whose lesson is certain
        let test = AnnouncedTest(id: "t3", date: tuesday, announced: monday, subject: Subject(id: "s-történelem", raw: "történelem"),
                                 lessonNumber: 2, topic: "Reformkor", mode: "Szóbeli felelet")
        let t = try #require(changes(snapshot(lessons: [hist]), snapshot(lessons: [hist], tests: [test])).first)
        #expect(t.title == "Új számonkérés: Történelem" && t.lines == ["Szóbeli felelet · Reformkor", "Kedd, jan. 19., 2. óra · 8:55–9:40"], "\(t)")
        #expect(NotificationTaps.link(Notifier.content(t).userInfo) == URL(string: "firka://more/tests/t3"), "one test: its own page")
        #expect(Notifier.content(t).threadIdentifier == "tests")
        // a message: who and what, not its text
        let m = Message(id: "p7", title: "Szülői értekezlet", author: "Kovács Anna", date: monday, html: "<p>Titkos részlet a levélből</p>")
        let msg = try #require(changes(snapshot(), snapshot(messages: [m])).first)
        #expect(msg.title == "Új üzenet: Kovács Anna" && msg.lines == ["Szülői értekezlet"], "\(msg)")
        #expect(!Notifier.content(msg).body.contains("Titkos"), "#186 no message text in the notification")
        #expect(NotificationTaps.link(Notifier.content(msg).userInfo) == URL(string: "firka://more/messages/p7"))
        // a lateness
        let late = Absence(id: "a2", subject: Subject(id: "s-történelem", raw: "történelem"), date: monday, lessonNumber: 1, late: true,
                           lateMinutes: 5, state: .pending)
        let a = try #require(changes(snapshot(), snapshot(absences: [late])).first)
        #expect(a.title == "Új késés: Történelem" && a.lines == ["Jan. 18., 1. óra · 5 perc · igazolandó"], "\(a)")
    }

    @Test("#204 a notification line without a topic or mode has no empty separator; the first meaningful one counts")
    func notificationPunctuation() throws {
        let tuesday = monday.adding(days: 1), math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (id: String, topic: String?, mode: String?) in
            AnnouncedTest(id: id, date: tuesday, announced: self.monday, subject: math, lessonNumber: nil, topic: topic, mode: mode)
        }
        let tests = [t("a", nil, nil), t("b", "", "Felelet"), t("c", "Törtek", "Felelet"), t("d", "  ", " ")]
        let alert = try #require(changes(snapshot(), snapshot(tests: tests)).first)
        #expect(alert.lines == ["Matematika · kedd, jan. 19.", "Matematika: Felelet · kedd, jan. 19.", "Matematika: Törtek · kedd, jan. 19.",
                                "Matematika · kedd, jan. 19."], "\(alert.lines)")
        #expect(t("x", "", "Felelet").line == "Felelet" && t("y", " ", "  ").line == "Számonkérés" && t("z", "Törtek", "Felelet").line == "Felelet · Törtek")
        var before = lesson("s", day: tuesday, from: 535, number: 2)
        before.room = "  "
        var after = before
        after.substitute = "Kiss Anna"
        let sub = try #require(changes(snapshot(lessons: [before]), snapshot(lessons: [after])).first)
        #expect(sub.lines.first == "Kedd, 2. óra · 8:55–9:40", "a blank room adds nothing: \(sub.lines)")
    }

    @Test("a link to one message, test or homework opens at least its list")
    func itemLinks() {
        #expect(AppTab.page(URL(string: "firka://more/messages/p7")!) == .messages)
        #expect(AppTab.page(URL(string: "firka://more/tests/t3")!) == .tests)
    }
}

@Suite("Package 4: search, times, status, widget")
@MainActor struct Package4FeatureTests {
    let monday = budapest(2027, 1, 18)
    var now: Date { monday.addingTimeInterval(14 * 3600 + 10 * 60) }  // 14:10, the school day over

    func g(_ id: String, _ v: Int, _ w: Int, subject: String = "matematika", topic: String = "Törtek") -> Grade {
        Grade(id: id, date: monday.adding(days: -3), recorded: monday.adding(days: -3), subject: Subject(id: "s-\(subject)", raw: subject),
              kind: .midYear, value: .grade, number: v, weight: w, topic: topic, mode: "Röpdolgozat", teacher: "Kovács Anna")
    }

    func index(lessons: [Lesson], grades: [Grade] = [], hidden: Set<String> = [], data: Snapshot = Snapshot()) -> [SearchItem] {
        SearchLogic.index(data, visibleGrades: grades, lessons: lessons, verified: [monday.startOfWeek, monday.startOfWeek.adding(days: 7)],
                          isHidden: { hidden.contains($0.id) }, now: now)
    }

    @Test("search: accents, case and abbreviations; the subject first; every word must match")
    func searchMatching() throws {
        var t = lesson("t", day: monday.adding(days: 1), from: 535, number: 2, subject: "történelem")
        t.room = "214"
        let m = lesson("m", day: monday.adding(days: 1), from: 480, number: 1)
        let items = index(lessons: [t, m], grades: [g("g1", 5, 100), g("g2", 4, 100)])
        #expect(SearchLogic.search("matek", in: items, now: now).first?.kind == .subject)
        #expect(SearchLogic.search("matek", in: items, now: now).first?.items.first?.title == "Matematika")
        #expect(SearchLogic.search("TORTENELEM", in: items, now: now).first?.items.first?.title == "Történelem")
        #expect(SearchLogic.search("töri 214", in: items, now: now).contains { $0.kind == .lesson }, "two words, both")
        #expect(SearchLogic.search("töri 112", in: items, now: now).allSatisfy { $0.kind != .lesson }, "one word not matching: not a result")
        #expect(SearchLogic.search("xyz", in: items, now: now).isEmpty && SearchLogic.search("  ", in: items, now: now).isEmpty)
        // #183 a student's words for subjects
        let info = lesson("d", day: monday.adding(days: 1), from: 600, number: 3, subject: "digitális kultúra")
        let geo = lesson("f", day: monday.adding(days: 1), from: 700, number: 4, subject: "földrajz")
        let more = index(lessons: [info, geo])
        #expect(SearchLogic.search("infó", in: more, now: now).first?.items.first?.title == "Digitális kultúra")
        #expect(SearchLogic.search("föci", in: more, now: now).first?.items.first?.title == "Földrajz")
        // #182 a subject's average: the grades' own maths (weighted), not a mean of numbers
        let avg = items.first { $0.kind == .subject && $0.title == "Matematika" }?.average
        #expect(avg == [g("g1", 5, 100), g("g2", 4, 100)].average)
    }

    @Test("search privacy: an unrevealed grade or a hidden lesson isn't there, nor a subject only they have")
    func searchPrivacy() {
        let hid = lesson("h", day: monday.adding(days: 1), from: 800, number: 7, subject: "hittan")
        let items = index(lessons: [hid], grades: [g("g1", 5, 100)], hidden: ["h"])  // the store hands only visible grades
        #expect(SearchLogic.search("hittan", in: items, now: now).isEmpty, "a hidden lesson's subject")
        #expect(!items.contains { $0.kind == .grade && $0.id != "g:g1" })
    }

    @Test("#180 #181 a room's next lesson: never one that's over or cancelled")
    func roomNext() throws {
        var early = lesson("a", day: monday, from: 535, number: 2)
        early.room = "112"
        var off = lesson("b", day: monday.adding(days: 1), from: 480, number: 1)
        off.room = "112"
        off.cancelled = true
        var next = lesson("c", day: monday.adding(days: 1), from: 645, number: 4)
        next.room = "112"
        let room = try #require(SearchLogic.search("112", in: index(lessons: [early, off, next]), now: now).first)
        #expect(room.kind == .room)
        guard case .lesson(let l) = room.items[0].target else { Issue.record("no lesson"); return }
        #expect(l.id == "c", "the 4th tomorrow, not today's finished 2nd or tomorrow's cancelled 1st")
        #expect(SearchLogic.roomName("128") == "128-as terem" && SearchLogic.roomName("305") == "305-ös terem" && SearchLogic.roomName("Tornaterem") == "Tornaterem")
    }

    @Test("#252a a room KRÉTA fills with dashes or spaces is no search result; its lesson still is, and real rooms are")
    func placeholderRooms() {
        let at = { (room: String?) in
            var l = lesson("p", day: monday.adding(days: 1), from: 480, number: 1)
            l.room = room
            return l
        }
        for raw in ["-", "–", "--", " - ", "— —", "   ", "", nil] as [String?] {
            let items = index(lessons: [at(raw)])
            #expect(!items.contains { $0.kind == .room }, "\(raw ?? "nil")")
            #expect(SearchLogic.search("matek", in: items, now: now).contains { $0.kind == .lesson }, "\(raw ?? "nil"): the lesson itself")
        }
        for (raw, title, typed) in [("0", "0-s terem", "0-s terem"), ("112", "112-es terem", "112"), ("A-12", "A-12", "a-12"), ("F9", "F9", "f9"),
                                    ("IB.025", "IB.025", "ib.025"), ("Tornaterem", "Tornaterem", "torna")] {
            let items = index(lessons: [at(raw)])
            #expect(items.filter { $0.kind == .room }.map(\.title) == [title] && items.contains { $0.id == "r:" + raw }, "\(raw)")
            #expect(SearchLogic.search(typed, in: items, now: now).contains { $0.kind == .room }, "\(typed)")
        }
    }

    @Test("assessment times only when the lesson is certain; the day alone otherwise (#184); a cancelled lesson said")
    func assessmentTimes() {
        let tuesday = monday.adding(days: 1), math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (n: Int?, day: Date) in AnnouncedTest(id: "t", date: day, announced: monday, subject: math, lessonNumber: n) }
        let second = lesson("2", day: tuesday, from: 535, number: 2), fifth = lesson("5", day: tuesday, from: 700, number: 5)
        let at = monday.addingTimeInterval(9 * 3600), week: Set<Date> = [monday.startOfWeek]
        #expect(HomeLogic.testWhen(t(2, tuesday), lessons: [second, fifth], verified: week, now: at) == "Holnap, 2. óra · 8:55–9:40")
        #expect(HomeLogic.testWhen(t(nil, tuesday), lessons: [second, fifth], verified: week, now: at) == "Holnap", "two maths lessons: no guess")
        var cancelled = second
        cancelled.cancelled = true
        #expect(HomeLogic.testWhen(t(2, tuesday), lessons: [cancelled], verified: week, now: at) == "Holnap, 2. óra · az óra elmarad")
        #expect(HomeLogic.testWhen(t(2, budapest(2027, 2, 3)), lessons: [], verified: week, now: at) == "Febr. 3., 2. óra",
                "the timetable not known yet: KRÉTA's own number (#189), no time")
        #expect(HomeLogic.testWhen(t(nil, budapest(2027, 2, 3)), lessons: [], verified: week, now: at) == "Febr. 3.")
        #expect(HomeLogic.testWhen(t(3, monday.adding(days: 4)), lessons: [lesson("3", day: monday.adding(days: 4), from: 590, number: 3)], verified: week, now: at)
                == "Péntek, 3. óra · 9:50–10:35")
    }

    @Test("homework deadlines in Budapest's days, whatever the phone's zone")
    func dayWords() {
        let late = monday.addingTimeInterval(23 * 3600 + 59 * 60)
        #expect(HomeLogic.dayText(monday, now: late) == "Ma")
        #expect(HomeLogic.dayText(monday.adding(days: 1), now: late) == "Holnap")
        #expect(HomeLogic.dayText(monday.adding(days: 1), now: monday.adding(days: 1)) == "Ma", "midnight: a new day")
        #expect(HomeLogic.dayText(monday.adding(days: 3), now: monday) == "Csütörtök")
        #expect(HomeLogic.dayText(monday.adding(days: -1), now: monday) == "Tegnap")
        #expect(HomeLogic.dayText(monday.adding(days: 7), now: monday) == "Jan. 25.")
    }

    @Test("status: fresh, from before, never downloaded; a failed sync makes everything \"from before\"")
    func statusSources() {
        var s = Snapshot()
        #expect(HomeLogic.sources(s, syncFailed: false, freshness: .neverLoaded, now: monday).allSatisfy { $0.state == .missing }, "first launch: nothing cached")
        s.updated = monday
        s.messageSources = ["p"]
        s.loadedKinds = ["tests"]
        s.failed = ["tests", "homework"]
        let src = Dictionary(uniqueKeysWithValues: HomeLogic.sources(s, syncFailed: false, freshness: .fresh, now: monday).map { ($0.name, $0.state) })
        #expect(src["Számonkérések"] == .cached && src["Házi feladatok"] == .missing && src["Jegyek"] == .fresh && src["Órarend"] == .fresh)
        #expect(HomeLogic.sources(s, syncFailed: true, freshness: .stale(monday), now: monday).first { $0.name == "Jegyek" }?.state == .cached)
    }

    @Test("widget: the headline says lesson, break, free period, first lesson or a later day, as Home does")
    func widgetHeadlines() {
        let day = Date().startOfDay
        func w(_ n: Int, _ h: Int, _ m: Int, cancelled: Bool = false, free: Bool? = nil, on: Date? = nil) -> WidgetLesson {
            let s = (on ?? day).addingTimeInterval(Double(h * 3600 + m * 60))
            return WidgetLesson(subject: "Óra \(n)", room: "1\(n)", start: s, end: s.addingTimeInterval(2700), number: n, cancelled: cancelled,
                                substituted: false, freeBefore: free)
        }
        let lessons = [w(1, 8, 0), w(2, 8, 55), w(3, 9, 50, cancelled: true), w(4, 10, 45, free: true), w(1, 8, 0, on: day.adding(days: 1))]
        let data = WidgetData(lessons: lessons, syncedWeeks: [day.startOfWeek, day.startOfWeek.adding(days: 7)], updated: day.addingTimeInterval(7 * 3600))
        let kind = { (h: Int, m: Int) in WidgetHeadline(WidgetEntryData(data, at: day.addingTimeInterval(Double(h * 3600 + m * 60))))?.kind }
        #expect(kind(7, 40) == .firstOfDay && kind(8, 20) == .now && kind(8, 50) == .breakTime && kind(10, 5) == .freePeriod && kind(12, 0) == .laterDay)
        #expect(WidgetEntryData(data, at: day.addingTimeInterval(36000)).stale == false)
        // an older file without the new fields still reads
        let old = #"{"lessons":[{"subject":"Matek","start":"2027-01-18T07:00:00Z","end":"2027-01-18T07:45:00Z","cancelled":false,"substituted":false}],"syncedWeeks":[]}"#
        #expect(WidgetData.decode(Data(old.utf8)).lessons.first?.subject == "Matek")
    }

    // MARK: Codex QA #187–#199

    @Test("#188 a week the sync failed: its cached lessons stay, marked from before, claiming nothing they can't know")
    func widgetCoverage() {
        let day = Date().startOfDay, week = day.startOfWeek
        func w(_ n: Int, _ h: Int, _ m: Int, free: Bool? = nil, cancelled: Bool = false, on: Date? = nil) -> WidgetLesson {
            let s = (on ?? day).addingTimeInterval(Double(h * 3600 + m * 60))
            return WidgetLesson(subject: "Óra \(n)", room: "1\(n)", start: s, end: s.addingTimeInterval(2700), number: n, cancelled: cancelled,
                                substituted: false, freeBefore: free)
        }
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

    @Test("#189 an assessment's lesson and time only from a week downloaded since the last sync; KRÉTA's own number stays")
    func assessmentVerified() {
        let tuesday = monday.adding(days: 1), at = monday.addingTimeInterval(9 * 3600), ok: Set<Date> = [monday.startOfWeek]
        let math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (n: Int?) in AnnouncedTest(id: "t", date: tuesday, announced: monday, subject: math, lessonNumber: n) }
        var second = lesson("2", day: tuesday, from: 535, number: 2)
        second.room = "112"
        #expect(HomeLogic.testWhen(t(2), lessons: [second], verified: ok, now: at) == "Holnap, 2. óra · 8:55–9:40")
        #expect(HomeLogic.testWhen(t(2), lessons: [second], verified: [], now: at) == "Holnap, 2. óra", "a cached week: KRÉTA's number, no time")
        #expect(HomeLogic.testWhen(t(nil), lessons: [second], verified: [], now: at) == "Holnap")
        var off = second
        off.cancelled = true
        #expect(HomeLogic.testWhen(t(2), lessons: [off], verified: [], now: at) == "Holnap, 2. óra", "nor a cancellation from a cached week")
        #expect(HomeLogic.confirmedLesson(of: t(2), in: [second], verified: []) == nil)
        #expect(HomeLogic.confirmedLesson(of: t(2), in: [second], verified: ok) == second, "recovery: the week downloaded")
        #expect(Notifier.testWhen(t(2), lessons: [second], verified: []) == "Kedd, jan. 19., 2. óra", "the notification's rule")
        var s = Snapshot()
        s.tests = [t(2)]
        let item = SearchLogic.index(s, visibleGrades: [], lessons: [second], verified: [], isHidden: { _ in false }, now: at).first { $0.kind == .test }
        #expect(item?.subtitle.hasSuffix("Holnap, 2. óra") == true, "the search's: \(item?.subtitle ?? "")")
        #expect(HomeLogic.testWhen(t(nil), lessons: [second, lesson("5", day: tuesday, from: 700, number: 5)], verified: ok, now: at) == "Holnap",
                "#155 two of its subject: still no guess")
    }

    @Test("#191 a room's lesson going on is \"Most\", the next after it ends; the index changes at lesson starts, ends and midnight")
    func searchTime() {
        var a = lesson("a", day: monday, from: 535, number: 2)
        a.room = "112"
        var b = lesson("b", day: monday, from: 645, number: 4)
        b.room = "112"
        let at = { (min: Int) in self.monday.addingTimeInterval(Double(min) * 60) }
        let room = { (now: Date) in
            SearchLogic.index(Snapshot(), visibleGrades: [], lessons: [a, b], verified: [], isHidden: { _ in false }, now: now).first { $0.kind == .room }?.subtitle ?? ""
        }
        #expect(room(at(540)).hasPrefix("Most: 2. óra"), "\(room(at(540)))")
        #expect(room(at(581)).hasPrefix("Legközelebb: Ma, 4. óra"), "\(room(at(581)))")
        #expect(SearchLogic.nextChange([a, b], after: at(540)) == a.end)
        #expect(SearchLogic.nextChange([a, b], after: at(581)) == b.start)
        #expect(SearchLogic.nextChange([a, b], after: at(800)) == monday.adding(days: 1), "Budapest's midnight: Ma becomes Tegnap")
    }

    @Test("#194 the widget's next lesson is Home's and the Live Activity's: an overlapping later lesson counts, a cancelled one doesn't")
    func widgetNext() {
        let d = Date().startOfDay
        func w(_ s: String, _ from: Int, _ to: Int, cancelled: Bool = false) -> WidgetLesson {
            WidgetLesson(subject: s, room: nil, start: d.addingTimeInterval(Double(from * 60)), end: d.addingTimeInterval(Double(to * 60)), number: nil,
                         cancelled: cancelled, substituted: false)
        }
        let a = w("A", 480, 570), b = w("B", 540, 585), x = w("X", 590, 635, cancelled: true), c = w("C", 600, 645)
        let data = WidgetData(lessons: [a, b, x, c], syncedWeeks: [d.startOfWeek, d.startOfWeek.adding(days: 7)], updated: d.addingTimeInterval(7 * 3600))
        let head = { (min: Int) in WidgetHeadline(WidgetEntryData(data, at: d.addingTimeInterval(Double(min * 60)))) }
        #expect(head(530)?.lesson == a && head(530)?.after == b && head(530)?.last == false, "in A at 8:50: B starts before A ends")
        #expect(LessonActivityAttributes.ContentState(lessons: data.lessons, now: d.addingTimeInterval(530 * 60))?.next == b)
        #expect(head(470)?.after == b, "before school")
        #expect(head(575)?.after == c, "in B: the cancelled X skipped")
        #expect(head(587)?.lesson == c && head(587)?.after == nil, "a break before the last")
        let p = w("P", 480, 525), q = w("Q", 480, 525), r = w("R", 535, 580)
        let same = WidgetData(lessons: [p, q, r], syncedWeeks: data.syncedWeeks, updated: data.updated)
        #expect(WidgetHeadline(WidgetEntryData(same, at: d.addingTimeInterval(490 * 60)))?.after == r, "two at once: the one after both")
    }

    @Test("#195 status: a timetable never downloaded isn't \"from before\"; one message source failing is \"partly\"; an extra failing is nothing")
    func statusParts() {
        let now = monday.addingTimeInterval(9 * 3600), week = monday.startOfWeek
        var s = Snapshot()
        s.updated = now
        s.messageSources = ["n", "f", "p"]
        s.loadedKinds = ["absences", "homework", "tests"]
        let all = { (s: Snapshot) in
            Dictionary(uniqueKeysWithValues: HomeLogic.sources(s, syncFailed: false, freshness: HomeLogic.freshness(updated: s.updated, syncedWeeks: s.syncedWeeks, now: now), now: now).map { ($0.name, $0.state) })
        }
        #expect(all(s)["Órarend"] == .missing && all(s)["Jegyek"] == .fresh, "first sync: grades came, both weeks failed, nothing cached")
        s.syncedWeeks = [week.adding(days: 7)]
        s.lessons = [lesson("1", day: monday, from: 480)]
        #expect(all(s)["Órarend"] == .cached, "a failed week whose earlier copy is kept")
        s.syncedWeeks = [week, week.adding(days: 7)]
        #expect(all(s)["Órarend"] == .fresh)
        s.failed = ["messages.n"]
        #expect(all(s)["Üzenetek"] == .partial)
        s.failed = ["messages.n", "messages.f", "messages.p"]
        #expect(all(s)["Üzenetek"] == .cached)
        s.failed = ["classAverages"]
        #expect(all(s).values.allSatisfy { $0 == .fresh })
    }

    @Test("#198 a teacher leads to their visible grades and homework, not back to the teacher alone")
    func teacherResults() throws {
        var s = Snapshot()
        s.homework = [Homework(id: "h1", subject: Subject(id: "s-fizika", raw: "fizika"), teacher: "Szabó Péter", given: monday, due: monday.adding(days: 2))]
        let items = index(lessons: [], grades: [g("g1", 5, 100)], data: s)
        let anna = try #require(SearchLogic.search("Kovács Anna", in: items, now: now).first { $0.kind == .teacher }?.items.first)
        guard case .query(let q) = anna.target else { Issue.record("not the search"); return }
        #expect(SearchLogic.search(q, in: items, now: now).contains { $0.kind == .grade }, "a teacher only on a visible grade")
        let peter = SearchLogic.search("Szabó Péter", in: items, now: now).map(\.kind)
        #expect(peter.contains(.teacher) && peter.contains(.homework), "\(peter)")
    }

    @Test("search: a word with its dot or a dash finds what has it: initials, chapter numbers, a teacher's own name")
    func punctuatedWords() throws {
        var s = Snapshot()
        s.tests = [AnnouncedTest(id: "t1", date: monday.adding(days: 2), announced: monday, subject: Subject(id: "s-fizika", raw: "fizika"),
                                 topic: "Témazáró 5. fejezet", teacher: "Kovács B. Éva")]
        let items = index(lessons: [], data: s)
        let eva = try #require(SearchLogic.search("Kovács", in: items, now: now).first { $0.kind == .teacher }?.items.first)
        guard case .query(let q) = eva.target else { Issue.record("not the search"); return }
        let found = SearchLogic.search(q, in: items, now: now).map(\.kind)
        #expect(found.contains(.teacher) && found.contains(.test), "\(found)")
        #expect(SearchLogic.search("5. fejezet", in: items, now: now).contains { $0.kind == .test })
    }

    // MARK: Codex verification #188a–#195a

    @Test("#189a a test's lesson ending only expires it when that lesson's week is trusted; otherwise it stays its whole day")
    func expiryNeedsATrustedWeek() {
        let tuesday = monday.adding(days: 1), math = Subject(id: "s-matematika", raw: "matematika")
        let t = AnnouncedTest(id: "t", date: tuesday, announced: monday, subject: math, lessonNumber: nil)
        let cached = lesson("m", day: tuesday, from: 535, number: 2)  // 8:55–9:40, its week failed today
        let at = { (min: Int) in tuesday.addingTimeInterval(Double(min * 60)) }
        #expect(HomeLogic.upcomingTests([t], lessons: [cached], verified: [], now: at(579)).count == 1)
        #expect(HomeLogic.upcomingTests([t], lessons: [cached], verified: [], now: at(580)).count == 1, "an unverified end proves nothing")
        #expect(HomeLogic.testSections([t], lessons: [cached], verified: [], now: at(1439)).past.isEmpty, "upcoming through its Budapest day")
        #expect(HomeLogic.testSections([t], lessons: [cached], verified: [], now: tuesday.adding(days: 1)).past.map(\.id) == ["t"])
        let ok = weeks([cached])
        #expect(HomeLogic.upcomingTests([t], lessons: [cached], verified: ok, now: at(579)).count == 1)
        #expect(HomeLogic.upcomingTests([t], lessons: [cached], verified: ok, now: at(580)).isEmpty, "verified: at its end exactly (#71)")
    }

    @Test("#191a search: a timetable result from a week not downloaded today says so; a fresh week's doesn't")
    func searchCachedWeek() {
        var a = lesson("a", day: monday, from: 535, number: 2)
        a.room = "112"
        var b = lesson("b", day: monday.adding(days: 7), from: 480, number: 1, subject: "fizika")
        b.room = "214"
        let nowIn = monday.addingTimeInterval(540 * 60)
        let items = { (ok: Set<Date>) in SearchLogic.index(Snapshot(), visibleGrades: [], lessons: [a, b], verified: ok, isHidden: { _ in false }, now: nowIn) }
        let sub = { (ok: Set<Date>, id: String) in items(ok).first { $0.id == id }?.subtitle ?? "" }
        let next: Set<Date> = [monday.adding(days: 7).startOfWeek]
        #expect(sub(next, "r:112").hasSuffix("korábbi adat"), "a current room from a failed week: \(sub(next, "r:112"))")
        #expect(sub(next, "l:a|\(a.start.timeIntervalSince1970)").hasSuffix("korábbi adat"))
        #expect(!sub(next, "r:214").contains("korábbi") && !sub(next, "l:b|\(b.start.timeIntervalSince1970)").contains("korábbi"), "the fresh week")
        let both = next.union([monday.startOfWeek])
        #expect(!sub(both, "r:112").contains("korábbi") && sub(both, "r:112").hasPrefix("Most:"), "recovery")
    }

    @Test("#194a two lessons at the same time: \"Utána\" is the one after both, before school, in a lesson, in a break")
    func sameStartNext() {
        let d = Date().startOfDay
        func w(_ s: String, _ from: Int, _ to: Int, cancelled: Bool = false) -> WidgetLesson {
            WidgetLesson(subject: s, room: nil, start: d.addingTimeInterval(Double(from * 60)), end: d.addingTimeInterval(Double(to * 60)), number: nil,
                         cancelled: cancelled, substituted: false)
        }
        let p = w("P", 480, 525), q = w("Q", 480, 525), r = w("R", 535, 580), x = w("X", 590, 635, cancelled: true)
        let data = WidgetData(lessons: [p, q, r, x], syncedWeeks: [d.startOfWeek, d.startOfWeek.adding(days: 7)], updated: d.addingTimeInterval(6 * 3600))
        let head = { (min: Int) in WidgetHeadline(WidgetEntryData(data, at: d.addingTimeInterval(Double(min * 60)))) }
        let activity = { (min: Int) in LessonActivityAttributes.ContentState(lessons: data.lessons, now: d.addingTimeInterval(Double(min * 60)))?.next }
        #expect(head(470)?.lesson == p && head(470)?.after == r && activity(470) == r, "before school: not Q at the same 8:00")
        #expect(head(490)?.after == r && activity(490) == r, "during P")
        #expect(head(530)?.lesson == r && head(530)?.after == nil && activity(530) == nil, "a break before the last: the cancelled X isn't next")
    }

    // MARK: External QA #200–#211

    @Test("#202 the chart's days are Budapest's: marks at its midnights, Hungarian labels as the readout's")
    func chartDays() {
        let d = budapest(2026, 12, 16)
        #expect(AverageChart.xLabel(d) == "dec. 16.", "\(AverageChart.xLabel(d))")
        #expect(AverageChart.xTicks(from: budapest(2026, 12, 14), to: budapest(2026, 12, 17, 15), count: 4) == (14...17).map { budapest(2026, 12, $0) })
        for (a, b) in [(budapest(2026, 3, 1), budapest(2026, 4, 30)), (budapest(2026, 1, 28), budapest(2026, 2, 5)), (budapest(2026, 9, 1), budapest(2027, 6, 15))] {
            for count in [2, 4] {
                let ticks = AverageChart.xTicks(from: a, to: b, count: count)
                #expect((1...count + 1).contains(ticks.count) && ticks.allSatisfy { $0 == $0.startOfDay && $0 >= a.startOfDay && $0 <= b },
                        "\(a)–\(b), \(count): \(ticks)")
            }
        }
    }

    @Test("#203 lessons rank: on now, then coming soonest first, then over latest first; date-only records by their day")
    func searchLessonOrder() {
        let ls = [lesson("a", day: monday, from: 480), lesson("b", day: monday, from: 535), lesson("c", day: monday, from: 590),
                  lesson("d", day: monday, from: 855)]  // 8:00, 8:55, 9:50, 14:15
        func order(_ min: Int, _ extra: [Lesson] = []) -> [String] {
            let at = monday.addingTimeInterval(Double(min * 60)), all = ls + extra
            let items = SearchLogic.index(Snapshot(), visibleGrades: [], lessons: all, verified: weeks(all), isHidden: { _ in false }, now: at)
            return SearchLogic.search("matek", in: items, now: at).first { $0.kind == .lesson }?.items.map { String($0.id.dropFirst(2).prefix(while: { $0 != "|" })) } ?? []
        }
        #expect(order(840) == ["d", "c", "b", "a"], "14:00: the one to come first, then the latest over: \(order(840))")
        #expect(order(420) == ["a", "b", "c", "d"], "before school")
        #expect(order(540) == ["b", "c", "d", "a"], "during the 2nd")
        #expect(order(585) == ["c", "d", "b", "a"], "between lessons")
        #expect(order(590) == ["c", "d", "b", "a"], "the 3rd's start exactly: on")
        #expect(order(635) == ["d", "c", "b", "a"], "the 3rd's end exactly: over")
        #expect(order(1000) == ["d", "c", "b", "a"], "all over")
        #expect(order(840, [lesson("e", day: monday.adding(days: 1), from: 480)]) == ["d", "e", "c", "b", "a"], "tomorrow's after today's to come")
        #expect(order(840, [lesson("f", day: monday, from: 810, minutes: 60)]) == ["f", "d", "c", "b", "a"], "an overlapping one on now")
        #expect(order(840, [lesson("z", day: monday, from: 855)]) == ["d", "z", "c", "b", "a"], "the same start: a fixed order")
        var s = Snapshot()
        let math = Subject(id: "s-matematika", raw: "matematika")
        s.homework = [Homework(id: "h2", subject: math, given: monday, due: monday.adding(days: 1)), Homework(id: "h1", subject: math, given: monday, due: monday)]
        let at = monday.addingTimeInterval(840 * 60)
        let hw = SearchLogic.search("matek", in: SearchLogic.index(s, visibleGrades: [], lessons: [], verified: [], isHidden: { _ in false }, now: at), now: at)
        #expect(hw.first { $0.kind == .homework }?.items.map(\.id) == ["h:h1", "h:h2"], "a deadline today stays first all day")
    }

    @Test("#209 the widget's coverage end in Hungarian: \"aug. 1-jéig\", \"aug. 2-ig\"; the app's long form unchanged")
    func untilSuffix() {
        #expect(budapest(2027, 8, 1).until(month: "MMM") == "aug. 1-jéig")
        #expect([2, 15, 27].map { budapest(2027, 8, $0).until(month: "MMM") } == ["aug. 2-ig", "aug. 15-ig", "aug. 27-ig"])
        #expect(TimetableNav.untilText(budapest(2027, 8, 1)) == "augusztus 1-jéig" && TimetableNav.untilText(budapest(2026, 12, 27)) == "december 27-ig")
    }

    @Test("#210 absence counters: never for a list that isn't there; a loaded empty list's zeros; cached records' counts kept")
    func absenceCounters() {
        var s = Snapshot()
        s.updated = monday
        s.failed = ["absences"]
        s.loadedKinds = []
        #expect(!HomeLogic.absenceCounters(s, syncFailed: false), "never downloaded, failed")
        s.loadedKinds = ["absences"]
        #expect(!HomeLogic.absenceCounters(s, syncFailed: false), "empty before, failed now: no zeros")
        s.absences = [Absence(id: "a", subject: Subject(id: "s", raw: "matematika"), date: monday, lessonNumber: 1, late: false, lateMinutes: nil, state: .pending)]
        #expect(HomeLogic.absenceCounters(s, syncFailed: false), "cached records: their counts (with the stale note)")
        s.absences = []
        s.failed = []
        #expect(HomeLogic.absenceCounters(s, syncFailed: false), "loaded and empty: real zeros; recovery")
    }

    @Test("a link to one message, test or homework names it; a list link doesn't")
    func itemIDs() {
        #expect(AppTab.item(URL(string: "firka://more/messages/p7")!) == "p7")
        #expect(AppTab.item(URL(string: "firka://more/tests")!) == nil && AppTab.item(URL(string: "firka://more/personalization/x")!) == nil)
    }
}

extension Global {
    /// Hidden lessons are app-wide state (HiddenLessons.shared): these run one at a time and put the rules back.
    @MainActor @Suite("Package 4: hidden lessons", .serialized)
    final class Package4Hidden {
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

        @Test("#192 a week replaced by one of the same size: search's index is rebuilt; a time boundary too")
        func searchSeesReplacedWeek() {
            let store = AppStore()
            var a = lesson("1", day: Date().startOfWeek, from: 480)
            a.room = "112"
            store.data.lessons = [a]
            let before = SearchView.signature(store, epoch: 0)
            a.room = "214"
            store.data.lessons = [a]  // the same count, update time and generation
            #expect(SearchView.signature(store, epoch: 0) != before)
            #expect(SearchView.signature(store, epoch: 1) != SearchView.signature(store, epoch: 0))
        }

        @Test("#195 a week downloaded on its own failing is no failed sync; a sync failing is")
        func syncFailedOnly() async {
            let store = AppStore()
            let fake = FakeProvider(), far = Date().startOfWeek.adding(days: 70)
            fake.failWeeks = [far]
            store.provider = fake
            _ = await store.lessons(week: far)
            #expect(store.error != nil && !store.syncFailed)
            store.provider = ScriptedWeeks([])  // no snapshot: the sync fails as offline
            await store.refresh()
            #expect(store.syncFailed)
            // #257 it stays while the next sync runs, and that one's success clears it, whatever else it couldn't get
            let next = FakeProvider()
            next.snapshot.failed = ["tests", "homework", "absences", "classAverages", "messages.p"]
            next.gate = Gate()
            store.provider = next
            let sync = Task { await store.refresh() }
            await next.reached.wait()
            #expect(store.syncFailed && store.loading)
            next.gate?.release()
            await sync.value
            #expect(!store.syncFailed && store.data.failed.count == 5)
        }

        @Test("#198 a renamed teacher: found by both names, their messages too")
        func renamedTeacherResults() {
            let saved = Renames.shared.teachers
            defer { Renames.shared.teachers = saved }
            Renames.shared.teachers = ["Kovács Anna": "Anna néni"]
            let monday = budapest(2027, 1, 18)
            let g = Grade(id: "g1", date: monday, recorded: monday, subject: Subject(id: "s-m", raw: "matematika"), kind: .midYear, value: .grade,
                          number: 5, weight: 100, topic: "Törtek", mode: nil, teacher: "Kovács Anna")
            var s = Snapshot()
            s.messageList = [Message(id: "p1", title: "Kirándulás", author: "Kovács Anna", date: monday, html: "")]
            let items = SearchLogic.index(s, visibleGrades: [g], lessons: [], verified: [], isHidden: { _ in false }, now: monday)
            for q in ["Anna néni", "Kovács"] {
                let kinds = SearchLogic.search(q, in: items, now: monday).map(\.kind)
                #expect(kinds.contains(.grade) && kinds.contains(.message) && kinds.contains(.teacher), "\(q): \(kinds)")
            }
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

        @Test("#208 senders in the order they're shown: renamed, Hungarian collation, a tie by the original name")
        func senderOrder() {
            let saved = Renames.shared.teachers
            defer { Renames.shared.teachers = saved }
            Renames.shared.teachers = ["Kovács Anna": "Anna néni", "Zöld Zoltán": "Tanár úr", "Ács Ádám": "Tanár úr"]
            let names: Set = ["Kovács Anna", "Bíró Béla", "Csizmadia Csaba", "Cukor Cecília", "Ábel Ádám", "Zöld Zoltán", "Ács Ádám"]
            #expect(Message.senderOrder(names) == ["Ábel Ádám", "Kovács Anna", "Bíró Béla", "Cukor Cecília", "Csizmadia Csaba", "Ács Ádám", "Zöld Zoltán"],
                    "\(Message.senderOrder(names))")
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
            #expect(s.widgetData.shown(at: today.addingTimeInterval(22 * 3600)) != .noMore)
        }
    }
}
