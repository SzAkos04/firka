import SwiftUI
import Testing
import UIKit
@testable import Firka

@Suite("Search")
@MainActor struct SearchTests {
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

    @Test("a subject the timetable calls shorter: its lessons are found by either name, their room said as one")
    func searchShortName() {
        var l = lesson("l", day: monday.adding(days: 1), from: 480, number: 1, subject: "digitális 2")
        l.subject?.id = "s-digitális kultúra 2"
        l.room = "8"
        let items = index(lessons: [l], grades: [g("g1", 5, 100, subject: "digitális kultúra 2")])
        for query in ["digitális kultúra", "digitális 2"] {
            let found = SearchLogic.search(query, in: items, now: now)
            #expect(found.contains { $0.kind == .lesson } && found.contains { $0.kind == .subject }, "\(query)")
        }
        #expect(items.first { $0.kind == .lesson }?.subtitle.contains("8-as terem") == true)
    }

    @Test("an id shared by unrelated subjects: a lesson is found by its own subject's name only",
          arguments: [(true, "EA"), (false, " ")])
    func searchSharedID(university: Bool, id: String) {
        var data = Snapshot()
        data.university = university
        let lessons = ["analízis", "fizika"].enumerated().map { i, name in
            var l = lesson("\(i)", day: monday.adding(days: 1), from: 480 + 60 * i, number: i + 1, subject: name)
            l.subject?.id = id
            return l
        }
        let items = index(lessons: lessons, data: data)
        #expect(SearchLogic.search("analízis", in: items, now: now).first { $0.kind == .lesson }?.items.map(\.title) == ["Analízis"])
    }

