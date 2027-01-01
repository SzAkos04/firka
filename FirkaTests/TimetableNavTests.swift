import Foundation
import Testing
@testable import Firka

/// The week strip: which week/day it shows, changing weeks, the "Ma" button, swiping. Dates are in Budapest time.
@Suite("Timetable navigation")
struct TimetableNavTests {
    let sunday = budapest(2026, 11, 22)      // a free Sunday
    let monday = budapest(2026, 11, 23)
    let lastMonday = budapest(2026, 11, 16)
    var schoolWeek: Set<Date> { Set((0..<5).map { monday.adding(days: $0) } + (0..<5).map { lastMonday.adding(days: $0) }) }

    @Test("a free weekend's jump says so")
    func weekendNote() {
        #expect(TimetableNav.weekendNote(today: sunday, shown: monday, lessonDays: schoolWeek) != nil)
        #expect(TimetableNav.weekendNote(today: sunday, shown: sunday, lessonDays: schoolWeek) == nil, "picked the Sunday itself")
        let saturday = monday.adding(days: 5)
        #expect(TimetableNav.weekendNote(today: saturday, shown: saturday, lessonDays: schoolWeek.union([saturday])) == nil)
        #expect(TimetableNav.weekendNote(today: monday, shown: monday, lessonDays: schoolWeek) == nil)
    }

    @Test("on a free Sunday the timetable opens on next Monday")
    func opensNextMonday() {
        #expect(TimetableNav.openingDay(today: sunday, lessonDays: schoolWeek) == monday)
        #expect(TimetableNav.week(showing: monday, lessonDays: schoolWeek) == monday)
    }

