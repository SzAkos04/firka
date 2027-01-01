import Foundation
import Testing
@testable import Firka

/// Changes of what is already known, worded and decided as the server does (server/push/changes.test.mjs
/// has the same cases): a room, a lesson's time, a test, a homework's deadline.
@Suite("Notifications: changes of known items")
struct NotifierChangeTests {
    let now = budapest(2026, 11, 26, 10)  // a Thursday; the synced weeks start on 23 and 30 November
    let tue = budapest(2026, 12, 1), wed = budapest(2026, 12, 2)

    func snapshot(_ lessons: [Lesson] = [], tests: [AnnouncedTest] = [], homework: [Homework] = [], weeks: [Date]? = nil) -> Snapshot {
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.lessons = [math(budapest(2026, 11, 27), 12 * 60, id: "w1", subject: "ének"), math(budapest(2026, 12, 4), 12 * 60, id: "w2", subject: "ének")] + lessons
        s.tests = tests
        s.homework = homework
        s.messageSources = ["n", "f", "p"]
        s.updated = now
        s.syncedWeeks = Set(weeks ?? [budapest(2026, 11, 23), budapest(2026, 11, 30)])
        return s
    }
    func math(_ day: Date, _ from: Int = 8 * 60 + 55, id: String = "m", room: String? = nil, number: Int? = nil, subject: String = "matematika",
              cancelled: Bool = false, substitute: String? = nil) -> Lesson {
        var l = lesson(id, day: day, from: from, number: number, subject: subject, cancelled: cancelled, substitute: substitute)
        l.room = room
        return l
    }
    func changes(_ old: Snapshot, _ new: Snapshot, off: Set<String> = [], hidden: (Lesson) -> Bool = { _ in false }) -> [Notifier.Alert] {
        news(old, new, at: now, off: off, hidden: hidden)
    }
    /// Syncs one after the other, as the background refresh saves them; what each announced.
    func sequence(_ snapshots: [Snapshot]) -> [[Notifier.Alert]] {
        var last = snapshots[0]
        return snapshots.dropFirst().map { next in
            var next = next
            next.keepBaseline(from: last)
            defer { last = next }
            return changes(last, next)
        }
    }
    func said(_ a: [Notifier.Alert]) -> [String] { a.map { ([$0.title] + $0.lines).joined(separator: "\n") } }
    func links(_ a: [Notifier.Alert]) -> [String?] { a.map { Notifier.link($0)?.absoluteString } }

