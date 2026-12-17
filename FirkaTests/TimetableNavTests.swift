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
        #expect(TimetableNav.entryNote(now: budapest(2026, 12, 12, 9), shown: shown, lessons: lessons) == "Hétvége van: a következő tanítási nap órái")
    }

    @Test("a free weekday morning opens the next school day with a note")
    func freeWeekdayMorning() {
        let friday = budapest(2026, 11, 27), saturday = friday.adding(days: 1)
        let lessons = [lesson("s", day: saturday, from: 8 * 60)]
        let morning = budapest(2026, 11, 27, 8)
        let shown = TimetableNav.entryDay(now: morning, lessons: lessons, synced: [monday])
        #expect(shown == saturday)
        #expect(TimetableNav.entryNote(now: morning, shown: shown, lessons: lessons) == "Ma nincs órád: a következő tanítási nap órái")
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
        #expect(TimetableNav.entryNote(now: at(4, 8), shown: opens(4, 8), lessons: lessons) == "Ma nincs órád: a következő tanítási nap órái")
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
    func pagerAnchor() {
        let today = budapest(2026, 12, 9), monday = budapest(2026, 12, 7)
        let pages = TimetableNav.weekPages(anchor: monday, today: today)
        #expect(TimetableNav.anchor(week: monday.adding(days: 7), anchor: monday, today: today) == monday)
        for edge in [pages.first!, pages.last!, monday.adding(days: 7 * 80)] {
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

    @Test("day letters tell Wednesday and Saturday apart", arguments: zip(7...13, ["H", "K", "Sz", "Cs", "P", "Szo", "V"]))
    func dayLetter(_ day: Int, _ letter: String) {
        #expect(budapest(2026, 12, day).dayLetter == letter)
    }

    @Test("Hétvégék: Mindig shows Saturday and Sunday every week; Automatikus as before; a working weekend always")
    func alwaysWeekends() {
        let week = budapest(2026, 12, 14), saturday = week.adding(days: 5), sunday = week.adding(days: 6)
        let weekdays = (0..<5).map { week.adding(days: $0) }
        #expect(TimetableNav.days(week: week, lessonDays: []) == weekdays, "Automatikus: Monday to Friday")
        #expect(TimetableNav.days(week: week, lessonDays: [], alwaysWeekends: true) == weekdays + [saturday, sunday])
        #expect(TimetableNav.days(week: week, lessonDays: [saturday]) == weekdays + [saturday], "a working Saturday shows anyway")
        #expect(TimetableNav.days(week: week, lessonDays: [], keep: sunday) == weekdays + [sunday], "a linked Sunday stays")
    }
}
