import Foundation
import Testing
@testable import Firka

/// What the screens show, computed without SwiftUI.
@Suite("Screens")
struct ScreenLogicTests {
    let monday = budapest(2026, 11, 23)

    @Test("greeting: the first given name (Hungarian order), by time of day", arguments: [
        ("Nagy László Ákos", 7, "Jó reggelt, László!"),
        ("Nagy László", 12, "Szia, László!"),
        ("Nagy László", 20, "Jó estét, László!"),
        ("Nagy László", 2, "Jó estét, László!"),  // after midnight it isn't morning yet
        ("Nagy László", 4, "Jó reggelt, László!"),
        ("László", 12, "Szia, László!"),
        ("", 12, "Firka"),
    ])
    func greeting(_ name: String, _ hour: Int, _ text: String) {
        #expect(HomeLogic.greeting(name: name, hour: hour) == text)
    }

    @Test("home: current, next and today's lessons")
    func homeDay() {
        let lessons = [lesson("1", day: monday, from: 480), lesson("2", day: monday, from: 535, cancelled: true),
                       lesson("3", day: monday, from: 590), lesson("h", day: monday, from: 645),
                       lesson("e", day: monday, from: 0, event: true), lesson("t", day: monday.adding(days: 1), from: 480)]
        let hidden: (Lesson) -> Bool = { $0.id == "h" }

        let during = HomeLogic.today(lessons, now: monday.addingTimeInterval(490 * 60), isHidden: hidden)
        #expect(during.current?.id == "1" && during.next?.id == "3", "the cancelled one isn't next")
        #expect(during.day == monday && during.lessons.map(\.id) == ["1", "2", "3"], "no events, no hidden lessons")

        let evening = HomeLogic.today(lessons, now: monday.addingTimeInterval(20 * 3600), isHidden: hidden)
        #expect(evening.current == nil && evening.next?.id == "t")
        #expect(evening.day == monday.adding(days: 1) && evening.lessons.map(\.id) == ["t"])

        let nothing = HomeLogic.today([], now: monday, isHidden: hidden)
        #expect(nothing.current == nil && nothing.next == nil && nothing.lessons.isEmpty && nothing.day == monday)
    }

    @Test("a list whose download failed: no \"Nincs…\" when empty, a note when the cached one shows")
    func failedList() {
        #expect(ListState.emptyTitle("Nincs házi feladat", failed: false) == "Nincs házi feladat")
        #expect(ListState.emptyTitle("Nincs házi feladat", failed: true) == "Nem sikerült betölteni")
        #expect(ListState.staleNote(failed: true, isEmpty: false) != nil)
        #expect(ListState.staleNote(failed: true, isEmpty: true) == nil, "the empty state says it")
        #expect(ListState.staleNote(failed: false, isEmpty: false) == nil)
    }

    @Test("Friday evening without next week lists no lessons")
    func fridayEvening() {
        let friday = monday.adding(days: 4)
        let lessons = [lesson("f1", day: friday, from: 480), lesson("f2", day: friday, from: 535)]
        let now = friday.addingTimeInterval(18 * 3600)
        let home = HomeLogic.today(lessons, now: now, isHidden: { _ in false })
        #expect(home.lessons.isEmpty, "today's are over and the next school day isn't known")
        #expect(TimetableNav.entryDay(now: now, lessons: lessons, synced: [monday]) != friday, "the timetable doesn't open on Friday")
    }

