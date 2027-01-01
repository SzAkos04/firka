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

    @Test("a greeting too long for the bar gives way to the short one, never to one cut off", arguments: AppTheme.allCases)
    func greetingFits(theme: AppTheme) {
        func said(_ name: String, _ hour: Int, _ width: CGFloat) -> String {
            HomeLogic.greeting(name: "Kovács " + name, hour: hour) { theme.style.largeTitleFits($0, .large, in: width) }
        }
        #expect(said("Anna", 7, 375) == "Jó reggelt, Anna!" && said("Alexandra", 7, 375) == "Szia, Alexandra!" && said("Alexandra", 7, 440) == "Jó reggelt, Alexandra!")
        for name in ["Levente", "Dominik", "Boglárka", "Krisztián", "Alexandra", "Zsuzsanna"] {
            for (hour, width) in [(7, 375.0), (20, 375), (7, 393), (20, 402)] {
                #expect(theme.style.largeTitleFits(said(name, hour, width), .large, in: width), "\(theme) \(name) \(hour) \(width)")
            }
        }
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
        #expect(ListState.staleNote(failed: true, isEmpty: false, what: "jegyek") == "Nem sikerült frissíteni. A korábban letöltött jegyek láthatók.")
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

    // MARK: Home: the card, the day's summary, its changes, the finished lessons (Monday 14 December 2026)

    static let dayStarts = [480, 535, 590, 645, 700, 755, 810]  // 8:00, 8:55, 9:50, 10:45, 11:40, 12:35, 13:30 (45 minutes)
    static let daySubjects = ["testnevelés", "matematika", "magyar nyelv és irodalom", "történelem", "angol nyelv", "fizika", "informatika"]
    /// The school day, numbered 1–7; `cancel` and `sub` by lesson number.
    func schoolDay(_ day: Date = budapest(2026, 12, 14), cancel: Set<Int> = [], sub: [Int: String] = [:], numbered: Bool = true) -> [Lesson] {
        (1...7).map { n in lesson("d\(n)", day: day, from: Self.dayStarts[n - 1], number: numbered ? n : nil, subject: Self.daySubjects[n - 1],
                                  cancelled: cancel.contains(n), substitute: sub[n]) }
    }
    func at(_ h: Int, _ m: Int, _ d: Int = 14) -> Date { budapest(2026, 12, d, h, m) }

    @Test("the card: before school, in a lesson with the next one, the last one, a break, a free period, the next day")
    func homeCard() {
        let day = schoolDay()
        #expect(HomeLogic.card(day, now: at(7, 36)) == .init(kind: .before, lesson: day[0]))
        #expect(HomeLogic.card(day, now: at(8, 15)) == .init(kind: .lesson, lesson: day[0], then: day[1]))
        #expect(HomeLogic.card(day, now: at(11, 12)) == .init(kind: .lesson, lesson: day[3], then: day[4]))
        #expect(HomeLogic.card(day, now: at(11, 32)) == .init(kind: .gap, lesson: day[4]), "an ordinary break: no evidence of more")
        #expect(HomeLogic.card(day, now: at(13, 52)) == .init(kind: .last, lesson: day[6]), "nothing after it: the last one")
        // exact boundaries: a lesson's end is the break, the next one's start is the lesson
        #expect(HomeLogic.card(day, now: at(8, 45)) == .init(kind: .gap, lesson: day[1]))
        #expect(HomeLogic.card(day, now: at(8, 55)) == .init(kind: .lesson, lesson: day[1], then: day[2]))
        // the next school day (Home's day list moves on to it once today's are over)
        let tuesday = schoolDay(budapest(2026, 12, 15))
        #expect(HomeLogic.card(tuesday, now: at(15, 30)) == .init(kind: .nextDay, lesson: tuesday[0]))
        #expect(HomeLogic.card(schoolDay(cancel: Set(1...7)), now: at(7, 36)) == nil, "every lesson cancelled: nothing to go to")
        #expect(HomeLogic.card(schoolDay(cancel: Set(1...7)), now: at(7, 36), next: tuesday[0]) == .init(kind: .nextDay, lesson: tuesday[0]),
                "…but the next lesson to go to, on its own day")
        #expect(HomeLogic.card([], now: at(7, 36)) == nil)
    }

    @Test("a free period only with evidence: a cancelled lesson in the gap, or a missing lesson number; never by its length")
    func homeFreePeriod() {
        let cancelled = schoolDay(cancel: [5])
        #expect(HomeLogic.card(cancelled, now: at(11, 50)) == .init(kind: .free, lesson: cancelled[5]))
        let skipped = schoolDay().filter { $0.number != 3 }
        #expect(HomeLogic.card(skipped, now: at(9, 45)) == .init(kind: .free, lesson: skipped[2]), "3 missing between 2 and 4")
        let neptun = schoolDay(numbered: false).filter { $0.id != "d3" }
        #expect(HomeLogic.card(neptun, now: at(9, 45)) == .init(kind: .gap, lesson: neptun[2]), "no numbers, nothing cancelled: a break")
        let cancelledFirst = schoolDay(cancel: [1])
        #expect(HomeLogic.card(cancelledFirst, now: at(7, 40)) == .init(kind: .before, lesson: cancelledFirst[1]), "not a free period before school")
    }

    @Test("the day's summary: lessons still to go (the whole day before it) and when the last one ends; nothing left, nothing said")
    func homeDaySummary() {
        let day = schoolDay(), end = at(14, 15)
        #expect(HomeLogic.daySummary(day, now: at(7, 36)) == .init(count: 7, end: end, whole: true))
        #expect(HomeLogic.daySummary(day, now: at(8, 15)) == .init(count: 6, end: end, whole: false))
        #expect(HomeLogic.daySummary(day, now: at(11, 12)) == .init(count: 3, end: end, whole: false))
        #expect(HomeLogic.daySummary(day, now: at(11, 32)) == .init(count: 3, end: end, whole: false))
        #expect(HomeLogic.daySummary(day, now: at(13, 52)) == nil, "the last lesson: the card says so")
        #expect(HomeLogic.daySummary(schoolDay(cancel: [5, 7]), now: at(11, 12)) == .init(count: 1, end: at(13, 20), whole: false),
                "cancelled ones neither count nor end the day")
        #expect(HomeLogic.daySummary(schoolDay(budapest(2026, 12, 15)), now: at(15, 30)) == .init(count: 7, end: at(14, 15, 15), whole: true))
        #expect(HomeLogic.daySummary(schoolDay(cancel: Set(1...7)), now: at(7, 36)) == nil)
    }

    @Test("the day's changes in words: a later start, an earlier end, a cancelled lesson between, a substitute; none, nothing")
    func homeDayChanges() {
        #expect(HomeLogic.dayChanges(schoolDay()).isEmpty)
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [1])) == [.init(cancelled: true, text: "Az első órád elmarad, 8:55-kor kezdesz.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [1, 2])) == [.init(cancelled: true, text: "Az első 2 órád elmarad, 9:50-kor kezdesz.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [7])) == [.init(cancelled: true, text: "Az utolsó órád elmarad, 13:20-kor végzel.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [1, 7])) == [.init(cancelled: true,
                text: "Az első és az utolsó órád elmarad: 8:55-kor kezdesz, 13:20-kor végzel.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [5])) == [.init(cancelled: true, text: "Elmarad: Angol nyelv, 11:40–12:25.")])
        #expect(HomeLogic.dayChanges(schoolDay(sub: [3: "Fekete Lili"])) == [.init(cancelled: false,
                text: "Fekete Lili helyettesít: Magyar nyelv és irodalom, 9:50.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: Set(1...7))) == [.init(cancelled: true, text: "Minden órád elmarad.")])
        #expect(HomeLogic.dayChanges(schoolDay(cancel: [3], sub: [3: "Fekete Lili"])).count == 1, "a cancelled lesson's substitute isn't news")
    }

    @Test("a cancelled lesson in the same slot as a held one is named, never counted as the day's first or last")
    func replacedSlotChanges() {
        let day = budapest(2026, 12, 14)
        let held = { (id: String, from: Int, subject: String) in lesson(id, day: day, from: from, subject: subject) }
        let off = { (from: Int) in lesson("k", day: day, from: from, subject: "kémia", cancelled: true) }
        let first = [held("f", 480, "fizika"), held("m", 535, "matematika")]
        for entries in [[off(480)] + first, first + [off(480)]] {
            #expect(HomeLogic.dayChanges(entries) == [.init(cancelled: true, text: "Elmarad: Kémia, 8:00–8:45.")])
        }
        for entries in [first + [off(535)], [off(535)] + first] {
            #expect(HomeLogic.dayChanges(entries) == [.init(cancelled: true, text: "Elmarad: Kémia, 8:55–9:40.")])
        }
    }

    @Test("how long until: minutes, an hour, hours and minutes (rounded up)")
    func homeDuration() {
        #expect(HomeLogic.duration(until: at(11, 40), now: at(11, 32)) == "8 perc")
        #expect(HomeLogic.duration(until: at(11, 40), now: at(11, 31, 14).addingTimeInterval(30)) == "9 perc", "rounded up")
        #expect(HomeLogic.duration(until: at(8, 55), now: at(7, 55)) == "1 óra")
        #expect(HomeLogic.duration(until: at(8, 55), now: at(7, 40)) == "1 óra 15 perc")
    }

    @Test("the finished lessons fold away: those over, never the one going on or one to come")
    func homeFinished() {
        let day = schoolDay()
        #expect(HomeLogic.finished(day, now: at(7, 36)).isEmpty)
        #expect(HomeLogic.finished(day, now: at(11, 12)).map(\.id) == ["d1", "d2", "d3"])
        #expect(HomeLogic.finished(day, now: at(11, 30)).map(\.id) == ["d1", "d2", "d3", "d4"], "over at its end")
        #expect(HomeLogic.finished(schoolDay(budapest(2026, 12, 15)), now: at(15, 30)).isEmpty, "the next day's: none")
    }

    @Test("#136 a cancelled lesson isn't a finished one: only lessons that took place fold away")
    func homeFinishedCancelled() {
        let mixed = schoolDay(cancel: [2])  // 8:00, 8:55 cancelled, 9:50
        #expect(HomeLogic.finished(mixed, now: at(9, 45)).map(\.id) == ["d1"], "one lesson took place, not two")
        #expect(HomeLogic.finished(mixed, now: at(9, 40)).map(\.id) == ["d1"], "the cancelled one's end changes nothing")
        #expect(HomeLogic.finished(mixed, now: at(8, 45)).map(\.id) == ["d1"], "over at its end")
        #expect(HomeLogic.finished(schoolDay(cancel: [1, 2]), now: at(9, 45)).isEmpty, "only cancelled ones before: no row at all")
    }

    @Test("#132 the shown day's last lessons cancelled: the card shows the next lesson to go to, with today(), card() and lessonFree()")
    func homeTrailingCancelled() {
        let tuesday = schoolDay(budapest(2026, 12, 15))
        func home(_ cancel: Set<Int>, _ h: Int, _ m: Int, withTuesday: Bool = true) -> (card: HomeLogic.Card?, free: TimetableNav.Ahead?) {
            // Monday 8:00, 8:55 (and 9:50 when it's cancelled too): its last lessons cancelled; then Tuesday's
            let all = Array(schoolDay(cancel: cancel).prefix(max(2, cancel.max() ?? 0))) + (withTuesday ? tuesday : [])
            let now = at(h, m), t = HomeLogic.today(all, now: now, isHidden: { _ in false })
            return (HomeLogic.card(t.lessons, now: now, next: t.next),
                    HomeLogic.lessonFree(all, now: now, isHidden: { _ in false }, ahead: .lesson(tuesday[0].start)))
        }
        let next = HomeLogic.Card(kind: .nextDay, lesson: tuesday[0])
        #expect(home([2], 8, 15).card == .init(kind: .last, lesson: schoolDay()[0]), "in the last lesson that takes place")
        for (h, m) in [(8, 45), (8, 50), (8, 55), (9, 20), (9, 39)] {
            #expect(home([2], h, m).card == next, "\(h):\(m): nothing more today: Tuesday's first")
            #expect(home([2, 3], h, m).card == next, "\(h):\(m): two cancelled at the end")
        }
        #expect(home([2], 9, 40).card == next, "past the cancelled one: the day list moves on too")
        #expect(home([1, 2], 7, 30).card == next, "every lesson cancelled")
        #expect(home([2], 8, 50).free == nil, "the card says it: no free-day row")
        let none = home([2], 8, 50, withTuesday: false)
        #expect(none.card == nil && none.free == .lesson(tuesday[0].start), "no next lesson known: the free row, as before")
    }

    @Test("#134 overlapping lessons: never the last while another is still to start; identical starts and sequential ones as before")
    func homeOverlap() {
        let a = lesson("a", day: budapest(2026, 12, 14), from: 480, minutes: 90), b = lesson("b", day: budapest(2026, 12, 14), from: 540, minutes: 90)
        #expect(HomeLogic.card([a, b], now: at(8, 50)) == .init(kind: .lesson, lesson: a, then: b), "B starts at 9:00")
        #expect(HomeLogic.daySummary([a, b], now: at(8, 50))?.count == 1)
        #expect(HomeLogic.card([a, b], now: at(9, 10))?.kind == .last, "both going on, nothing to start")
        let c = lesson("c", day: budapest(2026, 12, 14), from: 480)
        #expect(HomeLogic.card([a, c], now: at(8, 10))?.kind == .last, "an identical start: going on, not to come")
        let day = schoolDay()
        #expect(HomeLogic.card(day, now: at(8, 15)) == .init(kind: .lesson, lesson: day[0], then: day[1]))
    }

    @Test("#135 an unverified timetable: what is on and what comes, never 'utolsó óra' or 'lyukasóra'")
    func homeUnverified() {
        let day = schoolDay(), cancelled = schoolDay(cancel: [5])
        let states: [HomeLogic.Freshness] = [.neverLoaded, .incomplete, .stale(at(15, 0, 13))]
        #expect(HomeLogic.card(day, now: at(13, 52), freshness: .fresh)?.kind == .last)
        #expect(HomeLogic.card(cancelled, now: at(11, 50), freshness: .fresh)?.kind == .free)
        for s in states {
            #expect(HomeLogic.card(day, now: at(13, 52), freshness: s) == .init(kind: .lesson, lesson: day[6]), "\(s): going on, nothing more claimed")
            #expect(HomeLogic.card(cancelled, now: at(11, 50), freshness: s) == .init(kind: .before, lesson: cancelled[5]), "\(s): the next lesson")
            #expect(HomeLogic.card(day, now: at(8, 15), freshness: s) == .init(kind: .lesson, lesson: day[0], then: day[1]))
            #expect(HomeLogic.card(day, now: at(11, 32), freshness: s)?.kind == .gap)
        }
    }

    @Test("#138 malformed lesson numbers: no crash, no free period; zero-based numbers and real gaps as before")
    func homeLessonNumbers() {
        func pair(_ p: Int, _ n: Int) -> HomeLogic.Card.Kind? {
            let d = budapest(2026, 12, 14)
            return HomeLogic.card([lesson("p", day: d, from: 480, number: p), lesson("n", day: d, from: 545, number: n)], now: at(8, 50))?.kind
        }
        #expect(pair(Int.min, 2) == .gap)
        #expect(pair(Int.max, Int.min) == .gap)
        #expect(pair(-1, 5) == .gap)
        #expect(pair(0, 1) == .gap)
        #expect(pair(0, 2) == .free)
        #expect(pair(3, 4) == .gap)
        #expect(pair(3, 5) == .free)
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
        #expect(linked.announcedTest(in: tests, lessons: [linked])?.id == "x")
        #expect(lesson("l", day: day, from: 600, number: 3).announcedTest(in: tests, lessons: [])?.id == "m")
        #expect(lesson("l", day: day, from: 600, number: 4).announcedTest(in: tests, lessons: []) == nil)
        #expect(lesson("l", day: day.adding(days: 1), from: 600, number: 3).announcedTest(in: tests, lessons: []) == nil)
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

    @Test("home: upcoming homework without the done ones, KRÉTA's and the ticked")
    func openHomework() {
        let s = Subject(id: "s", raw: "matematika")
        let hw = { (uid: String, days: Int, solved: Bool?) in
            Homework(id: uid, subject: s, given: monday, due: monday.adding(days: days), done: solved)
        }
        let all = [hw("done", 1, true), hw("open", 2, false), hw("unknown", 3, nil), hw("past", -1, false), hw("ticked", 1, nil)]
        let isDone = { (h: Homework) in h.done == true || h.id == "ticked" }
        #expect(HomeLogic.openHomework(all, today: monday, isDone: isDone).map(\.id) == ["open", "unknown"])
    }

    @Test("the homework list: upcoming open ones, then the done ones folded; past ones stay past, done or not")
    func homeworkSections() {
        let s = Subject(id: "s", raw: "matematika")
        let hw = { (uid: String, days: Int, solved: Bool?) in
            Homework(id: uid, subject: s, given: monday, due: monday.adding(days: days), done: solved)
        }
        let all = [hw("done", 2, true), hw("late", 3, nil), hw("soon", 0, false), hw("ticked", 1, nil), hw("past", -2, true), hw("older", -5, nil)]
        let sections = HomeLogic.homeworkSections(all, today: monday) { $0.done == true || $0.id == "ticked" }
        #expect(sections.open.map(\.id) == ["soon", "late"])
        #expect(sections.done.map(\.id) == ["ticked", "done"])
        #expect(sections.past.map(\.id) == ["past", "older"])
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
        let subjects = StatsLogic.absenceSubjects(list)
        #expect(subjects.map(\.subject.name) == ["Történelem", "Matematika"])
        #expect(subjects.map(\.stats.missed) == [3, 2] && subjects.map(\.stats.lateMinutes) == [0, 5])
    }

    @Test("class average: only over the subjects you have grades in")
    func classOverall() throws {
        let g = try grades(gradeJSON("a", 5, 100))
        #expect(StatsLogic.classComparison(g, classAverages: ["1,MAT": 4.0, "2,TOR": 2.0])?.theirs == 4.0)
        #expect(StatsLogic.classComparison(g, classAverages: ["2,TOR": 2.0])?.theirs == nil)
        #expect(StatsLogic.classComparison(g, classAverages: nil)?.theirs == nil)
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
        #expect(try g.at(0).details == "Törtek · Írásbeli röpdolgozat · 200%")
        #expect(try g.at(1).details == "Törtek · Írásbeli röpdolgozat")
        var c = try g.at(2)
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
        #expect(HideRule(.weekly, for: lesson("y", day: monday, from: 480, number: nil)).summary == "Minden hétfő · 8:00", "AUD-033 without a number its time, as everywhere else")
        #expect(HideRule(.once, for: lesson("z", day: budapest(2026, 12, 14), from: 645, number: nil)).summary == "Csak dec. 14. · 10:45")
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
        #expect(n.subjects == [["Matematika"], ["Történelem"]])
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
        #expect(HomeLogic.freshness(updated: now.addingTimeInterval(-600), syncedWeeks: [week, week.adding(days: 7)], now: now) == .fresh)
        #expect(HomeLogic.freshness(updated: now, syncedWeeks: [], now: now) != .fresh)
        #expect(HomeLogic.freshness(updated: nil, syncedWeeks: [], now: now) == .neverLoaded)
        let yesterday = now.addingTimeInterval(-86400)
        #expect(HomeLogic.freshness(updated: yesterday, syncedWeeks: [week, week.adding(days: 7)], now: now) == .stale(yesterday))
        #expect(HomeLogic.freshness(updated: now.addingTimeInterval(-600), syncedWeeks: [week, week.adding(days: 7)], now: now) == .fresh,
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
        HomeLogic.upcomingTests(tests, lessons: lessons, verified: weeks(lessons), now: examDay.addingTimeInterval(minutes * 60)).map(\.id)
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
        let left = HomeLogic.upcomingTests(tests, lessons: early, verified: weeks(early), now: day.addingTimeInterval(600 * 60))
        let (shown, more) = HomeLogic.preview(left)
        #expect(shown.map(\.id) == (1...5).map { "next\($0)" } && !more, "no \"Összes számonkérés\" for a sixth that's over")

        let none = HomeLogic.upcomingTests(Array(tests.prefix(2)), lessons: early, verified: weeks(early), now: day.addingTimeInterval(600 * 60))
        #expect(none.isEmpty, "the section goes")
        #expect(early[0].announcedTest(in: none, lessons: early) == nil, "nor does Home's row keep its mark")
        #expect(early[0].announcedTest(in: tests, lessons: early)?.id == "done1", "Órarend's row keeps it")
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

    @Test("the week's mark: KRÉTA's one id for lessons on several days marks only the one with the test")
    func testLessonsOfAReusedID() {
        let monday = lesson("1", day: Self.examDay, from: 645, number: 4), tuesday = lesson("1", day: Self.examDay.adding(days: 1), from: 645, number: 4)
        #expect(HomeLogic.testLessons([Self.test("t", 4)], lessons: [monday, tuesday]) == [monday.occurrence])
        var linked = tuesday
        linked.testID = "t2"
        #expect(HomeLogic.testLessons([], lessons: [monday, linked]) == [linked.occurrence])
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
        // #155 Órarend's rows and a lesson's page by the same rule: an unsure test in neither, listed apart once
        #expect(fourth.announcedTest(in: [Self.test("t", nil)], lessons: both) == nil && fifth.announcedTest(in: [Self.test("t", nil)], lessons: both) == nil)
        #expect(HomeLogic.dayTests([Self.test("t", nil)], lessons: both, day: Self.examDay).rest.map(\.id) == ["t"])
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
        #expect(HomeLogic.upcomingTests(s.tests, lessons: s.lessons, verified: weeks(s.lessons), now: at).isEmpty)
        let home = HomeLogic.today(s.lessons, now: at, isHidden: { _ in false })
        #expect(home.current?.id == "running" && home.day == Self.examDay && Set(home.lessons.map(\.id)) == ["finished", "running"])
    }

    @Test("#16 a list that has never loaded isn't an empty one")
    func neverLoadedLists() {
        var s = Snapshot()
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .failed)
        #expect(ListState.status("absences", data: s, loading: true, syncFailed: false) == .loading)
        s.updated = Date()
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .loaded)
        s.failed = ["absences"]
        #expect(ListState.status("absences", data: s, loading: false, syncFailed: false) == .failed)
    }

    @Test("#11 huge lateness minutes don't trap the absences screen")
    func hugeLateness() throws {
        let late = #"{"Uid":"%@","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt","KesesPercben":5000000000000000000,"Tipus":{"Nev":"keses"}}"#
        let all = try absences("[\(late.replacingOccurrences(of: "%@", with: "1")),\(late.replacingOccurrences(of: "%@", with: "2"))]")
        #expect(AbsenceStats(all).lateMinutes >= 0)
        #expect(StatsLogic.absenceSubjects(all).first?.stats.lateMinutes ?? 0 >= 0)
        #expect(all.allSatisfy { $0.late }, "still lateness")
    }

    @Test("AUD-001 a sync that fails as a whole is every list's failure: said over what is cached, never as an empty list")
    func wholeSyncFailed() {
        let monday = budapest(2026, 12, 14)
        var s = Snapshot()
        #expect(ListState.status("grades", data: s, loading: true, syncFailed: false) == .loading, "the first sync")
        s.updated = monday
        s.loadedKinds = ["absences", "homework", "tests"]
        for kind in ["grades", "absences", "homework", "tests"] {
            #expect(ListState.status(kind, data: s, loading: false, syncFailed: false) == .loaded)
            #expect(ListState.status(kind, data: s, loading: false, syncFailed: true) == .failed, "\(kind)")
            #expect(ListState.status(kind, data: s, loading: true, syncFailed: true) == .failed, "\(kind): until a sync succeeds")
        }
        // #210 no zeros above "Nem sikerült betölteni"; cached records keep their counts, with the note
        #expect(HomeLogic.absenceCounters(s, syncFailed: false) && !HomeLogic.absenceCounters(s, syncFailed: true))
        #expect(absencesNote(s, syncFailed: true) == nil, "nothing cached to say it over")
        s.absences = [Absence(id: "a", subject: Subject(id: "m", raw: "matematika"), date: monday, lessonNumber: 1, late: false, lateMinutes: nil, state: .pending)]
        #expect(HomeLogic.absenceCounters(s, syncFailed: true))
        #expect(absencesNote(s, syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött adatok láthatók.")
        #expect(absencesNote(s, syncFailed: false) == nil)

        #expect(MessageFilter.staleNote([], syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött üzenetek láthatók.")
        #expect(MessageFilter.staleNote(["Faliújság"], syncFailed: true) == "Nem sikerült frissíteni. A korábban letöltött üzenetek láthatók.")
        #expect(MessageFilter.staleNote(["Üzenetek", "Faliújság"], syncFailed: false)
            == "Nem sikerült frissíteni: Üzenetek, Faliújság. A korábban letöltött üzenetek láthatók.", "#157 by name when only some failed")
        #expect(MessageFilter.staleNote([], syncFailed: false) == nil)
    }

    @Test("AUD-012 grades that failed on their own: said on Home and in its details, never as current; an older file's always loaded")
    func gradesFailedAlone() {
        let monday = budapest(2026, 12, 14)
        var s = Snapshot()
        s.updated = monday
        s.loadedKinds = ["tests"]  // a file from before grades could fail alone
        #expect(s.loadedHistory.contains("grades"))
        func state() -> HomeLogic.Source.State? { HomeLogic.sources(s, syncFailed: false, freshness: .fresh, now: monday).first { $0.name == "Jegyek" }?.state }
        #expect(state() == .fresh)
        s.failed = ["grades"]
        #expect(!s.loadedHistory.contains("grades") && state() == .missing, "never loaded")
        s.loadedKinds = ["tests", "grades"]
        #expect(s.loadedHistory.contains("grades") && state() == .cached)
        #expect(ListState.status("grades", data: s, loading: false, syncFailed: false) == .failed)
        #expect(HomeLogic.staleNote([.grades], failed: s.failed) == "Nem sikerült frissíteni: jegyek." && HomeLogic.staleNote([.surprise], failed: s.failed) != nil)
        #expect(HomeLogic.staleNote([.today], failed: s.failed) == nil, "no grades shown")
    }

    @MainActor @Test("AUD-024 said, not only drawn: a hidden lesson shown again, a surprise's type and weight, a lesson's marks")
    func spokenRows() {
        let monday = budapest(2026, 12, 14)
        var l = lesson("l", day: monday, from: 480)
        #expect(l.spokenRow(hidden: false, test: nil) == l.spoken)
        #expect(l.spokenRow(hidden: true, test: nil) == "\(l.spoken), elrejtve")
        #expect(l.spokenMarks(test: false) == "")
        l.homeworkID = "h"
        #expect(l.spokenMarks(test: true) == "számonkérés, házi feladat")

        var g = Grade(id: "g", date: monday, recorded: monday, subject: Subject(id: "m", raw: "matematika"), kind: .midYear, value: .grade, number: 5,
                      weight: 200, mode: "Írásbeli témazáró dolgozat")
        #expect(NewGradeRow.spoken(g, hidden: true) == "Új Matematika jegy, rejtve, Írásbeli témazáró dolgozat · 200%")
        #expect(NewGradeRow.spoken(g, hidden: false) == "Matematika: 5, Írásbeli témazáró dolgozat · 200%")
        (g.mode, g.weight) = (nil, 100)
        #expect(NewGradeRow.spoken(g, hidden: true) == "Új Matematika jegy, rejtve" && NewGradeRow.spoken(g, hidden: false) == "Matematika: 5", "nothing more to say")
    }

    @Test("a free period needs evidence: a cancelled lesson or a missing number, never a lesson the student hid")
    func freePeriodEvidence() {
        let monday = budapest(2027, 1, 18)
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

    @Test("assessment times only when the lesson is certain; the day alone otherwise (#184); a cancelled lesson said")
    func assessmentTimes() {
        let monday = budapest(2027, 1, 18)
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

    @Test("#189 an assessment's lesson and time only from a week downloaded since the last sync; KRÉTA's own number stays")
    func assessmentVerified() {
        let monday = budapest(2027, 1, 18)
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

    @Test("#189a a test's lesson ending only expires it when that lesson's week is trusted; otherwise it stays its whole day")
    func expiryNeedsATrustedWeek() {
        let monday = budapest(2027, 1, 18)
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

    @Test("homework deadlines in Budapest's days, whatever the phone's zone")
    func dayWords() {
        let monday = budapest(2027, 1, 18)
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
        let monday = budapest(2027, 1, 18)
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

    @Test("#195 status: a timetable never downloaded isn't \"from before\"; one message source failing is \"partly\"; an extra failing is nothing")
    func statusParts() {
        let monday = budapest(2027, 1, 18)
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

    @Test("#210 absence counters: never for a list that isn't there; a loaded empty list's zeros; cached records' counts kept")
    func absenceCounters() {
        let monday = budapest(2027, 1, 18)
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

    @Test("a test's lesson is of its own Budapest day, midnight to midnight, also when the clocks change", arguments: [
        budapest(2026, 11, 26), budapest(2026, 10, 25), budapest(2027, 3, 28)])
    func testLessonDay(_ day: Date) {
        let next = day.adding(days: 1), subject = Subject(id: "s-matematika", raw: "matematika")
        let first = lesson("first", day: day, from: 0), last = lesson("last", day: next, from: -1), after = lesson("after", day: next, from: 0)
        for date in [day, next.addingTimeInterval(-1)] {
            let t = AnnouncedTest(id: "t", date: date, announced: day, subject: subject)
            #expect(HomeLogic.lesson(of: t, in: [first, after])?.id == "first")
            #expect(HomeLogic.lesson(of: t, in: [last, after])?.id == "last")
            #expect(HomeLogic.lesson(of: t, in: [after]) == nil)
        }
    }

    @Test("#155 one test, one place: KRÉTA's link wins over its lesson number; an unsure one is listed apart once")
    func oneTestOnePlace() {
        let day = budapest(2026, 11, 26), math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (id: String, n: Int?) in AnnouncedTest(id: id, date: day, announced: day, subject: math, lessonNumber: n) }
        let second = lesson("2", day: day, from: 480, number: 2)
        var fourth = lesson("4", day: day, from: 600, number: 4)
        fourth.testID = "t"
        #expect(HomeLogic.rowTests([t("t", 2)], lessons: [second, fourth]).mapValues(\.id) == [fourth: "t"])
        let linked = HomeLogic.dayTests([t("t", 2)], lessons: [second, fourth], day: day)
        #expect(linked.inLesson.mapValues(\.id) == ["4": "t"] && linked.rest.isEmpty, "\(linked.inLesson.mapValues(\.id))")
        // no number, two maths lessons: neither row, listed apart
        let plain = lesson("4", day: day, from: 600, number: 4)
        let unsure = HomeLogic.dayTests([t("u", nil)], lessons: [second, plain], day: day)
        #expect(unsure.inLesson.isEmpty && unsure.rest.map(\.id) == ["u"], "\(unsure.inLesson.mapValues(\.id))")
        // two tests for one lesson: one in its row, the other apart, none lost
        let two = HomeLogic.dayTests([t("a", 2), t("b", 2)], lessons: [second], day: day)
        #expect(two.inLesson.count == 1 && two.rest.count == 1)
        // a test of a hidden lesson: not in another row, listed apart; the lesson page decides by the whole day too
        let hidden = lesson("h", day: day, from: 700, number: 4)
        let apart = HomeLogic.dayTests([t("h", 4)], lessons: [second, hidden], shown: [second], day: day)
        #expect(apart.inLesson.isEmpty && apart.rest.map(\.id) == ["h"])
        #expect(second.announcedTest(in: [t("t", 2)], lessons: [second, fourth]) == nil && fourth.announcedTest(in: [t("t", 2)], lessons: [second, fourth])?.id == "t")
        // another day's test is no row's
        let other = HomeLogic.dayTests([AnnouncedTest(id: "x", date: day.adding(days: 1), announced: day, subject: math, lessonNumber: 2)],
                                       lessons: [second], day: day)
        #expect(other.inLesson.isEmpty && other.rest.isEmpty)
    }

    @Test("#156 the tests list's Közelgő agrees with Home: a test whose lesson is over isn't upcoming")
    func testsListExpiry() {
        let day = budapest(2026, 11, 26), math = Subject(id: "s-matematika", raw: "matematika")
        let lessons = [lesson("4", day: day, from: 645, number: 4)]
        let tests = [AnnouncedTest(id: "t", date: day, announced: day, subject: math, lessonNumber: 4)]
        let now = day.addingTimeInterval(700 * 60)
        // red with the list's old rule (date only: still "upcoming"); now Home's, and the test stays reachable under Korábbi
        let s = HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: now)
        #expect(s.upcoming.map(\.id) == HomeLogic.upcomingTests(tests, lessons: lessons, verified: weeks(lessons), now: now).map(\.id))
        #expect(s.upcoming.isEmpty && s.past.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: lessons[0].end.addingTimeInterval(-60)).upcoming.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: lessons[0].end).past.map(\.id) == ["t"], "at its end exactly")
        var cancelled = lessons[0]
        cancelled.cancelled = true
        #expect(HomeLogic.testSections(tests, lessons: [cancelled], verified: weeks([cancelled]), now: now).past.map(\.id) == ["t"], "a cancelled lesson's end, as Home")
        // no timetable for it: its whole day, to Budapest's midnight
        #expect(HomeLogic.testSections(tests, lessons: [], verified: weeks([]), now: day.addingTimeInterval(24 * 3600 - 60)).upcoming.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: [], verified: weeks([]), now: day.adding(days: 1)).past.map(\.id) == ["t"])
    }

    @Test("#157a cached tests shown in Mai órák are said to be from before, with the tests section hidden too")
    func staleTestsInToday() {
        #expect(HomeLogic.staleNote([.today], failed: ["tests"]) == "Nem sikerült frissíteni: számonkérések.")
        #expect(HomeLogic.staleNote([.today, .tests], failed: ["tests"]) == "Nem sikerült frissíteni: számonkérések.", "named once")
        #expect(HomeLogic.staleNote([.today], failed: ["tests"], testsInToday: false) == nil, "no row shows a test")
        #expect(HomeLogic.staleNote([.tests], failed: ["tests"], testsInToday: false) != nil, "the section itself still does")
        #expect(HomeLogic.staleNote([.grades, .now], failed: ["tests"]) == nil, "neither shows tests")
        #expect(HomeLogic.staleNote([.today, .tests], failed: []) == nil, "recovered")
    }

    @Test("#169 #170 a lateness is told apart from missed lessons, an unknown duration as unknown")
    func lateness() {
        let day = budapest(2026, 12, 1), s = Subject(id: "kem", raw: "kémia")
        let late = Absence(id: "l", subject: s, date: day, late: true, lateMinutes: nil, state: .pending)
        #expect(AbsenceStats([late]).summary != "Nincs hiányzásod", "an unknown lateness is still one")
        #expect(!late.stateLabel.contains("0 perc"), "\(late.stateLabel)")
        var known = late
        known.lateMinutes = 5
        #expect(AbsenceStats([known]).summary.contains("igazolandó késés"), "\(AbsenceStats([known]).summary)")
    }

    @Test("#235 an absence's day and second line: only what is known, no \"Hiányzás\"")
    func absenceRows() {
        let now = budapest(2026, 12, 22, 10)
        #expect(Absence.dayHeader(budapest(2026, 12, 11), now: now) == "December 11., péntek")
        #expect(Absence.dayHeader(budapest(2025, 12, 11), now: now) == "2025. december 11., csütörtök")
        #expect(Absence.dayHeader(budapest(2026, 12, 31), now: budapest(2027, 1, 1)) == "2026. december 31., csütörtök", "Budapest's year")
        let a = { (n: Int?, late: Bool, m: Int?, state: Absence.State, excuse: String?) in
            Absence(id: "a", subject: Subject(id: "s", raw: "x"), date: budapest(2026, 12, 11), lessonNumber: n, late: late, lateMinutes: m, state: state, excuse: excuse)
        }
        #expect(a(3, true, 5, .pending, nil).rowDetail() == "3. óra · 5 perc késés" && a(4, false, nil, .pending, nil).rowDetail() == "4. óra")
        #expect(a(3, true, nil, .pending, nil).rowDetail() == "3. óra · késés, ismeretlen időtartam" && a(nil, true, 0, .excused, nil).rowDetail() == "0 perc késés")
        #expect(a(nil, true, nil, .pending, nil).rowDetail() == "Késés, ismeretlen időtartam" && a(nil, false, nil, .unexcused, nil).rowDetail() == nil)
        #expect(a(0, false, nil, .excused, "Orvosi igazolás").rowDetail(day: true) == "Dec. 11. · 0. óra · Orvosi igazolás")
    }

    @Test("#233 the lateness once: its length, and how many to excuse; nothing without any")
    func lateSummary() {
        let late = { (m: Int?, state: Absence.State) in Absence(id: UUID().uuidString, subject: Subject(id: "s", raw: "x"), date: budapest(2026, 12, 1), late: true, lateMinutes: m, state: state) }
        func said(_ all: [Absence]) -> [String?] { AbsenceStats(all).lateSummary.map { [$0.length, $0.pending] } ?? [] }
        #expect(said([]) == [] && said([late(5, .pending)]) == ["5 perc", "1 igazolandó"] && said([late(5, .excused), late(7, .unexcused)]) == ["12 perc", nil])
        #expect(said([late(0, .excused)]) == ["0 perc", nil], "a real zero")
        #expect(said([late(nil, .pending)]) == ["ismeretlen időtartam", "1 igazolandó"] && said([late(nil, .pending), late(5, .pending)]) == ["legalább 5 perc", "2 igazolandó"])
        let s = AbsenceStats([late(5, .pending)])
        #expect(s.pending == 0 && s.justified == 0 && s.unjustified == 0, "never a missed lesson")
    }

    @Test("#232 messages with one title and day are each their own; the names as renamed")
    func distinctMessages() {
        let m = Snapshot.decemberDemo().messages.filter { $0.title == "Téli sportnap" }
        #expect(Set(m.map(\.id)).count == 2 && Set(m.map { $0.date.startOfDay }).count == 1 && m.compactMap(\.author).sorted() == ["Igazgatóság", "Varga Béla"])
    }

    @Test("#246 #252 a room said as one, once", arguments: [
        ("0", "0-s terem"), ("100", "100-as terem"), ("1000", "1000-es terem"),
        ("7", "7-es terem"), ("21", "21-es terem"), ("204", "204-es terem"), ("3", "3-as terem"), ("105", "105-ös terem"), ("110", "110-es terem"), ("6", "6-os terem"),
        (" 21 ", "21-es terem"), ("F9", "F9-es terem"), ("B 12", "B 12-es terem"), ("IB.025", "IB.025 terem"), ("QBF13", "QBF13 terem"), ("K.287", "K.287 terem"), ("204/A", "204/A terem"), ("12.", "12. terem"), ("A", "A terem"),
        ("Tornaterem", "Tornaterem"), ("Tornaterem 2.", "Tornaterem 2."), ("Fizika labor", "Fizika labor"), ("12-es terem", "12-es terem"), ("terem 5", "terem 5"),
        ("Könyvtár", "Könyvtár"), ("Aula", "Aula"), ("II. emelet 14", "II. emelet 14"),
    ])
    func rooms(_ raw: String, _ shown: String) { #expect(raw.roomLabel == shown) }

    @Test("#252 a room KRÉTA fills with dashes is none on screen; the lesson keeps what came", arguments: ["-", "–", "--", " - ", "— —"])
    func dashRooms(_ raw: String) {
        let before = budapest(2026, 12, 14)
        var l = lesson("r", day: before, from: 480)
        l.room = raw
        var s = Snapshot()
        s.lessons = [l]
        #expect(!l.spoken.contains("terem"), "\(l.spoken)")
        #expect(s.widgetLessons.allSatisfy { $0.room == nil } && s.lessons[0].room == raw)
        l.room = "A-12"
        #expect(l.spoken.hasSuffix("terem: A-12"))
    }

    @Test("a lesson's page: its own day's test, though another day's lesson has the same id")
    func testOfAReusedIDsPage() {
        let monday = lesson("1", day: Self.examDay, from: 645, number: 4), tuesday = lesson("1", day: Self.examDay.adding(days: 1), from: 645, number: 4)
        let tests = [Self.test("t", 4)]
        #expect(monday.announcedTest(in: tests, lessons: [monday, tuesday])?.id == "t")
        #expect(tuesday.announcedTest(in: tests, lessons: [monday, tuesday]) == nil)
    }

    @Test("a lesson's page left open over a sync keeps its test")
    func testOfASyncedLesson() {
        let pushed = lesson("1", day: Self.examDay, from: 645, number: 4)
        var synced = pushed
        synced.topic = "Törtek"
        #expect(pushed.announcedTest(in: [Self.test("t", 4)], lessons: [synced])?.id == "t")
    }

    @Test("an open page shows its item as the last sync has it, else as it was opened")
    func latest() {
        let pushed = lesson("1", day: Self.examDay, from: 645), other = lesson("1", day: Self.examDay.adding(days: 1), from: 645)
        var cancelled = lesson("1", day: Self.examDay, from: 700)
        cancelled.cancelled = true
        #expect(pushed.latest(in: [other, cancelled]) == cancelled, "the same id that day, moved")
        #expect(pushed.latest(in: [cancelled, pushed]) == pushed, "the very one first")
        #expect(pushed.latest(in: [other]) == pushed)
        var changed = Self.test("t", 4)
        changed.topic = "Más"
        #expect(Self.test("t", 4).latest(in: [changed]) == changed && Self.test("t", 4).latest(in: []) == Self.test("t", 4))
    }

    @Test("a coming lesson has no state yet; one that started, or is cancelled, says it")
    func shownState() {
        var l = lesson("1", day: monday, from: 480)
        l.stateText = "Nem naplózott"
        #expect(l.shownState(at: monday) == nil && l.shownState(at: l.start) == "Nem naplózott")
        var off = lesson("2", day: monday, from: 480, cancelled: true)
        off.stateText = "Elmaradt"
        #expect(off.shownState(at: monday) == "Elmaradt")
    }

    @Test("a substituted lesson's room is said as a room")
    func substitutedRoom() {
        var l = lesson("1", day: monday, from: 480, substitute: "Fekete Lili")
        l.room = "8"
        #expect(l.rowDetails == "Helyettes: Fekete Lili · \("8-as terem".unbroken)")
    }

    @Test("a grade's weight is not said again beside words that name it")
    func weightBesideMode() {
        var g = grade("a", 5, 50, on: monday)
        g.mode = "Házi dolgozat 50%"
        #expect(g.weightNote(beside: g.mode) == nil && g.weightNote(beside: "Törtek") == "50%")
        g.weight = 100
        #expect(g.weightNote(beside: "Törtek") == nil)
    }

    @Test("an absence's lesson is written as a test's; a grade's word has a space before its number")
    func wording() {
        var a = Absence(id: "a", subject: Subject(id: "s", raw: "matematika"), date: monday, lessonNumber: 3, late: false, state: .pending)
        #expect(a.lessonText == nil)
        (a.lessonStart, a.lessonEnd) = (monday.addingTimeInterval(590 * 60), monday.addingTimeInterval(635 * 60))
        #expect(a.lessonText == "3. óra · 9:50–10:35")
        var g = grade("g", 5, on: monday)
        g.text = "Jeles(5)"
        #expect(g.valueText == "Jeles (5)")
        g.text = "Kiválóan teljesített (dicséret)"
        #expect(g.valueText == g.text)
    }

    @Test("one subject under two names: one row, the longer name, and a new name saved under both")
    func renameOneSubject() {
        var d = Snapshot()
        var short = lesson("l", day: monday, from: 480, subject: "digitális 2")
        short.subject?.id = "s"
        d.lessons = [short]
        d.grades = [grade("g", 5, on: monday, subject: "digitális kultúra 2")]
        d.grades[0].subject.id = "s"
        d.messageList = [Message(id: "f1", title: "t", author: "Rendszerüzenet", date: monday, html: ""),
                         Message(id: "f2", title: "t", author: "Kovács Anna", date: monday, html: "")]
        let n = Renames.names(in: d)
        #expect(n.subjects == [["Digitális kultúra 2", "Digitális 2"]])
        #expect(n.teachers == ["Kovács Anna"], "no system sender to rename")
        #expect(Renames.spread(["Digitális 2": "Digi"], over: n.subjects) == ["Digitális 2": "Digi", "Digitális kultúra 2": "Digi"])
        #expect(Renames.spread(["Digitális 2": "A", "Digitális kultúra 2": "B"], over: n.subjects) == ["Digitális 2": "A", "Digitális kultúra 2": "B"])
    }

    @Test("an id shared by unrelated subjects groups none: a university's course code, a blank KRÉTA id",
          arguments: [(true, "EA"), (false, " "), (false, "")])
    func renameSharedID(university: Bool, id: String) {
        var d = Snapshot()
        d.university = university
        d.lessons = ["Analízis", "Fizika"].enumerated().map { i, name in
            var l = lesson("\(i)", day: monday, from: 480 + 60 * i, subject: name)
            l.subject?.id = id
            return l
        }
        #expect(Renames.names(in: d).subjects == [["Analízis"], ["Fizika"]])
    }

    @Test("an open page follows a planned lesson given a new id once logged, only when no other could be it")
    func latestLogged() {
        let planned = lesson("plan", day: monday, from: 480)
        var logged = lesson("log", day: monday, from: 480)
        logged.testID = "t"
        #expect(planned.latest(in: [logged]) == logged)
        let other = lesson("else", day: monday, from: 480, subject: "fizika"), later = lesson("later", day: monday, from: 535)
        #expect(planned.latest(in: [other, later]) == planned)
        #expect(planned.latest(in: [logged, lesson("log2", day: monday, from: 480)]) == planned)
        var blank = planned, unknown = logged
        blank.subject?.id = " "
        unknown.subject?.id = " "
        #expect(blank.latest(in: [unknown]) == blank)
    }
}
