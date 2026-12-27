import Foundation
import Testing
import UIKit
import UserNotifications
@testable import Firka

@Suite("Notifications: what counts as new")
struct NotifierTests {
    let now = budapest(2026, 11, 23, 7)

    func snapshot(grades g: [Grade] = [], lessons: [Lesson] = [], name: String = "Nagy László", synced: Bool = true) -> Snapshot {
        var s = Snapshot()
        s.studentName = name
        s.grades = g
        s.lessons = lessons
        s.messageSources = ["n", "f", "p"]
        s.updated = synced ? now : nil
        return s
    }

    func snapshot(_ edit: (inout Snapshot) throws -> Void) rethrows -> Snapshot {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.messageSources = ["n", "f", "p"]
        s.updated = now
        try edit(&s)
        return s
    }

    func changes(_ old: Snapshot, _ new: Snapshot, surprise: Bool = true, off: Set<String> = [], hidden: Set<String> = []) -> [Notifier.Alert] {
        news(old, new, at: now, surprise: surprise, off: off, hidden: { hidden.contains($0.id) })
    }

    @Test func newGradeKeepsTheSurprise() throws {
        let old = snapshot(grades: try grades(gradeJSON("a", 4, 100)))
        let new = snapshot(grades: try grades(gradeJSON("a", 4, 100), gradeJSON("b", 5, 100)))
        #expect(changes(old, new) == [Notifier.Alert(id: "grades", title: "Új jegy érkezett", lines: ["Matematika: új jegy"])])
        #expect(changes(old, new, surprise: false).first?.lines == ["Matematika: 5"])
        #expect(changes(old, new, off: ["notifyGrades"]).isEmpty)
    }

    @Test("first sync after login or an account switch: nothing")
    func noBaseline() throws {
        let new = snapshot(grades: try grades(gradeJSON("b", 5, 100)))
        #expect(changes(snapshot(synced: false), new).isEmpty)
        #expect(changes(snapshot(name: "Más Valaki"), new).isEmpty)
    }

    @Test("a name that only the second sync brings (the profile failed in the first) doesn't drop the news")
    func nameArrivesLater() throws {
        let old = snapshot(grades: try grades(gradeJSON("a", 4, 100)), name: "")
        let new = snapshot(grades: try grades(gradeJSON("a", 4, 100), gradeJSON("b", 5, 100)))
        #expect(changes(old, new).map(\.id) == ["grades"])
    }

    @Test("a verified empty list (nothing yet) announces the first four grades")
    func verifiedEmptyBaseline() throws {
        let empty = snapshot()
        var four = snapshot(grades: try (1...4).map { try grades(gradeJSON("g\($0)", 5, 100)).at(0) })
        four.keepBaseline(from: empty)
        #expect(four.knownIDs == nil)
        #expect(changes(empty, four).first?.title == "4 új jegy érkezett")
    }

