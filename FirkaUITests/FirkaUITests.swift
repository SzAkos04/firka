import XCTest

/// The real app, tapped through in demo mode (fake data, no KRÉTA account, no network).
/// Catches what unit tests can't: a screen that crashes, a button that does nothing, wrong navigation.
@MainActor
final class FirkaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["FIRKA_DEMO"] = "1"  // fresh demo data on every launch
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        app.launchEnvironment["FIRKA_TIMETABLE_ENTRY_NOW"] = ISO8601DateFormatter().string(from: calendar.startOfDay(for: Date()))
    }

    /// Each test's first launch, with its fixture: setUp doesn't launch, so a test that needs another fixture than the
    /// default demo doesn't pay for a launch it throws away.
    private func launch(_ env: [String: String] = [:]) {
        app.launchEnvironment.merge(env) { $1 }
        app.launch()
    }

    private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
    private var weekTitle: XCUIElement { app.staticTexts["weekTitle"] }

    /// Lists animate: wait until the query has `n` matches. Checks right away first, since XCTest's
    /// predicate waits look only once a second.
    private func wait(_ q: XCUIElementQuery, count op: String, _ n: Int, _ message: String = "") {
        let p = NSPredicate(format: "count \(op) \(n)")
        if p.evaluate(with: q) { return }
        let e = expectation(for: p, evaluatedWith: q)
        e.expectationDescription = message
        wait(for: [e], timeout: 5)
    }

    /// Waits for `p` on `e`; checks right away first (XCTest's predicate waits look only once a second).
    private func until(_ p: NSPredicate, _ e: XCUIElement, _ message: String) {
        if p.evaluate(with: e) { return }
        let x = expectation(for: p, evaluatedWith: e)
        x.expectationDescription = message
        wait(for: [x], timeout: 5)
    }

    /// Until `e` stops moving (a scroll coming to rest), at most a second.
    private func settle(_ e: XCUIElement) {
        var last = e.frame
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.1)
            if e.frame == last { return }
            last = e.frame
        }
    }

    /// `waitForExistence`, but without its first second of waiting when the element is already there.
    private func shows(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }

    func testEveningTimetableAndDatedLink() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        let evening = calendar.date(byAdding: .hour, value: 18, to: monday)!
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": ISO8601DateFormatter().string(from: evening)])
        tab("Órarend")
        let selected = app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch
        XCTAssertTrue(shows(selected) && selected.label.contains("kedd"))
        let key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.timeZone = calendar.timeZone
        key.dateFormat = "yyyy-MM-dd"
        app.open(URL(string: "firka://timetable/\(key.string(from: monday))")!)
        XCTAssertTrue(shows(selected) && selected.label.contains("hétfő"))
    }

    /// The free-days fixture (FIRKA_DEMO=freeDays) on screen: a cancelled working Saturday, a dated link to the next
    /// week, and a free Friday morning that moves on, says why, and "Ma" goes back to it. Which day opens at each hour
    /// of the week is TimetableNavTests.freeDaysDemo (same fixture, no launches).
    func testEveningAfterCancelledOrFreeDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        let iso = ISO8601DateFormatter()
        let at = { (days: Int, h: Int) in iso.string(from: calendar.date(byAdding: .hour, value: days * 24 + h, to: monday)!) }
        let selected = { (day: String) in
            self.app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true AND label CONTAINS %@", day)).firstMatch
        }
        launch(["FIRKA_DEMO": "freeDays", "FIRKA_TIMETABLE_ENTRY_NOW": at(5, 9)])
        tab("Órarend")
        XCTAssertTrue(shows(selected("szombat")), "Saturday 09:00, its only lesson cancelled: still Saturday")
        XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier == 'lessonRow' AND label CONTAINS[c] 'elmarad'")).firstMatch),
                      "shown as cancelled")
        // a dated notification tap opens its own day, in another week
        let key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.timeZone = calendar.timeZone
        key.dateFormat = "yyyy-MM-dd"
        let nextMonday = monday.addingTimeInterval(7 * 86400)
        app.open(URL(string: "firka://timetable/\(key.string(from: nextMonday))")!)
        XCTAssertTrue(shows(selected("hétfő")), "the link's Monday")
        XCTAssertTrue(weekTitle.label.contains(calendar.component(.day, from: nextMonday).description), "next week's strip: \(weekTitle.label)")
        // a known free Friday in the morning: moved on, says why, and "Ma" goes back to the Friday
        relaunch(["FIRKA_TIMETABLE_ENTRY_NOW": at(4, 8)])
        tab("Órarend")
        XCTAssertTrue(shows(selected("szombat")), "Friday 08:00, free: the next school day")
        let note = app.staticTexts["entryNote"]
        XCTAssertTrue(shows(note) && note.label == "Ma nincs órád: a következő tanítási nap órái", note.label)
        app.buttons["Ma"].tap()
        XCTAssertTrue(shows(selected("péntek")), "\"Ma\": the free Friday itself")
    }

    /// The timetable on screen when the app goes to the background in the morning and comes back in the evening.
    func testTimetableBackInTheEvening() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        let iso = ISO8601DateFormatter()
        let at = { (h: Int) in iso.string(from: calendar.date(byAdding: .hour, value: h, to: monday)!) }
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": at(9), "FIRKA_TIMETABLE_RETURN_NOW": at(18)])
        tab("Órarend")
        let selected = { (day: String) in
            self.app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true AND label CONTAINS %@", day)).firstMatch
        }
        XCTAssertTrue(shows(selected("hétfő")), "in the morning: today")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selected("kedd")), "back after the last lesson: the next school day")
        // a day picked by hand stays
        app.buttons.matching(NSPredicate(format: "identifier == 'day' AND label CONTAINS 'szerda'")).firstMatch.tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selected("szerda")), "picked by hand: kept")
        // a dated link opened from the background still wins
        let key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.timeZone = calendar.timeZone
        key.dateFormat = "yyyy-MM-dd"
        XCUIDevice.shared.press(.home)
        app.open(URL(string: "firka://timetable/\(key.string(from: monday))")!)
        XCTAssertTrue(shows(selected("hétfő")), "the link's day")
    }

    func testEveryTabOpens() {
        launch()
        XCTAssertTrue(app.staticTexts["Szia, Elek!"].exists || app.staticTexts["Jó reggelt, Elek!"].exists || app.staticTexts["Jó estét, Elek!"].exists)
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        tab("Jegyek")
        for _ in 0..<3 where !app.buttons["Tantárgyak"].exists { app.swipeUp(velocity: .slow) }  // the picker is under the summary
        XCTAssertTrue(shows(app.buttons["Tantárgyak"]))
        tab("Hiányzások")
        XCTAssertTrue(shows(app.staticTexts["Késés, perc"]))
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["Beállítások"]))
    }

    /// Text must stand out from its background in light and dark mode alike (a colour that only works on one of them
    /// is invisible on the other). iOS's own accessibility audit measures it on every main screen.
    func testContrastInLightAndDarkMode() throws {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }  // the simulator keeps it: leave it as the other tests expect
        launch(["FIRKA_DEMO": "reportCard"])  // with half-year grades, so the report card is there to check
        let gradesPicker = { for _ in 0..<4 where !self.app.buttons["Legutóbbiak"].exists { self.app.swipeUp(velocity: .slow) } }
        // name, how to get there, how to leave it as the next one expects
        let screens: [(String, () -> Void, () -> Void)] = [
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Órarend", { self.tab("Órarend") }, {}),
            ("Órarend, hónap", { self.tab("Órarend"); self.app.buttons["Hónap"].tap() }, { self.app.buttons["Hét"].tap() }),
            ("Jegyek", { self.tab("Jegyek") }, {}),
            // audited where the picker leaves it: the report card's rows under it; Tantárgyak (and Matematika) right there
            ("Bizonyítvány", { self.tab("Jegyek"); gradesPicker(); self.app.buttons["Bizonyítvány"].tap() },
             { self.app.buttons["Tantárgyak"].firstMatch.tap() }),
            ("Matematika", { self.openMath() }, { self.tab("Jegyek") }),
            ("Hiányzások", { self.tab("Hiányzások") }, {}),
            ("Hiányzások, tantárgyak", { self.tab("Hiányzások"); self.app.buttons["Tantárgyak"].tap() }, { self.app.buttons["Mind"].tap() }),
            ("Egyebek", { self.tab("Egyebek") }, {}),
            ("Beállítások", { self.tab("Egyebek"); self.app.buttons["Beállítások"].tap() }, { self.tab("Egyebek") }),
        ]
        try audit(screens)
    }

    /// The university screens (FIRKA_DEMO=neptun), light and dark.
    func testUniversityContrastInLightAndDarkMode() throws {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "neptun"])
        try audit([
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Órarend", { self.tab("Órarend") }, {}),
            ("Jegyek", { self.tab("Jegyek") }, {}),
            ("Vizsgák", { self.tab("Vizsgák") }, {}),
            ("Egyebek", { self.tab("Egyebek") }, {}),
        ])
    }

    /// Low-contrast text on each screen, in light and dark mode: name, how to get there, how to leave it.
    private func audit(_ screens: [(String, () -> Void, () -> Void)]) throws {
        var found: [String] = []
        for mode in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = mode
            for (screen, open, leave) in screens {
                open()
                defer { leave() }
                settle(app.navigationBars.firstMatch)  // a scroll and the large title come to rest
                let tabBar = app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -60)  // with the fade above it
                let barBottom = app.navigationBars.firstMatch.frame.maxY  // rows scrolled up under it or the status bar
                try app.performAccessibilityAudit(for: .contrast) { issue in
                    // Not ours to fix: iOS's own secondary greys ("nearly passed"), disabled controls (meant to be faint),
                    // rows scrolled under the see-through tab bar or into the fade above it.
                    let ignore = issue.compactDescription.contains("nearly") || issue.element?.isEnabled == false
                        || issue.element.map { $0.frame.intersects(tabBar) || $0.frame.minY < barBottom } == true
                    if !ignore {
                        found.append("\(mode == .dark ? "sötét" : "világos") · \(screen): \(issue.element?.label ?? "?") – \(issue.compactDescription)")
                    }
                    return true  // collect all of them, report below
                }
            }
        }
        XCTAssertTrue(found.isEmpty, "low contrast:\n" + found.joined(separator: "\n"))
    }

    /// Changing weeks selects Monday (today's week: today); "Ma" goes back to where the timetable opened, and is off there.
    func testWeekChangeSelectsMondayAndMaGoesBack() {
        launch()
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let opening = weekTitle.label
        let ma = app.navigationBars.buttons["Ma"]
        let days = app.buttons.matching(identifier: "day")
        var selected: String? { days.allElementsBoundByIndex.first { $0.isSelected }?.label }
        let openingDay = selected
        XCTAssertFalse(ma.isEnabled, "already where Ma leads")
        XCTAssertEqual(days.count, 5)

        // not the opening day: on a Wednesday, Wednesday is today and Ma rightly stays off
        let (other, name) = openingDay?.contains("szerda") == true ? (3, "csütörtök") : (2, "szerda")
        days.element(boundBy: other).tap()
        XCTAssertTrue(selected?.contains(name) == true)
        XCTAssertTrue(ma.isEnabled)
        app.buttons["nextWeek"].tap()
        XCTAssertNotEqual(weekTitle.label, opening)
        XCTAssertTrue(selected?.contains("hétfő") == true, "a new week starts on Monday")
        app.buttons["previousWeek"].tap()
        XCTAssertEqual(weekTitle.label, opening)
        XCTAssertEqual(selected, openingDay, "back on today's week: today")
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(selected?.contains("hétfő") == true)

        ma.tap()
        XCTAssertEqual(weekTitle.label, opening)
        XCTAssertEqual(selected, openingDay)
        XCTAssertFalse(ma.isEnabled)
    }

    /// The week arrows sit by the title, not above Monday and Friday, so a thumb doesn't hit the wrong one.
    func testWeekArrowsAreAwayFromTheEdgeDays() {
        launch()
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let days = app.buttons.matching(identifier: "day")
        let first = days.element(boundBy: 0).frame, last = days.element(boundBy: days.count - 1).frame
        let prev = app.buttons["previousWeek"].frame, next = app.buttons["nextWeek"].frame
        XCTAssertGreaterThan(prev.midX, first.maxX, "the back arrow isn't above Monday")
        XCTAssertLessThan(next.midX, last.minX, "the forward arrow isn't above the last day")
        XCTAssertLessThanOrEqual(max(prev.maxY, next.maxY), first.minY, "the arrows don't reach into the day strip")
        for f in [prev, next] { XCTAssertGreaterThanOrEqual(min(f.width, f.height), 44, "a full-size tap target") }
    }

    /// The lessons start right under the day strip, no empty band between them.
    func testLessonsSitUnderTheDayStrip() {
        launch()
        tab("Órarend")
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(row))
        let gap = row.frame.minY - app.buttons.matching(identifier: "day").firstMatch.frame.maxY
        XCTAssertLessThanOrEqual(gap, 24, "gap under the strip: \(gap) pt")
    }

    func testAnnouncedTestInTheDayList() {
        launch()
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        // the demo's test is on Thursday of this week; on a free weekend the timetable opens on the next one
        if Calendar.current.isDateInWeekend(Date()) { app.buttons["previousWeek"].tap() }
        app.buttons.matching(identifier: "day").element(boundBy: 3).tap()
        // the row reads out as one: subject, time, room, then the test
        let row = app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "label CONTAINS 'Írásbeli témazáró · Az Árpád-kor'"))
        XCTAssertTrue(shows(row.firstMatch), "the day's test, not only a dot on the strip")
        XCTAssertEqual(row.count, 1, "in its lesson's row, not a row of its own above the lessons")
    }

    func testAbsenceFilterDetailAndSubjects() {
        launch()
        tab("Hiányzások")
        app.buttons["Igazolandó"].tap()
        let rows = app.buttons.matching(identifier: "absenceRow")
        XCTAssertTrue(shows(rows.firstMatch))
        XCTAssertEqual(rows.count, 1, "only the one to excuse")
        rows.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítette"]), "the detail says who recorded it")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Tantárgyak"].tap()
        XCTAssertTrue(shows(app.staticTexts.matching(identifier: "absenceSubject").firstMatch))
        app.buttons["Igazolatlan"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs igazolatlan hiányzásod"]), "an empty tab says so, not a blank page")
    }

    /// The largest text sizes: fixed widths grow with the text instead of squeezing it.
    func testLargeTextGrowsTheWeekTitle() {
        launch()
        let normal = weekTitleWidth()
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        XCTAssertGreaterThan(weekTitleWidth(), normal * 1.3)
        XCTAssertTrue(app.buttons["nextWeek"].isHittable && app.buttons["previousWeek"].isHittable, "the arrows stay on screen")
    }

    private func weekTitleWidth() -> CGFloat {
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        return weekTitle.frame.width
    }

    func testMonthViewAndBack() {
        launch()
        tab("Órarend")
        app.buttons["Hónap"].tap()
        XCTAssertFalse(weekTitle.exists)
        let ma = app.navigationBars.buttons["Ma"]
        XCTAssertFalse(ma.isEnabled, "already on today, like the week view")
        app.buttons["Következő hónap"].tap()
        XCTAssertTrue(ma.isEnabled)
        app.buttons["Előző hónap"].tap()
        app.buttons["Előző hónap"].tap()
        ma.tap()
        XCTAssertFalse(ma.isEnabled)
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(weekTitle))
    }

    /// Órarend › Időrács: the day as a time grid in the week and month views, the picked day kept, the choice remembered.
    func testDayTimeline() {
        launch()
        tab("Órarend")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch), "the list by default")
        let dayShown = app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch.label
        app.buttons["dayLayout"].tap()
        app.buttons["Időrács"].tap()
        let block = app.buttons.matching(identifier: "timelineBlock").firstMatch
        XCTAssertTrue(shows(block), "the day's lessons as blocks")
        XCTAssertFalse(app.buttons.matching(identifier: "lessonRow").firstMatch.exists)
        XCTAssertTrue(block.label.contains("–"), "subject and time read out: \(block.label)")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch.label, dayShown,
                       "the same day")
        block.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "a block opens its lesson")
        app.buttons["BackButton"].tap()
        app.buttons["Hónap"].tap()
        XCTAssertTrue(shows(block), "the month view's picked day too")
        app.buttons["Hét"].tap()

        app.terminate()
        app.launchEnvironment["FIRKA_DEMO"] = nil  // the demo as it was left: the setting not reset
        app.launch()
        tab("Órarend")
        XCTAssertTrue(shows(block), "remembered")
        app.buttons["dayLayout"].tap()
        app.buttons["Lista"].tap()
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch), "back to the list")
    }

    /// Beállítások › Naptár: off by default; turning it on first says why full calendar access is asked for, and
    /// "Mégse" leaves it off (no system prompt, nothing written).
    func testCalendarExportExplainsBeforeAsking() {
        app.resetAuthorizationStatus(for: .calendar)
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let toggle = app.switches["calendarToggle"]
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        XCTAssertEqual(toggle.value as? String, "0", "opt-in")
        toggle.switches.firstMatch.tap()
        let why = app.alerts["Hozzáférés a naptárhoz"]
        XCTAssertTrue(shows(why), "the reason before the system's question")
        why.buttons["Mégse"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["calendarRefresh"].exists)
    }

    func testLiveActivitySwitchFlips() {
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let toggle = app.switches["Mai órák a zárolt képernyőn"]
        XCTAssertTrue(shows(toggle))
        let before = toggle.value as? String
        toggle.switches.firstMatch.tap()
        XCTAssertNotEqual(toggle.value as? String, before, "the switch shows the new setting")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, before)
    }

    /// With eight new grades the lesson card comes first, its room in view; a long university subject keeps its room.
    func testLessonCardFirstWithManyNewGrades() {
        launch(["FIRKA_DEMO": "1", "FIRKA_HIDE_NEWEST": "8"])
        let card = app.buttons["nowCard"]
        XCTAssertTrue(shows(card))
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(card.frame), "the card in view at first, not under the new grades")
        let newGrades = app.buttons.matching(identifier: "newGradeRow").firstMatch
        if newGrades.exists { XCTAssertLessThan(card.frame.minY, newGrades.frame.minY, "the lesson before the new grades") }
        XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "newGradeRow").count, 3, "the rest behind one row")
        card.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "the card opens the lesson")

        relaunch(["FIRKA_DEMO": "neptun"])
        let uni = app.buttons["nowCard"]
        XCTAssertTrue(shows(uni))
        XCTAssertTrue(["K.287", "IB.025", "F29", "QBF13"].contains { uni.label.contains($0) }, "the room whole: \(uni.label)")
    }

    /// Offline: a week that failed to download says so instead of "Nincs óra", in the week and month views.
    func testFailedWeekIsNotAFreeDay() {
        launch(["FIRKA_DEMO": "offline"])
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "lessonRow").firstMatch), "the cached week")
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        let failed = app.staticTexts["Nem sikerült betölteni"]
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.staticTexts["Nincs óra"].exists)
        app.swipeDown()  // retry: still offline
        XCTAssertTrue(shows(failed, timeout: 10))
        let retry = app.buttons["timetableRetry"]
        XCTAssertTrue(shows(retry), "the way to try again, under the message")
        retry.tap()
        XCTAssertTrue(shows(failed, timeout: 10), "still offline: failed again, not a free day")
        XCTAssertFalse(app.staticTexts["Nincs óra"].exists)
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        app.buttons["Következő hónap"].tap()
        XCTAssertTrue(shows(failed, timeout: 10), "the month view too")
        XCTAssertTrue(shows(retry), "the month view's retry")
        retry.tap()
        XCTAssertTrue(shows(failed, timeout: 10))
    }

    func testGradesNeverLoadedOfferRetry() {
        launch(["FIRKA_DEMO": "offlineFirst"])
        tab("Jegyek")
        let failed = app.staticTexts["Nem sikerült betölteni"]
        XCTAssertTrue(shows(failed, timeout: 10), "nothing has loaded yet: not \"no grades\"")
        XCTAssertFalse(app.staticTexts["Még nincs jegyed"].exists)
        app.buttons["gradesRetry"].tap()
        XCTAssertTrue(shows(failed, timeout: 10), "still offline")
    }

    func testTimetableKeepsTheDayAcrossViews() {
        launch()
        tab("Órarend")
        let initialWeek = weekTitle.label
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        // a weekday from the 10th on: the week view moves a free weekend day on to Monday
        let cal = Calendar.current, next = cal.date(byAdding: .month, value: 1, to: Date())!
        var n = 10
        while cal.isDateInWeekend(cal.date(from: DateComponents(year: cal.component(.year, from: next), month: cal.component(.month, from: next), day: n))!) { n += 1 }
        let day = app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1)
        XCTAssertTrue(shows(day))
        let picked = day.label
        day.tap()
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(weekTitle))
        XCTAssertNotEqual(weekTitle.label, initialWeek, "the picked day's week, not this one")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch.exists)
        app.buttons["Hónap"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "monthDay").matching(NSPredicate(format: "label == %@ AND isSelected == true", picked)).firstMatch.exists,
                      "back in the month: the same day still picked")
    }

    /// A university's mailbox: no KRÉTA sources to pick, both messages from the menu and by search, and a search
    /// with no result cleared in one tap.
    func testUniversityMessages() {
        launch(["FIRKA_DEMO": "neptun"])
        tab("Egyebek")
        app.buttons["Üzenetek"].tap()
        XCTAssertTrue(shows(app.staticTexts["Vizsgajelentkezés megnyílt"]))
        XCTAssertTrue(app.staticTexts["Órarendváltozás"].exists)
        XCTAssertFalse(app.buttons["Faliújság"].exists, "no KRÉTA sources")
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zzz")
        XCTAssertTrue(shows(app.staticTexts["Nincs találat"]))
        app.buttons["clearMessageSearch"].tap()
        XCTAssertTrue(shows(app.staticTexts["Órarendváltozás"]))
        search.tap()
        search.typeText("Vizsga")
        XCTAssertTrue(shows(app.staticTexts["Vizsgajelentkezés megnyílt"]))
        XCTAssertFalse(app.staticTexts["Órarendváltozás"].exists)
    }

    /// Every grade hidden isn't "no grades": the rows to flip are there, their values unsaid until flipped,
    /// and a flipped one reads out its subject and grade.
    func testAllGradesHiddenIsNotEmpty() {
        launch(["FIRKA_DEMO": "1", "FIRKA_HIDE_NEWEST": "99"])
        tab("Jegyek")
        let row = app.buttons.matching(identifier: "newGradeRow").firstMatch
        XCTAssertTrue(shows(row))
        XCTAssertFalse(app.staticTexts["Még nincs jegyed"].exists)
        XCTAssertTrue(row.label.hasSuffix("rejtve") && row.label.rangeOfCharacter(from: .decimalDigits) == nil, "no value before the tap: \(row.label)")
        row.tap()
        let flipped = app.descendants(matching: .any).matching(identifier: "newGradeRow").firstMatch
        XCTAssertTrue(flipped.label.rangeOfCharacter(from: .decimalDigits) != nil, "the grade read out after: \(flipped.label)")
    }

    /// A notification about messages, homework or tests opens that list, also over a page already open.
    func testNotificationOpensItsList() {
        launch()
        app.open(URL(string: "firka://more/messages")!)
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]), "the messages")
        app.staticTexts["Szalagavató próba"].tap()
        app.open(URL(string: "firka://more/homework")!)
        XCTAssertTrue(shows(app.navigationBars["Házi feladatok"]), "from a message's page to the homework list")
        tab("Kezdőlap")
        app.open(URL(string: "firka://more")!)
        let more = app.tabBars.buttons["Egyebek"]
        XCTAssertTrue(more.waitForExistence(timeout: 3) && more.isSelected, "firka://more still opens the Egyebek tab")
    }

    /// A notification about a changed lesson opens the timetable on that day: before the tab was ever shown, and after.
    func testTimetableNotificationOpensItsDay() {
        launch()
        let cal = Calendar.current, key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.dateFormat = "yyyy-MM-dd"
        // Wednesdays two and three weeks ahead: weekdays always have a day button, and neither is this week
        let wed = cal.nextDate(after: Date(), matching: DateComponents(weekday: 4), matchingPolicy: .nextTime)!
        let selected = app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch
        var weeks: [String] = []
        for ahead in [14, 21] {
            let target = cal.date(byAdding: .day, value: ahead, to: wed)!
            app.open(URL(string: "firka://timetable/\(key.string(from: target))")!)
            XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected)
            XCTAssertTrue(shows(selected) && selected.label.contains("\(cal.component(.day, from: target))"), "that day picked: \(selected.label)")
            weeks.append(weekTitle.label)
        }
        XCTAssertNotEqual(weeks[0], weeks[1], "the second link moves to its own week")
    }

    /// A tapped local timetable notification (its content handed over as the tap delegate does, at launch) opens its
    /// day: a weekday of the next month in the week view, a Saturday of the next month in the month view.
    func testLocalTimetableNotificationOpensItsDay() {
        let cal = Calendar.current, key = DateFormatter(), month = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.dateFormat = "yyyy-MM-dd"
        month.locale = Locale(identifier: "hu_HU")
        month.dateFormat = "MMMM"
        let next = cal.date(from: cal.dateComponents([.year, .month], from: cal.date(byAdding: .month, value: 1, to: Date())!))!
        var weekday = cal.date(byAdding: .day, value: 9, to: next)!  // from the 10th: never this week
        while cal.isDateInWeekend(weekday) { weekday = cal.date(byAdding: .day, value: 1, to: weekday)! }
        let saturday = cal.nextDate(after: cal.date(byAdding: .day, value: -1, to: next)!, matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!

        launch(["FIRKA_TAPPED_NOTIFICATION": "firka://timetable/\(key.string(from: weekday))"])
        let selected = app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch
        XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(shows(selected))
        XCTAssertTrue(selected.label.hasPrefix("\(month.string(from: weekday)) \(cal.component(.day, from: weekday))."), "that day picked: \(selected.label)")

        app.launchArguments += ["-timetableMonth", "YES"]  // the argument domain: the demo's reset doesn't clear it
        relaunch(["FIRKA_TAPPED_NOTIFICATION": "firka://timetable/\(key.string(from: saturday))"])
        let day = app.buttons.matching(identifier: "monthDay").element(boundBy: cal.component(.day, from: saturday) - 1)
        XCTAssertTrue(shows(day) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(day.isSelected, "the Saturday picked in its month: \(day.label)")
    }

    /// Hiding a lesson says it's only in Firka, and can be undone at once.
    func testHideLessonAndUndo() {
        launch()
        tab("Órarend")
        let rows = app.buttons.matching(identifier: "lessonRow")
        XCTAssertTrue(shows(rows.firstMatch))
        let before = rows.count
        rows.firstMatch.press(forDuration: 1)
        app.buttons["Elrejtés…"].tap()
        XCTAssertTrue(shows(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'csak a Firkában'")).firstMatch))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'KRÉTA'")).firstMatch.exists)
        app.buttons["A tantárgy összes órája"].tap()
        let undo = app.buttons["Visszavonás"]
        XCTAssertTrue(shows(undo))
        XCTAssertLessThan(rows.count, before)
        undo.tap()
        wait(rows, count: "==", before, "the lesson back")
    }

    /// Home's "Összes jegy" opens every grade in Home's own stack (it used to switch to the Jegyek tab's summary),
    /// a row opens its detail, and Back lands on Home where it was.
    func testHomeAllGrades() {
        launch()
        let all = app.buttons["allGrades"]
        for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(all.label, "Összes jegy")
        all.tap()
        let jegyek = app.tabBars.buttons["Jegyek"]
        XCTAssertTrue(shows(jegyek) && jegyek.isSelected, "the Jegyek tab, not a copy of its list")
        XCTAssertTrue(app.segmentedControls.buttons["Legutóbbiak"].isSelected)
        let row = app.buttons["recentGradeRow"].firstMatch
        XCTAssertTrue(shows(row) && row.isHittable, "a grade row right away, no summary to scroll past")
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]), "the grade's detail")

        // a subject left open on the Jegyek tab: the link still shows the list
        app.navigationBars.buttons.firstMatch.tap()
        app.segmentedControls.buttons["Tantárgyak"].tap()
        app.swipeDown(velocity: .fast)
        app.tabBars.buttons["Kezdőlap"].tap()
        for _ in 0..<6 where !(all.exists && all.isHittable) { app.swipeUp(velocity: .slow) }
        all.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Legutóbbiak"].isSelected)
        XCTAssertTrue(shows(row) && row.isHittable)
    }

    /// Launch again with more of the fixture changed (or the first time, from a helper).
    private func relaunch(_ env: [String: String]) {
        if app.state != .notRunning { app.terminate() }
        app.launchEnvironment.merge(env) { $1 }
        app.launch()
    }

    func testReportCard() {
        launch(["FIRKA_DEMO": "reportCard"])
        tab("Jegyek")
        let card = app.buttons["Bizonyítvány"]
        for _ in 0..<4 where !card.exists { app.swipeUp(velocity: .slow) }  // the picker sits under the chart
        card.tap()
        XCTAssertTrue(shows(app.staticTexts["Félév"]))
        XCTAssertTrue(shows(app.staticTexts["Év vége"]))
    }

    func testLessonHomeworkAndTestDetails() {
        launch()
        tab("Órarend")
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "lesson detail")
        tab("Egyebek")
        app.buttons["Házi feladatok"].tap()
        app.staticTexts["Matematika"].firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Feladva"]), "homework detail")
        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        app.staticTexts["Írásbeli témazáró · Az Árpád-kor"].tap()
        XCTAssertTrue(shows(app.staticTexts["Mód"]), "test detail")
    }

    func testServerNotificationSettings() {
        launch(["FIRKA_PUSH_SERVER": "https://push.invalid"])
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let toggle = app.switches["serverPushToggle"]
        XCTAssertTrue(shows(toggle), "shown only when the app has a server's address")
        if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
        XCTAssertTrue(shows(app.staticTexts["A szerver nem érhető el (Tailscale be van kapcsolva?)"]), "no server there")
        // the server can't send: the phone does (its blocker, if any, shows too: ServerPushTests.deliveryMode)
        let mode = app.descendants(matching: .any)["deliveryMode"]
        XCTAssertTrue(shows(mode) && mode.label == "Értesítéseket küld, ez a telefon", mode.label)
        app.buttons["serverPushTest"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült elküldeni (Tailscale be van kapcsolva?)"]))
        toggle.switches.firstMatch.tap()  // off again: the setting outlives the launch
        XCTAssertFalse(app.buttons["serverPushTest"].exists)
    }

    func testSurpriseGradesReveal() {
        launch()
        let hidden = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'jegy, rejtve'"))
        XCTAssertEqual(hidden.count, 3, "demo mode leaves the 3 newest grades as surprises")
        hidden.firstMatch.tap()
        XCTAssertEqual(hidden.count, 2)
        app.buttons["Mind felfedése"].tap()
        wait(hidden, count: "==", 0, "all revealed")
    }

    /// Jegyek › Matematika.
    private func openMath() {
        tab("Jegyek")
        let math = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matematika,'")).firstMatch  // "4,00, Matematika, 5, 5…"
        for _ in 0..<5 where !(math.exists && math.isHittable) { app.swipeUp(velocity: .slow) }  // under the summary; slow: no fling to wait out
        math.tap()
        XCTAssertTrue(shows(app.navigationBars["Matematika"]))
    }

    /// The chart readout keeps one even background (light and dark, first, middle and last point, large text) and
    /// stays inside the chart. The point is picked at launch (FIRKA_CHART_PICK).
    func testChartReadoutReadable() {
        launch(["FIRKA_CHART_PICK": "last"])  // each pick below then changes the readout: first, middle, last, first…
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        var problems: [String] = []
        func check(_ name: String) {
            let readout = app.descendants(matching: .any)["chartReadout"], chart = app.otherElements["averageChart"].firstMatch
            var swiped = false
            for _ in 0..<4 where !(readout.exists && readout.isHittable) { app.swipeUp(velocity: .slow); swiped = true }
            guard shows(readout) else { return problems.append("\(name): no readout") }
            if swiped { settle(readout) }
            let shot = XCUIScreen.main.screenshot()
            let keep = XCTAttachment(screenshot: shot)
            keep.name = name
            keep.lifetime = .keepAlways
            add(keep)
            let f = readout.frame
            if !chart.frame.insetBy(dx: -1, dy: -1).contains(f) { problems.append("\(name): outside the chart \(f) \(chart.frame)") }
            let left = pixel(shot, CGPoint(x: f.minX + 3, y: f.midY)), right = pixel(shot, CGPoint(x: f.maxX - 3, y: f.midY))
            let dark = XCUIDevice.shared.appearance == .dark
            if zip(left, right).contains(where: { abs($0 - $1) > 0.06 }) { problems.append("\(name): uneven \(left) … \(right)") }
            for c in [left, right] where dark ? luminance(c) > 0.25 : luminance(c) < 0.85 { problems.append("\(name): fill \(c)") }
        }
        // each chart opened once; the appearance and the picked point change in place (debug buttons: ChartPick)
        for (chart, open) in [("összesített", { self.tab("Jegyek") }), ("matematika", { self.openMath() })] {
            open()
            for mode in [XCUIDevice.Appearance.light, .dark] {
                XCUIDevice.shared.appearance = mode
                for at in ["first", "middle", "last"] {
                    let readout = app.descendants(matching: .any)["chartReadout"]
                    let before = readout.exists ? readout.label : ""
                    app.buttons["chartPick-\(at)"].tap()
                    until(NSPredicate(format: "exists == true AND label != %@", before), readout, "\(chart): picked \(at)")
                    settle(readout)  // its width is measured, then it moves to fit
                    check("\(chart), \(at), \(mode == .dark ? "sötét" : "világos")")
                }
            }
        }
        XCUIDevice.shared.appearance = .light
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        relaunch(["FIRKA_CHART_PICK": "last"])
        XCUIDevice.shared.appearance = .light
        tab("Jegyek")
        check("összesített, last, nagy betű")
        openMath()
        check("matematika, last, nagy betű")
        XCTAssertEqual(problems, [])
    }

    /// The screenshot's colour at a point (in points), 0…1.
    private func pixel(_ shot: XCUIScreenshot, _ p: CGPoint) -> [Double] {
        let cg = shot.image.cgImage!, s = Double(cg.width) / shot.image.size.width
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: -(p.x * s).rounded(.down), y: -(Double(cg.height) - 1 - (p.y * s).rounded(.down)),
                                width: Double(cg.width), height: Double(cg.height)))
        return px.prefix(3).map { Double($0) / 255 }
    }

    private func luminance(_ c: [Double]) -> Double { 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] }

    /// The subject page with the class average (the demo), and without one (a school that hides them): still works.
    func testSubjectWithAndWithoutClassAverage() {
        launch()
        openMath()
        let classAverage = app.descendants(matching: .any)["subjectClassAverage"]
        XCTAssertTrue(shows(classAverage), "the class average next to yours")
        XCTAssertTrue(app.staticTexts["Jegyek száma"].exists)
        app.terminate()
        app.launchEnvironment["FIRKA_DEMO"] = "noClassAverages"
        app.launch()
        openMath()
        XCTAssertTrue(shows(app.staticTexts["Jegyek száma"]), "the page is all there")
        XCTAssertFalse(classAverage.exists, "no class average row")
    }

    func testSubjectAndGradeDetail() {
        launch()
        tab("Jegyek")
        let picker = app.buttons["Legutóbbiak"]
        for _ in 0..<4 where !picker.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(picker.exists)
        XCTAssertFalse(app.buttons["Bizonyítvány"].exists, "no term grades in the demo: no report card tab")
        tab("Kezdőlap")
        openMath()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Témazáró'")).firstMatch.tap()
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kovács Anna'")).firstMatch),
                      "the grade's teacher on the detail screen")
    }

    func testWhatIfWithAWeightAndRemovingOne() {
        launch()
        openMath()
        let weight = app.buttons["200%"]
        for _ in 0..<4 where !weight.isHittable { app.swipeUp() }
        weight.tap()
        app.buttons["whatIf5"].tap()
        app.buttons["300%"].tap()
        app.buttons["whatIf1"].tap()
        let chips = app.buttons.matching(identifier: "whatIfChip")
        XCTAssertEqual(chips.count, 2)
        XCTAssertTrue(chips.firstMatch.label.contains("200%"))
        let change = app.staticTexts["whatIfBefore"]
        XCTAssertTrue(shows(change) && change.label.hasSuffix("→"), "the average before, then the one after: \(change.label)")
        chips.firstMatch.tap()
        XCTAssertEqual(chips.count, 1, "a tapped grade goes, the other stays")
        XCTAssertTrue(chips.firstMatch.label.contains("300%"))
    }

    func testHideALessonAndShowItAgain() {
        launch()
        tab("Órarend")
        let rows = app.buttons.matching(identifier: "lessonRow")
        if !shows(rows.firstMatch) { app.buttons["nextWeek"].tap() }  // a free day: use next week's Monday
        let row = rows.firstMatch
        XCTAssertTrue(shows(row))
        let before = rows.count
        row.press(forDuration: 0.6)
        app.buttons["Elrejtés…"].tap()
        app.buttons["A tantárgy összes órája"].tap()
        wait(rows, count: "==", before - 1, "the subject's lesson disappears")
        tab("Egyebek")
        app.buttons["Elrejtett órák"].tap()
        XCTAssertTrue(shows(app.staticTexts["A tantárgy összes órája"]))
        app.cells.firstMatch.swipeLeft()
        app.buttons.matching(NSPredicate(format: "label IN {'Delete', 'Törlés'}")).firstMatch.tap()
        tab("Órarend")
        wait(rows, count: "==", before, "shown again")
    }

    /// The mailbox before anything loaded, loaded and empty, and with one source never loaded: each says which, and
    /// the failed ones offer a retry.
    func testMessagesLoadStates() {
        func open(_ demo: String) {
            relaunch(["FIRKA_DEMO": demo])
            tab("Egyebek")
            app.buttons["Üzenetek, feljegyzések"].tap()
        }
        open("offlineFirst")
        XCTAssertTrue(shows(app.staticTexts["Az üzenetek nem töltődtek be"], timeout: 10), "nothing loaded: not \"no messages\"")
        XCTAssertFalse(app.staticTexts["Nincs üzenet"].exists)
        app.buttons["messagesRetry"].tap()
        XCTAssertTrue(shows(app.staticTexts["Az üzenetek nem töltődtek be"], timeout: 10), "still offline")

        open("noMessages")
        XCTAssertTrue(shows(app.staticTexts["Nincs üzenet"]), "every source answered, none has a message")
        XCTAssertFalse(app.buttons["messagesRetry"].exists)

        open("partialMessages")
        XCTAssertTrue(shows(app.staticTexts["Nem töltődött be: Faliújság"]), "the source that never loaded is named")
        XCTAssertTrue(app.buttons["messagesRetry"].exists)
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch), "the loaded ones show")
        XCTAssertTrue(app.descendants(matching: .any)["unreadMessageCount"].exists, "the unread count stays")
    }

    func testMessagesHomeworkAndTests() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        app.staticTexts["Szalagavató próba"].tap()
        XCTAssertTrue(shows(app.staticTexts["Pénteken 14:00-tól próba a tornateremben."]))
        tab("Egyebek")  // tapping the open tab goes back to its start
        app.buttons["Házi feladatok"].tap()
        XCTAssertTrue(shows(app.staticTexts["Matematika"]), "the demo homework")
        XCTAssertTrue(shows(app.staticTexts["Megoldva"]), "the solved one says so")
        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(app.staticTexts["Írásbeli témazáró · Az Árpád-kor"]))
    }

    func testMessagesUnreadFilterAndSearch() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertTrue(app.descendants(matching: .any)["Olvasatlan"].exists, "the unread teacher message is marked")
        app.buttons["Faliújság"].tap()
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.buttons["Mind"].tap()
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown() }
        search.tap()
        search.typeText("fizika")
        XCTAssertTrue(shows(app.staticTexts["Dicséret"]), "found in the note's text")
        XCTAssertFalse(app.staticTexts["Szalagavató próba"].exists)
    }

    func testUnreadMessageCountAndFilter() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        let count = app.staticTexts["unreadMessageCount"]
        XCTAssertTrue(shows(count))
        XCTAssertEqual(count.label, "1 olvasatlan")
        filterMenu("Olvasatlanok")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertFalse(app.staticTexts["Szalagavató próba"].exists)
        let active = app.buttons["activeMessageFilters"]
        XCTAssertTrue(shows(active), "the filter on is said above the list")
        app.buttons["Faliújság"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs találat"]), "the unread one is in another source")
        XCTAssertEqual(count.label, "1 olvasatlan")
        // the way out of an empty combination is where the user looks: in the empty list
        let clear = app.buttons["clearMessageFilters"]
        XCTAssertTrue(shows(clear), "an empty filter result offers to clear the filters")
        clear.tap()
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch), "this source's messages again")
        XCTAssertFalse(app.staticTexts["Nincs találat"].exists)
        XCTAssertFalse(active.exists)
        XCTAssertTrue(app.buttons["Faliújság"].isSelected, "the source stays: only the filters went")
        filterMenu("Olvasatlanok")
        app.buttons["Mind"].tap()
        app.staticTexts["Szülői értekezlet"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(shows(count))
        XCTAssertEqual(count.label, "Mind elolvasva")
        XCTAssertTrue(shows(app.staticTexts["Nincs olvasatlan üzenet"]))
        active.tap()
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]), "cleared: all messages again")
        XCTAssertFalse(active.exists)
        filterMenu("Olvasottak")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]))
    }

    func testUnreadBadgeInTheMenu() {
        launch()
        tab("Egyebek")
        let row = app.buttons["messagesMenu"]
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.label, "Üzenetek, feljegyzések", "the row still says what it is")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet", "and how many are unread, before opening it")
        XCTAssertTrue(app.staticTexts["1"].exists, "the badge's number")
        row.tap()
        filterMenu("Csillagozottak")
        app.buttons["Faliújság"].tap()
        tab("Egyebek")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet", "filters don't change the total")
        row.tap()
        app.staticTexts["Szülői értekezlet"].tap()
        tab("Egyebek")
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.value as? String ?? "", "", "read: no badge")
        XCTAssertFalse(app.staticTexts["1"].exists)
    }

    func testNeptunUnreadBadgeInTheMenu() {
        launch(["FIRKA_DEMO": "neptun"])
        tab("Egyebek")
        let row = app.buttons["messagesMenu"]
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.label, "Üzenetek")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet")
        row.tap()
        app.staticTexts["Vizsgajelentkezés megnyílt"].tap()
        tab("Egyebek")
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.value as? String ?? "", "")
    }

    /// Opens the messages' filter menu and picks `items` in turn (a submenu's name, then its choice).
    private func filterMenu(_ items: String...) {
        let menu = app.buttons["messageFilterMenu"]
        XCTAssertTrue(shows(menu))
        menu.tap()
        for item in items {
            let b = app.buttons[item].firstMatch
            XCTAssertTrue(shows(b), item)
            b.tap()
        }
    }

    func testMessageSenderFilter() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        filterMenu("Küldő", "Igazgatóság")
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        filterMenu("Küldő", "Mindegyik")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
    }

    func testStarMessageAndFilter() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        app.staticTexts["Szalagavató próba"].tap()
        let star = app.buttons["messageStar"]
        XCTAssertTrue(shows(star))
        star.tap()
        XCTAssertEqual(star.label, "Csillag eltávolítása")
        app.navigationBars.buttons.firstMatch.tap()
        filterMenu("Csillagozottak")
        XCTAssertTrue(shows(app.staticTexts["Szalagavató próba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.staticTexts["Szalagavató próba"].tap()
        star.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs csillagozott üzenet"]))
    }

    func testRenameASubject() {
        launch()
        tab("Egyebek")
        app.buttons["Tantárgyak, tanárok átnevezése"].tap()
        let field = app.textFields["Matematika"]
        XCTAssertTrue(shows(field))
        field.tap()
        field.typeText("Matek")
        tab("Jegyek")
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matek,'")).firstMatch
        for _ in 0..<5 where !renamed.exists { app.swipeUp() }
        XCTAssertTrue(renamed.exists, "the new name shows up on the grades screen")
    }

    func testLogoutGoesToLogin() {
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        app.swipeUp()
        app.buttons["Kijelentkezés"].firstMatch.tap()
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
    }

    /// Logged out: KRÉTA or a university; the university list finds BME without accents, and an address can be typed.
    func testLoginChoosesKretaOrUniversity() {
        launch(["FIRKA_DEMO": "loggedOut"])
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
        XCTAssertEqual(app.buttons["loginNeptun"].label, "Neptun (egyetem)", "named like KRÉTA (középiskola)")
        app.buttons["loginNeptun"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(shows(search))
        search.tap()
        search.typeText("muszaki")
        XCTAssertTrue(shows(app.buttons["Budapesti Műszaki és Gazdaságtudományi Egyetem"]))
        XCTAssertFalse(app.buttons["Szegedi Tudományegyetem"].exists, "the search narrows the list")
        XCTAssertTrue(app.buttons["neptunAddress"].exists, "a university not on the list: type its Neptun address")
    }

    /// A typed Neptun address is checked before any lookup; a bad one or a failed lookup says why, and the dialog,
    /// its cancel, the list and the sheet's cancel still work after it.
    func testNeptunAddressSaysWhatIsWrong() {
        launch(["FIRKA_DEMO": "loggedOut"])
        app.buttons["loginNeptun"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(shows(search))
        search.tap()
        search.typeText("muszaki")   // a short list, so the address button is on screen
        func type(_ text: String) {
            XCTAssertTrue(shows(app.buttons["neptunAddress"]))
            app.buttons["neptunAddress"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(shows(field))
            field.tap()
            let old = (field.value as? String).flatMap { $0 == field.placeholderValue ? nil : $0 } ?? ""
            if !old.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
            field.typeText(text)
            app.alerts.buttons["Tovább"].tap()
            // under XCUITest the first tap after typing only ends the editing (by hand one tap does it)
            if app.alerts["Neptun címe"].waitForExistence(timeout: 1) { app.alerts["Neptun címe"].buttons["Tovább"].tap() }
        }
        func error(_ text: String) {
            let alert = app.alerts["Nem sikerült"]
            XCTAssertTrue(shows(alert, timeout: 20), "an error instead of nothing")
            XCTAssertTrue(alert.staticTexts[text].exists, alert.debugDescription)
            alert.buttons["OK"].tap()
        }
        type("https://[")
        error("Ez nem webcím. Így add meg: https://neptun.egyetem.hu/hallgato/")
        type("   ")
        error("Add meg a Neptun webes címét.")

        app.buttons["neptunAddress"].tap()
        app.alerts.buttons["Mégse"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 3), "cancel just closes it")

        type("https://127.0.0.1:9/hallgato/")   // nothing listens there: the lookup fails
        error("Nem érhető el a Neptun. Van internet?")

        XCTAssertTrue(shows(app.buttons["Budapesti Műszaki és Gazdaságtudományi Egyetem"]), "the list still works")
        app.buttons["Bezárás"].tap()   // the search's close first, then the sheet's cancel
        XCTAssertTrue(shows(app.buttons["Mégse"]))
        app.buttons["Mégse"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]), "the sheet's cancel goes back to the login")
    }

    /// The new grades are the current term's: another term doesn't show them or their reveal buttons, however
    /// quickly it is switched; back on the current term and on Home they are there.
    func testUniversityNewGradesOnlyOnTheCurrentTerm() {
        launch(["FIRKA_DEMO": "neptun"])
        tab("Jegyek")
        let reveal = app.buttons["Mind felfedése"], rows = app.buttons.matching(identifier: "newGradeRow")
        XCTAssertTrue(shows(reveal) && rows.count > 0)
        func pick(_ term: String) {
            app.buttons["semesterPicker"].tap()
            app.buttons[term].firstMatch.tap()
        }
        pick("2025/26/2")
        XCTAssertTrue(shows(app.staticTexts["Nincs tárgy ebben a félévben."]))
        XCTAssertFalse(reveal.exists || rows.firstMatch.exists, "not on an older term")
        pick("2026/27/1")
        XCTAssertTrue(shows(reveal) && rows.count > 0, "back on the current term")
        for term in ["2025/26/2", "2026/27/1", "2025/26/2"] { pick(term) }  // quickly
        XCTAssertTrue(shows(app.staticTexts["Nincs tárgy ebben a félévben."]))
        XCTAssertFalse(reveal.exists || rows.firstMatch.exists)
        tab("Kezdőlap")
        XCTAssertTrue(shows(rows.firstMatch), "Home keeps its feed")
    }

    /// A university's data (FIRKA_DEMO=neptun): credit averages and courses on Grades, exams instead of absences.
    func testUniversityGradesAndExams() {
        launch(["FIRKA_DEMO": "neptun"])
        tab("Jegyek")
        XCTAssertTrue(shows(app.staticTexts["Kreditindex"]))
        XCTAssertTrue(app.staticTexts["Korrigált kreditindex"].exists && app.staticTexts["Súlyozott átlag"].exists)
        XCTAssertTrue(shows(app.staticTexts["Analízis 1"]))
        XCTAssertFalse(app.tabBars.buttons["Hiányzások"].exists)
        tab("Vizsgák")
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "examRow").firstMatch))
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["Üzenetek"]), "one mailbox: just Üzenetek")
        XCTAssertFalse(app.buttons["Házi feladatok"].exists, "universities have none in Neptun")
    }
}