    @Test("search privacy: an unrevealed grade or a hidden lesson isn't there, nor a subject only they have")
    func searchPrivacy() {
        let hid = lesson("h", day: monday.adding(days: 1), from: 800, number: 7, subject: "hittan")
        var s = Snapshot()
        s.grades = [g("g1", 5, 100), g("g9", 1, 100, subject: "ének", topic: "Népdal")]  // g9 is still a surprise
        // the store hands only visible grades: the snapshot's own list is not to be searched
        let items = index(lessons: [hid], grades: [g("g1", 5, 100)], hidden: ["h"], data: s)
        #expect(SearchLogic.search("ének", in: items, now: now).isEmpty, "a hidden grade's subject")
        #expect(SearchLogic.search("népdal", in: items, now: now).isEmpty, "a hidden grade's topic")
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
        guard case .lesson(let l) = try room.items.at(0).target else { Issue.record("no lesson"); return }
        #expect(l.id == "c", "the 4th tomorrow, not today's finished 2nd or tomorrow's cancelled 1st")
        #expect("128".roomName == "128-as terem" && "305".roomName == "305-ös terem" && "Tornaterem".roomName == "Tornaterem")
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

    @Test("AUD-011 search finds each kind by its own word, a changed lesson by its state; both count less than a name")
    func searchByKind() throws {
        let monday = budapest(2026, 12, 14)
        let now = budapest(2026, 12, 14, 10)
        let math = Subject(id: "m", raw: "matematika"), lit = Subject(id: "i", raw: "irodalom")
        func grade(_ id: String, _ s: Subject) -> Grade {
            Grade(id: id, date: monday, recorded: monday, subject: s, kind: .midYear, value: .grade, number: 5, weight: 100, topic: "Törtek", teacher: "Kovács Anna")
        }
        var s = Snapshot()
        s.tests = [AnnouncedTest(id: "1", date: monday.adding(days: 1), announced: monday, subject: math)]
        s.homework = [Homework(id: "1", subject: lit, html: "42. oldal", given: monday, due: monday.adding(days: 1))]
        s.messageList = [Message(id: "p1", title: "Kirándulás", author: "Varga Szabolcs", date: monday, html: "Hétfőn indulunk")]
        let lessons = [lesson("off", day: monday, from: 660, subject: "fizika", cancelled: true),
                       lesson("sub", day: monday, from: 720, subject: "biológia", substitute: "Fekete Lili"), lesson("on", day: monday, from: 780, subject: "kémia")]
        func index() -> [SearchItem] {
            SearchLogic.index(s, visibleGrades: [grade("1", math), grade("2", lit)], lessons: lessons, verified: weeks(lessons), isHidden: { _ in false }, now: now)
        }
        func found(_ q: String) -> Set<String> {
            Set(SearchLogic.search(q, in: index(), now: now).flatMap { g in g.items.map { "\(g.kind) \(($0.id.split(separator: "|").first ?? "").dropFirst(2))" } })
        }
        for q in ["jegy", "jegyek", "Jegy "] { #expect(found(q) == ["grade 1", "grade 2"], "\(q): \(found(q))") }
        for q in ["számonkérés", "szamonkeresek"] { #expect(found(q) == ["test 1"], "\(q): \(found(q))") }
        for q in ["házi", "házi feladat", "házi feladatok"] { #expect(found(q) == ["homework 1"], "\(q): \(found(q))") }
        for q in ["üzenet", "üzenetek"] { #expect(found(q) == ["message p1"], "\(q): \(found(q))") }
        for q in ["elmarad", "elmaradt"] { #expect(found(q) == ["lesson off"], "\(q): \(found(q))") }
        #expect(found("helyettesítés") == ["lesson sub"], "\(found("helyettesítés"))")
        #expect(found("matek jegy") == ["grade 1"], "\(found("matek jegy"))")
        #expect(found("kémia elmarad").isEmpty, "that one is held")
        #expect(found("je").isEmpty && found("ü").isEmpty, "two letters aren't a kind yet: \(found("je")), \(found("ü"))")
        // a name with the same word first
        s.messageList.append(Message(id: "p2", title: "Jegyek lezárása", author: "Igazgatóság", date: monday.adding(days: -30), html: ""))
        #expect(SearchLogic.search("jegy", in: index(), now: now).map(\.kind) == [.message, .grade])
    }

    @Test("a key's score: the whole key, its start, a word's start, inside it; the same as splitting every key into words")
    func scoreMatchesSplitting() {
        func split(_ term: String, _ k: String) -> Double {
            if k == term { return 100 }
            if k.hasPrefix(term) { return 80 }
            if k.split(whereSeparator: { " ,.·()-–/".contains($0) }).contains(where: { $0.hasPrefix(term) }) || (" " + k).contains(" " + term) { return 55 }
            return term.count >= 3 && k.contains(term) ? 25 : 0
        }
        // every key of up to five of these, against every term of up to three
        let letters = ["a", "b", " ", ".", "-"]
        func words(_ n: Int) -> [String] { n == 0 ? [""] : words(n - 1).flatMap { w in letters.map { w + $0 } } }
        let terms = (1...3).flatMap(words), wrong = (0...5).flatMap(words).first { k in terms.contains { SearchLogic.score($0, [k]) != split($0, k) } }
        #expect(wrong == nil)
        #expect(SearchLogic.score("ab", ["xab", "x ab", "ab x"]) == 80, "the best of its keys")
        // the quick look at the bytes first never says no to what is there
        let texts = ["Történelem", "Mozgóképkultúra és médiaismeret", "e\u{301}cole", "ŐŰ", "Straße", "👨‍👩‍👧 család", "\r\nsor", "", "5.b – terem"].map(SearchLogic.fold)
        for k in texts { for t in (texts + ["t", "e", "o", "ss", "👩", "\n", "\u{301}", "5."]) where !t.isEmpty && k.contains(t) { #expect(SearchLogic.mayHold(k, t), "\(t) in \(k)") } }
        // the same letters in other bytes
        let (one, other) = (SearchLogic.fold("한글"), SearchLogic.fold("한글".decomposedStringWithCanonicalMapping))
        #expect(SearchLogic.score(one, [other]) == 100 && SearchLogic.score(other, [one]) == 100 && SearchLogic.score(";", ["\u{37E}"]) == 100)
        #expect(!SearchLogic.mayHold("tortenelem", "matek") && !SearchLogic.mayHold("", "a"))
    }
}

extension Global {
    /// The search over the store and the shared renames.
    @MainActor @Suite("Search: its screen, the store, renamed teachers", .serialized)
    final class SearchScreenTests {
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

        @Test("the known lessons follow every change of the timetable, one of the same size too")
        func knownLessonsFollowTheTimetable() {
            let store = AppStore()
            var a = lesson("1", day: Date().startOfWeek, from: 480)
            store.data.lessons = [a]
            #expect(store.knownLessons == [a] && store.knownLessons == [a])
            a.room = "214"
            store.data.lessons = [a]
            #expect(store.knownLessons == [a])
            store.data = Snapshot()
            #expect(store.knownLessons.isEmpty)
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

        @Test("AUD-017 scrolling the search's results puts the keyboard away")
        func searchScrollsTheKeyboardAway() async throws {
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: NavigationStack { SearchView() }.environment(AppStore()))
            window.isHidden = false
            defer { window.isHidden = true }
            func list(_ v: UIView) -> UICollectionView? { v as? UICollectionView ?? v.subviews.firstHit(list) }
            await until(2) { list(window) != nil }
            // left to itself the searchable list has .none; UI tests can't see it, they type without a keyboard on screen
            #expect(try #require(list(window)).keyboardDismissMode == .onDragWithAccessory)
        }
    }
}