    @Test("an empty list right after grades keeps the old baseline")
    func suspectEmptyKeepsBaseline() throws {
        let history = snapshot(grades: try (1...4).map { try grades(gradeJSON("g\($0)", 5, 100)).at(0) })
        var empty = snapshot()
        empty.keepBaseline(from: history)
        #expect(empty.knownIDs == ["grades": ["g1", "g2", "g3", "g4"]])
        #expect(changes(history, empty).isEmpty)
        var still = snapshot()
        still.keepBaseline(from: empty)
        #expect(still.knownIDs == empty.knownIDs, "empty again: still suspect")

        var back = snapshot(grades: history.grades + (try grades(gradeJSON("g5", 3, 100))))
        back.keepBaseline(from: still)
        #expect(back.knownIDs == nil)
        #expect(changes(still, back) == [Notifier.Alert(id: "grades", title: "Új jegy érkezett", lines: ["Matematika: új jegy"])],
                "the list back is not news; the one new grade is")
    }

    @Test("the suspect-empty baseline survives the cache file")
    func baselineSurvivesTheCache() throws {
        let history = snapshot(grades: try (1...4).map { try grades(gradeJSON("g\($0)", 5, 100)).at(0) })
        var empty = snapshot()
        empty.keepBaseline(from: history)
        let loaded = try reloaded(empty)
        #expect(loaded.knownIDs == ["grades": ["g1", "g2", "g3", "g4"]])
        #expect(changes(loaded, history).isEmpty, "the grades back after a restart are not news")
        #expect(try reloaded(empty) { $0["knownIDs"] = nil }.knownIDs == nil)
    }

    @Test func manyGradesAreCappedAtFiveLines() throws {
        let old = snapshot(grades: try grades(gradeJSON("x", 3, 100)))
        let new = snapshot(grades: old.grades + (try (1...7).map { try grades(gradeJSON("g\($0)", 5, 100)).at(0) }))
        let a = try #require(changes(old, new).first)
        #expect(a.title == "7 új jegy érkezett" && a.lines.count == 5)
    }

    @Test("cancelled lessons: only new, future, not hidden")
    func cancelled() {
        let day = budapest(2026, 11, 23)
        let old = snapshot(lessons: [lesson("a", day: day, from: 480), lesson("b", day: day, from: 540, cancelled: true)])
        let new = snapshot(lessons: [
            lesson("a", day: day, from: 480, cancelled: true),              // newly cancelled → yes
            lesson("b", day: day, from: 540, cancelled: true),              // already known → no
            lesson("p", day: budapest(2026, 11, 20), from: 480, cancelled: true),  // in the past → no
            lesson("h", day: day, from: 600, cancelled: true),              // hidden by the user → no
        ])
        let a = changes(old, new, hidden: ["h"])
        #expect(a.map(\.id) == ["cancelled"] && a[0].lines.count == 1 && a[0].title == "Elmarad: Matematika", "\(a)")
    }

    @Test func substitution() {
        let day = budapest(2026, 11, 23)
        let old = snapshot(lessons: [lesson("a", day: day, from: 480)])
        let new = snapshot(lessons: [lesson("a", day: day, from: 480, substitute: "Fekete Lili")])
        #expect(changes(old, new).first?.title == "Helyettesítés: Matematika" && changes(old, new).first?.lines.last == "Helyettesít: Fekete Lili")
    }

    @Test("timetable changes: one notification per day")
    func timetableChangesByDay() {
        let fri = budapest(2026, 11, 27), sat = budapest(2026, 11, 28), dec = budapest(2026, 12, 1)
        let old = snapshot(lessons: [lesson("a", day: fri, from: 480), lesson("b", day: sat, from: 480), lesson("c", day: dec, from: 480),
                                     lesson("d", day: sat, from: 540), lesson("e", day: dec, from: 540)])
        let new = snapshot(lessons: [lesson("a", day: fri, from: 480, cancelled: true), lesson("b", day: sat, from: 480, cancelled: true),
                                     lesson("c", day: dec, from: 480, cancelled: true),
                                     lesson("d", day: sat, from: 540, substitute: "Fekete Lili"), lesson("e", day: dec, from: 540, substitute: "Kiss Ede")])
        let a = changes(old, new)
        #expect(a.map(\.id) == ["cancelled", "cancelled", "cancelled", "substituted", "substituted"])
        #expect(a.map(\.day) == [fri, sat, dec, sat, dec])
        #expect(a.map(\.lines.count) == [1, 1, 1, 2, 2], "a substitution: when, then who")
        let links = a.map { Notifier.content($0).userInfo["url"] as? String }
        #expect(links == ["firka://timetable/2026-11-27", "firka://timetable/2026-11-28", "firka://timetable/2026-12-01",
                          "firka://timetable/2026-11-28", "firka://timetable/2026-12-01"])
        for (alert, link) in zip(a, links) {
            #expect(link.flatMap(URL.init(string:)).flatMap(AppTab.day) == alert.day, "the timetable's own reading of the link: the same day")
        }
    }

    @Test("#177 other notifications open their list, as the server's do")
    func otherNotificationsLink() throws {
        let old = snapshot(grades: try grades(gradeJSON("a", 4, 100)))
        let new = snapshot(grades: try grades(gradeJSON("a", 4, 100), gradeJSON("b", 5, 100)))
        let a = try #require(changes(old, new).first)
        #expect(a.day == nil && NotificationTaps.link(Notifier.content(a).userInfo) == URL(string: "firka://grades"))
        #expect(NotificationTaps.link(Notifier.content(Notifier.Alert(id: "unknown", title: "", lines: [])).userInfo) == nil, "a kind without a list")
        #expect(NotificationTaps.link(Notifier.content(Notifier.Alert(id: "cancelled", title: "", lines: [], day: budapest(2026, 11, 28))).userInfo)
                == URL(string: "firka://timetable/2026-11-28"), "what a tap hands to the timetable")
    }

    @Test("an absence the school turns unexcused is news; turning excused isn't")
    func absenceTurnsUnexcused() throws {
        func absence(_ uid: String, _ state: String) throws -> Absence {
            try absences(#"[{"Uid":"\#(uid)","Tantargy":\#(subjectJSON),"Datum":"2026-11-16T23:00:00Z","IgazolasAllapota":"\#(state)"}]"#).at(0)
        }
        var old = snapshot(), new = snapshot()
        old.absences = [try absence("a", "Igazolando"), try absence("b", "Igazolando"), try absence("c", "Igazolatlan")]
        new.absences = [try absence("a", "Igazolatlan"), try absence("b", "Igazolt"), try absence("c", "Igazolatlan")]
        #expect(changes(old, new) == [Notifier.Alert(id: "unexcused", title: "Igazolatlan lett: Matematika", lines: ["Nov. 17. · hiányzás"])])
        #expect(changes(old, new, off: ["notifyAbsences"]).isEmpty)
    }

    @Test("another substitute teacher on the same lesson is news; the same one again isn't")
    func substituteChanges() {
        let day = budapest(2026, 11, 23)
        let old = snapshot(lessons: [lesson("a", day: day, from: 480, substitute: "Fekete Lili"), lesson("b", day: day, from: 540, substitute: "Kiss Ede")])
        let new = snapshot(lessons: [lesson("a", day: day, from: 480, substitute: "Nagy Béla"), lesson("b", day: day, from: 540, substitute: "Kiss Ede")])
        let a = changes(old, new)
        #expect(a.map(\.id) == ["substituted"] && a[0].lines.last == "Helyettesít: Nagy Béla")
    }

    @Test("a grade the teacher corrects is news (its value only without surprise grades)")
    func gradeEdited() throws {
        let old = snapshot(grades: try grades(gradeJSON("a", 3, 100), gradeJSON("b", 5, 100)))
        let new = snapshot(grades: try grades(gradeJSON("a", 4, 100), gradeJSON("b", 5, 100)))
        #expect(changes(old, new) == [Notifier.Alert(id: "edited", title: "Módosult egy jegy", lines: ["Matematika: módosult"])])
        #expect(changes(old, new, surprise: false).first?.lines == ["Matematika: 3 → 4"])
        #expect(changes(old, new, off: ["notifyGrades"]).isEmpty)
    }

    @Test("a grade in words with other spaces around it is the same grade")
    func gradeSpaces() throws {
        let now = try grades(gradeJSON("a", nil, nil, valueType: "Szoveges", text: "Kiválóan teljesített"))
        var was = now
        was[0].text = "Kiválóan  teljesített "  // as saved by a version that kept KRÉTA's spaces
        #expect(changes(snapshot(grades: was), snapshot(grades: now)).isEmpty)
    }

    @Test("a grade in words is announced in words, new and corrected, though KRÉTA shortens each to a dash")
    func gradeInWords() throws {
        func words(_ text: String) throws -> Snapshot { snapshot(grades: try grades(gradeJSON("a", nil, nil, valueType: "Szoveges", text: text, short: "-"))) }
        #expect(changes(snapshot(grades: try grades(gradeJSON("b", 5, 100))), try words("Jól megfelelt"), surprise: false).map(\.lines) == [["Matematika: Jól megfelelt"]])
        #expect(changes(try words("Nem írt"), try words("Jól megfelelt"), surprise: false).map(\.lines) == [["Matematika: Nem írt → Jól megfelelt"]])
    }

    @Test("the first sync that has teacher messages doesn't announce years of them")
    func inboxBaseline() throws {
        var old = snapshot()
        old.messageSources = ["n", "f"]
        var new = snapshot()
        new.messageList = try inbox(#"[{"azonosito":1,"tipus":{"kod":"BEERKEZETT"},"uzenet":{"azonosito":1,"kuldesDatum":"2026-11-18T09:50:50","targy":"Régi"}}]"#)
        #expect(changes(old, new).isEmpty)
    }

    @Test("why notifications can't arrive, if something blocks them")
    func blocked() {
        let ok = Notifier.blocker(auth: .authorized, refresh: .available, lowPower: false)
        #expect(ok == nil)
        #expect(Notifier.blocker(auth: .denied, refresh: .available, lowPower: false)
                == "A Firka értesítései ki vannak kapcsolva az iOS Beállításokban.")
        #expect(Notifier.blocker(auth: .notDetermined, refresh: .available, lowPower: false) != nil)
        #expect(Notifier.blocker(auth: .authorized, refresh: .denied, lowPower: false)
                == "Az Appfrissítés a háttérben ki van kapcsolva, ezért a Firka csak megnyitva frissül.", "AUD-028 iOS's own name for its switch")
        #expect(Notifier.blocker(auth: .authorized, refresh: .restricted, lowPower: false) != nil)
        #expect(Notifier.blocker(auth: .authorized, refresh: .available, lowPower: true)?.contains("Alacsony fogyasztású") == true)
    }

    @Test("#22 a list that never loaded is a baseline on its first download, not news")
    func neverLoadedListIsABaseline() throws {
        let old = snapshot { $0.failed = ["absences", "homework", "tests"] }
        let new = try snapshot {
            $0.absences = try absences("[\(absenceRow)]")
            $0.homework = try homework("[\(homeworkRow)]")
            $0.tests = try announcedTests("[\(testRow)]")
        }
        #expect(changes(old, new).map(\.id) == [], "\(changes(old, new))")
        // loaded before (empty, verified): a new one is news
        #expect(Set(changes(snapshot { _ in }, new).map(\.id)) == ["absences", "homework", "tests"])
    }

    @Test("#23 a message source that came back empty keeps its ids as the baseline")
    func oneEmptySourceKeepsItsBaseline() throws {
        let p1 = try inbox("[\(inboxJSON(1))]"), n1 = try notices(#"[{"Uid":"1","Cim":"Kirándulás","ErvenyessegKezdete":"2026-11-10T08:00:00Z"}]"#)
        let first = snapshot { $0.messageList = p1 + n1 }
        var second = snapshot { $0.messageList = n1 }
        second.keepBaseline(from: first)
        var third = snapshot { $0.messageList = p1 + n1 }
        third.keepBaseline(from: second)
        #expect(changes(second, third).isEmpty, "p1 is back, not new: \(changes(second, third))")
    }

    @Test("#24 a lesson id used on two days: each day's occurrence is compared on its own")
    func reusedLessonIDs() {
        let today = budapest(2026, 11, 23), tomorrow = today.adding(days: 1)
        let old = snapshot { $0.lessons = [lesson("a", day: today, from: 600, substitute: "T")] }
        let new = snapshot { $0.lessons = [lesson("a", day: today, from: 600, substitute: "T"), lesson("a", day: tomorrow, from: 480, substitute: "T")] }
        #expect(changes(old, new).map(\.id) == ["substituted"])
        let cancelledOld = snapshot { $0.lessons = [lesson("a", day: today, from: 600, cancelled: true)] }
        let cancelledNew = snapshot { $0.lessons = [lesson("a", day: today, from: 600, cancelled: true), lesson("a", day: tomorrow, from: 480, cancelled: true)] }
        #expect(changes(cancelledOld, cancelledNew).map(\.id) == ["cancelled"])
    }
}