    @Test("#215 another room for a known lesson; spaces, case and a missing room are no change")
    func roomChange() throws {
        let m = { (room: String?) in snapshot([math(tue, room: room, number: 2)]) }
        let out = sequence([m("112a"), m(" 112A "), m(nil), m("112a"), m("204"), m("204"), m(""), m("301")])
        #expect(out.map(said) == [[], [], [], ["Teremváltozás: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n112a → 204"], [], [],
                                  ["Teremváltozás: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n204 → 301"]])
        #expect(try links(out.at(3)) == ["firka://timetable/2026-12-01"])
        #expect(sequence([m(nil), m("112")]).map(said) == [[]], "a room first learnt is no change")
    }

    @Test("#252 a room of only dashes or spaces is no room: never said nor compared, a last known one neither", arguments: ["-", "–", " - ", "— —"])
    func roomOfDashes(none: String) {
        let m = { (room: String?) in snapshot([math(tue, room: room, number: 2)]) }
        #expect(sequence([m("112"), m(none), m("204")]).map(said) == [[], ["Teremváltozás: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204"]], "the last known room stays")
        #expect(sequence([m(none), m("112")]).map(said) == [[]], "a last known one")
        let sub = { (room: String?) in math(tue, room: room, number: 2, substitute: "Kiss Anna") }
        let replaced = ["Helyettesítés: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Kiss Anna"]
        #expect(said(changes(m(none), snapshot([sub(none)]))) == replaced)
        #expect(said(changes(m(none), snapshot([math(tue, 590, room: none)]))) == ["Áthelyezett óra: Matematika\nKedd, dec. 1., 8:55 → 9:50"])
        #expect(said(changes(m(nil), snapshot([sub(none), sub(nil)]))) == replaced, "listed with dashes and without a room: one lesson, no conflict")
    }

    @Test("another week's change carries its date, this week's doesn't; a weekly one is still told once")
    func otherWeekDated() {
        let fri = budapest(2026, 11, 27), next = budapest(2026, 12, 4)
        let m = { (day: Date, room: String, id: String) in math(day, id: id, room: room, number: 2) }
        let both = { (room: String) in snapshot([m(fri, room, "a"), m(next, room, "b")]) }
        #expect(said(changes(both("112"), both("204"))) == ["Teremváltozás: Matematika\nPéntek, 2. óra · 8:55–9:40\n112 → 204"])
        #expect(said(changes(snapshot([m(next, "112", "b")]), snapshot([m(next, "204", "b")])))
                == ["Teremváltozás: Matematika\nPéntek, dec. 4., 2. óra · 8:55–9:40\n112 → 204"])
        let two = { (room: String) in snapshot([m(tue, room, "a"), math(tue, 590, id: "c", room: room, number: 3)]) }
        #expect(changes(two("112"), two("204")).flatMap(\.lines) == ["Matematika · kedd, dec. 1. 8:55: 112 → 204", "Matematika · kedd, dec. 1. 9:50: 112 → 204"])
    }

    @Test("#215 one alert per lesson; hidden, finished and switched-off ones are silent")
    func roomChangeWithOthers() {
        let before = snapshot([math(tue, room: "112", number: 2)])
        #expect(said(changes(before, snapshot([math(tue, room: "204", number: 2, cancelled: true)]))) == ["Elmarad: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40"])
        #expect(said(changes(before, snapshot([math(tue, room: "204", number: 2, substitute: "Kiss Anna")])))
                == ["Helyettesítés: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Kiss Anna\nTerem: 112 → 204"])
        let after = snapshot([math(tue, room: "204", number: 2)])
        #expect(changes(before, after, off: ["notifyLessons"]).isEmpty && changes(before, after, hidden: { $0.id == "m" }).isEmpty)
        let today = budapest(2026, 11, 26)
        #expect(changes(snapshot([math(today, 8 * 60, room: "1")]), snapshot([math(today, 8 * 60, room: "2")])).isEmpty, "over at 8:45")
        // several on a day are one alert; the same change a week later is told once
        let week = { (room: String) in
            snapshot([budapest(2026, 11, 27), budapest(2026, 12, 4)].flatMap { [math($0, 8 * 60, id: "p", room: room, subject: "fizika"), math($0, 9 * 60, id: "q", room: room)] })
        }
        #expect(said(changes(week("1"), week("2"))) == ["2 teremváltozás\nFizika · péntek 8:00: 1 → 2\nMatematika · péntek 9:00: 1 → 2"])
    }

    @Test("#216 the same lesson at another time, with its room and substitute")
    func moved() {
        let f = { (day: Date, from: Int, room: String?, sub: String?) in math(day, from, id: "f", room: room, subject: "fizika", substitute: sub) }
        let old = snapshot([f(tue, 590, "204", nil)])
        let cases: [(Lesson, String, String)] = [
            (f(tue, 700, "204", nil), "Áthelyezett óra: Fizika\nKedd, dec. 1., 9:50 → 11:40\nTerem: 204", "firka://timetable/2026-12-01"),
            (f(wed, 700, "204", nil), "Áthelyezett óra: Fizika\nKedd, dec. 1., 9:50 → szerda, dec. 2., 11:40\nTerem: 204", "firka://timetable/2026-12-02"),
            (f(wed, 700, "301", "Kiss Anna"), "Áthelyezett óra: Fizika\nKedd, dec. 1., 9:50 → szerda, dec. 2., 11:40\nTerem: 204 → 301\nHelyettesít: Kiss Anna", "firka://timetable/2026-12-02"),
            (math(wed, 700, id: "f", subject: "fizika", cancelled: true), "Elmarad: Fizika\nSzerda, dec. 2. · 11:40–12:25", "firka://timetable/2026-12-02"),
        ]
        for (l, text, link) in cases {
            let a = changes(old, snapshot([l]))
            #expect(said(a) == [text] && links(a) == [link])
        }
        let fri = snapshot([f(budapest(2026, 11, 27), 590, "204", nil)])
        #expect(said(changes(fri, snapshot([f(wed, 700, "204", nil)]))) == ["Áthelyezett óra: Fizika\nPéntek, nov. 27., 9:50 → szerda, dec. 2., 11:40\nTerem: 204"])
    }

    @Test("#216 no move is guessed")
    func notMoved() {
        let x = { (id: String, day: Date, subject: String) in math(day, 540, id: id, subject: subject) }
        let thu = budapest(2026, 12, 3), fri = budapest(2026, 11, 27)
        #expect(changes(snapshot([x("x", tue, "matematika")]), snapshot([x("y", wed, "matematika")])).isEmpty, "another id")
        #expect(changes(snapshot([x("x", tue, "matematika")]), snapshot([x("x", wed, "fizika")])).isEmpty, "the id reused")
        #expect(changes(snapshot([x("x", tue, "matematika"), x("x", wed, "matematika")]), snapshot([x("x", thu, "matematika"), x("x", wed, "matematika")])).isEmpty, "an id on several days")
        let onlyNext = [budapest(2026, 11, 30)], onlyThis = [budapest(2026, 11, 23)]
        #expect(changes(snapshot([x("x", fri, "matematika")]), snapshot([x("x", fri, "matematika"), x("x", wed, "matematika")], weeks: onlyNext)).isEmpty, "its old week failed")
        var unknown = snapshot([x("x", fri, "matematika")], weeks: onlyThis)
        unknown.lessons.removeAll { $0.start >= budapest(2026, 11, 30) }
        #expect(changes(unknown, snapshot([x("x", wed, "matematika")])).isEmpty, "its new week wasn't known")
        #expect(changes(snapshot([x("x", tue, "matematika")]), snapshot([x("x", wed, "matematika")]), hidden: { $0.id == "x" && $0.start < budapest(2026, 12, 2) }).isEmpty, "hidden where it was")
        var uni = snapshot([x("x", tue, "matematika")]), uniNew = snapshot([x("x", wed, "matematika")])
        (uni.university, uniNew.university) = (true, true)
        #expect(changes(uni, uniNew).isEmpty, "Neptun's ids aren't known to stay")
    }

    @Test("a lesson KRÉTA gives a new id once it's logged is the same one: only what changed on it is news")
    func newIdWhenLogged() {
        let m = { (id: String, sub: String?) in math(tue, id: id, number: 2, substitute: sub) }
        let off = { (id: String) in math(tue, id: id, number: 2, cancelled: true) }
        let cancelled = "Elmarad: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40", replaced = { (who: String) in "Helyettesítés: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: \(who)" }
        #expect(said(changes(snapshot([m("plan", "Kiss Anna")]), snapshot([m("log", "Kiss Anna")]))) == [], "already announced")
        #expect(said(changes(snapshot([off("plan")]), snapshot([off("log")]))) == [], "a cancelled one too")
        #expect(said(changes(snapshot([m("plan", "Kiss Anna")]), snapshot([m("log", "Nagy Béla")]))) == [replaced("Nagy Béla")])
        #expect(said(changes(snapshot([m("plan", nil)]), snapshot([off("log")]))) == [cancelled], "newly cancelled")
        let rooms = { (id: String, room: String) in snapshot([math(tue, id: id, room: room, number: 2)]) }
        #expect(said(changes(rooms("plan", "112"), rooms("log", "204"))) == ["Teremváltozás: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204"])
    }

    @Test("a new id is matched to no lesson when more than one could be it")
    func newIdAmbiguous() {
        let off = { (id: String) in math(tue, id: id, number: 2, cancelled: true) }, on = { (id: String) in math(tue, id: id, number: 2) }
        let cancelled = ["Elmarad: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40"]
        #expect(said(changes(snapshot([off("a"), off("b")]), snapshot([off("c")]))) == cancelled, "two groups known")
        #expect(said(changes(snapshot([off("a")]), snapshot([off("c"), on("d")]))) == cancelled, "two groups now")
        #expect(said(changes(snapshot([off("a")]), snapshot([off("a"), off("c")]))) == cancelled, "the known one is still there")
        #expect(said(changes(snapshot([off("a")]), snapshot([math(tue, id: "a", number: 2, subject: "fizika"), off("c")]))) == cancelled, "its id is still there")
        #expect(said(changes(snapshot([math(tue, id: "a", number: 2, subject: "fizika", cancelled: true)]), snapshot([off("c")]))) == cancelled, "another subject")
        var old = snapshot([off("a")]), new = snapshot([off("c")])
        (old.university, new.university) = (true, true)
        #expect(changes(old, new).count == 1, "Neptun's as before")
    }

    @Test("#214 #221 a lesson listed twice is one; two different ones under one id say nothing until they agree")
    func duplicateLessons() {
        let plain = snapshot([math(tue, number: 2)]), sub = { (who: String) in math(tue, number: 2, substitute: who) }
        #expect(said(changes(plain, snapshot([sub("Kiss Anna"), sub("Kiss Anna")]))) == ["Helyettesítés: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Kiss Anna"])
        let conflict = snapshot([sub("Kiss Anna"), sub("Nagy Béla")])
        let out = sequence([plain, conflict, conflict, snapshot([sub("Nagy Béla")]), snapshot([sub("Nagy Béla")])])
        #expect(out.map(said) == [[], [], ["Helyettesítés: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\nHelyettesít: Nagy Béla"], []])
    }

    func exam(_ day: Date, _ number: Int? = 2, topic: String? = "Törtek", mode: String? = "Írásbeli témazáró dolgozat") -> AnnouncedTest {
        AnnouncedTest(id: "t1", date: day, announced: now, subject: Subject(id: "s-matematika", raw: "matematika"), lessonNumber: number, topic: topic, mode: mode)
    }

    @Test("#217 a known test changed: one alert that opens it")
    func testChanged() {
        let thu = budapest(2026, 12, 3), old = snapshot(tests: [exam(tue)])
        let cases: [(Snapshot, String)] = [
            (snapshot([math(thu, number: 2)], tests: [exam(thu)]), "Módosult a dolgozat időpontja: Matematika\nDec. 1. → dec. 3.\n2. óra · 8:55–9:40"),
            (snapshot(tests: [exam(thu)]), "Módosult a dolgozat időpontja: Matematika\nDec. 1. → dec. 3.\n2. óra"),
            (snapshot([math(tue, 645, number: 4)], tests: [exam(tue, 4)]), "Módosult a dolgozat időpontja: Matematika\nKedd, dec. 1. · 2. óra → 4. óra\n10:45–11:30"),
            (snapshot(tests: [exam(tue, topic: "A reformkor")]), "Módosult a dolgozat: Matematika\nKedd, dec. 1., 2. óra\nÚj témakör: A reformkor"),
            (snapshot(tests: [exam(tue, mode: "Szóbeli felelet")]), "Módosult a felelet: Matematika\nKedd, dec. 1., 2. óra\nÚj típus: Szóbeli felelet"),
            (snapshot(tests: [exam(thu, topic: "A reformkor", mode: "Projektmunka")]),
             "Módosult a számonkérés időpontja: Matematika\nDec. 1. → dec. 3.\n2. óra\nÚj témakör: A reformkor\nÚj típus: Projektmunka"),
        ]
        for (new, text) in cases {
            let a = changes(old, new)
            #expect(said(a) == [text] && links(a) == ["firka://more/tests/t1"])
            #expect(changes(new, new).isEmpty)
        }
        #expect(changes(old, cases[0].0, off: ["notifyHomework"]).isEmpty)
    }

    @Test("#217 no made-up test change; one gone from the list isn't called cancelled")
    func testNotChanged() {
        let old = snapshot([math(tue, number: 2)], tests: [exam(tue)])
        #expect(changes(old, snapshot([math(tue, number: 3)], tests: [exam(tue)])).isEmpty, "the timetable alone")
        let gap = snapshot(tests: [exam(tue, nil, topic: nil, mode: " ")])
        #expect(sequence([old, gap, old]) == [[], []], "fields missing for a while")
        #expect(sequence([old, gap, snapshot(tests: [exam(tue, topic: "Más")])]).last.map(said)
                == ["Módosult a dolgozat: Matematika\nKedd, dec. 1., 2. óra\nÚj témakör: Más"], "compared with the last known one")
        #expect(changes(old, snapshot(tests: [exam(tue, topic: " törtek ")])).isEmpty)
        #expect(changes(old, snapshot(tests: [exam(budapest(2026, 11, 20))])).isEmpty, "into the past")
        #expect(changes(old, snapshot()).isEmpty, "gone")
        #expect(sequence([old, snapshot(), snapshot(tests: [exam(budapest(2026, 12, 3))])]).last.map(said)
                == ["Módosult a dolgozat időpontja: Matematika\nDec. 1. → dec. 3.\n2. óra"], "an empty answer in between hides no change")
    }

    @Test("#218 a homework's deadline moved: by Budapest's days, never the text")
    func deadline() {
        let h = { (due: Date, done: Bool?) in
            snapshot(homework: [Homework(id: "h1", subject: Subject(id: "s-magyar", raw: "magyar nyelv"), html: "titkos", given: now, due: due, done: done)])
        }
        let old = h(budapest(2026, 12, 4, 23, 59), nil)
        let later = changes(old, h(budapest(2026, 12, 7, 23, 59), nil))
        #expect(said(later) == ["Módosult a határidő: Magyar nyelv\nDec. 4. → dec. 7. (3 nappal később)"] && links(later) == ["firka://more/homework/h1"])
        #expect(said(changes(old, h(budapest(2026, 12, 3, 23, 59), nil))) == ["Módosult a határidő: Magyar nyelv\nDec. 4. → dec. 3. (1 nappal korábban)"])
        #expect(said(changes(old, h(budapest(2026, 12, 5), nil))) == ["Módosult a határidő: Magyar nyelv\nDec. 4. → dec. 5. (1 nappal később)"], "midnight is the next day")
        #expect(changes(old, h(budapest(2026, 12, 4, 8), nil)).isEmpty, "the same day")
        #expect(changes(old, h(budapest(2026, 11, 20), nil)).isEmpty, "into the past")
        #expect(changes(old, h(budapest(2026, 12, 7), true)).isEmpty, "done")
        #expect(changes(old, h(budapest(2026, 12, 7), nil), off: ["notifyHomework"]).isEmpty)
    }

    @Test("#222 a test alert never carries the time of a lesson its own number contradicts, nor that it is cancelled")
    func testNumberAgainstTheLink() {
        let thu = budapest(2026, 12, 3)
        func linked(_ day: Date, _ number: Int?, from: Int = 535, cancelled: Bool = false) -> Snapshot {
            var l = math(day, from, number: number, cancelled: cancelled)
            l.testID = "t1"
            return snapshot([l])
        }
        func said(_ from: AnnouncedTest?, _ to: AnnouncedTest, _ s: Snapshot) -> [String] {
            var old = s, new = s
            old.tests = from.map { [$0] } ?? []
            old.loadedKinds = ["tests", "homework", "absences"]
            new.tests = [to]
            return self.said(changes(old, new)).filter { !$0.hasPrefix("Elmarad") }.map { $0.split(separator: "\n").dropFirst().joined(separator: "\n") }
        }
        let tue2 = exam(tue), moved = "Kedd, dec. 1. · 2. óra → 4. óra"
        #expect(said(tue2, exam(tue, 4), linked(tue, 2)) == [moved])
        #expect(said(tue2, exam(tue, 4), linked(tue, 2, cancelled: true)) == [moved], "a stale cancelled lesson")
        #expect(said(tue2, exam(tue, 4), linked(tue, nil)) == [moved], "a linked lesson without a number")
        #expect(said(tue2, exam(tue, 4), linked(tue, 4, from: 645)) == [moved + "\n10:45–11:30"], "they agree")
        #expect(said(tue2, exam(thu), linked(thu, 4)) == ["Dec. 1. → dec. 3.\n2. óra"])
        #expect(said(tue2, exam(thu), linked(thu, 2)) == ["Dec. 1. → dec. 3.\n2. óra · 8:55–9:40"])
        #expect(said(tue2, exam(thu), linked(thu, 2, cancelled: true)) == ["Dec. 1. → dec. 3.\n2. óra · az óra elmarad"])
        #expect(said(tue2, exam(thu, 4), linked(thu, 2)) == ["Dec. 1. → dec. 3.\n4. óra"], "both")
        #expect(said(tue2, exam(thu, nil), linked(thu, 2)) == ["Dec. 1. → dec. 3.\n2. óra · 8:55–9:40"], "the number unknown")
        #expect(said(nil, exam(tue, 4), linked(tue, 2)) == ["Írásbeli témazáró dolgozat · Törtek\nKedd, dec. 1., 4. óra"], "a new test")
        #expect(said(exam(tue, 4), exam(tue, 4, topic: "Más"), linked(tue, 2)) == ["Kedd, dec. 1., 4. óra\nÚj témakör: Más"])
    }

    @Test("#225 no move while the id is ambiguous or blank; a genuine one stays")
    func ambiguousMove() {
        let m = { (from: Int, room: String) in math(tue, from, room: room) }, old = snapshot([m(535, "112")])
        let twice = [m(535, "112"), m(535, "113"), m(700, "112")]
        #expect(changes(old, snapshot(twice)).isEmpty && changes(old, snapshot(twice.reversed())).isEmpty, "the first occurrence is still there")
        #expect(changes(snapshot(twice), old).isEmpty && changes(snapshot(twice), snapshot([m(800, "112")])).isEmpty, "conflicting before")
        #expect(sequence([old, snapshot(twice), old]).map(said) == [[], []])
        let moved = ["Áthelyezett óra: Matematika\nKedd, dec. 1., 8:55 → 11:40\nTerem: 112"]
        #expect(sequence([old, snapshot([m(535, "112"), m(535, "113")]), snapshot([m(700, "112")])]).last.map(said) == moved, "against the last usable answer")
        #expect(said(changes(old, snapshot([m(700, "112"), m(700, "112")]))) == moved, "an exact repeat is one lesson")
        for id in ["", "  "] {
            let b = { (from: Int, room: String, off: Bool) in snapshot([math(tue, from, id: id, room: room, cancelled: off)]) }
            #expect(changes(b(535, "112", false), b(700, "112", false)).isEmpty, "a blank id: no move")
            #expect(changes(b(535, "112", false), b(535, "204", false)).isEmpty, "nor a room change")
            #expect(changes(b(535, "112", true), b(535, "112", true)).isEmpty, "nor the same cancellation again and again")
        }
        let s = snapshot(twice)
        #expect(s.lessons.count == 5, "the timetable shows what KRÉTA sent")
        let blank = { (day: Date) in
            var l = math(day, 540)
            l.subject = Subject(id: "", raw: "matematika")
            return snapshot([l])
        }
        #expect(changes(blank(tue), blank(wed)).isEmpty, "a blank subject id proves no move")
    }

    @Test("#226 a room belongs to its subject")
    func roomOfAnotherSubject() {
        let m = { (room: String?) in snapshot([math(tue, room: room, number: 2)]) }
        let p = { (room: String?) in snapshot([math(tue, room: room, number: 2, subject: "fizika")]) }
        func none(_ room: String?) -> Snapshot {
            var l = math(tue, room: room, number: 2)
            l.subject = nil
            return snapshot([l])
        }
        let phys = "Teremváltozás: Fizika\nKedd, dec. 1., 2. óra · 8:55–9:40\n204 → 301", maths = "Teremváltozás: Matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204"
        #expect(sequence([m("112"), p("204"), p("301")]).map(said) == [[], [phys]])
        #expect(sequence([m("112"), p(nil), p("204")]).map(said) == [[], []], "its room later")
        #expect(sequence([m("112"), none("204"), m("204")]).map(said) == [[], [maths]], "the subject missing for a while")
        #expect(sequence([m("112"), none("204"), p("204")]).map(said) == [[], []])
        #expect(sequence([none("112"), none("204")]).map(said) == [[maths]], "no subject ever")
        var renamed = m("204")
        renamed.lessons[2].subject?.raw = "emelt matematika"
        #expect(said(changes(m("112"), renamed)) == ["Teremváltozás: Emelt matematika\nKedd, dec. 1., 2. óra · 8:55–9:40\n112 → 204"])
        let sub = snapshot([math(tue, room: "204", number: 2, subject: "fizika", substitute: "Kiss Anna")])
        #expect(said(changes(m("112"), sub)) == ["Helyettesítés: Fizika\nKedd, dec. 1., 2. óra · 8:55–9:40 · 204\nHelyettesít: Kiss Anna"])
    }

    @Test("#226a without a subject id a room is its source name's")
    func roomWithoutASubject() {
        func n(_ name: String?, _ room: String?) -> Snapshot {
            var l = math(tue, room: room, number: 2)
            (l.subject, l.name) = (nil, name)
            return snapshot([l])
        }
        let m = { (room: String) in snapshot([math(tue, room: room, number: 2)]) }
        let change = { (rooms: String) in ["Kedd, dec. 1., 2. óra · 8:55–9:40\n" + rooms] }
        func said(_ s: [Snapshot]) -> [[String]] { sequence(s).map { $0.map { $0.lines.joined(separator: "\n") } } }
        #expect(said([n("matematika", "112"), n("fizika", "204"), n("fizika", "301")]) == [[], change("204 → 301")], "different names")
        #expect(said([n("matematika", "112"), n("fizika", nil), n("fizika", "204")]) == [[], []], "its room later")
        #expect(said([n("matematika", "112"), n("matematika", "204"), n("matematika", "204")]) == [change("112 → 204"), []])
        #expect(said([n("emelt matematika", "112"), n(" Emelt  Matematika ", "204")]) == [change("112 → 204")], "spaces and case")
        #expect(said([n(nil, "112"), n(" ", "204")]) == [[]], "no name either time")
        #expect(said([n("matematika", "112"), n(nil, "204"), n("matematika", "204")]) == [[], change("112 → 204")], "the name missing for a while")
        #expect(said([n("matematika", "112"), n(nil, "204"), n("fizika", "204")]) == [[], []])
        #expect(said([m("112"), n("fizika", "204"), m("204")]) == [[], change("112 → 204")], "the subject missing under another name, then back")
        #expect(said([n("matematika", "112"), m("204"), m("301")]) == [[], change("204 → 301")], "the id first learnt")
        // a blank id is no id, whatever the subject is called
        func blank(_ raw: String, _ room: String) -> Snapshot {
            var l = math(tue, room: room, number: 2)
            l.subject = Subject(id: " ", raw: raw)
            return snapshot([l])
        }
        #expect(said([blank("matematika", "112"), blank("fizika", "204")]) == [[]])
    }

    @Test("#226b the entry's type, shown when KRÉTA gives no name, is no name to know a lesson by")
    func genericTypeIsNoName() throws {
        /// As KRÉTA sends it, through the app's mapping: Tuesday 8:55.
        func kreta(_ room: String?, name: String?, subject: String? = nil) throws -> Snapshot {
            let json = { (s: String?) in s.map { "\"\($0)\"" } ?? "null" }
            let o: Ora = try decode(#"{"Uid":"m","Datum":"2026-11-30T23:00:00Z","KezdetIdopont":"2026-12-01T07:55:00Z","VegIdopont":"2026-12-01T08:40:00Z","Oraszam":2,"Nev":\#(json(name)),"TeremNeve":\#(json(room)),"Tantargy":\#(subject.map { #"{"Uid":"\#($0)","Nev":"\#($0)"}"# } ?? "null"),"Tipus":{"Uid":"1,TanitasiOra","Nev":"TanitasiOra","Leiras":"Tanítási óra"}}"#)
            return snapshot([Lesson(kreta: o)])
        }
        func said(_ s: [Snapshot]) -> [[String]] { sequence(s).map(self.said) }
        let change = { (title: String, rooms: String) in ["Teremváltozás: \(title)\nKedd, dec. 1., 2. óra · 8:55–9:40\n\(rooms)"] }
        #expect(try said([kreta("112", name: nil), kreta("204", name: nil)]) == [[]], "A: nothing says it's the same lesson")
        #expect(try said([kreta("112", name: "matematika"), kreta("204", name: nil), kreta("204", name: "matematika"), kreta("204", name: "matematika")])
                == [[], change("Matematika", "112 → 204"), []], "B: the name missing for a while hides no change")
        #expect(try said([kreta("112", name: "matematika"), kreta("204", name: nil), kreta("204", name: nil), kreta("204", name: "matematika")]).last
                == change("Matematika", "112 → 204"), "however long")
        #expect(try said([kreta("112", name: "matematika"), kreta("204", name: nil), kreta("204", name: "fizika")]) == [[], []])
        #expect(try said([kreta("112", name: "Tanítási óra"), kreta("204", name: "Tanítási óra")]) == [change("Tanítási óra", "112 → 204")], "a real name, whatever its words")
        #expect(try said([kreta("112", name: "x", subject: "mat"), kreta("204", name: nil, subject: "mat")]) == [change("Mat", "112 → 204")], "a subject id decides")
        // still what's shown, and still so from the cache; an older cache file has no such mark
        let shown = try kreta("112", name: nil)
        #expect(shown.lessons.last?.title == "Tanítási óra")
        let loaded = try reloaded(shown)
        #expect(loaded.lessons == shown.lessons)
        #expect(try said([loaded, kreta("204", name: nil)]) == [[]])
        let older = try reloaded(shown) { json in
            json["lessons"] = (json["lessons"] as? [[String: Any]])?.map { $0.filter { $0.key != "nameIsType" } }
        }
        #expect(older.lessons.last?.title == "Tanítási óra")
        #expect(try said([older, kreta("204", name: nil), kreta("204", name: "matematika")]) == [[], []], "nothing made up after the update")
    }

    @Test("#227 a weekly change is told once only when it says the same")
    func weeklyChanges() {
        let days = [budapest(2026, 11, 27), budapest(2026, 12, 4)]
        func at(_ from: Int, _ rooms: [String?] = ["112", "112"], _ subs: [String?] = [nil, nil]) -> Snapshot {
            snapshot(days.indices.map { math(days[$0], from, id: "p", room: rooms[$0], substitute: subs[$0]) })
        }
        let a = changes(at(480, ["112", "303"]), at(600, ["112", "303"], ["Kiss Anna", "Nagy Béla"]))
        #expect(said(a) == ["Áthelyezett óra: Matematika\nPéntek, 8:00 → 10:00\nTerem: 112\nHelyettesít: Kiss Anna",
                            "Áthelyezett óra: Matematika\nPéntek, dec. 4., 8:00 → 10:00\nTerem: 303\nHelyettesít: Nagy Béla"])
        #expect(links(a) == ["firka://timetable/2026-11-27", "firka://timetable/2026-12-04"])
        #expect(changes(at(480, [nil, nil]), at(600, ["1", "2"])).count == 2)
        #expect(said(changes(at(480), at(600))) == ["Áthelyezett óra: Matematika\nPéntek, 8:00 → 10:00\nTerem: 112"], "the same change: once")
    }

    @Test("#229 a lesson listed with two different tests, or as two different ones, proves no test's time")
    func conflictingLinks() {
        func two(_ link: String?, cancelled: Bool = false) -> Lesson {
            var l = math(tue, id: "l2", number: 2, cancelled: cancelled)
            l.testID = link
            return l
        }
        let three = math(tue, 590, id: "l3", number: 3), exact = "Kedd, dec. 1., 2. óra · 8:55–9:40"
        func words(_ lessons: [Lesson]) -> String? {
            var old = snapshot(lessons), new = old
            old.loadedKinds = ["tests"]
            new.tests = [exam(tue, nil)]
            old.tests = []
            return changes(old, new).first { $0.id == "tests" }?.lines.last
        }
        #expect(words([two("t1"), two("Y"), three]) == "Kedd, dec. 1." && words([two("Y"), two("t1"), three]) == "Kedd, dec. 1.")
        #expect(words([two("t1"), two("t1"), three]) == exact && words([two("t1"), three]) == exact)
        #expect(words([two("t1"), two(nil), three]) == exact && words([two(nil), two("t1"), three]) == exact)
        #expect(words([two(nil), two(nil), three]) == "Kedd, dec. 1." && words([two("t1"), two("Y")]) == exact, "the subject's only lesson")
        #expect(words([two("t1", cancelled: true), two("t1"), three]) == "Kedd, dec. 1." && words([two("t1"), two("t1", cancelled: true), three]) == "Kedd, dec. 1.")
    }

    @Test("a cache file from before the kept baseline loads, and nothing in it is news")
    func olderCache() throws {
        let s = snapshot([math(tue, room: "112")], tests: [exam(tue)])
        let loaded = try reloaded(s) { $0["baseline"] = nil }
        #expect(changes(loaded, s).isEmpty)
    }
}