    @Test("#108 #117 Home's free period: a lesson or a hidden one ahead in the sync decides; otherwise the timetable's own knowledge")
    func lessonFree() {
        let week = budapest(2026, 12, 14), now = budapest(2026, 12, 19, 22, 34), end = budapest(2026, 12, 27)
        let synced: Set<Date> = [week, week.adding(days: 7)]
        let past = (0..<5).map { lesson("p\($0)", day: week.adding(days: $0), from: 480) }
        let none: (Lesson) -> Bool = { _ in false }
        let free = { (all: [Lesson], loaded: Set<Date>, at: Date, hidden: @escaping (Lesson) -> Bool) in
            HomeLogic.lessonFree(all, now: at, isHidden: hidden,
                                 ahead: TimetableNav.ahead(after: at, lessons: all, loaded: loaded, isHidden: hidden))
        }
        #expect(free(past, synced, now, none) == .unknown(end), "not 'two weeks': 28 Dec isn't loaded")
        #expect(free(past, synced.union([budapest(2027, 1, 4)]), now, none) == .unknown(end), "not past a gap")
        let ahead = lesson("a", day: budapest(2026, 12, 22), from: 480)
        #expect(free(past + [ahead], synced, now, none) == nil, "a lesson ahead: the usual card")
        #expect(free(past + [ahead], synced, now, { $0.id == "a" }) == .onlyHidden)
        #expect(free(past + [lesson("c", day: budapest(2026, 12, 22), from: 480, cancelled: true)], synced, now, none) == .unknown(end),
                "#123 a cancelled lesson ahead is nothing to go to: the card doesn't show it, so the free row does")
        #expect(free(past + [lesson("e", day: budapest(2026, 12, 22), from: 0, event: true)], synced, now, none) == .unknown(end),
                "a school-calendar event isn't a lesson")
        #expect(free(past, [], now, none) == nil, "nothing loaded: nothing claimed")
        #expect(free(past, synced, budapest(2026, 12, 18, 16), none) == .unknown(end), "Friday afternoon, the next week empty")
        // a week found past the break (the timetable's or Home's search): Home says the same next school day
        let jan4 = lesson("j", day: budapest(2027, 1, 4), from: 480)
        let more = synced.union([budapest(2026, 12, 28), budapest(2027, 1, 4)])
        let found = TimetableNav.ahead(after: now, lessons: past + [jan4], loaded: more, isHidden: none)
        #expect(HomeLogic.lessonFree(past, now: now, isHidden: none, ahead: found) == .lesson(budapest(2027, 1, 4, 8)),
                "the sync's lessons say nothing ahead; the downloaded week's Monday is the next school day")
    }

    @Test("#123 a cancelled lesson ahead doesn't hide the next school day: the card's place shows it, the day list the lesson")
    func cancelledAheadOnHome() {
        let week = budapest(2026, 12, 14), now = budapest(2026, 12, 19, 22, 34), dec22 = budapest(2026, 12, 22)
        let past = (0..<5).map { lesson("p\($0)", day: week.adding(days: $0), from: 480) }
        let synced = past + [lesson("c", day: dec22, from: 480, cancelled: true)]
        let found = lesson("j", day: budapest(2027, 1, 4), from: 480)
        let loaded: Set<Date> = [week, week.adding(days: 7), budapest(2026, 12, 28), budapest(2027, 1, 4)]
        let none: (Lesson) -> Bool = { _ in false }
        let home = HomeLogic.today(synced, now: now, isHidden: none)
        let ahead = TimetableNav.ahead(after: now, lessons: synced + [found], loaded: loaded, isHidden: none)
        #expect(home.current == nil && home.next == nil, "no lesson for the card")
        #expect(home.lessons.map(\.id) == ["c"], "the cancelled lesson stays in the day list")
        #expect(ahead == .lesson(budapest(2027, 1, 4, 8)))
        #expect(HomeLogic.lessonFree(synced, now: now, isHidden: none, ahead: ahead) == ahead, "the card's place: the next school day")
        // a lesson to go to is the card's; one hidden is said as hidden, cancelled or not
        let real = past + [lesson("r", day: dec22, from: 480)]
        #expect(HomeLogic.today(real, now: now, isHidden: none).next?.id == "r")
        #expect(HomeLogic.lessonFree(real, now: now, isHidden: none, ahead: ahead) == nil)
        #expect(HomeLogic.lessonFree(real, now: now, isHidden: { $0.id == "r" }, ahead: ahead) == .onlyHidden)
    }

    @Test("minutes left in a lesson, rounded up: 45:00 is 45, 44:59 is 45, 30 seconds is 1", arguments: [
        (2700.0, 45), (2699, 45), (2640, 44), (30, 1),
    ])
    func minutesLeft(_ seconds: Double, _ minutes: Int) {
        #expect(HomeLogic.minutesLeft(until: monday.addingTimeInterval(seconds), now: monday) == minutes)
    }

    @Test("a lesson's announced test")
    func lessonsTest() {
        let day = budapest(2026, 11, 26)
        let math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (uid: String, n: Int?, subject: Subject) in
            AnnouncedTest(id: uid, date: day, announced: day, subject: subject, lessonNumber: n)
        }
        var linked = lesson("l", day: day, from: 600, number: 3)
        linked.testID = "x"
        let tests = [t("other", 3, Subject(id: "s-fizika", raw: "fizika")), t("x", 5, math), t("m", 3, math)]
        #expect(linked.announcedTest(in: tests)?.id == "x")
        #expect(lesson("l", day: day, from: 600, number: 3).announcedTest(in: tests)?.id == "m")
        #expect(lesson("l", day: day, from: 600, number: 4).announcedTest(in: tests) == nil)
        #expect(lesson("l", day: day.adding(days: 1), from: 600, number: 3).announcedTest(in: tests) == nil)
    }

    @Test("a day's tests sit in their lessons' rows")
    func dayTests() {
        let day = budapest(2026, 11, 26)
        let t = { (uid: String, n: Int?, subject: String, on: Date) in
            AnnouncedTest(id: uid, date: on, announced: day, subject: Subject(id: "s-\(subject)", raw: subject), lessonNumber: n)
        }
        let tests = [t("m", 3, "matematika", day), t("f", 2, "fizika", day), t("next", 3, "matematika", day.adding(days: 1))]
        let shown = [lesson("a", day: day, from: 600, number: 3), lesson("b", day: day, from: 660, number: 4, subject: "angol")]
        let s = HomeLogic.dayTests(tests, lessons: shown, day: day)
        #expect(s.inLesson.mapValues(\.id) == ["a": "m"])
        #expect(s.rest.map(\.id) == ["f"])
    }

    @Test("absences: an empty tab says so instead of showing nothing")
    func absenceEmptyText() {
        #expect(AbsenceFilter.all.emptyText == "Nincs hiányzásod")
        #expect(AbsenceFilter.unexcused.emptyText == "Nincs igazolatlan hiányzásod")
        #expect(AbsenceFilter.pending.emptyText == "Nincs igazolandó hiányzásod")
        #expect(AbsenceFilter.subjects.emptyText == "Nincs hiányzásod")
    }

    @Test("home: upcoming homework without the ones marked solved in KRÉTA")
    func openHomework() {
        let s = Subject(id: "s", raw: "matematika")
        let hw = { (uid: String, days: Int, solved: Bool?) in
            Homework(id: uid, subject: s, given: monday, due: monday.adding(days: days), done: solved)
        }
        let all = [hw("done", 1, true), hw("open", 2, false), hw("unknown", 3, nil), hw("past", -1, false)]
        #expect(HomeLogic.openHomework(all, today: monday).map(\.id) == ["open", "unknown"])
    }

    @Test("homework and tests: upcoming and past order")
    func upcomingPast() {
        let dates = [monday.adding(days: -2), monday.adding(days: 3), monday, monday.adding(days: -9), monday.adding(days: 1)]
        let s = HomeLogic.split(dates, today: monday) { $0 }
        #expect(s.upcoming == [monday, monday.adding(days: 1), monday.adding(days: 3)])
        #expect(s.past == [monday.adding(days: -2), monday.adding(days: -9)])
    }

    @Test("absence stats: lateness isn't counted as absence, its minutes add up")
    func absenceStats() throws {
        func a(_ uid: String, _ state: String, late: Int? = nil) -> String {
            #"{"Uid":"\#(uid)","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"\#(state)","KesesPercben":\#(late.map(String.init) ?? "null"),"Tipus":{"Nev":"\#(late == nil ? "hianyzas" : "keses")"}}"#
        }
        let list = try absences("[" + [a("1", "Igazolt"), a("2", "Igazolt"), a("3", "Igazolatlan"), a("4", "Igazolando"),
                                                   a("5", "Igazolt", late: 5), a("6", "Igazolatlan", late: 12)].joined(separator: ",") + "]")
        let s = AbsenceStats(list)
        #expect(s.justified == 2 && s.unjustified == 1 && s.pending == 1 && s.lateMinutes == 17)
    }

    @Test("absence filter and per-subject totals")
    func absenceFilterAndSubjects() throws {
        func a(_ uid: String, _ state: String, subject: String = subjectJSON, late: Int? = nil) -> String {
            #"{"Uid":"\#(uid)","Tantargy":\#(subject),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"\#(state)","KesesPercben":\#(late.map(String.init) ?? "null"),"Tipus":{"Nev":"\#(late == nil ? "hianyzas" : "keses")"}}"#
        }
        let list = try absences("[" + [a("1", "Igazolt"), a("2", "Igazolatlan", subject: historyJSON), a("3", "Igazolando"),
                                                   a("4", "Igazolatlan", late: 5), a("5", "Igazolt", subject: historyJSON),
                                                   a("6", "Igazolt", subject: historyJSON)].joined(separator: ",") + "]")
        #expect(AbsenceFilter.all.apply(list).count == 6)
        #expect(AbsenceFilter.unexcused.apply(list).map(\.id) == ["2", "4"])
        #expect(AbsenceFilter.pending.apply(list).map(\.id) == ["3"])
        let subjects = AbsenceFilter.bySubject(list)
        #expect(subjects.map(\.subject.name) == ["Történelem", "Matematika"])
        #expect(subjects.map(\.absences) == [3, 2] && subjects.map(\.lateMinutes) == [0, 5])
    }

    @Test("class average: only over the subjects you have grades in")
    func classOverall() throws {
        let g = try grades(gradeJSON("a", 5, 100))
        #expect(GradesLogic.classOverall(g, averages: ["1,MAT": 4.0, "2,TOR": 2.0]) == 4.0)
        #expect(GradesLogic.classOverall(g, averages: ["2,TOR": 2.0]) == nil)
        #expect(GradesLogic.classOverall(g, averages: nil) == nil)
    }

    @Test("subjects in KRÉTA's order, then by name")
    func subjectOrder() throws {
        let tor = historyJSON  // SortIndex 1
        let ang = #"{"Uid":"3,ANG","Nev":"angol","SortIndex":1}"#
        let g = try grades(gradeJSON("t", 4, 100, subject: tor), gradeJSON("m", 5, 100), gradeJSON("a", 3, 100, subject: ang))
        #expect(GradesLogic.subjects(g).map(\.subject.raw) == ["matematika", "angol", "történelem"])
    }

    @Test("a subject's grade count: the ones in its average, like the overall \"N jegy alapján\"")
    func subjectGradeCount() throws {
        let g = try grades(gradeJSON("a", 5, 100), gradeJSON("b", 3, 200),
                           gradeJSON("c", nil, nil, valueType: "Szoveges", text: "Nem írt"),  // a text grade isn't counted
                           gradeJSON("d", 4, nil, kind: "felevi_jegy_ertekeles"),            // nor the half-year grade
                           gradeJSON("t", 4, 100, subject: historyJSON))
        #expect(GradesLogic.subjects(g).map(\.grades.countedInAverage) == [2, 1])
    }

    @Test("report card column average; nothing yet is a dash")
    func columnAverage() {
        #expect(GradesLogic.columnAverage([5, 4, nil, 4]) == "4,33")
        #expect(GradesLogic.columnAverage([nil, nil]) == "–")
    }

    @Test("grade details: topic, mode, weight only when it adds something")
    func gradeDetails() throws {
        let g = try grades(gradeJSON("a", 5, 200), gradeJSON("b", 5, 100), gradeJSON("c", 5, 50))
        #expect(g[0].details == "Törtek · Írásbeli röpdolgozat · 200%")
        #expect(g[1].details == "Törtek · Írásbeli röpdolgozat")
        var c = g[2]
        c.mode = "Szóbeli felelet 50%"
        c.topic = nil
        #expect(c.details == "Szóbeli felelet 50%", "KRÉTA already wrote the weight into the mode")
    }

    @Test("hidden lesson rules described in Hungarian")
    func hideRuleText() {
        let l = lesson("x", day: monday, from: 480, number: 3)
        #expect(HideRule(.once, for: l).summary == "Csak nov. 23. · 3. óra")
        #expect(HideRule(.weekly, for: l).summary == "Minden hétfő · 3. óra")
        #expect(HideRule(.subject, for: l).summary == "A tantárgy összes órája")
        #expect(HideRule(.weekly, for: lesson("y", day: monday, from: 480, number: nil)).summary == "Minden hétfő · 08:00")
    }

    @Test("login code only from our own redirect")
    func loginCode() {
        let redirect = "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect"
        #expect(Kreta.code(fromRedirect: URL(string: redirect + "?code=AB12&state=x")!, state: "x") == "AB12")
        #expect(Kreta.code(fromRedirect: URL(string: redirect + "?code=AB12&state=y")!, state: "x") == nil, "a code from another login attempt")
        #expect(Kreta.code(fromRedirect: URL(string: redirect + "?code=AB12")!, state: "x") == nil, "no state: not our login")
        #expect(Kreta.code(fromRedirect: URL(string: redirect + "?error=access_denied&state=x")!, state: "x") == nil)
        #expect(Kreta.code(fromRedirect: URL(string: "https://idp.e-kreta.hu/Account/Login?code=AB12&state=x")!, state: "x") == nil)
        #expect(Kreta.isRedirect(URL(string: "https://mobil.e-kreta.hu/ellenorzo-student/prod/oauthredirect?error=x")!))
    }

    @Test("a load failure shows; our cancelled redirect doesn't")
    func loginPageFailure() {
        #expect(LoginWebView.isLoadFailure(URLError(.notConnectedToInternet)))
        #expect(LoginWebView.isLoadFailure(URLError(.secureConnectionFailed)))
        #expect(!LoginWebView.isLoadFailure(URLError(.cancelled)))
        #expect(!LoginWebView.isLoadFailure(NSError(domain: "WebKitErrorDomain", code: 102)), "the redirect we stop ourselves")
    }

    @Test("a lesson is on now only between its start and end, and not when it's cancelled")
    func lessonOnNow() {
        let day = budapest(2026, 11, 23)
        let l = lesson("a", day: day, from: 8 * 60)
        #expect(l.isOn(at: budapest(2026, 11, 23, 8, 10)))
        #expect(!l.isOn(at: budapest(2026, 11, 23, 8, 45)) && !l.isOn(at: budapest(2026, 11, 23, 7, 59)))
        #expect(!lesson("b", day: day, from: 8 * 60, cancelled: true).isOn(at: budapest(2026, 11, 23, 8, 10)))
    }

    @Test("rename screen lists and search")
    func renameNames() throws {
        var d = Snapshot()
        d.grades = try grades(gradeJSON("a", 5, 100), gradeJSON("b", 4, 100, subject: historyJSON))
        d.lessons = [lesson("l", day: monday, from: 480, substitute: "Ács Béla")]
        let n = Renames.names(in: d)
        #expect(n.subjects == ["Matematika", "Történelem"])
        #expect(n.teachers == ["Ács Béla", "Kovács Anna"])
        #expect(Renames.matches("Matematika", search: "", custom: nil))
        #expect(Renames.matches("Matematika", search: "mat", custom: nil))
        #expect(Renames.matches("Matematika", search: "Matek", custom: "Matek"))
        #expect(!Renames.matches("Matematika", search: "töri", custom: nil))
    }

    @Test("attachment icons by extension, any case", arguments: [
        ("a.PDF", "doc.richtext"), ("b.docx", "doc.text"), ("c.xlsx", "tablecells"), ("d.pptx", "rectangle.on.rectangle"),
        ("e.HEIC", "photo"), ("f.mp4", "film"), ("g.zip", "doc.zipper"), ("noext", "doc"),
    ])
    func icons(_ name: String, _ icon: String) {
        #expect(AttachmentList.icon(name) == icon)
    }

    @Test("home: free day, failed first load, stale timetable")
    func timetableFreshness() {
        let now = budapest(2026, 11, 26).addingTimeInterval(10 * 3600), week = now.startOfWeek
        #expect(HomeLogic.freshness(updated: now.addingTimeInterval(-600), syncedWeeks: [week, week.adding(days: 7)], error: nil, now: now) == .fresh)
        #expect(HomeLogic.freshness(updated: now, syncedWeeks: [], error: nil, now: now) != .fresh)
        #expect(HomeLogic.freshness(updated: nil, syncedWeeks: [], error: nil, now: now) == .neverLoaded)
        #expect(HomeLogic.freshness(updated: nil, syncedWeeks: [], error: "x", now: now) == .neverLoaded)
        let yesterday = now.addingTimeInterval(-86400)
        #expect(HomeLogic.freshness(updated: yesterday, syncedWeeks: [week, week.adding(days: 7)], error: "x", now: now) == .stale(yesterday))
        #expect(HomeLogic.freshness(updated: now.addingTimeInterval(-600), syncedWeeks: [week, week.adding(days: 7)], error: "x", now: now) == .fresh,
                "this morning's is today's")
    }

    @Test("server errors aren't called a missing connection")
    func errorWords() {
        #expect(!AppStore.message(for: KretaError.http(503)).contains("internet") && AppStore.message(for: KretaError.http(503)).contains("503"))
        #expect(!AppStore.message(for: KretaError.http(503)).contains("KRÉTA"), "a university's server too")
        #expect(AppStore.message(for: URLError(.notConnectedToInternet)).contains("internet"))
        #expect(AppStore.message(for: CocoaError(.fileReadCorruptFile)) == "Nem sikerült frissíteni.")
    }

    @Test("a lesson row says its state in words, read out as subject, state, time, room")
    func lessonWords() {
        let day = budapest(2026, 11, 26)
        var l = Lesson(id: "x", start: day.addingTimeInterval(8 * 3600), end: day.addingTimeInterval(8 * 3600 + 2700),
                       subject: Subject(id: "s", raw: "matematika"), name: "matematika", number: 1, room: "21")
        #expect(l.status == nil)
        #expect(l.spoken == "Matematika, 8:00–8:45, terem: 21")
        l.substitute = "Kiss Anna"
        #expect(l.status == "Helyettesítés")
        #expect(l.spoken == "Matematika, Helyettesítés, 8:00–8:45, terem: 21")
        l.cancelled = true
        #expect(l.status == "Elmarad")
    }

    @Test("home previews: five shown, a link to all only when there's a sixth")
    func previewLimit() {
        #expect(HomeLogic.preview(Array(1...5)) == ([1, 2, 3, 4, 5], false))
        #expect(HomeLogic.preview(Array(1...6)) == ([1, 2, 3, 4, 5], true))
    }

    // #71: Home's upcoming tests leave once their lesson ends (2026-12-15, maths in the 4th lesson, 10:45–11:30).
    static let examDay = budapest(2026, 12, 15)
    static func test(_ uid: String, _ n: Int?, _ subject: String = "matematika", on: Date = examDay) -> AnnouncedTest {
        AnnouncedTest(id: uid, date: on, announced: on.adding(days: -5), subject: Subject(id: "s-\(subject)", raw: subject),
                      lessonNumber: n, topic: "5-ös tétel", mode: "Szóbeli felelet")
    }
    static func upcoming(_ tests: [AnnouncedTest], _ lessons: [Lesson], at minutes: Double) -> [String] {
        HomeLogic.upcomingTests(tests, lessons: lessons, now: examDay.addingTimeInterval(minutes * 60)).map(\.id)
    }

    @Test("home tests: shown until their lesson ends, by KRÉTA's times", arguments: [
        644,      // 10:44, before it
        645,      // 10:45, it starts
        660,      // 11:00, during it
        689.9833, // 11:29:59
    ] as [Double])
    func testBeforeItsEnd(_ at: Double) {
        let math = [lesson("4", day: Self.examDay, from: 645, number: 4)]
        #expect(Self.upcoming([Self.test("t", 4)], math, at: at) == ["t"])
    }

    @Test("home tests: gone from the lesson's end on, until midnight and after", arguments: [690, 691, 1385, 1439.9833] as [Double])  // 11:30, 11:31, 23:05, 23:59:59
    func testAfterItsEnd(_ at: Double) {
        let math = [lesson("4", day: Self.examDay, from: 645, number: 4)]
        #expect(Self.upcoming([Self.test("t", 4)], math, at: at) == [])
    }

    @Test("home tests: tomorrow's stay, yesterday's go, the day's others keep their own lessons")
    func testOtherDays() {
        let day = Self.examDay
        let lessons = [lesson("4", day: day, from: 645, number: 4), lesson("6", day: day, from: 755, number: 6, subject: "fizika"),
                       lesson("y", day: day.adding(days: -1), from: 645, number: 4), lesson("n", day: day.adding(days: 1), from: 480, number: 1)]
        let tests = [Self.test("phys", 6, "fizika"), Self.test("maths", 4), Self.test("tomorrow", 1, on: day.adding(days: 1)),
                     Self.test("yesterday", 4, on: day.adding(days: -1))]
        #expect(Self.upcoming(tests, lessons, at: 600) == ["phys", "maths", "tomorrow"])
        #expect(Self.upcoming(tests, lessons, at: 720) == ["phys", "tomorrow"], "12:00: only the maths one is over")
        #expect(Self.upcoming(tests, lessons, at: 23 * 60 + 5) == ["tomorrow"])
    }

    @Test("home tests: two maths lessons in a row, each test goes with its own")
    func testConsecutiveLessons() {
        let lessons = [lesson("4", day: Self.examDay, from: 645, number: 4), lesson("5", day: Self.examDay, from: 700, number: 5)]
        let tests = [Self.test("fourth", 4), Self.test("fifth", 5)]
        #expect(Self.upcoming(tests, lessons, at: 690) == ["fifth"], "11:30, though maths starts again at 11:40")
        #expect(Self.upcoming(tests, lessons, at: 744) == ["fifth"])
        #expect(Self.upcoming(tests, lessons, at: 745) == [])
    }

    @Test("home tests: KRÉTA's link wins over the subject and lesson number")
    func testExplicitLink() {
        var fifth = lesson("5", day: Self.examDay, from: 700, number: 5)
        fifth.testID = "t"
        let lessons = [lesson("4", day: Self.examDay, from: 645, number: 4), fifth]
        #expect(Self.upcoming([Self.test("t", 4)], lessons, at: 700) == ["t"], "linked to the 5th, which runs till 12:25")
        #expect(Self.upcoming([Self.test("t", 4)], lessons, at: 745) == [])
    }

    @Test("home tests: no lesson number, the day's only lesson of the subject decides; with two, the day does")
    func testWithoutNumber() {
        let fourth = lesson("4", day: Self.examDay, from: 645, number: 4)
        let other = lesson("6", day: Self.examDay, from: 755, number: 6, subject: "fizika")
        #expect(Self.upcoming([Self.test("t", nil)], [fourth, other], at: 690) == [])
        let both = [fourth, lesson("5", day: Self.examDay, from: 700, number: 5)]
        #expect(Self.upcoming([Self.test("t", nil)], both, at: 23 * 60 + 5) == ["t"], "which one is unsure: kept till midnight")
    }

    @Test("home tests: no timetable, or not the test's lesson in it, keeps the day's test till midnight")
    func testWithoutTimetable() {
        let late = 23 * 60 + 5.0
        #expect(Self.upcoming([Self.test("t", 4)], [], at: late) == ["t"])
        #expect(Self.upcoming([Self.test("t", 4)], [lesson("3", day: Self.examDay, from: 590, number: 3)], at: late) == ["t"])
        #expect(Self.upcoming([Self.test("t", 4)], [lesson("4", day: Self.examDay.adding(days: 7), from: 645, number: 4)], at: late) == ["t"])
        #expect(Self.upcoming([Self.test("t", 4)], [lesson("4", day: Self.examDay, from: 645, number: 4, subject: "fizika")], at: late) == ["t"])
        let twice = [lesson("a", day: Self.examDay, from: 645, number: 4), lesson("b", day: Self.examDay, from: 700, number: 4)]
        #expect(Self.upcoming([Self.test("t", 4)], twice, at: late) == ["t"], "two 4th maths lessons: unsure")
    }

    @Test("home tests: a hidden lesson still ends its test; a school-calendar event never does")
    func testHiddenLessonsAndEvents() {
        // the whole timetable is passed: hiding a lesson (HiddenLessons) only hides its row
        let hiddenOne = lesson("4", day: Self.examDay, from: 645, number: 4)
        #expect(Self.upcoming([Self.test("t", 4)], [hiddenOne], at: 700) == [])
        var event = lesson("e", day: Self.examDay, from: 480, event: true)
        event.testID = "t"
        #expect(Self.upcoming([Self.test("t", 4)], [event], at: 700) == ["t"])
    }

    @Test("home tests: a lesson made longer by a timetable update keeps its test longer")
    func testLessonChanged() {
        let single = lesson("4", day: Self.examDay, from: 645, number: 4)
        let double = lesson("4", day: Self.examDay, from: 645, minutes: 90, number: 4)
        #expect(Self.upcoming([Self.test("t", 4)], [single], at: 700) == [])
        #expect(Self.upcoming([Self.test("t", 4)], [double], at: 700) == ["t"])
        #expect(Self.upcoming([Self.test("t", 4)], [double], at: 735) == [])
    }

    @Test("home tests: Budapest's day, whatever the phone's time zone (also run in America/Los_Angeles by scripts/test.sh)")
    func testSchoolTimeZone() {
        // 10:45 in Budapest is 01:45 in Los Angeles, a day later than the test's date (00:00 Budapest, 15:00 there)
        let lessons = [lesson("4", day: Self.examDay, from: 645, number: 4)]
        #expect(Self.upcoming([Self.test("t", 4)], lessons, at: 600) == ["t"])
        #expect(Self.upcoming([Self.test("t", 4)], lessons, at: 690) == [])
        #expect(Self.upcoming([Self.test("t", 4, on: Self.examDay.adding(days: 1))], lessons, at: 23 * 60 + 5) == ["t"])
    }

    @Test("home tests: ended ones don't take the preview's five places; none left, no section and no row marks")
    func testPreviewAndRows() {
        let day = Self.examDay
        let early = (1...2).map { lesson("e\($0)", day: day, from: 420 + $0 * 50, number: $0) }
        let tests = early.map { Self.test("done\($0.number!)", $0.number) } + (1...5).map { Self.test("next\($0)", 1, on: day.adding(days: $0)) }
        let left = HomeLogic.upcomingTests(tests, lessons: early, now: day.addingTimeInterval(600 * 60))
        let (shown, more) = HomeLogic.preview(left)
        #expect(shown.map(\.id) == (1...5).map { "next\($0)" } && !more, "no \"Összes megtekintése\" for a sixth that's over")

        let none = HomeLogic.upcomingTests(Array(tests.prefix(2)), lessons: early, now: day.addingTimeInterval(600 * 60))
        #expect(none.isEmpty, "the section goes")
        #expect(early[0].announcedTest(in: none) == nil, "nor does Home's row keep its mark")
        #expect(early[0].announcedTest(in: tests)?.id == "done1", "Órarend's row keeps it")
    }

    @Test("#72 home tests: one testID on two lessons is unsure, kept till midnight whatever their order")
    func testDuplicateLink() {
        var fourth = lesson("4", day: Self.examDay, from: 645, number: 4), fifth = lesson("5", day: Self.examDay, from: 700, number: 5)
        fourth.testID = "t"
        fifth.testID = "t"
        for lessons in [[fourth, fifth], [fifth, fourth]] {
            #expect(Self.upcoming([Self.test("t", 4)], lessons, at: 695) == ["t"], "11:35, order \(lessons.map(\.id))")
            #expect(Self.upcoming([Self.test("t", nil)], lessons, at: 23 * 60 + 5) == ["t"])
            #expect(HomeLogic.rowTests([Self.test("t", 4)], lessons: lessons).isEmpty, "in neither row")
        }
    }

    @Test("#73 home rows: a test only in the row of its certain lesson, as its expiry; an unsure one in no row")
    func testRowsMatchExpiry() {
        let fourth = lesson("4", day: Self.examDay, from: 645, number: 4), fifth = lesson("5", day: Self.examDay, from: 700, number: 5)
        let both = [fourth, fifth]
        #expect(HomeLogic.rowTests([Self.test("t", nil)], lessons: both).isEmpty, "no number, two maths lessons: neither row")
        #expect(Self.upcoming([Self.test("t", nil)], both, at: 750) == ["t"], "but still in the tests section")
        #expect(HomeLogic.rowTests([Self.test("t", 5)], lessons: both).mapValues(\.id) == [fifth: "t"])
        #expect(HomeLogic.rowTests([Self.test("t", nil)], lessons: [fourth]).mapValues(\.id) == [fourth: "t"])
        var linked = fourth
        linked.testID = "t"
        #expect(HomeLogic.rowTests([Self.test("t", 5)], lessons: [linked, fifth]).mapValues(\.id) == [linked: "t"], "KRÉTA's link first")
        // a hidden maths lesson makes it unsure too, as for the expiry (both get the whole timetable)
        let hidden = lesson("h", day: Self.examDay, from: 755, number: nil)
        #expect(HomeLogic.rowTests([Self.test("t", nil)], lessons: [fourth, hidden]).isEmpty)
        // Órarend's rows keep their own matching
        #expect(fourth.announcedTest(in: [Self.test("t", nil)])?.id == "t" && fifth.announcedTest(in: [Self.test("t", nil)])?.id == "t")
    }

    @Test("#74 finishedTest fixture: valid lessons on the clock's school day, even at midnight", arguments: [
        (0, 0, 0), (0, 0, 1), (11, 45, 0), (23, 59, 59),
    ])
    func finishedTestFixture(_ h: Int, _ m: Int, _ sec: Int) {
        let now = Self.examDay.addingTimeInterval(Double(h * 3600 + m * 60 + sec))
        let s = Snapshot.finishedTestDemo(Snapshot(), now: now)
        for l in s.lessons { #expect(l.start < l.end && l.start.startOfDay == Self.examDay && l.end.startOfDay == Self.examDay, "\(l.id)") }
        #expect(s.tests.map(\.date) == [Self.examDay])
        // the UI test's clock (11:45): the test's lesson is over, the other one on, both listed for today
        let at = Self.examDay.addingTimeInterval(11 * 3600 + 45 * 60)
        #expect(HomeLogic.upcomingTests(s.tests, lessons: s.lessons, now: at).isEmpty)
        let home = HomeLogic.today(s.lessons, now: at, isHidden: { _ in false })
        #expect(home.current?.id == "running" && home.day == Self.examDay && Set(home.lessons.map(\.id)) == ["finished", "running"])
    }
}
