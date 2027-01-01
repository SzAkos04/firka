import XCTest

/// Órarend: the week, the month, sideways, the school breaks.
extension FirkaUITests {
    /// The link to `d`'s day in Budapest.
    private func timetableLink(_ d: Date) -> String {
        "firka://timetable/\(d.formatted(Date.ISO8601FormatStyle(timeZone: Self.budapest.timeZone).year().month().day()))"
    }

    /// Sideways: a finger turning a page over the grid (swipeLeft() is too short for one).
    private func page(_ from: Double, _ to: Double) {
        drag(from: CGVector(dx: from, dy: 0.6), to: CGVector(dx: to, dy: 0.6))
    }

    /// Sideways, once the page has come to rest: one week's day headers on screen (a weekend with lessons: up to seven), the first
    /// one the title's first day. Waits for that layout rather than a fixed time.
    /// `day`: a day of the month that must be among them.
    private func inStep(_ message: String, day: Int? = nil, file: StaticString = #filePath, line: UInt = #line) {
        func number(_ s: String) -> Int? { s.firstMatch(of: /\d+/).flatMap { Int($0.output) } }
        var shown: [String] = []
        for _ in 0..<40 {
            shown = weekDaysOnScreen()
            if (5...7).contains(shown.count), let first = shown.first, number(first) == number(weekTitle.label),
               day == nil || shown.contains(where: { number($0) == day }) { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("\(message): title \(weekTitle.label), page \(shown)", file: file, line: line)
    }

    /// The day headers on screen sideways.
    private func weekDaysOnScreen() -> [String] {
        visible("weekDay") { window, frame in window.intersection(frame).width > 1 }.sorted { $0.frame.minX < $1.frame.minX }.map(\.label)
    }

    /// The first lesson of the week that is on screen, found in one snapshot: there are 30 of them.
    private func tapBlock(in window: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        guard let i = all(.button).filter({ $0.identifier == "weekBlock" }).firstIndex(where: { window.contains($0.frame) }) else {
            return XCTFail("no lesson on screen", file: file, line: line)
        }
        app.buttons.matching(identifier: "weekBlock").element(boundBy: i).tap()
    }

    /// The elements with `identifier` whose frame passes `inside` the window, read in one snapshot: a lazy page can
    /// leave or arrive between a query's list and its elements' frames, and resolving 60 elements one by one takes
    /// seconds.
    private func visible(_ identifier: String, inside: (CGRect, CGRect) -> Bool = { $0.contains($1) }) -> [XCUIElementSnapshot] {
        visible({ $0.identifier == identifier }, inside: inside)
    }

    private func visible(_ match: (XCUIElementSnapshot) -> Bool, inside: (CGRect, CGRect) -> Bool = { $0.contains($1) }) -> [XCUIElementSnapshot] {
        guard let root = try? app.snapshot() else { return [] }
        let window = root.children.first { $0.elementType == .window }?.frame ?? root.frame
        func walk(_ e: XCUIElementSnapshot) -> [XCUIElementSnapshot] { [e] + e.children.flatMap(walk) }
        return walk(root).filter { match($0) && inside(window, $0.frame) }
    }

    /// The day picked in the strip, if `label` is in its name.
    private func selectedDay(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true AND label CONTAINS %@", label)).firstMatch
    }

    private var selectedDays: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")) }

    /// Órarend, the tab that turns, open.
    private func openTurning() {
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
    }

    /// Turns the phone and waits until the app has turned with it and come to rest: the window's shape and size class,
    /// and that layout's control within the window (elements read mid-turn still have the old orientation's frames),
    /// unmoved between two snapshots. Sideways that is Órarend's "Ma" and the day headers, upright the tab bar.
    private func turn(_ side: UIDeviceOrientation, file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.orientation = side
        let wide = side.isLandscape, window = app.windows.firstMatch
        let control: (XCUIElementSnapshot) -> Bool = wide ? { $0.identifier == "weekToday" } : { $0.elementType == .tabBar }
        let end = Date().addingTimeInterval(5)
        var last: [CGRect] = []
        repeat {
            let f = window.frame
            // at rest: the same frames in two snapshots in a row (the pager scrolls to the week after a turn)
            let now = (f.width > f.height) == wide && window.verticalSizeClass == (wide ? .compact : .regular)
                ? (visible(control) + (wide ? visible("weekDay") : [])).map(\.frame) : []
            if !now.isEmpty && now == last { return }
            last = now
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        XCTFail("not turned \(wide ? "sideways" : "upright"): window \(window.frame), vertical size class "
                + "\(window.verticalSizeClass.rawValue), its control on screen \(!visible(control).isEmpty)", file: file, line: line)
    }

    /// Taps once `e` can take it: after a turn of the phone its frame is briefly off screen, and a tap then fails to
    /// scroll it into view (kAXScrollToVisibleAction).
    private func press(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        until(NSPredicate(format: "isHittable == true"), e, "\(e.identifier) can be tapped")
        e.tap()
    }

    /// Whether an element with `identifier` is within the window, waiting up to `timeout`.
    private func onScreen(_ identifier: String, timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if !visible(identifier).isEmpty { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < end
        return false
    }

    /// The one on screen: a week without lessons may have another beside it.
    private var timetableFree: XCUIElement {
        let all = app.descendants(matching: .any).matching(identifier: "timetableFree")
        return all.allElementsBoundByIndex.first { $0.frame.minX >= 0 && $0.frame.maxX <= app.frame.maxX } ?? all.firstMatch
    }

    func testEveningTimetableAndDatedLink() {
        let calendar = Self.budapest, monday = Self.monday
        let evening = calendar.date(byAdding: .hour, value: 18, to: monday)!
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": iso(evening)], on: "Órarend")
        let selected = selectedDays.firstMatch
        XCTAssertTrue(shows(selected) && selected.label.contains("kedd"))
        XCTAssertTrue(openLink(timetableLink(monday), until: selectedDay("hétfő")), "the link's Monday")
    }

    /// The free-days fixture (FIRKA_DEMO=freeDays) on screen: a cancelled working Saturday, a dated link to the next
    /// week, and a free Friday morning that moves on, says why, and "Ma" goes back to it. Which day opens at each hour
    /// of the week is TimetableNavTests.freeDaysDemo (same fixture, no launches).
    func testEveningAfterCancelledOrFreeDay() {
        let calendar = Self.budapest, monday = Self.monday
        let at = { (days: Int, h: Int) in self.iso(calendar.date(byAdding: .hour, value: days * 24 + h, to: monday)!) }
        launch(["FIRKA_DEMO": "freeDays", "FIRKA_TIMETABLE_ENTRY_NOW": at(5, 9)], on: "Órarend")
        XCTAssertTrue(shows(selectedDay("szombat")), "Saturday 09:00, its only lesson cancelled: still Saturday")
        XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier == 'lessonRow' AND label CONTAINS[c] 'elmarad'")).firstMatch),
                      "shown as cancelled")
        // a dated notification tap opens its own day, in another week
        let nextMonday = monday.addingTimeInterval(7 * 86400)
        XCTAssertTrue(openLink(timetableLink(nextMonday), until: selectedDay("hétfő")), "the link's Monday")
        XCTAssertTrue(weekTitle.label.contains(calendar.component(.day, from: nextMonday).description), "next week's strip: \(weekTitle.label)")
        // a known free Friday in the morning: moved on, says why, and "Ma" goes back to the Friday
        relaunch(["FIRKA_TIMETABLE_ENTRY_NOW": at(4, 8)], on: "Órarend")
        XCTAssertTrue(shows(selectedDay("szombat")), "Friday 08:00, free: the next school day")
        let note = app.staticTexts["entryNote"]
        XCTAssertTrue(shows(note) && note.label == "Ma nincs órád, ezért a következő órákat látod.", note.label)
        app.buttons["Ma"].tap()
        XCTAssertTrue(shows(selectedDay("péntek")), "\"Ma\": the free Friday itself")
    }

    /// The note saying why a later day opened goes once that day has come, even if the day was tapped meanwhile.
    func testEntryNoteGoesOnceItsDayComes() {
        let calendar = Self.budapest, monday = Self.monday
        let at = { (days: Int, h: Int) in self.iso(calendar.date(byAdding: .hour, value: days * 24 + h, to: monday)!) }
        launch(["FIRKA_DEMO": "freeDays", "FIRKA_TIMETABLE_ENTRY_NOW": at(4, 8), "FIRKA_TIMETABLE_RETURN_NOW": at(5, 9)], on: "Órarend")
        let note = app.staticTexts["entryNote"]
        XCTAssertTrue(shows(selectedDay("szombat")) && shows(note), "Friday 08:00, free: Saturday, and why")
        selectedDay("szombat").tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selectedDay("szombat")), "picked: kept")
        until(NSPredicate(format: "exists == false"), note, "on the day itself there is nothing to explain")
    }

    /// The timetable on screen when the app goes to the background in the morning and comes back in the evening.
    func testTimetableBackInTheEvening() {
        let calendar = Self.budapest, monday = Self.monday
        let at = { (h: Int) in self.iso(calendar.date(byAdding: .hour, value: h, to: monday)!) }
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": at(9), "FIRKA_TIMETABLE_RETURN_NOW": at(18)], on: "Órarend")
        XCTAssertTrue(shows(selectedDay("hétfő")), "in the morning: today")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selectedDay("kedd")), "back after the last lesson: the next school day")
        // a day picked by hand stays
        app.buttons.matching(NSPredicate(format: "identifier == 'day' AND label CONTAINS 'szerda'")).firstMatch.tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selectedDay("szerda")), "picked by hand: kept")
        // a dated link opened from the background still wins
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(openLink(timetableLink(monday), until: selectedDay("hétfő")), "the link's day")
    }

    /// "Ma" in the evening leads back to today; the next morning that is yesterday, and the day's rules move on.
    func testTodayButtonThenTheNextMorning() {
        let calendar = Self.budapest, monday = Self.monday
        let at = { (h: Int) in self.iso(calendar.date(byAdding: .hour, value: h, to: monday)!) }
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": at(18), "FIRKA_TIMETABLE_RETURN_NOW": at(33)], on: "Órarend")
        XCTAssertTrue(shows(selectedDay("kedd")), "in the evening: the next school day")
        app.navigationBars.buttons["Ma"].tap()
        XCTAssertTrue(shows(selectedDay("hétfő")))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(shows(selectedDay("kedd")), "the next morning: today, not yesterday")
    }

    /// At the largest text a note and its button are one under the other, not squeezed side by side.
    func testLargestTextStacksTimetableRetryAndUndo() {
        textSize = Self.largestText
        launch(["FIRKA_DEMO": "offline"], on: "Órarend")
        func under(_ button: XCUIElement, _ text: XCUIElement, _ what: String) {
            XCTAssertTrue(shows(text, timeout: 10) && shows(button), what)
            XCTAssertGreaterThanOrEqual(button.frame.minY, text.frame.maxY - 1, "\(what): \(text.frame) \(button.frame)")
        }
        let stale = app.descendants(matching: .any).matching(identifier: "timetableStale").firstMatch
        if !shows(stale, timeout: 2) { app.buttons["nextWeek"].tap() }
        under(app.buttons["timetableStaleRetry"], stale, "the cached week's note")
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        XCTAssertTrue(shows(row))
        row.press(forDuration: 1)
        app.buttons["Elrejtés…"].tap()
        app.buttons["A tantárgy összes órája"].tap()
        under(app.buttons["Visszavonás"], app.staticTexts["Óra elrejtve"], "the undo banner")
        app.buttons["Hónap"].tap()
        still()
        keepScreenshot("large-month")
        app.buttons["Következő hónap"].tap()
        app.buttons["Következő hónap"].tap()
        under(app.buttons["timetableRetry"], app.staticTexts["Nem sikerült betölteni"], "the month's failed day")
    }

    /// Changing weeks selects Monday (today's week: today); "Ma" goes back to where the timetable opened, and is off there.
    /// A week with no lessons at all shows the week's state with nothing picked (#107). The clock is the demo week's
    /// Monday, so the next week has lessons and the one before has none, whatever day the test runs.
    func testWeekChangeSelectsMondayAndMaGoesBack() {
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday)], on: "Órarend")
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
        let free = app.descendants(matching: .any)["timetableFree"]
        XCTAssertTrue(shows(free) && free.label.contains("Ezen a héten nincs órád"), "an empty week: its state")
        XCTAssertNil(selected, "and nothing picked")

        ma.tap()
        XCTAssertEqual(weekTitle.label, opening)
        XCTAssertEqual(selected, openingDay)
        XCTAssertFalse(ma.isEnabled)
    }

    /// The week arrows sit by the title, not above Monday and Friday, so a thumb doesn't hit the wrong one.
    func testWeekArrowsAreAwayFromTheEdgeDays() {
        launch(on: "Órarend")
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
        launch(on: "Órarend")
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(row))
        let gap = row.frame.minY - app.buttons.matching(identifier: "day").firstMatch.frame.maxY
        XCTAssertLessThanOrEqual(gap, 24, "gap under the strip: \(gap) pt")
    }

    func testAnnouncedTestInTheDayList() {
        launch(on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        // the demo's test is on Thursday of this week; on a free weekend the timetable opens on the next one
        if Calendar.current.isDateInWeekend(Date()) { app.buttons["previousWeek"].tap() }
        app.buttons.matching(identifier: "day").element(boundBy: 3).tap()
        // the row reads out as one: subject, time, room, then the test
        let row = app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "label CONTAINS 'Írásbeli témazáró · Az Árpád-kor'"))
        XCTAssertTrue(shows(row.firstMatch), "the day's test, not only a dot on the strip")
        XCTAssertEqual(row.count, 1, "in its lesson's row, not a row of its own above the lessons")

        // AUD-034 the lesson's page opens the test, and says the homework's deadline and opens that too
        row.firstMatch.tap()
        let test = app.buttons["lessonTest"]
        XCTAssertTrue(shows(test))
        let hide = app.buttons["Óra elrejtése…"]
        XCTAssertTrue(!hide.exists || hide.frame.minY > test.frame.maxY, "the test before hiding the lesson")
        keepScreenshot("lesson-page-test")
        test.tap()
        XCTAssertTrue(shows(app.staticTexts["Bejelentve"]), "the test's own page")
        back()
        XCTAssertTrue(shows(test))
        back()
        app.buttons.matching(identifier: "day").element(boundBy: 4).tap()
        app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "value CONTAINS 'házi feladat'")).firstMatch.tap()
        let homework = app.buttons["lessonHomework"]
        XCTAssertTrue(shows(homework))
        XCTAssertTrue(homework.label.hasPrefix("Határidő"), homework.label)
        XCTAssertTrue(!hide.exists || hide.frame.minY > homework.frame.maxY, "the homework too")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '42. oldal'")).firstMatch.exists, "its text stays on the page")
        keepScreenshot("lesson-page-homework")
        homework.tap()
        XCTAssertTrue(shows(app.staticTexts["Feladva"]), "the homework's own page")
    }

    /// The page of a cancelled lesson says so first, in every theme; a substitute's has the colour on the name.
    func testLessonPageSaysTheChangeFirst() {
        for theme in ["kihegyezve", "kockas", "negyvenot", "merleg"] {
            launch(["FIRKA_THEME": theme], on: "Órarend")
            XCTAssertTrue(shows(weekTitle))
            if Calendar.current.isDateInWeekend(Date()) { app.buttons["previousWeek"].tap() }
            let row = { (what: String) in self.app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "label CONTAINS %@", what)).firstMatch }
            app.buttons.matching(identifier: "day").element(boundBy: 2).tap()
            scrollTo(row("Elmarad"))
            row("Elmarad").tap()
            let cancelled = any("lessonCancelled")
            XCTAssertTrue(shows(cancelled), theme)
            XCTAssertLessThan(cancelled.frame.minY, app.staticTexts["Időpont"].frame.minY, "\(theme): before when it would have been")
            XCTAssertFalse(app.staticTexts["Elmaradt"].exists, "\(theme): said once")
            both("lesson-cancelled-\(theme)")
            back()
            app.buttons.matching(identifier: "day").element(boundBy: 1).tap()
            row("Helyettesítés").tap()
            XCTAssertTrue(shows(app.staticTexts["Fekete Lili"]) || saying("Fekete Lili").exists, theme)
            both("lesson-substituted-\(theme)")
            back()
        }
    }

    func testMonthViewAndBack() {
        launch(on: "Órarend")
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

    func testTimetableKeepsTheDayAcrossViews() {
        launch(on: "Órarend")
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
        XCTAssertTrue(selectedDays.firstMatch.exists)
        app.buttons["Hónap"].tap()
        XCTAssertTrue(app.buttons.matching(identifier: "monthDay").matching(NSPredicate(format: "label == %@ AND isSelected == true", picked)).firstMatch.exists,
                      "back in the month: the same day still picked")
    }

    /// The whole week and the phone turned sideways open on the week of the day picked in the month: the page, not only the title.
    func testWholeWeekOpensOnTheMonthsDay() {
        launch(on: "Órarend")
        let overview = app.navigationBars.buttons["weekOverview"]
        XCTAssertTrue(shows(overview))
        overview.tap()
        inStep("the whole week as it opens")
        // the weeks of the 10th and the 20th are never the same, and one of them isn't the one it opened on
        for (n, sideways) in [(10, false), (20, false), (10, true)] {
            app.buttons["Hónap"].tap()
            let day = app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1)
            XCTAssertTrue(shows(day))
            day.tap()
            if sideways { turn(.landscapeRight) } else { app.buttons["Hét"].tap() }
            let title = weekTitle
            XCTAssertTrue(shows(title))
            inStep("the \(n)th picked in the month")
            // the title's first day: the Monday of the picked day's week
            let first = title.label.firstMatch(of: /\d+/).flatMap { Int($0.output) } ?? 0
            XCTAssertTrue((n - 6...n).contains(first), "\(title.label) for the \(n)th")
        }
        turn(.portrait)
    }

    /// Offline: a week that failed to download says so instead of a free day or week, in the week and month views.
    func testFailedWeekIsNotAFreeDay() {
        launch(["FIRKA_DEMO": "offline"], on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "lessonRow").firstMatch), "the cached week")
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        let failed = app.staticTexts["Nem sikerült betölteni"]
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["timetableFree"].exists)
        app.swipeDown()  // retry: still offline
        XCTAssertTrue(shows(failed, timeout: 10))
        let retry = app.buttons["timetableRetry"]
        XCTAssertTrue(shows(retry), "the way to try again, under the message")
        retry.tap()
        XCTAssertTrue(shows(failed, timeout: 10), "still offline: failed again, not a free day")
        XCTAssertFalse(app.descendants(matching: .any)["timetableFree"].exists)
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        app.buttons["Következő hónap"].tap()
        XCTAssertTrue(shows(failed, timeout: 10), "the month view too")
        XCTAssertTrue(shows(retry), "the month view's retry")
        retry.tap()
        XCTAssertTrue(shows(failed, timeout: 10))
    }

    /// #21: a week that didn't download shows its cached lessons with a note and a retry, in the week and month views.
    func testCachedLessonsOfAFailedWeekSaySo() {
        launch(["FIRKA_DEMO": "offline"], on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        let stale = app.descendants(matching: .any).matching(identifier: "timetableStale").firstMatch
        // only this week synced: the strip opens on it, or (a weekend) on the next one
        if !shows(stale, timeout: 2) { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(stale, timeout: 10), "next week's download failed: said over its cached lessons")
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "lessonRow").firstMatch, timeout: 5), "the cached lessons stay")
        XCTAssertTrue(app.buttons["timetableStaleRetry"].exists)
        app.buttons["Hónap"].tap()
        XCTAssertTrue(shows(stale, timeout: 10), "the month view too")
    }

    /// A notification about a changed lesson opens the timetable on that day: before the tab was ever shown, and after.
    func testTimetableNotificationOpensItsDay() {
        launch()
        let cal = Self.budapest
        // Wednesdays two and three weeks ahead: weekdays always have a day button, and neither is this week
        let wed = cal.nextDate(after: Date(), matching: DateComponents(weekday: 4), matchingPolicy: .nextTime)!
        let selected = selectedDays.firstMatch
        var weeks: [String] = []
        for ahead in [14, 21] {
            let target = cal.date(byAdding: .day, value: ahead, to: wed)!
            XCTAssertTrue(openLink(timetableLink(target), until: selectedDay("\(cal.component(.day, from: target))")),
                          "that day picked: \(selected.label)")
            XCTAssertTrue(app.tabBars.buttons["Órarend"].isSelected)
            weeks.append(weekTitle.label)
        }
        XCTAssertNotEqual(weeks[0], weeks[1], "the second link moves to its own week")
    }

    /// A tapped local timetable notification (its content handed over as the tap delegate does, at launch) opens its
    /// day: a weekday of the next month in the week view, a Saturday of the next month in the month view.
    func testLocalTimetableNotificationOpensItsDay() {
        let cal = Self.budapest, month = DateFormatter()
        month.locale = Locale(identifier: "hu_HU")
        month.timeZone = cal.timeZone
        month.dateFormat = "MMMM"
        let next = cal.date(from: cal.dateComponents([.year, .month], from: cal.date(byAdding: .month, value: 1, to: Date())!))!
        var weekday = cal.date(byAdding: .day, value: 9, to: next)!  // from the 10th: never this week
        while cal.isDateInWeekend(weekday) { weekday = cal.date(byAdding: .day, value: 1, to: weekday)! }
        let saturday = cal.nextDate(after: cal.date(byAdding: .day, value: -1, to: next)!, matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!

        app.terminate()  // the tap starts the app
        launch(["FIRKA_TAPPED_NOTIFICATION": timetableLink(weekday)])
        let selected = selectedDays.firstMatch
        XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(shows(selected))
        XCTAssertTrue(selected.label.hasPrefix("\(month.string(from: weekday)) \(cal.component(.day, from: weekday))."), "that day picked: \(selected.label)")

        app.launchArguments += ["-timetableMonth", "YES"]  // the argument domain: the demo's reset doesn't clear it
        relaunch(["FIRKA_TAPPED_NOTIFICATION": timetableLink(saturday)])
        let day = app.buttons.matching(identifier: "monthDay").element(boundBy: cal.component(.day, from: saturday) - 1)
        XCTAssertTrue(shows(day) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(day.isSelected, "the Saturday picked in its month: \(day.label)")
    }

    /// #36: a link to a free Saturday opens Órarend with that Saturday picked in the strip.
    /// #53: and it stays picked through Hét → Hónap → Hét.
    func testLinkedSaturdaySurvivesViewModes() {
        let cal = Self.budapest
        let saturday = cal.date(byAdding: .day, value: 21, to: cal.nextDate(after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!)!
        launch(["FIRKA_TAPPED_NOTIFICATION": timetableLink(saturday)])
        XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(shows(selectedDay("szombat"), timeout: 5), "the linked day is in the strip, picked")
        app.buttons["Hónap"].tap()
        XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier == 'monthDay' AND isSelected == true")).firstMatch))
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(selectedDay("szombat")), "still the Saturday, not Monday")
    }

    /// #35: a swipe back into a week not loaded yet lands on Friday, then on its working Saturday once the week loads.
    func testSwipeBackFindsAWorkingSaturday() {
        launch(["FIRKA_DEMO": "slowWeeks"], on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        if Self.budapest.isDateInWeekend(Date()) { app.buttons["previousWeek"].tap() }  // opened on next week: back to this one's Monday
        let days = app.buttons.matching(identifier: "day")
        days.element(boundBy: 0).tap()
        XCTAssertTrue(shows(selectedDay("hétfő")))
        // a finger across the strip, left to right: the previous school day (swipeRight() on one day is too short)
        drag(days.element(boundBy: 0), to: days.element(boundBy: 3))
        let picked = selectedDays.firstMatch
        XCTAssertTrue(shows(selectedDay("péntek"), timeout: 2) || selectedDay("szombat").exists, "the week's last known day at once: \(picked.label)")
        XCTAssertTrue(shows(selectedDay("szombat"), timeout: 10), "then its working Saturday, once the week has loaded")
    }

    /// A week still loading (3 s, `FIRKA_DEMO=slowWeeks`) is drawn as grey lessons, no spinner: while the finger drags the
    /// whole week's page in, in the day list and in the month. A swipe goes on over them, and the lessons take their place.
    func testLoadingWeekShowsItsShape() {
        func spinners() -> Int { app.activityIndicators.count }
        let skeleton = any("skeleton"), blocks = app.buttons.matching(identifier: "weekBlock"), rows = app.buttons.matching(identifier: "lessonRow")
        let env = ["FIRKA_DEMO": "slowWeeks", "FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday)]
        launch(env, on: "Órarend")
        XCTAssertTrue(shows(rows.firstMatch))
        XCTAssertFalse(skeleton.exists, "this week is here")
        app.navigationBars.buttons["weekOverview"].tap()
        XCTAssertTrue(shows(blocks.firstMatch))
        let opening = weekTitle.label
        page(0.85, 0.15)
        until(NSPredicate(format: "label != %@", opening), weekTitle, "a swipe to the next week")
        XCTAssertTrue(onScreen("skeleton", timeout: 1), "its shape while it loads")
        XCTAssertEqual(skeleton.label, "Betöltés…")
        XCTAssertEqual(spinners(), 0)
        keepScreenshot("loading-week-light")
        keepDark("loading-week-dark", fade: 0.5)
        let next = weekTitle.label
        page(0.85, 0.15)
        until(NSPredicate(format: "label != %@", next), weekTitle, "a swipe on, over the shapes")
        XCTAssertTrue(onScreen("weekBlock", timeout: 6), "the lessons in their place")
        XCTAssertTrue(visible("skeleton").isEmpty)

        launch(env, on: "Órarend")
        XCTAssertTrue(shows(rows.firstMatch))
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(shows(skeleton, timeout: 1), "the day list's rows")
        XCTAssertEqual(spinners(), 0)
        keepScreenshot("loading-day-list")
        XCTAssertTrue(shows(rows.firstMatch, timeout: 6) && gone(skeleton))

        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        app.buttons["Következő hónap"].tap()
        XCTAssertTrue(shows(skeleton, timeout: 1), "the month's chosen day")
        XCTAssertEqual(spinners(), 0)
        keepScreenshot("loading-month")
        XCTAssertTrue(gone(skeleton, timeout: 6))
    }

    /// The first sync after a login (1.5 s, `FIRKA_DEMO=slowFirst`): every screen in its own shape until it is through,
    /// in every theme.
    func testFirstSyncShowsEachScreensShape() {
        let skeleton = any("skeleton")
        for (name, tab, page) in [("home", "Kezdőlap", nil), ("grades", "Jegyek", nil), ("absences", "Hiányzások", nil), ("messages", "Egyebek", "Üzenetek"),
                                  ("homework", "Egyebek", "Házi feladatok"), ("tests", "Egyebek", "Számonkérések")] as [(String, String, String?)] {
            launch(["FIRKA_DEMO": "slowFirst"], on: tab)
            if let page { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", page)).firstMatch.tap() }
            XCTAssertTrue(shows(skeleton, timeout: 2), name)
            XCTAssertEqual(skeleton.label, "Betöltés…")
            XCTAssertEqual(app.activityIndicators.count, 0, name)
            keepScreenshot("first-sync-\(name)")
            XCTAssertTrue(gone(skeleton, timeout: 6), "\(name): the data in their place")
            if Self.pictures { Thread.sleep(forTimeInterval: 0.5) }  // the data fade in over the skeleton's place
            keepScreenshot("first-sync-\(name)-loaded")
        }
        for theme in ["kockas", "negyvenot", "merleg"] {
            for tab in ["Kezdőlap", "Jegyek"] {
                launch(["FIRKA_DEMO": "slowFirst", "FIRKA_THEME": theme], on: tab)
                XCTAssertTrue(shows(skeleton, timeout: 2), theme)
                keepScreenshot("first-sync-\(theme)-\(tab)")
            }
        }
    }

    /// Hiding a lesson says it's only in Firka, and can be undone at once.
    func testHideLessonAndUndo() {
        launch(on: "Órarend")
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

    func testHideALessonAndShowItAgain() {
        launch(on: "Órarend")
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
        XCTAssertFalse(app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Edit', 'Szerkesztés'}")).firstMatch.exists, "nothing to delete")
        keepScreenshot("hidden-lessons")
        app.buttons["Visszaállítás"].firstMatch.tap()  // in sight, no swipe to know of
        XCTAssertTrue(shows(app.staticTexts["Nincs elrejtett óra"]))
        tab("Órarend")
        wait(rows, count: "==", before, "shown again")
    }

    private func weekTitleWidth() -> CGFloat {
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        return weekTitle.frame.width
    }

    /// The largest text sizes: fixed widths grow with the text instead of squeezing it.
    func testLargeTextGrowsTheWeekTitle() {
        launch()
        let normal = weekTitleWidth()
        textSize = "UICTContentSizeCategoryAccessibilityL"
        launch()
        XCTAssertGreaterThan(weekTitleWidth(), normal * 1.3)
        XCTAssertTrue(app.buttons["nextWeek"].isHittable && app.buttons["previousWeek"].isHittable, "the arrows stay on screen")
    }

    /// #18: at the largest text the week arrows and every day of the strip stay on screen, and the arrows work.
    func testLargestTextKeepsTheWeekNavigable() {
        textSize = Self.largestText
        launch(on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        let window = app.windows.firstMatch.frame
        for id in ["previousWeek", "nextWeek"] {
            let b = app.buttons[id]
            XCTAssertTrue(b.isHittable && window.contains(b.frame), "\(id) on screen: \(b.frame)")
        }
        let days = app.buttons.matching(identifier: "day")
        XCTAssertGreaterThanOrEqual(days.count, 5)
        for i in 0..<days.count { XCTAssertTrue(window.contains(days.element(boundBy: i).frame), "day \(i) on screen") }
        keepScreenshot("largest text, week")  // "…" day numbers show only in a picture
        let before = weekTitle.label
        app.buttons["nextWeek"].tap()
        XCTAssertNotEqual(weekTitle.label, before)
    }

    /// #242–#247 the month: one card with its legend, the break as a band, today apart from the picked day; the rows.
    func testP46Timetable() {
        continueAfterFailure = true
        launch(Self.december.merging(["FIRKA_THEME": "merleg"]) { $1 }, on: "Órarend")
        app.buttons["Hónap"].tap()
        app.buttons["Előző hónap"].tap()  // opened on the first school day after the break; December opens on today
        let day = { (n: Int) in self.app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1) }
        XCTAssertTrue(shows(day(22)))
        both("p46-month-break")
        let legend = any("monthLegend")
        XCTAssertTrue(legend.exists && legend.label.contains("Számonkérés"), "the legend")
        let event = any("calendarEvent")
        if legend.exists, event.exists { XCTAssertLessThan(legend.frame.maxY, event.frame.minY, "in the calendar's card, above the day") }
        XCTAssertTrue(event.exists && event.label.contains("Téli szünet") && event.label.contains("December 21. – január 1."), event.exists ? event.label : "no event row")
        XCTAssertFalse(saying("Nem órarendi nap").exists, "no KRÉTA metadata")
        XCTAssertTrue(day(22).label.contains("ma") && day(22).label.contains("Téli szünet"), day(22).label)
        day(16).tap()
        settle(day(16))
        both("p46-month-lessons")
        XCTAssertTrue(shows(saying("terem: F9")), "spoken as before (the words on screen: ScreenLogicTests.rooms)")
        scrollDown()
        both("p46-month-rows")
        relaunch(Self.december, on: "Órarend")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch))
        both("p46-week-rows")
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(shows(any("calendarEvent")))
        both("p46-week-break")
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        both("p46-month-january")
    }

    /// The whole week upright: opened from the bar, five days on one screen, a tap opens the lesson, a swipe and the
    /// arrows change the week, and "Ma" comes back. The same button leads back to the day list. Not offered at
    /// accessibility text sizes.
    func testUprightWeek() {
        launch(on: "Órarend")
        let overview = app.navigationBars.buttons["weekOverview"]
        XCTAssertTrue(shows(overview))
        overview.tap()
        let blocks = app.buttons.matching(identifier: "weekBlock")
        XCTAssertTrue(shows(blocks.firstMatch), "the week as blocks")
        XCTAssertGreaterThan(blocks.count, 10, "every day of the week, not one")
        XCTAssertEqual(weekDaysOnScreen().count, 5, "Monday–Friday on one screen")
        keepScreenshot("upright-week-light")
        keepDark("upright-week-dark")

        let window = app.windows.firstMatch.frame
        tapBlock(in: window)
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "a tap opens the lesson")
        back()

        let opening = weekTitle.label
        app.buttons["nextWeek"].tap()
        until(NSPredicate(format: "label != %@", opening), weekTitle, "› to the next week")
        page(0.15, 0.85)
        until(NSPredicate(format: "label == %@", opening), weekTitle, "a swipe back")
        page(0.85, 0.15)
        until(NSPredicate(format: "label != %@", opening), weekTitle, "a swipe on")
        let ma = app.navigationBars.buttons["Ma"]
        ma.tap()
        until(NSPredicate(format: "label == %@", opening), weekTitle, "Ma")
        XCTAssertFalse(ma.isEnabled)

        overview.tap()
        XCTAssertTrue(shows(selectedDays.firstMatch), "the day list again")
        app.buttons["Hónap"].tap()
        XCTAssertTrue(gone(weekTitle))
        overview.tap()
        XCTAssertTrue(shows(blocks.firstMatch) && app.buttons["Hét"].isSelected, "from the month straight to the whole week")

        // the largest text short of the accessibility sizes: offered, five days, the holiday named as elsewhere
        textSize = "UICTContentSizeCategoryXXXL"
        launch(Self.december, on: "Órarend")  // opens on the first school week after the winter break
        XCTAssertTrue(shows(overview))
        overview.tap()
        XCTAssertTrue(shows(blocks.firstMatch))
        settle(blocks.firstMatch)
        keepScreenshot("upright-week-xxxl")
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(shows(timetableFree))
        XCTAssertTrue(timetableFree.label.contains("Téli szünet"), "a holiday week: \(timetableFree.label)")
        keepScreenshot("upright-week-holiday-xxxl")
        launch(["FIRKA_DEMO": "offline", "FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday)], on: "Órarend")
        overview.tap()
        for _ in 0..<3 { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni"], timeout: 10), "a week that didn't load")

        textSize = Self.largestText
        launch(on: "Órarend")
        XCTAssertTrue(shows(weekTitle))
        XCTAssertFalse(overview.exists, "not offered at accessibility text sizes")
    }

    /// A day off in a week with lessons: its column in the whole week says why it is empty, upright and sideways, in every theme.
    func testHolidayInTheWholeWeek() {
        let friday = iso(Self.monday.addingTimeInterval((4 * 24 + 9) * 3600))
        for theme in ["kihegyezve", "kockas", "negyvenot", "merleg"] {
            launch(["FIRKA_DEMO": "freeDays", "FIRKA_THEME": theme, "FIRKA_TIMETABLE_ENTRY_NOW": friday], on: "Órarend")
            let overview = app.navigationBars.buttons["weekOverview"], off = any("weekDayOff")
            XCTAssertTrue(shows(overview))
            overview.tap()
            XCTAssertTrue(shows(off), theme)
            XCTAssertEqual(off.label, "péntek: Ünnepnap", theme)
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "weekDayOff").count, 1, "no day with lessons, cancelled ones neither")
            settle(off)
            keepScreenshot("holiday-\(theme)-light")
            keepDark("holiday-\(theme)-dark", fade: 0.5)
        }
        textSize = "UICTContentSizeCategoryXXXL"
        relaunch(["FIRKA_THEME": "kihegyezve"], on: "Órarend")
        app.navigationBars.buttons["weekOverview"].tap()
        XCTAssertTrue(shows(any("weekDayOff")), "the largest text it is offered at")
        settle(any("weekDayOff"))
        keepScreenshot("holiday-xxxl")
        turn(.landscapeRight)
        XCTAssertTrue(shows(any("weekDayOff")), "sideways")
        keepScreenshot("holiday-sideways")
        turn(.portrait)
        // opened in the afternoon the grid is scrolled to now: the name is in the middle of what is seen (WeekDayOff.shift; the picture shows it)
        relaunch(["FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday.addingTimeInterval((4 * 24 + 13) * 3600))], on: "Órarend")
        turn(.landscapeRight)
        XCTAssertTrue(shows(any("weekDayOff")), "in the afternoon")
        keepScreenshot("holiday-afternoon")
        turn(.portrait)
        relaunch(["FIRKA_TIMETABLE_ENTRY_NOW": friday], on: "Órarend")
        // six days in the narrowest columns: zoomed, and an iPhone SE's
        for size in ["320x568", "375x667"] {
            for (name, text) in [("usual", nil), ("xxxl", "UICTContentSizeCategoryXXXL")] {
                textSize = text
                relaunch(["FIRKA_SIZE": size], on: "Órarend")
                app.navigationBars.buttons["weekOverview"].tap()
                XCTAssertTrue(shows(any("weekDayOff")), "\(size) \(name)")
                still()
                keepScreenshot("holiday-\(size)-\(name)")
            }
        }
    }

    /// The break running now is a row of today's list, and only today's.
    func testRunningBreakInTheDayList() {
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday.addingTimeInterval(8 * 3600 + 50 * 60))], on: "Órarend")  // 8:00–8:45, then 8:55
        let row = app.staticTexts["breakRow"]
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.label, "Szünet · még 5 perc")
        keepScreenshot("day-list-break")
        app.buttons.matching(identifier: "day").element(boundBy: 1).tap()
        XCTAssertTrue(gone(row), "another day has no running break")
    }

    // MARK: Sideways

    /// Órarend sideways: the whole week on one axis, with controls big enough to hit and a swipe to change the week; a
    /// tap lists the lesson (and those sharing its time) with exact times, and a row opens the lesson. Turning back
    /// shows the day picked sideways. Other tabs stay upright.
    func testLandscapeWeek() {
        launch()
        openTurning()
        XCUIDevice.shared.orientation = .landscapeLeft
        let blocks = app.buttons.matching(identifier: "weekBlock")
        XCTAssertTrue(shows(blocks.firstMatch), "the week as blocks")
        XCTAssertGreaterThan(blocks.count, 10, "every day of the week, not one")
        XCTAssertEqual(app.windows.firstMatch.verticalSizeClass, .compact, "Órarend turns")
        settle(app.buttons["nextWeek"])  // frames read mid-turn are scaled
        XCTAssertFalse(app.buttons["weekDay"].exists, "the day headers are labels, nothing small to mis-tap")
        let window = app.windows.firstMatch.frame
        let onScreen = weekDaysOnScreen()
        XCTAssertEqual(onScreen.count, 5, "one week's page, not halves of two: \(onScreen)")
        for (name, e) in [("‹", app.buttons["previousWeek"]), ("›", app.buttons["nextWeek"]), ("Ma", app.buttons["weekToday"])] {
            XCTAssertGreaterThanOrEqual(e.frame.height, 44, "\(name) is easy to hit: \(e.frame)")
        }
        let opening = weekTitle.label
        page(0.85, 0.15)
        until(NSPredicate(format: "label != %@", opening), weekTitle, "a swipe goes to the next week")
        page(0.15, 0.85)
        until(NSPredicate(format: "label == %@", opening), weekTitle, "and back")
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(shows(timetableFree))
        let free = timetableFree
        XCTAssertTrue(free.label.contains("Ezen a héten nincs órád"), "a week without lessons (a break) says so: \(free.label)")
        app.buttons["weekToday"].tap()
        XCTAssertTrue(shows(blocks.firstMatch))

        tapBlock(in: window)  // this week's page, not a neighbour's
        let row = app.buttons.matching(identifier: "weekPopoverRow").firstMatch
        XCTAssertTrue(shows(row), "a tap lists the lesson")
        XCTAssertTrue(row.label.contains("–"), "with its exact times: \(row.label)")
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "a row opens its lesson")
        app.buttons["BackButton"].tap()

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shows(selectedDays.firstMatch),
                      "upright again: the day strip")

        // the tab bar slides back in after the turn: tapping it mid-slide fails to scroll it into view
        let grades = app.tabBars.buttons["Jegyek"].firstMatch
        until(NSPredicate(format: "isHittable == true"), grades, "the tab bar is back")
        settle(grades)
        tab("Jegyek")
        XCTAssertTrue(shows(app.buttons["statsButton"]) && grades.isSelected)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)  // time to turn, if it wrongly would: nothing to wait for when it doesn't
        XCTAssertEqual(app.windows.firstMatch.verticalSizeClass, .regular, "other tabs stay upright")
    }

    /// Sideways at the largest accessibility text: "Ma" grows with its label instead of clipping it, and the arrows
    /// and one week's page stay on screen. (Clipped day numbers and the time-now chip show only in a screenshot.)
    func testLargeTextSideways() {
        textSize = "UICTContentSizeCategoryAccessibilityXL"
        launch()
        openTurning()
        XCUIDevice.shared.orientation = .landscapeLeft
        let ma = app.buttons["weekToday"]
        XCTAssertTrue(shows(ma))
        inStep("one week at the largest text")
        XCTAssertGreaterThan(ma.frame.width, 70, "the label's own width, not a fixed 56: \(ma.frame)")
        XCTAssertTrue(app.buttons["nextWeek"].isHittable && app.buttons["previousWeek"].isHittable)
    }

    /// A week still loading as the phone is turned, either way: its shape is there from the start and whole, from the first
    /// day to the last, all through a wave of the light.
    func testLoadingWeekKeepsItsShapeSideways() {
        continueAfterFailure = true
        defer { XCUIDevice.shared.orientation = .portrait }
        for (name, side) in [("left", UIDeviceOrientation.landscapeLeft), ("right", .landscapeRight)] {
            XCUIDevice.shared.orientation = .portrait
            launch(["FIRKA_DEMO": "slowWeeks", "FIRKA_ANIMATIONS": "1", "FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday)], on: "Órarend")
            XCTAssertTrue(shows(app.buttons["nextWeek"]))
            app.buttons["nextWeek"].tap()
            XCUIDevice.shared.orientation = side
            XCTAssertTrue(poll(3) { self.app.windows.firstMatch.verticalSizeClass == .compact })
            let parts = [("first day", 0.10...0.26), ("middle", 0.25...0.75), ("last day", 0.78...0.94)]
            var pictures = 0, empty: [String: Int] = [:], seen: Set<[UInt8]> = [], watched = 0.0
            let start = Date()
            while watched < 2, any("skeleton").exists {
                let shot = XCUIScreen.main.screenshot()
                watched = Date().timeIntervalSince(start)
                pictures += 1
                for (part, across) in parts {
                    let px = lessons(shot, across)
                    if px.max()! - px.min()! < 12 { empty[part, default: 0] += 1 }  // all of one colour
                    if part == "middle" { seen.insert(px) }
                }
                if pictures == 1 { let a = XCTAttachment(screenshot: shot); a.name = "loading-sideways-\(name)"; a.lifetime = .keepAlways; add(a) }
            }
            XCTAssertGreaterThan(watched, 1.5, "\(name): a whole wave seen while it loads, in \(pictures) pictures")
            XCTAssertEqual(empty, [:], "\(name): without shapes, of \(pictures) pictures")
            XCTAssertGreaterThan(seen.count, 2, "\(name): the light runs over it")
        }
    }

    /// A sideways picture's lessons, small and grey: `across` is the part of its width. Drawn as an image, which turns it:
    /// its pixels are stored upright.
    private func lessons(_ shot: XCUIScreenshot, _ across: ClosedRange<Double>) -> [UInt8] {
        let side = 40, scale = (x: Double(side) / (across.upperBound - across.lowerBound), y: Double(side) / 0.45)
        var px = [UInt8](repeating: 0, count: side * side)
        let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.interpolationQuality = .none
        ctx.translateBy(x: 0, y: Double(side))
        ctx.scaleBy(x: 1, y: -1)  // UIKit's y goes down
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        shot.image.draw(in: CGRect(x: -across.lowerBound * scale.x, y: -0.45 * scale.y, width: scale.x, height: scale.y))
        return px
    }

    /// Sideways while weeks load slowly (3 s each, `FIRKA_DEMO=slowWeeks`), each way separately: turned upright and
    /// back mid-load; then, with a week loading, the app sent to the background and a dated link to a Wednesday two or
    /// more weeks ahead opening it again in the evening (when coming back alone would move to the next school day).
    /// Once loaded, the title, the day headers, the lessons on screen and the day picked upright are the link's.
    func testLandscapeLeftWhileAWeekLoads() { landscapeWhileAWeekLoads(.landscapeLeft) }
    func testLandscapeRightWhileAWeekLoads() { landscapeWhileAWeekLoads(.landscapeRight) }

    private func landscapeWhileAWeekLoads(_ side: UIDeviceOrientation) {
        let cal = Self.budapest
        let wed = cal.nextDate(after: cal.date(byAdding: .day, value: 14, to: Date())!, matching: DateComponents(weekday: 4),
                               matchingPolicy: .nextTime)!
        let evening = cal.date(bySettingHour: 18, minute: 0, second: 0, of: Date())!
        launch(["FIRKA_DEMO": "slowWeeks", "FIRKA_TIMETABLE_RETURN_NOW": iso(evening)])
        openTurning()
        turn(side)
        let next = app.buttons["nextWeek"]
        let opening = weekTitle.label
        press(next)
        until(NSPredicate(format: "label != %@", opening), weekTitle, "next week, still loading")
        turn(.portrait)
        turn(side)
        inStep("turned while the week loads")
        XCTAssertTrue(onScreen("weekBlock", timeout: 6), "its lessons arrive: spinners \(app.activityIndicators.count), "
                      + "free \(app.descendants(matching: .any)["timetableFree"].exists), \(weekTitle.label)")

        press(next)  // the week after: loading again
        XCUIDevice.shared.press(.home)
        let day = cal.component(.day, from: wed)
        let wedHeader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'weekDay' AND label CONTAINS %@", " \(day).,")).firstMatch
        XCTAssertTrue(openLink(timetableLink(wed), until: wedHeader, timeout: 8),
                      "the link's Wednesday, the app coming back with it")
        turn(side)
        inStep("the link's week", day: day)
        XCTAssertTrue(onScreen("weekBlock", timeout: 6), "the link's week's lessons arrive")
        inStep("still the link's week once loaded", day: day)
        turn(.portrait)
        XCTAssertTrue(shows(selectedDay("\(day).")), "the link's day picked, not the evening's next school day: "
                      + selectedDays.firstMatch.label)
    }

    /// Sideways, the page, the title and the picked day stay one week: a notification's week past the year of pages
    /// and both arrows from it, two quick taps, a swipe then an arrow, a turn mid-slide, "Ma" from far, a link to
    /// another tab and back, and the month view's day there and back.
    func testLandscapePagerStaysInStep() {
        let cal = Self.budapest
        let far = cal.nextDate(after: cal.date(byAdding: .day, value: 7 * 60, to: Date())!, matching: DateComponents(weekday: 4),
                               matchingPolicy: .nextTime)!
        launch(["FIRKA_TAPPED_NOTIFICATION": timetableLink(far)])
        XCTAssertTrue(shows(weekTitle))
        turn(.landscapeRight)
        let next = app.buttons["nextWeek"], previous = app.buttons["previousWeek"], ma = app.buttons["weekToday"]
        inStep("the notification's week", day: cal.component(.day, from: far))
        let farTitle = weekTitle.label

        press(next)
        until(NSPredicate(format: "label != %@", farTitle), weekTitle, "› from a week 60 ahead: it has a next page")
        inStep("after ›")
        press(previous)
        press(previous)
        inStep("two quick ‹")
        press(next)
        until(NSPredicate(format: "label == %@", farTitle), weekTitle, "the two quick taps went two weeks")
        inStep("back on the far week")

        page(0.85, 0.15)
        press(next)
        inStep("a swipe then an arrow")
        press(next)
        turn(.portrait)
        turn(.landscapeRight)
        inStep("turned upright and back mid-slide")

        press(ma)
        until(NSPredicate(format: "isEnabled == false"), ma, "Ma from a far week")
        inStep("Ma")
        press(next)
        until(NSPredicate(format: "isEnabled == true"), ma, "a week on from today")
        inStep("a week on from today")
        let todayTitle = weekTitle.label

        let grades = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Jegyek' AND isSelected == true")).firstMatch
        XCTAssertTrue(openLink("firka://grades", until: grades), "the link's tab, upright")
        XCTAssertTrue(poll(3) { app.frame.height > app.frame.width })
        until(NSPredicate(format: "isHittable == true"), grades, "the tab bar is back")
        settle(grades)
        tab("Órarend")
        XCTAssertTrue(shows(next))
        XCTAssertEqual(weekTitle.label, todayTitle, "back on Órarend: the same week")
        inStep("back from another tab")

        turn(.portrait)
        XCTAssertTrue(shows(app.buttons["Hónap"]))
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        let first = cal.date(from: cal.dateComponents([.year, .month], from: cal.date(byAdding: .month, value: 1, to: Date())!))!
        var weekday = cal.date(byAdding: .day, value: 14, to: first)!  // from the 15th, on a weekday: a header sideways
        while cal.isDateInWeekend(weekday) { weekday = cal.date(byAdding: .day, value: 1, to: weekday)! }
        let n = cal.component(.day, from: weekday)
        let day = app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1)
        day.tap()
        turn(.landscapeLeft)
        inStep("the month view's day, sideways", day: n)
        turn(.portrait)
        XCTAssertTrue(shows(day))
        XCTAssertTrue(day.isSelected, "upright again: the same day in the month")
    }

    /// #173 #174 sideways: a week whose lessons are all hidden isn't a free week; a week kept from before says so.
    func testLandscapeHiddenAndCachedWeeks() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "1", "FIRKA_HIDE_ALL": "1"])
        openTurning()
        XCUIDevice.shared.orientation = .landscapeLeft
        // the page on screen: the week after it, ready beside it, has no lessons and may say so
        XCTAssertTrue(poll(3) { self.visible("timetableFree").contains { $0.label.contains("elrejtetted") } }, "every lesson hidden is no free week: \(visible("timetableFree").map(\.label))")
        keepScreenshot("qa-landscape-hidden")
        XCTAssertFalse(visible("timetableFree").contains { $0.label.contains("nincs órád") })
        XCUIDevice.shared.orientation = .portrait
        app.launchEnvironment["FIRKA_HIDE_ALL"] = nil
        // from Monday: at the weekend it opens at the next week, and the one after that was never downloaded
        relaunch(["FIRKA_DEMO": "offline", "FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.monday.addingTimeInterval(10 * 3600))])
        openTurning()
        XCUIDevice.shared.orientation = .landscapeLeft
        settle(app.buttons["nextWeek"])
        let opening = weekTitle.label
        app.buttons["nextWeek"].tap()
        until(NSPredicate(format: "label != %@", opening), weekTitle, "next week")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "weekBlock").firstMatch), "next week's cached lessons")
        let stale = shows(any("landscapeStale"))
        keepScreenshot("qa-landscape-cached")
        XCTAssertTrue(stale, "...said to be from before")
    }

    // MARK: School break (#106–#109, #117): Saturday 19 December 2026, 22:34; lessons 14–18, the next week loaded and empty;
    // the weeks after download on demand (BreakDemo): 28 December–3 January empty, lessons from Monday 4 January

    private var breakNow: String { "2026-12-19T22:34:00+01:00" }
    private func launchBreak() { launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": breakNow, "FIRKA_TIMETABLE_ENTRY_NOW": breakNow]) }

    /// A finger across the strip, from day `from` to day `to` (by index): right to left is the next day.
    private func swipeStrip(from: Int, to: Int) {
        let days = app.buttons.matching(identifier: "day")
        drag(days.element(boundBy: from), to: days.element(boundBy: to))
    }

    /// #106 #107: the break's Saturday shows the week it ends, Monday–Friday with nothing picked, and says what the loaded
    /// timetable knows; the empty next week says so as a week; a picked day as a day; "Ma" comes back; swipes go on from
    /// the weekend both ways, back into the lessons. Light and dark.
    func testSchoolBreakOverview() {
        launchBreak()
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let days = app.buttons.matching(identifier: "day")
        XCTAssertEqual(weekTitle.label, "dec. 14–18.", "the days shown, not the Sunday")
        XCTAssertEqual(days.count, 5, "Monday–Friday: the free Saturday isn't a column of its own")
        XCTAssertEqual(selectedDays.count, 0, "no Friday picked in its place")
        XCTAssertTrue(shows(timetableFree) && timetableFree.label.contains("Hétvége van"))
        // #117 the next school day, found past the downloaded weeks: not their end as the end of the break
        until(NSPredicate(format: "label CONTAINS %@", "Következő tanítási nap: január 4., hétfő"), timetableFree, "the next school day")
        XCTAssertFalse(timetableFree.label.contains("27-ig"), timetableFree.label)
        XCTAssertFalse(app.buttons["Ma"].isEnabled, "already where Ma leads")
        keepScreenshot("break-weekend-light")
        keepDark("break-weekend-dark")

        app.buttons["nextWeek"].tap()
        until(NSPredicate(format: "label == %@", "dec. 21–25."), weekTitle, "the empty week")
        XCTAssertEqual(days.count, 5)
        until(NSPredicate(format: "label CONTAINS %@", "Ezen a héten nincs órád"), timetableFree, "the week's state")
        XCTAssertTrue(timetableFree.label.contains("Következő tanítási nap: január 4., hétfő"), timetableFree.label)
        XCTAssertEqual(selectedDays.count, 0, "a whole empty week: no day picked")
        XCTAssertTrue(app.buttons["Ma"].isEnabled)
        keepDark("break-week-dark")
        keepScreenshot("break-week-light")
        days.element(boundBy: 2).tap()
        XCTAssertTrue(shows(selectedDay("szerda")), "a tapped day is picked")
        XCTAssertTrue(timetableFree.label.contains("Ezen a napon nincs órád"), timetableFree.label)

        app.buttons["Ma"].tap()
        until(NSPredicate(format: "label == %@", "dec. 14–18."), weekTitle, "Ma: back to the break's weekend")
        XCTAssertEqual(selectedDays.count, 0)
        XCTAssertTrue(timetableFree.label.contains("Hétvége van"))
        swipeStrip(from: 3, to: 0)  // forward from Saturday: the next week
        until(NSPredicate(format: "label == %@", "dec. 21–25."), weekTitle, "a swipe forward goes on to the next week")
        swipeStrip(from: 0, to: 3)  // back from its Monday: Friday 18, with its lessons
        XCTAssertTrue(shows(selectedDay("péntek")), "back into the school week")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch), "its lessons")

        // #113 the same Saturday chosen on purpose is no overview: its own column, selected; Ma brings the overview back
        func overview(_ message: String) {
            until(NSPredicate(format: "label == %@", "dec. 14–18."), weekTitle, message)
            XCTAssertEqual(days.count, 5, message)
            XCTAssertEqual(selectedDays.count, 0, message)
            XCTAssertFalse(app.buttons["Ma"].isEnabled, message)
        }
        app.buttons["Ma"].tap()
        overview("Ma: the overview")
        app.buttons["Hónap"].tap()
        app.buttons["Hét"].tap()
        overview("to the month and back without a tap: nothing picked")
        app.buttons["Hónap"].tap()
        let saturdayCell = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'monthDay' AND label BEGINSWITH 'december 19.'")).firstMatch
        XCTAssertTrue(shows(saturdayCell))
        saturdayCell.tap()
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(selectedDay("szombat")), "the Saturday tapped in the month: its column, selected")
        XCTAssertEqual(days.count, 6)
        XCTAssertEqual(weekTitle.label, "dec. 14–19.")
        XCTAssertTrue(timetableFree.label.contains("Ezen a napon nincs órád"), timetableFree.label)
        XCTAssertTrue(app.buttons["Ma"].isEnabled, "Ma: the overview again")
        // #113a leaving the app and coming back keeps the Saturday picked on purpose (the same date as the automatic one)
        XCUIDevice.shared.press(.home)
        app.activate()
        sleep(2)  // becoming active again runs the opening rule (on the next turn): checked once it has had its chance
        XCTAssertTrue(shows(selectedDay("szombat")), "back from the background: still the picked Saturday")
        XCTAssertEqual(weekTitle.label, "dec. 14–19.")
        // #113b sideways the grid shows Monday–Friday (a picked free Saturday isn't a school day): the title says the same
        XCUIDevice.shared.orientation = .landscapeLeft
        settle(app.buttons["nextWeek"])  // frames read mid-turn are scaled
        XCTAssertEqual(weekTitle.label, "dec. 14–18.", "sideways: the title matches the columns")
        let window = app.windows.firstMatch.frame
        let headers = weekDaysOnScreen()
        XCTAssertEqual(headers.count, 5, headers.description)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shows(selectedDay("szombat")), "upright again: the picked Saturday")
        // the toolbar fades back in after the turn: a tap on "Ma" mid-fade is lost
        until(NSPredicate(format: "isHittable == true AND isEnabled == true"), app.buttons["Ma"], "the toolbar back upright")
        settle(app.buttons["Ma"])
        app.buttons["Ma"].tap()
        overview("Ma after a picked Saturday")
        XCTAssertTrue(openLink("firka://timetable/2026-12-20", until: selectedDay("vasárnap")), "a linked Sunday: its column")
        XCTAssertEqual(weekTitle.label, "dec. 14–20.")
        app.buttons["Ma"].tap()
        overview("Ma after a linked Sunday")

        // a weekday in a week with no lessons: the week's state; today tapped shows the day, and Ma the week again
        launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": breakNow, "FIRKA_TIMETABLE_ENTRY_NOW": "2026-12-22T10:00:00+01:00"], on: "Órarend")
        until(NSPredicate(format: "label == %@", "dec. 21–25."), weekTitle, "opens on today's empty week")
        until(NSPredicate(format: "label CONTAINS %@", "Ezen a héten nincs órád"), timetableFree, "the week's state")
        XCTAssertEqual(selectedDays.count, 0)
        XCTAssertFalse(app.buttons["Ma"].isEnabled)
        days.element(boundBy: 1).tap()
        XCTAssertTrue(shows(selectedDay("kedd")), "today tapped")
        XCTAssertTrue(timetableFree.label.contains("Ezen a napon nincs órád"), timetableFree.label)
        XCTAssertTrue(app.buttons["Ma"].isEnabled, "Ma can bring the week's state back")
        app.buttons["Ma"].tap()
        until(NSPredicate(format: "label CONTAINS %@", "Ezen a héten nincs órád"), timetableFree, "Ma: the week's state")
        XCTAssertEqual(selectedDays.count, 0)
        XCTAssertFalse(app.buttons["Ma"].isEnabled)
    }

    /// #108 #117: Home says the next school day, found past the downloaded weeks (not their end, not "two weeks"), once:
    /// in the lesson card's place, or in Mai órák when the card is off; Órarend says the same; a tap opens it. Light and dark.
    func testSchoolBreakHome() {
        launchBreak()
        let free = app.buttons.matching(identifier: "homeFree")
        XCTAssertTrue(shows(free.firstMatch))
        until(NSPredicate(format: "label CONTAINS %@", "Január 4., hétfő"), free.firstMatch, "the next school day")
        XCTAssertTrue(free.firstMatch.label.contains("Következő tanítási nap") && !free.firstMatch.label.contains("27-ig"), free.firstMatch.label)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'két hétben'")).firstMatch.exists)
        XCTAssertEqual(free.count, 1, "Mai órák doesn't say it again")
        XCTAssertFalse(app.buttons["nowCard"].exists)
        keepScreenshot("break-home-light")
        keepDark("break-home-dark")

        openPersonalization()
        app.buttons["homeLayoutLink"].tap()
        app.switches["homeSection-now"].switches.firstMatch.flip()  // the card off: Mai órák says it
        tab("Kezdőlap")
        XCTAssertTrue(shows(free.firstMatch))
        XCTAssertEqual(free.count, 1)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Mai órák'")).firstMatch.exists, "in Mai órák")
        keepScreenshot("break-home-today-only")
        free.firstMatch.tap()
        XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected, "a tap opens Órarend")
        XCTAssertEqual(weekTitle.label, "dec. 14–18.")
        XCTAssertTrue(timetableFree.label.contains("Következő tanítási nap: január 4., hétfő"), "the same as Home: \(timetableFree.label)")
    }

    /// #120 browsing into the weeks the search is downloading (BreakDemo answers after 1 s each): every week shows what it
    /// has, the next school day is found all the same, and Home says it too.
    func testBrowsingWhileTheBreakSearchRuns() {
        launchBreak()
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        for _ in 0..<3 { app.buttons["nextWeek"].tap() }  // to 4 January, while the search downloads 28 December and 4 January
        until(NSPredicate(format: "label == %@", "jan. 4–8."), weekTitle, "the week of 4 January")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch, timeout: 10), "its lessons, not an empty week")
        XCTAssertFalse(timetableFree.exists, "no 'no lessons' state over a week that has them")
        app.buttons["previousWeek"].tap()
        until(NSPredicate(format: "label == %@", "dec. 28. – jan. 1."), weekTitle, "28 December")
        until(NSPredicate(format: "label CONTAINS %@", "Következő tanítási nap: január 4., hétfő"), timetableFree, "an empty week, and the next school day")
        tab("Kezdőlap")
        let free = app.buttons.matching(identifier: "homeFree").firstMatch
        until(NSPredicate(format: "label CONTAINS %@", "Január 4., hétfő"), free, "Home: the same next school day")
    }

    /// #249 any day under the band has the break's card, once, its weekends too; another event of the day stays; a week inside it
    /// that failed (#248): no whole range until the retry.
    func testP46BreakDays() {
        continueAfterFailure = true
        let day = { (n: Int) in self.app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1) }
        let cards = app.descendants(matching: .any).matching(identifier: "calendarEvent")
        func open(_ demo: String) {
            relaunch(Self.december.merging(["FIRKA_DEMO": demo]) { $1 }, on: "Órarend")
            app.buttons["Hónap"].tap()
            app.buttons["Előző hónap"].tap()
            XCTAssertTrue(shows(day(22)))
        }
        open("december")
        for n in [22, 26, 27, 28, 24, 22] {
            day(n).tap()
            XCTAssertTrue(shows(cards.firstMatch), "\(n): the break's card")
            let said = cards.allElementsBoundByIndex.map(\.label)
            XCTAssertEqual(said.filter { $0 == "Téli szünet, December 21. – január 1." }.count, 1, "\(n): once: \(said)")
            XCTAssertEqual(said.contains("Szenteste"), n == 24, "\(n): \(said)")
            XCTAssertEqual(said.count, n == 24 ? 2 : 1, "\(n)")
            XCTAssertFalse(app.staticTexts["Nincs óra"].exists, "\(n)")
            if n == 26 { both("p46-month-weekend") }
            if n == 24 { both("p46-month-two-events") }
        }
        day(20).tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs óra"]) && !cards.firstMatch.exists, "a free day outside it")
        day(26).tap()
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(cards.firstMatch) && cards.count == 1, "the week view's same day")
        both("p46-week-weekend")

        // the break's own weekend as it opens: the card, and still what comes after (#107)
        let saturday = "2026-12-26T10:00:00+01:00"
        relaunch(["FIRKA_DEMO": "december", "FIRKA_HOME_NOW": saturday, "FIRKA_TIMETABLE_ENTRY_NOW": saturday], on: "Órarend")
        app.buttons["Ma"].tap()
        XCTAssertTrue(shows(cards.firstMatch) && shows(timetableFree), "both")
        XCTAssertTrue(timetableFree.label.contains("Hétvége van") && timetableFree.label.contains("Az órarended január 3-ig érhető el"), timetableFree.exists ? timetableFree.label : "-")
        keepScreenshot("p46-week-open-weekend")

        app.launchEnvironment["FIRKA_THEME"] = "merleg"
        open("breakGap")
        for n in [22, 30] {
            day(n).tap()
            XCTAssertTrue(shows(cards.firstMatch))
            XCTAssertEqual(cards.firstMatch.label, "Téli szünet", "\(n): a week inside it failed: no range")
            XCTAssertEqual(any("timetableStale").exists, n == 30, "\(n)")
        }
        both("p46-month-gap")
        app.buttons["timetableStaleRetry"].tap()
        until(NSPredicate(format: "label == 'Téli szünet, December 21. – január 1.'"), cards.firstMatch, "recovered")
        XCTAssertFalse(any("timetableStale").exists)
        keepScreenshot("p46-month-recovered")
    }
}