@Suite("Notifications: the other kinds")
struct NotifierKindsTests {
    let now = budapest(2026, 11, 23, 7)

    func base() -> Snapshot {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.messageSources = ["n", "f", "p"]
        s.updated = now
        return s
    }

    @Test("homework, tests, absences, messages: one alert each, only when switched on")
    func kinds() throws {
        let old = base()
        var new = base()
        new.homework = try homework(#"[{"Uid":"h1","Tantargy":\#(subjectJSON),"FeladasDatuma":"2026-11-20T08:00:00Z","HataridoDatuma":"2026-11-25T08:00:00Z"}]"#)
        new.tests = try announcedTests(#"[{"Uid":"t1","Datum":"2026-11-26T08:00:00Z","BejelentesDatuma":"2026-11-20T08:00:00Z","Tantargy":\#(subjectJSON),"Temaja":"Törtek"}]"#)
        new.absences = try absences(#"[{"Uid":"a1","Tantargy":\#(subjectJSON),"Datum":"2026-11-20T08:00:00Z","IgazolasAllapota":"Igazolando"}]"#)
        new.messageList = try inbox("[\(inboxJSON(9, subject: "Fogadóóra"))]")
        let all = news(old, new, at: now, surprise: false)
        #expect(all == [
            // the subject in the title, the day (and lesson) in the text
            .init(id: "homework", title: "Új házi feladat: Matematika", lines: ["Határidő: szerda, nov. 25."], target: "h1"),
            .init(id: "tests", title: "Új számonkérés: Matematika", lines: ["Törtek", "Csütörtök, nov. 26."], target: "t1"),
            .init(id: "absences", title: "Új hiányzás: Matematika", lines: ["Nov. 20. · igazolandó"]),
            .init(id: "messages", title: "Új üzenet: Varga Szabolcs", lines: ["Fogadóóra"], target: "p9"),
        ])
        for (key, id) in [("notifyHomework", "homework"), ("notifyAbsences", "absences"), ("notifyMessages", "messages")] {
            let some = news(old, new, at: now, surprise: false, off: [key])
            #expect(!some.map(\.id).contains(id))
        }
        #expect(news(new, new, at: now, surprise: false).isEmpty, "nothing new, nothing sent")
    }

    @Test("no duplicate or past timetable notifications")
    func substitutionRules() {
        let day = budapest(2026, 11, 23)
        var old = base()
        old.lessons = [lesson("a", day: day, from: 480), lesson("p", day: budapest(2026, 11, 20), from: 480)]
        var new = base()
        new.lessons = [lesson("a", day: day, from: 480, cancelled: true, substitute: "X Y"),
                       lesson("p", day: budapest(2026, 11, 20), from: 480, substitute: "X Y")]
        let a = news(old, new, at: now, surprise: false)
        #expect(a.map(\.id) == ["cancelled"])
    }

    @Test("no timetable before (first sync with lessons): no lesson alerts")
    func noLessonBaseline() {
        var new = base()
        new.lessons = [lesson("a", day: budapest(2026, 11, 23), from: 480, cancelled: true)]
        #expect(news(base(), new, at: now, surprise: false).isEmpty)
    }

    // the texts, on Monday 18 January 2027
    let monday = budapest(2027, 1, 18)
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
        news(old, new, at: monday.addingTimeInterval(7 * 3600))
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
}