    @Test("changing weeks selects Monday; back on today's week, today")
    func moveSelectsMonday() {
        let wednesday = budapest(2026, 11, 25)
        let next = budapest(2026, 11, 30)
        #expect(TimetableNav.move(week: monday, by: 1, today: wednesday, lessonDays: schoolWeek) == (next, next))
        #expect(TimetableNav.move(week: monday, by: -1, today: wednesday, lessonDays: schoolWeek) == (lastMonday, lastMonday))
        #expect(TimetableNav.move(week: next, by: -1, today: wednesday, lessonDays: schoolWeek) == (monday, wednesday))
        #expect(TimetableNav.move(week: next, by: -1, today: sunday, lessonDays: schoolWeek) == (monday, monday),
                "free Sunday: the coming week is today's, and Monday is where Ma leads")
        #expect(TimetableNav.move(week: lastMonday, by: 1, today: sunday, lessonDays: schoolWeek) == (monday, monday))
    }

    @Test("the \"Ma\" button is off where it would lead anyway")
    func atToday() {
        let wednesday = budapest(2026, 11, 25)
        #expect(TimetableNav.isAtToday(day: wednesday, today: wednesday, lessonDays: schoolWeek))
        #expect(!TimetableNav.isAtToday(day: budapest(2026, 11, 26), today: wednesday, lessonDays: schoolWeek))
        #expect(TimetableNav.isAtToday(day: monday, today: sunday, lessonDays: schoolWeek), "free Sunday: Monday is where Ma leads")
        #expect(!TimetableNav.isAtToday(day: budapest(2026, 11, 30), today: sunday, lessonDays: schoolWeek))
    }

    @Test("sideways, \"Ma\" is off on the week it leads to: there is no day to pick there")
    func atTodayWeek() {
        let wednesday = budapest(2026, 11, 25)
        #expect(TimetableNav.isAtToday(week: wednesday.startOfWeek, today: wednesday, lessonDays: schoolWeek))
        #expect(!TimetableNav.isAtToday(week: wednesday.startOfWeek.adding(days: 7), today: wednesday, lessonDays: schoolWeek))
        #expect(TimetableNav.isAtToday(week: monday, today: sunday, lessonDays: schoolWeek), "free Sunday: the next week")
    }

    @Test("a working Saturday is a school day: it opens on it and the strip shows it")
    func workingSaturday() {
        let saturday = budapest(2026, 11, 21)
        let days = schoolWeek.union([saturday])
        #expect(TimetableNav.openingDay(today: saturday, lessonDays: days) == saturday)
        #expect(TimetableNav.week(showing: saturday, lessonDays: days) == lastMonday)
        let shown = TimetableNav.days(week: lastMonday, lessonDays: days)
        #expect(shown.count == 6 && shown.last == saturday, "Saturday yes, the free Sunday no")
    }

    @Test("a weekend with only a school-calendar event (no lessons) doesn't add columns")
    func weekendEventOnly() {
        let saturday = budapest(2026, 11, 28)
        let found = TimetableNav.lessonDays([lesson("a", day: monday, from: 8 * 60),
                                             lesson("e", day: saturday, from: 0, event: true)])
        #expect(found == [monday])
        #expect(TimetableNav.days(week: monday, lessonDays: found).count == 5)
        #expect(TimetableNav.openingDay(today: saturday, lessonDays: found) == budapest(2026, 11, 30))
    }

    @Test("on a weekday the timetable opens on today, in its own week")
    func weekday() {
        let wednesday = budapest(2026, 11, 25)
        #expect(TimetableNav.openingDay(today: wednesday, lessonDays: schoolWeek) == wednesday)
        #expect(TimetableNav.week(showing: wednesday, lessonDays: schoolWeek) == monday)
    }

    @Test("after the last lesson it opens the next school day")
    func opensAfterLessons() {
        let wednesday = budapest(2026, 11, 25)
        let thursday = wednesday.adding(days: 1)
        let classes = [lesson("today", day: wednesday, from: 15 * 60),
                       lesson("tomorrow", day: thursday, from: 8 * 60)]
        for hour in [8, 15] {
            #expect(TimetableNav.entryDay(now: budapest(2026, 11, 25, hour), lessons: classes, synced: [monday]) == wednesday)
        }
        #expect(TimetableNav.entryDay(now: budapest(2026, 11, 25, 18), lessons: classes, synced: [monday]) == thursday)
        #expect(TimetableNav.entryDay(now: classes[0].end, lessons: classes, synced: [monday]) == thursday)
        #expect(TimetableNav.openingDay(today: wednesday, lessonDays: [wednesday, thursday]) == wednesday)
    }

    @Test("Friday evening goes to a working Saturday or to Monday")
    func opensAfterFriday() {
        let friday = budapest(2026, 11, 27)
        let saturday = friday.adding(days: 1)
        let monday = friday.adding(days: 3)
        let classes = [lesson("friday", day: friday, from: 8 * 60)]
        let now = budapest(2026, 11, 27, 18)
        #expect(TimetableNav.entryDay(now: now, lessons: classes, synced: [self.monday]) == monday)
        #expect(TimetableNav.entryDay(now: now, lessons: classes + [lesson("saturday", day: saturday, from: 8 * 60)], synced: [self.monday]) == saturday)
    }

    @Test("an all-cancelled day ends at the lessons' end")
    func opensAfterCancelledDay() {
        let tuesday = monday.adding(days: 1)
        let classes = [lesson("c1", day: monday, from: 8 * 60, cancelled: true), lesson("c2", day: monday, from: 9 * 60, cancelled: true),
                       lesson("t", day: tuesday, from: 8 * 60)]
        #expect(TimetableNav.entryDay(now: budapest(2026, 11, 23, 18), lessons: classes, synced: [monday]) == tuesday)
        #expect(TimetableNav.entryDay(now: budapest(2026, 11, 23, 8), lessons: classes, synced: [monday]) == monday, "still to come: shown")
    }

    @Test("a known free weekday opens the next school day")
    func opensAfterKnownFreeDay() {
        let friday = budapest(2026, 11, 27), saturday = friday.adding(days: 1), nextMonday = friday.adding(days: 3)
        let saturdayClass = [lesson("s", day: saturday, from: 8 * 60)]
        let evening = budapest(2026, 11, 27, 18)
        #expect(TimetableNav.entryDay(now: evening, lessons: saturdayClass, synced: [monday]) == saturday)
        #expect(TimetableNav.entryDay(now: evening, lessons: [], synced: [monday]) == nextMonday, "nothing on Saturday: Monday")
        #expect(TimetableNav.entryDay(now: evening, lessons: [], synced: [monday, nextMonday]) == friday,
                "next week known and empty (a break): no next school day to show, so today (audit #37)")
        #expect(TimetableNav.entryDay(now: evening, lessons: saturdayClass, synced: []) == friday, "not loaded: not known to be free")
        #expect(TimetableNav.entryDay(now: evening, lessons: [lesson("e", day: friday, from: 8 * 60, event: true)] + saturdayClass,
                                      synced: [monday]) == saturday, "a school event isn't a lesson")
    }

    @Test("a working Saturday with a cancelled lesson")
    func cancelledWorkingSaturday() {
        let saturday = budapest(2026, 12, 12), week = budapest(2026, 12, 7), nextMonday = budapest(2026, 12, 14)
        let lessons = [lesson("sat", day: saturday, from: 9 * 60, minutes: 60, cancelled: true), lesson("mon", day: nextMonday, from: 8 * 60)]
        let days = TimetableNav.lessonDays(lessons)
        #expect(TimetableNav.entryDay(now: budapest(2026, 12, 12, 9), lessons: lessons, synced: [week, nextMonday]) == saturday)
        #expect(TimetableNav.entryDay(now: budapest(2026, 12, 12, 9, 59), lessons: lessons, synced: [week, nextMonday]) == saturday)
        #expect(TimetableNav.entryDay(now: budapest(2026, 12, 12, 10), lessons: lessons, synced: [week, nextMonday]) == nextMonday, "over at its end")
        #expect(TimetableNav.days(week: week, lessonDays: days).last == saturday, "the strip shows the Saturday")
        #expect(TimetableNav.week(showing: saturday, lessonDays: days) == week)
        #expect(TimetableNav.entryNote(now: budapest(2026, 12, 12, 9), shown: saturday, lessons: lessons) == nil, "today itself: no note")
    }

    @Test("a genuinely free weekend opens on Monday, saying why")
    func freeWeekend() {
        let nextMonday = budapest(2026, 12, 14)  // seen on Saturday the 12th
        let lessons = [lesson("mon", day: nextMonday, from: 8 * 60)]
        let shown = TimetableNav.entryDay(now: budapest(2026, 12, 12, 9), lessons: lessons, synced: [budapest(2026, 12, 7), nextMonday])
        #expect(shown == nextMonday)
        #expect(TimetableNav.entryNote(now: budapest(2026, 12, 12, 9), shown: shown, lessons: lessons) == "Hétvége van, ezért a jövő hetet látod.")
    }

    @Test("a free weekday morning opens the next school day with a note")
    func freeWeekdayMorning() {
        let friday = budapest(2026, 11, 27), saturday = friday.adding(days: 1)
        let lessons = [lesson("s", day: saturday, from: 8 * 60)]
        let morning = budapest(2026, 11, 27, 8)
        let shown = TimetableNav.entryDay(now: morning, lessons: lessons, synced: [monday])
        #expect(shown == saturday)
        #expect(TimetableNav.entryNote(now: morning, shown: shown, lessons: lessons) == "Ma nincs órád, ezért a következő órákat látod.")
        let days = TimetableNav.lessonDays(lessons)
        #expect(!TimetableNav.isAtToday(day: shown, today: friday, lessonDays: days), "\"Ma\" is on")
        #expect(TimetableNav.openingDay(today: friday, lessonDays: days) == friday, "and leads to the free Friday")
        let evening = [lesson("f", day: friday, from: 8 * 60)] + lessons
        #expect(TimetableNav.entryNote(now: budapest(2026, 11, 27, 18), shown: saturday, lessons: evening) == nil,
                "after the day's lessons: the usual evening move, no note")
    }

    /// The UI test's fixture (FIRKA_DEMO=freeDays), evening by evening: the date rules live here, the UI test checks
    /// what shows on screen for two of them.
    @Test("the free-days demo: where the timetable opens through the week")
    func freeDaysDemo() {
        let monday = Date().startOfWeek, synced: Set<Date> = [monday, monday.adding(days: 7)]
        let lessons = Snapshot.freeDaysDemo(.demo, monday: monday).lessons
        let at = { (day: Int, hour: Int) in Calendar.hu.date(byAdding: .hour, value: day * 24 + hour, to: monday)! }
        let opens = { (day: Int, hour: Int) in TimetableNav.entryDay(now: at(day, hour), lessons: lessons, synced: synced) }
        #expect(opens(0, 9) == monday, "Monday morning: the cancelled lessons")
        #expect(lessons.contains { $0.start.startOfDay == monday && $0.cancelled }, "shown as cancelled")
        #expect(opens(0, 18) == monday.adding(days: 1), "Monday evening, all cancelled: Tuesday")
        #expect(opens(4, 18) == monday.adding(days: 5), "Friday evening, free: the working Saturday")
        #expect(opens(5, 9) == monday.adding(days: 5), "Saturday 09:00, its only lesson cancelled: still Saturday")
        #expect(opens(5, 18) == monday.adding(days: 7), "Saturday evening: next Monday")
        #expect(opens(4, 8) == monday.adding(days: 5), "Friday 08:00, free: the next school day")
        #expect(TimetableNav.entryNote(now: at(4, 8), shown: opens(4, 8), lessons: lessons) == "Ma nincs órád, ezért a következő órákat látod.")
    }

    @Test("sideways pages: a year either side of today and of the anchor, without gaps")
    func weekPages() {
        let today = budapest(2026, 12, 9), monday = budapest(2026, 12, 7)
        let pages = TimetableNav.weekPages(anchor: monday, today: today)
        #expect(pages.count == 105 && pages.first == monday.adding(days: -364) && pages.last == monday.adding(days: 364))
        #expect(zip(pages, pages.dropFirst()).allSatisfy { $0.adding(days: 7) == $1 }, "a week apart each, across DST")
        let far = monday.adding(days: 7 * 60)  // a notification's week past the year
        let both = TimetableNav.weekPages(anchor: far, today: today)
        #expect(both.first == pages.first && both.last == far.adding(days: 364), "today's year and the far week's, joined")
    }

    @Test("sideways: a week at an edge or off the pages re-centres them on it; one with neighbours keeps them")
    func pagerAnchor() throws {
        let today = budapest(2026, 12, 9), monday = budapest(2026, 12, 7)
        let pages = TimetableNav.weekPages(anchor: monday, today: today)
        #expect(TimetableNav.anchor(week: monday.adding(days: 7), anchor: monday, today: today) == monday)
        for edge in [try pages.at(0), try #require(pages.last), monday.adding(days: 7 * 80)] {
            let a = TimetableNav.anchor(week: edge, anchor: monday, today: today)
            let again = TimetableNav.weekPages(anchor: a, today: today)
            let i = again.firstIndex(of: edge)
            #expect(a == edge && i != nil && i! > 0 && i! < again.count - 1, "neighbours both sides of \(edge)")
        }
    }

    @Test("swiping crosses weeks at the ends")
    func stepAcrossWeeks() {
        let friday = budapest(2026, 11, 27)
        #expect(TimetableNav.step(day: monday, week: monday, lessonDays: schoolWeek, by: 1) == (monday, budapest(2026, 11, 24)))
        #expect(TimetableNav.step(day: friday, week: monday, lessonDays: schoolWeek, by: 1) == (budapest(2026, 11, 30), budapest(2026, 11, 30)))
        #expect(TimetableNav.step(day: monday, week: monday, lessonDays: schoolWeek, by: -1) == (lastMonday, budapest(2026, 11, 20)))
    }

    @Test("swiping from a day outside the strip goes to its first day, or back a week")
    func stepFromOutside() {
        #expect(TimetableNav.step(day: sunday, week: monday, lessonDays: schoolWeek, by: 1) == (monday, monday))
        #expect(TimetableNav.step(day: sunday, week: monday, lessonDays: schoolWeek, by: -1) == (lastMonday, budapest(2026, 11, 20)))
    }

    @Test("swiping back from Monday reaches a working Saturday")
    func stepBackToSaturday() {
        let saturday = budapest(2026, 11, 21)
        #expect(TimetableNav.step(day: monday, week: monday, lessonDays: schoolWeek.union([saturday]), by: -1) == (lastMonday, saturday))
    }

    // MARK: school break, Saturday 19 December 2026: lessons 14–18, the next week loaded and empty (#106–#109)

    let breakMonday = budapest(2026, 12, 14)
    var breakLessons: Set<Date> { Set((0..<5).map { breakMonday.adding(days: $0) }) }
    var breakSynced: Set<Date> { [breakMonday, breakMonday.adding(days: 7)] }

    @Test("#106 the free weekend before a known-empty week: Monday–Friday, nothing picked; a linked weekend day stays")
    func breakOverviewStrip() {
        let saturday = budapest(2026, 12, 19), sunday = budapest(2026, 12, 20)
        let weekdays = (0..<5).map { breakMonday.adding(days: $0) }
        for today in [saturday, sunday] {
            let opening = TimetableNav.openingDay(today: today, lessonDays: breakLessons, synced: breakSynced)
            #expect(opening == today, "stays on the weekend day (#52)")
            let keep = TimetableNav.kept(day: opening, today: today, lessonDays: breakLessons, synced: breakSynced, picked: false)
            #expect(keep == nil, "chosen automatically: no column of its own")
            #expect(TimetableNav.days(week: breakMonday, lessonDays: breakLessons, keep: keep) == weekdays)
            #expect(TimetableNav.isAtToday(day: opening, today: today, lessonDays: breakLessons, synced: breakSynced), "Ma: already there")
        }
        // a weekend day picked or linked on purpose keeps its column (#36/#53), also during the break
        let later = budapest(2027, 1, 9)
        #expect(TimetableNav.kept(day: later, today: saturday, lessonDays: breakLessons, synced: breakSynced, picked: false) == later)
        #expect(TimetableNav.kept(day: sunday, today: saturday, lessonDays: breakLessons, synced: breakSynced, picked: false) == sunday,
                "tomorrow, asked for: not the automatic day")
        // a working Saturday is its own column anyway
        #expect(TimetableNav.days(week: breakMonday, lessonDays: breakLessons.union([saturday]), keep: nil).last == saturday)
    }

    @Test("#116 'munkanap' marks a weekend day with real lessons only: not a free one, not an event alone")
    func workingWeekend() {
        let saturday = budapest(2026, 12, 19), sunday = budapest(2026, 12, 20), friday = budapest(2026, 12, 18)
        let free = breakLessons  // Monday–Friday lessons, a free weekend
        #expect(!TimetableNav.isWorkingWeekend(saturday, lessonDays: free) && !TimetableNav.isWorkingWeekend(sunday, lessonDays: free))
        #expect(TimetableNav.isWorkingWeekend(saturday, lessonDays: free.union([saturday])), "a working Saturday")
        let cancelled = TimetableNav.lessonDays([lesson("c", day: saturday, from: 540, cancelled: true)])
        #expect(TimetableNav.isWorkingWeekend(saturday, lessonDays: cancelled), "its lesson cancelled: still a working day")
        let event = TimetableNav.lessonDays([lesson("e", day: sunday, from: 0, event: true)])
        #expect(!TimetableNav.isWorkingWeekend(sunday, lessonDays: event), "a school-calendar event alone")
        #expect(!TimetableNav.isWorkingWeekend(friday, lessonDays: free), "weekdays never say it")
    }

    @Test("#113a coming back to the app redoes the automatic opening only while the day is still the automatic one, not picked")
    func reopensAutomatically() {
        let saturday = budapest(2026, 12, 19), friday = budapest(2026, 12, 18)
        #expect(TimetableNav.reopensAutomatically(day: saturday, autoSelected: saturday, picked: false), "the evening rule again")
        #expect(!TimetableNav.reopensAutomatically(day: saturday, autoSelected: saturday, picked: true), "the same date picked on purpose")
        #expect(!TimetableNav.reopensAutomatically(day: friday, autoSelected: saturday, picked: false), "moved elsewhere")
        #expect(!TimetableNav.reopensAutomatically(day: saturday, autoSelected: nil, picked: false), "opened by a link")
        // "Ma" leads to a day of its own: once that has passed, the day's rules again
        #expect(TimetableNav.reopensAutomatically(day: friday, autoSelected: saturday, picked: false, jumped: friday, today: saturday), "\"Ma\", next morning")
        #expect(!TimetableNav.reopensAutomatically(day: friday, autoSelected: saturday, picked: false, jumped: friday, today: friday), "\"Ma\", the same day")
        #expect(!TimetableNav.reopensAutomatically(day: friday, autoSelected: saturday, picked: true, jumped: friday, today: saturday), "picked since")
    }

    @Test("#113 the same free weekend day: chosen automatically, no column; picked on purpose (link, tap, month), its column")
    func breakDayAutomaticVersusPicked() {
        let saturday = budapest(2026, 12, 19), sunday = budapest(2026, 12, 20)
        for (today, day) in [(saturday, saturday), (sunday, sunday), (saturday, sunday)] {
            let opening = TimetableNav.openingDay(today: today, lessonDays: breakLessons, synced: breakSynced)
            let auto = TimetableNav.kept(day: day, today: today, lessonDays: breakLessons, synced: breakSynced, picked: false)
            let picked = TimetableNav.kept(day: day, today: today, lessonDays: breakLessons, synced: breakSynced, picked: true)
            #expect(auto == (day == opening ? nil : day), "\(day)")
            #expect(picked == day, "picked on purpose: always its own column")
            #expect(TimetableNav.days(week: breakMonday, lessonDays: breakLessons, keep: picked).last == day)
        }
    }

    @Test("#106 swiping from the free weekend after the strip: forward the next week, back its Friday")
    func stepFromWeekendAfterStrip() {
        let saturday = budapest(2026, 12, 19), friday = budapest(2026, 12, 18), next = budapest(2026, 12, 21)
        #expect(TimetableNav.step(day: saturday, week: breakMonday, lessonDays: breakLessons, by: 1) == (next, next))
        #expect(TimetableNav.step(day: saturday, week: breakMonday, lessonDays: breakLessons, by: -1) == (breakMonday, friday))
    }

    @Test("#107 the timetable is known up to the end of the loaded weeks in a row, never past a gap")
    func coverage() {
        let end = budapest(2026, 12, 27)
        #expect(TimetableNav.loadedUntil(week: breakMonday, loaded: breakSynced) == end)
        #expect(TimetableNav.loadedUntil(week: breakMonday, loaded: breakSynced.union([budapest(2027, 1, 4)])) == end, "not past a gap")
        #expect(TimetableNav.loadedUntil(week: budapest(2026, 12, 28), loaded: breakSynced) == nil, "not loaded: unknown")
        #expect(TimetableNav.untilText(end) == "december 27-ig" && TimetableNav.untilText(budapest(2027, 1, 3)) == "január 3-ig")
        #expect(TimetableNav.untilText(budapest(2027, 1, 1)) == "január 1-jéig", "the 1st: elsejéig")
    }

    // MARK: #117 the next school day past a break, told apart from how far the timetable is downloaded

    let breakNow = budapest(2026, 12, 19, 22, 34)
    var breakWeek: [Lesson] { (0..<5).map { lesson("b\($0)", day: breakMonday.adding(days: $0), from: 480) } }
    private func ahead(_ lessons: [Lesson], _ loaded: Set<Date>, after: Date? = nil, hidden: Set<String> = [],
                       search: TimetableNav.Search? = nil) -> TimetableNav.Ahead? {
        TimetableNav.ahead(after: after ?? breakNow, lessons: breakWeek + lessons, loaded: loaded, isHidden: { hidden.contains($0.id) }, search: search)
    }

    @Test("#117 past a break: the next lesson when a downloaded week has one; otherwise only how far the timetable is known")
    func nextSchoolDay() {
        let dec28 = budapest(2026, 12, 28), jan4 = budapest(2027, 1, 4), jan6 = budapest(2027, 1, 6)
        #expect(ahead([], breakSynced) == .unknown(budapest(2026, 12, 27)), "19 Dec: known to the 27th, nothing said past it")
        #expect(ahead([], breakSynced.union([dec28])) == .unknown(budapest(2027, 1, 3)), "28 Dec–3 Jan downloaded, empty")
        let monday = lesson("m", day: jan4, from: 480)
        #expect(ahead([monday], breakSynced.union([dec28, jan4])) == .lesson(jan4.addingTimeInterval(480 * 60)), "Monday 4 January")
        #expect(ahead([lesson("w", day: jan6, from: 600)], breakSynced.union([dec28, jan4])) == .lesson(jan6.addingTimeInterval(600 * 60)),
                "a lesson mid-week")
        #expect(ahead([monday], breakSynced.union([jan4])) == .unknown(budapest(2026, 12, 27)),
                "a missing week before it: never free across it")
        #expect(ahead([], [breakMonday]) == .unknown(budapest(2026, 12, 20)) && ahead([], []) == nil, "the week itself not loaded: nothing")
        // the same for the timetable's Saturday (from midnight) as for Home's evening
        #expect(ahead([monday], breakSynced.union([dec28, jan4]), after: budapest(2026, 12, 19)) == .lesson(jan4.addingTimeInterval(480 * 60)))
        #expect(TimetableNav.dayText(jan4) == "január 4., hétfő" && TimetableNav.dayText(budapest(2026, 12, 31)) == "december 31., csütörtök")
    }

    @Test("#117 hidden lessons aren't a break, a cancelled one isn't a lesson to go to, a school-calendar event isn't a lesson")
    func nextSchoolDayLessonKinds() {
        let dec28 = budapest(2026, 12, 28), jan4 = budapest(2027, 1, 4), jan5 = budapest(2027, 1, 5)
        let loaded = breakSynced.union([dec28, jan4])
        let hidden = lesson("h", day: jan4, from: 480), cancelled = lesson("c", day: jan4, from: 480, cancelled: true)
        let tuesday = lesson("t", day: jan5, from: 540)
        #expect(ahead([hidden], loaded, hidden: ["h"]) == .onlyHidden, "only hidden lessons ahead")
        #expect(ahead([hidden, tuesday], loaded, hidden: ["h"]) == .lesson(jan5.addingTimeInterval(540 * 60)), "the first one shown")
        #expect(ahead([cancelled, tuesday], loaded) == .lesson(jan5.addingTimeInterval(540 * 60)), "a cancelled Monday: Tuesday")
        #expect(ahead([cancelled], loaded) == .unknown(budapest(2027, 1, 10)), "cancelled only: nothing to go to")
        #expect(ahead([lesson("e", day: jan4, from: 0, event: true)], loaded) == .unknown(budapest(2027, 1, 10)), "an event alone")
        // what Home already counts as ahead: a lesson going on now
        #expect(ahead([], breakSynced, after: budapest(2026, 12, 18, 8, 10)) == .lesson(budapest(2026, 12, 18, 8)))
    }

    @Test("#117 while later weeks are looked at, and when one failed, the known part is said as such")
    func nextSchoolDaySearch() {
        let end = budapest(2026, 12, 27), jan4 = budapest(2027, 1, 4)
        let dec28 = budapest(2026, 12, 28)
        #expect(ahead([], breakSynced, search: .running(dec28)) == .searching(end))
        #expect(ahead([], breakSynced, search: .failed(dec28)) == .failed(end))
        #expect(ahead([], breakSynced, search: .done) == .unknown(end))
        // #122 only the week right after what is known: a gap since downloaded, or another week's end, isn't it
        #expect(ahead([], breakSynced.union([dec28]), search: .failed(dec28)) == .unknown(budapest(2027, 1, 3)))
        #expect(ahead([], [budapest(2027, 2, 1)], after: budapest(2027, 2, 1), search: .failed(dec28)) == .unknown(budapest(2027, 2, 7)))
        #expect(ahead([lesson("m", day: jan4, from: 480)], breakSynced.union([dec28, jan4]), search: .failed(dec28))
                == .lesson(jan4.addingTimeInterval(480 * 60)), "a known lesson stands")
    }

    @Test("#117 which week to download next: one at a time past this and next week, at most four, never over a gap")
    func weekToSearch() {
        let dec28 = budapest(2026, 12, 28)
        let search = { (loaded: Set<Date>, lessons: [Lesson]) in
            TimetableNav.weekToSearch(now: self.breakNow, ahead: self.ahead(lessons, loaded))
        }
        #expect(search(breakSynced, []) == dec28)
        #expect(search(breakSynced.union([dec28]), []) == budapest(2027, 1, 4))
        let four = breakSynced.union((0..<4).map { dec28.adding(days: 7 * $0) })
        #expect(search(four, []) == nil, "four weeks past next week: the limit")
        #expect(search(breakSynced.union([dec28]), [lesson("l", day: dec28, from: 480)]) == nil, "a lesson found: done")
        #expect(search([breakMonday], []) == nil, "next week itself missing: not searched past")
        #expect(search(breakSynced, [lesson("n", day: budapest(2026, 12, 22), from: 480)]) == nil, "a lesson next week")
        #expect(TimetableNav.weekToSearch(now: breakNow, ahead: .searching(budapest(2026, 12, 27))) == nil)
    }

    @Test("a past free week says nothing about what is ahead when the known weeks end before today")
    func saysAhead() {
        let today = budapest(2026, 12, 24)
        #expect(!TimetableNav.saysAhead(.unknown(budapest(2026, 11, 1)), today: today))
        #expect(!TimetableNav.saysAhead(.searching(budapest(2026, 11, 1)), today: today))
        #expect(!TimetableNav.saysAhead(.failed(budapest(2026, 11, 1)), today: today))
        #expect(TimetableNav.saysAhead(.unknown(budapest(2027, 1, 3)), today: today))
        #expect(TimetableNav.saysAhead(.unknown(today), today: today))
        #expect(TimetableNav.saysAhead(.lesson(budapest(2027, 1, 4, 8)), today: today))
    }

    @Test("day letters tell Wednesday and Saturday apart", arguments: zip(7...13, ["H", "K", "Sz", "Cs", "P", "Szo", "V"]))
    func dayLetter(_ day: Int, _ letter: String) {
        #expect(budapest(2026, 12, day).dayLetter == letter)
    }

    @Test("#35 back into an unloaded week lands on its last school day once it loads, a working Saturday too")
    func backOntoWorkingSaturday() {
        let monday = budapest(2026, 12, 7)
        let (week, day) = TimetableNav.step(day: monday, week: monday, lessonDays: [], by: -1)
        #expect(day == monday.adding(days: -3), "Friday while unknown")
        let saturday = monday.adding(days: -2)
        #expect(TimetableNav.landing(asked: (week, day), week: week, day: day, lessonDays: [saturday]) == saturday)
        #expect(TimetableNav.landing(asked: (week, day), week: week, day: monday.adding(days: -5), lessonDays: [saturday]) == monday.adding(days: -5),
                "a day picked meanwhile stays")
        #expect(TimetableNav.landing(asked: nil, week: week, day: day, lessonDays: [saturday]) == day)
    }

    @Test("#36 a linked free weekend day is in the strip")
    func linkedWeekendDay() {
        let saturday = budapest(2026, 12, 19)
        #expect(TimetableNav.days(week: saturday.startOfWeek, lessonDays: [], keep: saturday).contains(saturday))
        #expect(!TimetableNav.days(week: saturday.startOfWeek, lessonDays: [], keep: nil).contains(saturday))
    }

    @Test("#37 with every week known and empty, it stays on today with no 'next school day' note")
    func emptyHolidayWeeks() {
        let monday = budapest(2026, 12, 7)
        let now = monday.addingTimeInterval(9 * 3600)
        let day = TimetableNav.entryDay(now: now, lessons: [], synced: [monday, monday.adding(days: 7)])
        #expect(day == monday)
        #expect(TimetableNav.entryNote(now: now, shown: day, lessons: []) == nil)
        // the next week unknown: Friday evening still moves on to Monday
        let friday = monday.adding(days: 4)
        let l = lesson("x", day: friday, from: 480)
        #expect(TimetableNav.entryDay(now: friday.addingTimeInterval(20 * 3600), lessons: [l], synced: [monday]) == monday.adding(days: 7))
    }

    @Test("#52 a known-empty weekend stays on its day with no 'next teaching day'; an unknown next week still moves on")
    func emptyWeekend() {
        let monday = budapest(2026, 12, 7)
        let saturday = budapest(2026, 12, 12), sunday = budapest(2026, 12, 13), next = budapest(2026, 12, 14)
        for day in [saturday, sunday] {
            let now = day.addingTimeInterval(10 * 3600)
            for synced in [Set([monday, next]), Set([monday, next, next.adding(days: 7)])] {  // one break week, two
                let shown = TimetableNav.entryDay(now: now, lessons: [], synced: synced)
                #expect(shown == day, "\(day) \(synced.count)")
                #expect(TimetableNav.openingDay(today: day, lessonDays: [], synced: synced) == day)
                #expect(TimetableNav.weekendNote(today: day, shown: shown, lessonDays: [], synced: synced) == nil)
                #expect(TimetableNav.entryNote(now: now, shown: shown, lessons: []) == nil)
            }
            #expect(TimetableNav.entryDay(now: now, lessons: [], synced: [monday]) == next, "next week unknown: Monday, as before")
            #expect(TimetableNav.openingDay(today: day, lessonDays: [], synced: [monday]) == next)
            #expect(TimetableNav.weekendNote(today: day, shown: next, lessonDays: [], synced: [monday]) != nil)
        }
    }

    @Test("#175 a Saturday opening on a working Sunday says why, not \"the next week\"")
    func workingSundayNote() {
        let sat = budapest(2026, 12, 19), sun = budapest(2026, 12, 20)
        let lessons = [lesson("s", day: sun, from: 480)]
        #expect(TimetableNav.entryNote(now: sat.addingTimeInterval(9 * 3600), shown: sun, lessons: lessons)?.contains("jövő hetet") != true)
    }

    @Test("AUD-023 the week's title: one month named once, and every school week's on one line at the default text")
    func weekTitles() {
        #expect(TimetableNav.weekTitle(budapest(2026, 12, 21), budapest(2026, 12, 25)) == "dec. 21–25.")
        #expect(TimetableNav.weekTitle(budapest(2026, 12, 28), budapest(2027, 1, 1)) == "dec. 28. – jan. 1.")
        for i in 0..<42 {
            let week = budapest(2026, 8, 31).adding(days: 7 * i)
            for last in 4...6 {  // a working Saturday or Sunday too
                let title = TimetableNav.weekTitle(week, week.adding(days: last))
                #expect(title.width(.headline, .large) <= TimetableNav.titleWidth, "\(title): \(title.width(.headline, .large))")
            }
        }
    }

    // MARK: The running break in today's list

    private let school = budapest(2026, 12, 7)
    private func at(_ id: String, _ h: Int, _ m: Int, number: Int? = 1, cancelled: Bool = false) -> Lesson {
        lesson(id, day: school, from: h * 60 + m, number: number, cancelled: cancelled)
    }
    private func now(_ h: Int, _ m: Int, _ s: Int = 0) -> Date { budapest(2026, 12, 7, h, m).addingTimeInterval(Double(s)) }
    /// 8:00–8:45 and 8:55–9:40.
    private var two: [Lesson] { [at("a", 8, 0), at("b", 8, 55, number: 2)] }

    @Test("a break runs from the minute a lesson ends until the next one starts, and at no other time")
    func breakMinutes() {
        let first = HomeLogic.pause(two, now: now(8, 45))
        #expect(first?.kind == .gap && first?.lesson.id == "b")
        #expect(HomeLogic.pause(two, now: now(8, 54, 59))?.kind == .gap)
        for t in [now(8, 44, 59), now(8, 55), now(7, 59), now(9, 40), now(15, 0)] {
            #expect(HomeLogic.pause(two, now: t) == nil, "\(t.time): in a lesson, before the first or after the last")
        }
    }

    @Test("a free period only on Home's evidence: a lesson number missing or a cancelled lesson in the gap")
    func breakOrFreePeriod() {
        #expect(HomeLogic.pause([at("a", 8, 0), at("c", 9, 50, number: 3)], now: now(9, 0))?.kind == .free)
        #expect(HomeLogic.pause([at("a", 8, 0), at("b", 11, 0, number: 2)], now: now(9, 0))?.kind == .gap, "long, but nothing says free")
        let cancelled = [at("a", 8, 0), at("x", 8, 55, number: 2, cancelled: true), at("c", 9, 50, number: 3)]
        for t in [now(8, 50), now(9, 10)] {
            let free = HomeLogic.pause(cancelled, now: t)
            #expect(free?.kind == .free && free?.lesson.id == "c", "\(t.time): nothing to go to before c")
        }
        #expect(HomeLogic.pause(two + [at("x", 9, 50, number: 3, cancelled: true)], now: now(8, 50))?.kind == .gap, "cancelled after it")
        // a timetable not confirmed today can't know of a free period, as on Home; a plain break it still says
        #expect(HomeLogic.pause(cancelled, now: now(9, 10), freshness: .incomplete) == nil)
        #expect(HomeLogic.pause(two, now: now(8, 50), freshness: .incomplete)?.kind == .gap)
    }

    @Test("a hidden lesson is neither what the break leads to nor a free period's evidence")
    func breakWithHidden() {
        let day = [at("a", 8, 0), at("h", 8, 55, number: 2), at("c", 9, 50, number: 3)]
        let pause = HomeLogic.pause(day, now: now(9, 0), isHidden: { $0.id == "h" })
        #expect(pause?.kind == .gap && pause?.lesson.id == "c")
        #expect(HomeLogic.pause(two, now: now(8, 50), isHidden: { $0.id == "b" }) == nil, "nothing left to go to")
    }

    @Test("a day without lessons has no break")
    func breakWithoutLessons() {
        #expect(HomeLogic.pause([], now: now(10, 0)) == nil)
        #expect(HomeLogic.pause([lesson("e", day: school, from: 0, event: true)], now: now(10, 0)) == nil)
    }
}
