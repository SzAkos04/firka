import Foundation
import Testing
@testable import Firka

/// What the screens show, computed without SwiftUI.
@Suite("Screens")
struct ScreenLogicTests {
    let monday = budapest(2026, 11, 23)

    @Test("greeting: the first given name (Hungarian order), by time of day", arguments: [
        ("Teszt Elek Ákos", 7, "Jó reggelt, Elek!"),
        ("Teszt Elek", 12, "Szia, Elek!"),
        ("Teszt Elek", 20, "Jó estét, Elek!"),
        ("Teszt Elek", 2, "Jó estét, Elek!"),  // after midnight it isn't morning yet
        ("Teszt Elek", 4, "Jó reggelt, Elek!"),
        ("Elek", 12, "Szia, Elek!"),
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
}
