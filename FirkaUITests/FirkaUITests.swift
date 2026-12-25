import XCTest

/// The real app, tapped through in demo mode (fake data, no KRÉTA account, no network).
/// Catches what unit tests can't: a screen that crashes, a button that does nothing, wrong navigation.
@MainActor
final class FirkaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait  // a test (or a hand) may have left it sideways
        app = XCUIApplication()
        app.launchEnvironment["FIRKA_DEMO"] = "1"  // fresh demo data on every launch
        app.launchEnvironment["FIRKA_PUSH_SERVER"] = "https://push.invalid"  // never the owner's real server (Config/Local.xcconfig)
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

    /// Sideways: a finger turning a page over the grid (swipeLeft() is too short for one).
    private func page(_ from: Double, _ to: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.6)))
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

    /// `waitForExistence`, but without its first second of waiting when the element is already there.
    private func shows(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }

    /// A link as a tapped notification brings it: through the system, to the app as it is (XCUIApplication.open starts
    /// a new process). Taps iOS's one-time "Open" prompt if it comes; true once `shown` exists.
    private func openLink(_ url: String, until shown: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        XCUIDevice.shared.system.open(URL(string: url)!)
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if shown.exists { return true }
            if prompt.exists { prompt.tap() }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        return shown.exists
    }

    /// The day picked in the strip, if `label` is in its name.
    private func selectedDay(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true AND label CONTAINS %@", label)).firstMatch
    }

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
        XCTAssertTrue(openLink("firka://timetable/\(key.string(from: monday))", until: selectedDay("hétfő")), "the link's Monday")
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
        XCTAssertTrue(openLink("firka://timetable/\(key.string(from: nextMonday))", until: selected("hétfő")), "the link's Monday")
        XCTAssertTrue(weekTitle.label.contains(calendar.component(.day, from: nextMonday).description), "next week's strip: \(weekTitle.label)")
        // a known free Friday in the morning: moved on, says why, and "Ma" goes back to the Friday
        relaunch(["FIRKA_TIMETABLE_ENTRY_NOW": at(4, 8)])
        tab("Órarend")
        XCTAssertTrue(shows(selected("szombat")), "Friday 08:00, free: the next school day")
        let note = app.staticTexts["entryNote"]
        XCTAssertTrue(shows(note) && note.label == "Ma nincs órád, ezért a következő órákat látod.", note.label)
        app.buttons["Ma"].tap()
        XCTAssertTrue(shows(selected("péntek")), "\"Ma\": the free Friday itself")
    }

    /// The note saying why a later day opened goes once that day has come, even if the day was tapped meanwhile.
    func testEntryNoteGoesOnceItsDayComes() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        calendar.firstWeekday = 2
        let monday = calendar.dateInterval(of: .weekOfYear, for: Date())!.start
        let iso = ISO8601DateFormatter()
        let at = { (days: Int, h: Int) in iso.string(from: calendar.date(byAdding: .hour, value: days * 24 + h, to: monday)!) }
        launch(["FIRKA_DEMO": "freeDays", "FIRKA_TIMETABLE_ENTRY_NOW": at(4, 8), "FIRKA_TIMETABLE_RETURN_NOW": at(5, 9)])
        tab("Órarend")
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
        XCTAssertTrue(openLink("firka://timetable/\(key.string(from: monday))", until: selected("hétfő")), "the link's day")
    }

    func testEveryTabOpens() {
        launch()
        XCTAssertTrue(app.staticTexts["Szia, László!"].exists || app.staticTexts["Jó reggelt, László!"].exists || app.staticTexts["Jó estét, László!"].exists)
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        tab("Jegyek")
        for _ in 0..<3 where !app.buttons["Tantárgyak"].exists { app.swipeUp(velocity: .slow) }  // the picker is under the summary
        XCTAssertTrue(shows(app.buttons["Tantárgyak"]))
        tab("Hiányzások")
        XCTAssertTrue(shows(any("absenceSummary")))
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
            ("Hiányzások, tantárgyak", { self.tab("Hiányzások"); self.filterAbsences("Tantárgyanként") }, { self.app.buttons["absenceFilterOff"].tap() }),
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
    /// A week with no lessons at all shows the week's state with nothing picked (#107). The clock is the demo week's
    /// Monday, so the next week has lessons and the one before has none, whatever day the test runs.
    func testWeekChangeSelectsMondayAndMaGoesBack() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Budapest")!
        cal.firstWeekday = 2
        let monday = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        launch(["FIRKA_TIMETABLE_ENTRY_NOW": ISO8601DateFormatter().string(from: monday)])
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

        // AUD-034 the lesson's page opens the test, and says the homework's deadline and opens that too
        row.firstMatch.tap()
        let test = app.buttons["lessonTest"]
        XCTAssertTrue(shows(test))
        keepScreenshot("lesson-page-test")
        test.tap()
        XCTAssertTrue(shows(app.staticTexts["Bejelentve"]), "the test's own page")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(shows(test))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(identifier: "day").element(boundBy: 4).tap()
        app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "value CONTAINS 'házi feladat'")).firstMatch.tap()
        let homework = app.buttons["lessonHomework"]
        XCTAssertTrue(shows(homework))
        XCTAssertTrue(homework.label.hasPrefix("Határidő"), homework.label)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '42. oldal'")).firstMatch.exists, "its text stays on the page")
        keepScreenshot("lesson-page-homework")
        homework.tap()
        XCTAssertTrue(shows(app.staticTexts["Feladva"]), "the homework's own page")
    }

    func testAbsenceFilterDetailAndSubjects() {
        launch()
        tab("Hiányzások")
        filterAbsences("Igazolandó")
        let rows = app.buttons.matching(identifier: "absenceRow")
        XCTAssertTrue(shows(rows.firstMatch))
        XCTAssertEqual(rows.count, 1, "only the one to excuse")
        rows.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítette"]), "the detail says who recorded it")
        app.navigationBars.buttons.firstMatch.tap()
        filterAbsences("Tantárgyanként")
        XCTAssertTrue(shows(app.staticTexts.matching(identifier: "absenceSubject").firstMatch))
        filterAbsences("Igazolatlan")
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

    /// Sideways at the largest accessibility text: "Ma" grows with its label instead of clipping it, and the arrows
    /// and one week's page stay on screen. (Clipped day numbers and the time-now chip show only in a screenshot.)
    func testLargeTextSideways() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        launch()
        tab("Órarend")
        XCUIDevice.shared.orientation = .landscapeLeft
        let ma = app.buttons["weekToday"]
        XCTAssertTrue(shows(ma))
        inStep("one week at the largest text")
        XCTAssertGreaterThan(ma.frame.width, 70, "the label's own width, not a fixed 56: \(ma.frame)")
        XCTAssertTrue(app.buttons["nextWeek"].isHittable && app.buttons["previousWeek"].isHittable)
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

    /// Órarend sideways: the whole week on one axis, with controls big enough to hit and a swipe to change the week; a
    /// tap lists the lesson (and those sharing its time) with exact times, and a row opens the lesson. Turning back
    /// shows the day picked sideways. Other tabs stay upright.
    func testLandscapeWeek() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        launch()
        tab("Órarend")
        XCUIDevice.shared.orientation = .landscapeLeft
        let blocks = app.buttons.matching(identifier: "weekBlock")
        XCTAssertTrue(shows(blocks.firstMatch), "the week as blocks")
        XCTAssertGreaterThan(blocks.count, 10, "every day of the week, not one")
        XCTAssertEqual(app.windows.firstMatch.verticalSizeClass, .compact, "Órarend turns")
        settle(app.buttons["nextWeek"])  // frames read mid-turn are scaled
        XCTAssertFalse(app.buttons["weekDay"].exists, "the day headers are labels, nothing small to mis-tap")
        let window = app.windows.firstMatch.frame
        let onScreen = app.descendants(matching: .any).matching(identifier: "weekDay").allElementsBoundByIndex
            .filter { window.intersection($0.frame).width > 1 }
        XCTAssertEqual(onScreen.count, 5, "one week's page, not halves of two: \(onScreen.map(\.label))")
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
        let free = app.descendants(matching: .any)["timetableFree"]
        XCTAssertTrue(shows(free) && free.label.contains("Ezen a héten nincs órád"), "a week without lessons (a break) says so: \(free.label)")
        app.buttons["weekToday"].tap()
        XCTAssertTrue(shows(blocks.firstMatch))

        blocks.allElementsBoundByIndex.first { window.contains($0.frame) }!.tap()  // this week's page, not a neighbour's
        let row = app.buttons.matching(identifier: "weekPopoverRow").firstMatch
        XCTAssertTrue(shows(row), "a tap lists the lesson")
        XCTAssertTrue(row.label.contains("–"), "with its exact times: \(row.label)")
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "a row opens its lesson")
        app.buttons["BackButton"].tap()

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch),
                      "upright again: the day strip")

        // the tab bar slides back in after the turn: tapping it mid-slide fails to scroll it into view
        until(NSPredicate(format: "isHittable == true"), app.tabBars.buttons["Jegyek"].firstMatch, "the tab bar is back")
        tab("Jegyek")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)  // time to turn, if it wrongly would: nothing to wait for when it doesn't
        XCTAssertEqual(app.windows.firstMatch.verticalSizeClass, .regular, "other tabs stay upright")
    }

    /// Sideways while weeks load slowly (3 s each, `FIRKA_DEMO=slowWeeks`), each way separately: turned upright and
    /// back mid-load; then, with a week loading, the app sent to the background and a dated link to a Wednesday two or
    /// more weeks ahead opening it again in the evening (when coming back alone would move to the next school day).
    /// Once loaded, the title, the day headers, the lessons on screen and the day picked upright are the link's.
    func testLandscapeLeftWhileAWeekLoads() { landscapeWhileAWeekLoads(.landscapeLeft) }
    func testLandscapeRightWhileAWeekLoads() { landscapeWhileAWeekLoads(.landscapeRight) }

    private func landscapeWhileAWeekLoads(_ side: UIDeviceOrientation) {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        let cal = Calendar.current, key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.dateFormat = "yyyy-MM-dd"
        let wed = cal.nextDate(after: cal.date(byAdding: .day, value: 14, to: Date())!, matching: DateComponents(weekday: 4),
                               matchingPolicy: .nextTime)!
        let evening = cal.date(bySettingHour: 18, minute: 0, second: 0, of: Date())!
        launch(["FIRKA_DEMO": "slowWeeks", "FIRKA_TIMETABLE_RETURN_NOW": ISO8601DateFormatter().string(from: evening)])
        tab("Órarend")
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
        XCTAssertTrue(openLink("firka://timetable/\(key.string(from: wed))", until: wedHeader, timeout: 8),
                      "the link's Wednesday, the app coming back with it")
        turn(side)
        inStep("the link's week", day: day)
        XCTAssertTrue(onScreen("weekBlock", timeout: 6), "the link's week's lessons arrive")
        inStep("still the link's week once loaded", day: day)
        turn(.portrait)
        XCTAssertTrue(shows(selectedDay("\(day).")), "the link's day picked, not the evening's next school day: "
                      + app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch.label)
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

    /// Sideways, the page, the title and the picked day stay one week: a notification's week past the year of pages
    /// and both arrows from it, two quick taps, a swipe then an arrow, a turn mid-slide, "Ma" from far, a link to
    /// another tab and back, and the month view's day there and back.
    func testLandscapePagerStaysInStep() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        let cal = Calendar.current, key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.dateFormat = "yyyy-MM-dd"
        let far = cal.nextDate(after: cal.date(byAdding: .day, value: 7 * 60, to: Date())!, matching: DateComponents(weekday: 4),
                               matchingPolicy: .nextTime)!
        launch(["FIRKA_TAPPED_NOTIFICATION": "firka://timetable/\(key.string(from: far))"])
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

    /// Beállítások › Naptár: off by default; turning it on first says why full calendar access is asked for, what goes
    /// in, and that it syncs through the calendar's account and stays after signing out; "Mégse" leaves it off (no
    /// system prompt, nothing written).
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
        let says = { (text: String) in why.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists }
        XCTAssertTrue(says("tantárgy, kezdés, vége, terem") && says("szinkronizálódhatnak") && says("kijelentkezve is megmaradnak"),
                      "what goes in, that it syncs through the account, and that it stays after signing out")
        why.buttons["Mégse"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["calendarRefresh"].exists)
    }

    func testLiveActivitySwitchFlips() {
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let toggle = reveal(app.switches["Mai órák a zárolt képernyőn"])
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

    /// Offline: a week that failed to download says so instead of a free day or week, in the week and month views.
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
        XCTAssertTrue(shows(app.staticTexts["Megnyílt a vizsgajelentkezés"]))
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
        XCTAssertTrue(shows(app.staticTexts["Megnyílt a vizsgajelentkezés"]))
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
        // AUD-024 its type and weight are on screen, so they're said; the value isn't until the tap
        let name = row.label.replacingOccurrences(of: "Új ", with: "").components(separatedBy: " jegy, rejtve")[0]
        XCTAssertTrue(row.label.hasPrefix("Új \(name) jegy, rejtve") && !row.label.contains("\(name): "), "no value before the tap: \(row.label)")
        row.tap()
        let flipped = app.descendants(matching: .any).matching(identifier: "newGradeRow").firstMatch
        XCTAssertNotNil(flipped.label.range(of: "^\(name): [1-5]", options: .regularExpression), "the grade read out after: \(flipped.label)")
    }

    /// A notification about messages, homework or tests opens that list, also over a page already open.
    func testNotificationOpensItsList() {
        launch()
        XCTAssertTrue(openLink("firka://more/messages", until: app.staticTexts["Szalagavatópróba"]), "the messages")
        app.staticTexts["Szalagavatópróba"].tap()
        XCTAssertTrue(shows(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Igazgatóság · '")).firstMatch), "its page open")
        XCTAssertTrue(openLink("firka://more/homework", until: app.navigationBars["Házi feladatok"]), "from a message's page to the homework list")
        tab("Kezdőlap")
        let more = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Egyebek' AND isSelected == true")).firstMatch
        XCTAssertTrue(openLink("firka://more", until: more), "firka://more still opens the Egyebek tab")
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
            XCTAssertTrue(openLink("firka://timetable/\(key.string(from: target))", until: selectedDay("\(cal.component(.day, from: target))")),
                          "that day picked: \(selected.label)")
            XCTAssertTrue(app.tabBars.buttons["Órarend"].isSelected)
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

    /// #256 Home's "Összes jegy" is a page of Home's own: every visible grade, newest first, over a list that waits where it
    /// was; Jegyek keeps whatever was open there. The newest two grades are still to reveal (FIRKA_HIDE_NEWEST).
    func testHomeAllGrades() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "surprise,grades,messages", "FIRKA_HIDE_NEWEST": "2"]) { $1 })
        let all = app.buttons["allGrades"], home = app.tabBars.buttons["Kezdőlap"], page = app.navigationBars["Összes jegy"], row = rows("recentGradeRow")
        func reach() { for _ in 0..<6 where !(all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY) { app.swipeUp(velocity: .slow) } }
        func atHome(_ y: CGFloat, _ message: String) {
            XCTAssertTrue(shows(all) && home.isSelected && !page.exists, message)
            settle(all)
            XCTAssertEqual(all.frame.minY, y, accuracy: 2, "\(message): where it was")
        }
        XCTAssertTrue(shows(home))
        reach()
        settle(all)
        let y = all.frame.minY
        XCTAssertEqual(all.label, "Összes jegy")
        both("all-grades-home")
        all.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        guard shows(page) else { return XCTFail("the page over Home, not another tab") }
        XCTAssertTrue(home.isSelected, "still Kezdőlap")
        XCTAssertFalse(app.segmentedControls.firstMatch.exists || any("averageChart").exists || app.buttons["statsButton"].exists, "a list, nothing else")
        XCTAssertTrue(row.firstMatch.isHittable)
        let first = row.allElementsBoundByIndex.prefix(4).map { $0.label.replacingOccurrences(of: "\u{A0}", with: " ") }  // a date never breaks
        XCTAssertTrue(zip(first, ["dec. 5.", "dec. 4.", "dec. 3.", "dec. 2."]).allSatisfy { $0.contains($1) }, "newest first, without the two to reveal: \(first)")
        both("all-grades")
        row.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]) && home.isSelected, "the grade's detail")
        both("all-grades-detail")
        back()
        XCTAssertTrue(shows(page) && row.firstMatch.isHittable, "back to the list")
        back()
        atHome(y, "back on Home")
        // a finger from the edge, and again and again
        for i in 1...3 {
            all.tap()
            XCTAssertTrue(shows(page) && shows(row.firstMatch), "opened \(i)")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
            atHome(y, "swiped back \(i)")
        }

        // Jegyek keeps a subject, then the statistics, left open there
        tab("Jegyek")
        let subject = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Irodalom,'")).firstMatch
        scrollTo(subject)
        subject.tap()
        XCTAssertTrue(shows(app.navigationBars["Irodalom"]))
        home.tap()
        all.tap()
        XCTAssertTrue(shows(page) && home.isSelected)
        tab("Jegyek")
        XCTAssertTrue(shows(app.navigationBars["Irodalom"]), "the subject still open")
        back()
        openStats()
        home.tap()
        XCTAssertTrue(shows(page), "the page waits on Home too")
        back()
        all.tap()
        XCTAssertTrue(shows(page))
        tab("Jegyek")
        XCTAssertTrue(shows(statsHeader), "the statistics still open")

        // revealed on Home: in the list
        home.tap()
        back()
        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        app.buttons["Mind felfedése"].tap()
        reach()
        all.tap()
        until(NSPredicate(format: "label CONTAINS 'dec.\u{A0}7.'"), row.firstMatch, "the revealed newest one first")

        // the links keep opening Jegyek, over the page left open on Home
        XCTAssertTrue(openLink("firka://grades/recent", until: app.segmentedControls.buttons["Legutóbbiak"]))
        XCTAssertTrue(app.tabBars.buttons["Jegyek"].isSelected && app.segmentedControls.buttons["Legutóbbiak"].isSelected && row.firstMatch.isHittable, "Jegyek on Legutóbbiak")
        // another account: the page left open on Home goes with the first one
        home.tap()
        XCTAssertTrue(shows(page), "still open on Home")
        let other = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Eszter!'")).firstMatch
        XCTAssertTrue(openLink("firka://debug/switch-account", until: other, timeout: 10) && !page.exists && home.isSelected, "the other account's Home")
    }

    /// #256 the same page at the largest text.
    func testAllGradesLargestText() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        app.launchArguments += Self.largestText
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "grades"]) { $1 })
        let all = app.buttons["allGrades"], row = rows("recentGradeRow").firstMatch
        for _ in 0..<14 where !(all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY) { app.swipeUp(velocity: .slow) }
        all.tap()
        guard shows(app.navigationBars["Összes jegy"]) else { return XCTFail("the page") }
        XCTAssertTrue(shows(row) && row.isHittable && row.label.contains("dec.\u{A0}7."), "the newest grade at once")
        both("all-grades-large")
        app.swipeUp(velocity: .slow)
        rows("recentGradeRow").allElementsBoundByIndex.first { $0.isHittable }?.tap()
        XCTAssertTrue(shows(app.navigationBars.buttons["BackButton"].firstMatch))
        back()
        XCTAssertTrue(shows(app.navigationBars["Összes jegy"]))
    }

    /// #257 "Összes jegy" after a failed sync: said over the grades kept, until one succeeds (GradeSyncsDemo); a sync without
    /// everything but the grades is no failure of theirs; only grades still to reveal: nothing about them.
    func testAllGradesFailedRefresh() throws {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_DEMO": "gradeSyncs", "FIRKA_HOME_SECTIONS": "grades", "FIRKA_HIDE_NEWEST": "2"]) { $1 })
        let all = app.buttons["allGrades"], page = app.navigationBars["Összes jegy"], row = rows("recentGradeRow").firstMatch
        let warnings = app.staticTexts.matching(NSPredicate(format: "label == 'Nem sikerült frissíteni. A korábban letöltött jegyek láthatók.'"))
        func pull() { row.press(forDuration: 0.05, thenDragTo: app.tabBars.firstMatch) }
        func open() {
            for _ in 0..<14 where !(all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY) { app.swipeUp(velocity: .slow) }
            all.tap()
            XCTAssertTrue(shows(page))
        }
        func newest(_ message: String) {
            XCTAssertTrue(row.isHittable && row.label.contains("dec.\u{A0}5."), "\(message): the grades there, not the two to reveal: \(row.label)")
        }
        XCTAssertTrue(shows(all))
        open()
        newest("at first")
        XCTAssertEqual(warnings.count, 0, "nothing failed")

        pull()
        XCTAssertTrue(shows(warnings.firstMatch), "the sync failed: said")
        guard warnings.count == 1 else { return XCTFail("once: \(warnings.count)") }
        XCTAssertEqual(app.alerts.count, 0)
        newest("failed")
        XCTAssertGreaterThanOrEqual(row.frame.minY, warnings.firstMatch.frame.maxY, "not over the first grade")
        both("all-grades-failed")
        try audit([("Összes jegy", {}, {})])
        XCUIDevice.shared.appearance = .light
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]), "the kept grades still open")
        back()
        XCTAssertTrue(shows(page) && warnings.count == 1)

        pull()
        wait(warnings, count: "==", 0, "the grades came: gone, whatever else failed")
        newest("recovered")
        pull()
        XCTAssertTrue(shows(warnings.firstMatch), "failed again")
        back()
        XCTAssertTrue(shows(all) && app.tabBars.buttons["Kezdőlap"].isSelected && !page.exists && warnings.count == 0, "Home, with its own line")
        open()
        XCTAssertTrue(shows(warnings.firstMatch), "still so")
        pull()
        wait(warnings, count: "==", 0, "a whole sync")
        newest("whole")

        pull()
        wait(rows("recentGradeRow"), count: "==", 0, "only the two to reveal are left")
        XCTAssertTrue(shows(app.staticTexts["Nincs megjeleníthető jegy"]), "neither blank nor \"no grades\"")
        XCTAssertEqual(warnings.count, 0)
        XCTAssertFalse(saying("Röpdolgozat").exists, "nothing about them")
        both("all-grades-none")

        // the largest text
        app.launchArguments += Self.largestText
        relaunch([:])
        XCTAssertTrue(shows(app.tabBars.firstMatch))
        open()
        pull()
        XCTAssertTrue(shows(warnings.firstMatch))
        both("all-grades-failed-large")
        let note = warnings.firstMatch.frame
        XCTAssertTrue(note.minX >= 0 && note.maxX <= app.frame.maxX && note.minY >= page.frame.maxY - 1, "whole: \(note)")
        app.swipeUp(velocity: .slow)
        XCTAssertTrue(rows("recentGradeRow").allElementsBoundByIndex.contains { $0.isHittable }, "the grades reachable under it")
    }

    /// #255 the class average's number once: in its row; the chart's key names the line (VoiceOver reads the line's value),
    /// the comparison gives the difference. An earlier sync's said as such; nothing where a school hides them.
    func testClassAverageSaidOnce() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let key = any("classLine"), mark = { (name: String) in self.app.otherElements.matching(NSPredicate(format: "label == %@", name)).firstMatch }
        func shown(_ number: String) -> [String] { app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains(number) } }
        func open(_ subject: String) {
            let r = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(subject),")).firstMatch
            scrollTo(r)
            r.tap()
            XCTAssertTrue(shows(app.navigationBars[subject]))
        }
        relaunch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        XCTAssertTrue(shows(any("gradesClassAverage")) && app.staticTexts["9 közös tantárgy alapján"].exists, "the summary's row, with what it covers")
        both("class-summary")
        XCTAssertEqual(key.label, "Jelenlegi osztályátlag")
        XCTAssertEqual(shown("3,78").count, 1, "\(shown("3,78"))")
        XCTAssertEqual(mark("Jelenlegi osztályátlag").value as? String, "3,78", "VoiceOver has the line's value")
        open("Biológia")
        XCTAssertTrue(any("subjectClassAverage").label.contains("3,76"), any("subjectClassAverage").label)
        XCTAssertEqual(key.label, "Jelenlegi osztályátlag")
        let difference = any("subjectClass")
        scrollTo(difference)
        both("class-subject")
        XCTAssertTrue(difference.label.contains("Osztályátlaghoz képest") && difference.label.contains("+0,19") && !difference.label.contains("3,76") && !difference.label.contains("jelenlegi"), difference.label)
        // the last sync kept the earlier averages
        relaunch(["FIRKA_DEMO": "statsDecember"])
        tab("Jegyek")
        scrollTo(key)
        XCTAssertEqual(key.label, "Korábban letöltött osztályátlag")
        open("Matematika")
        scrollTo(difference)
        XCTAssertEqual(key.label, "Korábban letöltött osztályátlag")
        XCTAssertTrue(difference.label.contains("a korábban letöltött osztályátlaggal számolva"), difference.label)
        keepScreenshot("p46-class-subject-cached")
        // none
        relaunch(["FIRKA_DEMO": "noClassAverages"])
        tab("Jegyek")
        XCTAssertTrue(shows(any("averageChart")))
        XCTAssertFalse(any("gradesClassAverage").exists || key.exists)
        open("Matematika")
        scrollTo(any("subjectNextGrade"))
        XCTAssertFalse(any("subjectClassAverage").exists || key.exists || difference.exists)
        // the largest text
        app.launchArguments += Self.largestText
        relaunch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        scrollTo(key, 14)
        both("class-large")
        open("Biológia")
        scrollTo(difference, 20)
        both("class-large-subject")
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
        // AUD-015 three subjects have their half-year grade, the others still their half-year forecast
        let expected = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'várható '")), half = app.staticTexts["Félév"].frame
        XCTAssertTrue(shows(expected.firstMatch))
        app.swipeUp(velocity: .slow)
        let columns = Set(expected.allElementsBoundByIndex.filter { $0.exists }.map { abs($0.frame.midX - half.midX) < 12 })
        XCTAssertEqual(columns, [true, false], "forecasts in both columns, each subject's own")
        both("report-card-forecast")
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
        XCTAssertTrue(shows(app.staticTexts["A szerver nem érhető el. Ellenőrizd, hogy be van-e kapcsolva a Tailscale."]), "no server there")
        // the server can't send: the phone does (its blocker, if any, shows too: ServerPushTests.deliveryMode)
        let mode = app.descendants(matching: .any)["deliveryMode"]
        XCTAssertTrue(shows(mode) && mode.label == "Értesítéseket küld, ez a telefon", mode.label)
        app.buttons["serverPushTest"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült elküldeni. Ellenőrizd, hogy be van-e kapcsolva a Tailscale."]))
        toggle.switches.firstMatch.tap()  // off again: the setting outlives the launch
        XCTAssertFalse(app.buttons["serverPushTest"].exists)
    }

    /// #219 #220 Settings with the owner's server (a fake one, FIRKA_SERVER): who sends, its last full check; off pauses it,
    /// says so only when the server does, keeps the warning and offers a retry otherwise; on resumes.
    func testServerPauseInSettings() {
        openServerSettings("busy")
        let toggle = app.switches["serverPushToggle"], mode = any("deliveryMode")
        until(NSPredicate(format: "label == 'Értesítéseket küld, a szerver (ntfy)'"), mode, "healthy")
        XCTAssertTrue(shows(any("serverLastOk")) && !any("serverNotice").exists, "all well: nothing to explain")
        keepScreenshot("server-on")
        toggle.switches.firstMatch.tap()  // this server refuses the first pause
        XCTAssertTrue(shows(app.staticTexts["A szerveres értesítéseket nem sikerült kikapcsolni."]))
        XCTAssertTrue(app.buttons["serverRetry"].exists && !any("serverPaused").exists)
        keepScreenshot("server-off-failed")
        XCTAssertEqual(reveal(app.staticTexts["serverOffWarning"]).label,
                       "A szerver továbbra is küldhet értesítéseket az ntfy appban a legutóbbi beállításokkal (meglepetésjegyek is).",
                       "not confirmed: the warning stays, and doesn't say the switch is this phone's alone (#230)")
        bringUp(app.staticTexts["serverOffWarning"])
        keepScreenshot("server-off-failed-footer")
        app.swipeDown()
        app.buttons["serverRetry"].tap()
        XCTAssertTrue(shows(any("serverPaused")), "the server says it's paused")
        XCTAssertEqual(any("serverPaused").label, "Szerveres értesítések, szünetelnek")
        XCTAssertFalse(app.staticTexts["serverOffWarning"].exists || any("serverNotice").exists || mode.exists)
        keepScreenshot("server-paused")
        app.swipeDown()
        toggle.switches.firstMatch.tap()
        until(NSPredicate(format: "label == 'Értesítéseket küld, a szerver (ntfy)'"), mode, "resumed")
        toggle.switches.firstMatch.tap()  // off again: the setting outlives the launch
        XCTAssertTrue(shows(any("serverPaused")))
    }

    /// #220 What's wrong in one line with the last full check, in dark mode and at the largest text; an older server can't be paused.
    func testServerProblemsInSettings() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        XCUIDevice.shared.appearance = .dark
        openServerSettings("partial")
        XCTAssertTrue(shows(app.staticTexts["A szerver nem kapott meg minden adatot a KRÉTÁ-ból. Addig a telefon értesít."]))
        XCTAssertEqual(any("deliveryMode").label, "Értesítéseket küld, ez a telefon")
        XCTAssertTrue(any("serverLastOk").exists)
        keepScreenshot("server-partial-dark")
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        openServerSettings("partial")
        for _ in 0..<10 where !(any("serverLastOk").exists && any("serverLastOk").isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(any("serverNotice").frame.maxX <= app.frame.maxX && any("serverNotice").frame.minX >= 0)
        keepScreenshot("server-partial-largest")
        openServerSettings("old")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        let warning = app.staticTexts["serverOffWarning"]
        for _ in 0..<10 where !warning.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(warning.exists && !any("serverPaused").exists, "an older server can't be paused")
        XCTAssertTrue(warning.label.hasPrefix("A szerveres értesítések kikapcsolása csak ezt a telefont érinti"), "and how to stop it there")
        bringUp(warning)
        keepScreenshot("server-old-largest")
    }

    /// #230 The switch off with the server signed out (a session that expired while paused ends there): said, not guessed why.
    func testServerSignedOutInSettings() {
        openServerSettings("loggedOut")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["A szerver nincs bejelentkezve a KRÉTÁ-ba. Jelentkeztesd be újra."]))
        XCTAssertFalse(any("serverPaused").exists || app.buttons["serverRetry"].exists, "not known to be paused, nothing to try from here")
        keepScreenshot("server-signedout")
        XCTAssertEqual(reveal(app.staticTexts["serverOffWarning"]).label,
                       "A szerver most nem értesít, de újra bejelentkeztetve ismét küldhet értesítéseket az ntfy appban.")
        bringUp(app.staticTexts["serverOffWarning"])
        keepScreenshot("server-signedout-footer")
        addTeardownBlock { @MainActor in XCUIDevice.shared.appearance = .light }
        XCUIDevice.shared.appearance = .dark
        app.launchArguments += Self.largestText
        openServerSettings("loggedOut")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        let warning = app.staticTexts["serverOffWarning"], notice = any("serverNotice")
        for _ in 0..<10 where !(notice.exists && notice.isHittable) { app.swipeUp(velocity: .slow) }
        bringUp(notice)
        keepScreenshot("server-signedout-largest")
        for _ in 0..<10 where !warning.exists { app.swipeUp(velocity: .slow) }
        bringUp(warning)
        XCTAssertTrue(warning.frame.minX >= 0 && warning.frame.maxX <= app.frame.maxX)
        keepScreenshot("server-signedout-footer-largest")
    }

    /// Scrolls until all of `e` is above the tab bar.
    private func bringUp(_ e: XCUIElement) {
        for _ in 0..<6 where e.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp(velocity: .slow) }
    }

    /// Settings with the fake server in `state` and its switch on.
    private func openServerSettings(_ state: String) {
        launch(["FIRKA_PUSH_SERVER": "https://push.invalid", "FIRKA_SERVER": state])
        tab("Egyebek")
        reveal(app.buttons["Beállítások"]).tap()
        let toggle = app.switches["serverPushToggle"]
        XCTAssertTrue(shows(toggle))
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp(velocity: .slow) }
        if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
    }

    func testSurpriseGradesReveal() {
        launch()
        let hidden = app.buttons.matching(NSPredicate(format: "label CONTAINS 'jegy, rejtve'"))
        XCTAssertEqual(hidden.count, 3, "demo mode leaves the 3 newest grades as surprises")
        hidden.firstMatch.tap()
        XCTAssertEqual(hidden.count, 2)
        app.buttons["Mind felfedése"].tap()
        wait(hidden, count: "==", 0, "all revealed")
        // AUD-034 a revealed one opens its page; the first tap only revealed it
        let revealed = app.descendants(matching: .any).matching(identifier: "newGradeRow").firstMatch
        XCTAssertFalse(app.staticTexts["Rögzítve"].exists)
        revealed.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]), "the grade's own page, on Home")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons["Kezdőlap"].isSelected)
        tab("Jegyek")
        XCTAssertTrue(shows(revealed))
        revealed.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]), "and on Jegyek")

        // AUD-016 all at once: the ones behind "További 3 új jegy" too, on screen
        relaunch(["FIRKA_HIDE_NEWEST": "6"])
        XCTAssertTrue(shows(app.buttons["moreNewGrades"]))
        app.buttons["Mind felfedése"].tap()
        wait(app.descendants(matching: .any).matching(identifier: "newGradeRow"), count: "==", 6, "every revealed grade in the list")
        XCTAssertFalse(app.buttons["moreNewGrades"].exists)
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
        XCTAssertTrue(app.staticTexts["Átlagba számító jegyek"].exists)
        app.terminate()
        app.launchEnvironment["FIRKA_DEMO"] = "noClassAverages"
        app.launch()
        openMath()
        XCTAssertTrue(shows(app.staticTexts["Átlagba számító jegyek"]), "the page is all there")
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
        let grade = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Témazáró'")).firstMatch
        scrollTo(grade)  // below the subject's Statisztika section (Package 3)
        grade.tap()
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kovács Anna'")).firstMatch),
                      "the grade's teacher on the detail screen")
    }

    func testWhatIfWithAWeightAndRemovingOne() {
        launch()
        openMath()
        let weight = app.buttons["200%"]
        for _ in 0..<4 where !weight.isHittable { app.swipeUp() }
        let hint = app.staticTexts["whatIfHint"]
        XCTAssertFalse(hint.exists, "#130 nothing added: no word about deleting (a recorded grade can't be)")
        weight.tap()
        app.buttons["whatIf5"].tap()
        XCTAssertTrue(shows(hint) && hint.label == "A hozzáadott jegyre koppintva törölheted.", "the first one added: the hint")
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
        XCTAssertTrue(hint.exists, "one left: still said")
        chips.firstMatch.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3), "the last one gone: the hint too")
        XCTAssertTrue(app.buttons["whatIf1"].exists && app.buttons["200%"].exists, "the weights and grades stay")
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
        XCTAssertTrue(shows(any("hiddenLessonsHint")), "how to bring it back, said")
        XCTAssertFalse(app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Edit', 'Szerkesztés'}")).firstMatch.exists, "nothing to delete")
        keepScreenshot("hidden-lessons")
        app.cells.firstMatch.swipeLeft()
        app.buttons["Visszaállítás"].firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs elrejtett óra"]))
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
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni az üzeneteket"], timeout: 10), "nothing loaded: not \"no messages\"")
        XCTAssertFalse(app.staticTexts["Nincs üzenet"].exists)
        app.buttons["messagesRetry"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni az üzeneteket"], timeout: 10), "still offline")

        open("noMessages")
        XCTAssertTrue(shows(app.staticTexts["Nincs üzenet"]), "every source answered, none has a message")
        XCTAssertFalse(app.buttons["messagesRetry"].exists)

        open("partialMessages")
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni: Faliújság"]), "the source that never loaded is named")
        XCTAssertTrue(app.buttons["messagesRetry"].exists)
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch), "the loaded ones show")
        XCTAssertTrue(app.descendants(matching: .any)["unreadMessageCount"].exists, "the unread count stays")
    }

    func testMessagesHomeworkAndTests() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        app.staticTexts["Szalagavatópróba"].tap()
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
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.buttons["Mind"].tap()
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown() }
        search.tap()
        search.typeText("fizika")
        XCTAssertTrue(shows(app.staticTexts["Dicséret"]), "found in the note's text")
        XCTAssertFalse(app.staticTexts["Szalagavatópróba"].exists)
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
        XCTAssertFalse(app.staticTexts["Szalagavatópróba"].exists)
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
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]), "cleared: all messages again")
        XCTAssertFalse(active.exists)
        filterMenu("Olvasottak")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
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
        app.staticTexts["Megnyílt a vizsgajelentkezés"].tap()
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
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        filterMenu("Küldő", "Mindegyik")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
    }

    func testStarMessageAndFilter() {
        launch()
        tab("Egyebek")
        app.buttons["Üzenetek, feljegyzések"].tap()
        app.staticTexts["Szalagavatópróba"].tap()
        let star = app.buttons["messageStar"]
        XCTAssertTrue(shows(star))
        star.tap()
        XCTAssertEqual(star.label, "Csillag eltávolítása")
        app.navigationBars.buttons.firstMatch.tap()
        filterMenu("Csillagozottak")
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.staticTexts["Szalagavatópróba"].tap()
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
        field.typeText("Matek\n")  // Return puts the on-screen keyboard away: it covers the tab bar where the simulator shows it
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        tab("Jegyek")
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matek,'")).firstMatch
        for _ in 0..<5 where !renamed.exists { app.swipeUp() }
        XCTAssertTrue(renamed.exists, "the new name shows up on the grades screen")
    }

    func testLogoutGoesToLogin() {
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        keepScreenshot("settings")
        reveal(app.buttons["Kijelentkezés"].firstMatch).tap()
        XCTAssertTrue(shows(app.alerts.firstMatch))
        keepScreenshot("logout-alert")
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
    }

    /// Logged out: KRÉTA or a university; the university list finds BME without accents, and an address can be typed.
    func testLoginChoosesKretaOrUniversity() {
        launch(["FIRKA_DEMO": "loggedOut"])
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
        XCTAssertEqual(app.buttons["loginNeptun"].label, "Neptun (egyetem)", "named like KRÉTA (iskola)")
        XCTAssertEqual(app.buttons["loginKreta"].label, "KRÉTA (iskola)", "primary schools use it too")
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
        error("Ez nem érvényes webcím. Például: https://neptun.egyetem.hu/hallgato/")
        type("   ")
        error("Add meg a Neptun webes címét.")

        app.buttons["neptunAddress"].tap()
        app.alerts.buttons["Mégse"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 3), "cancel just closes it")

        type("https://127.0.0.1:9/hallgato/")   // nothing listens there: the lookup fails
        error("A Neptun nem érhető el. Próbáld újra később.")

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
        XCTAssertTrue(shows(app.navigationBars.firstMatch))
        XCTAssertFalse(app.buttons["homeSearch"].exists, "#197 Package 4's search is KRÉTA's")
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
        // AUD-026 only what a university account has
        app.buttons["Tantárgyak, tanárok átnevezése"].tap()
        XCTAssertTrue(shows(app.navigationBars["Átnevezés"]))
        XCTAssertFalse(saying("KRÉTA").exists, "Neptun's name stays, not KRÉTA's")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Beállítások"].tap()
        XCTAssertTrue(shows(app.switches["Új jegyek"]) && app.switches["Üzenetek, feljegyzések"].exists)
        XCTAssertFalse(app.switches["Házi feladatok, számonkérések"].exists || app.switches["Hiányzások, késések"].exists)
    }

    /// A university result's page says what Neptun gives: the term and course code, and when Firka first saw it.
    func testUniversityGradePage() {
        launch(["FIRKA_DEMO": "neptun", "FIRKA_HIDE_NEWEST": "0", "FIRKA_HOME_SECTIONS": "grades"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Analízis 1'")).firstMatch
        XCTAssertTrue(shows(row))
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Érték"]), "the grade's page")
        for wrong in ["Rögzítve", "Dátum", "Típus", "Mód"] { XCTAssertFalse(app.staticTexts[wrong].exists, wrong) }
        for right in ["Félév", "Tárgykód", "Kredit", "Megjelent a Firkában"] { XCTAssertTrue(app.staticTexts[right].exists, right) }
    }

    // MARK: - Release audit (December 2026), by finding

    /// #71: a test whose lesson is over leaves Home at once (not at midnight); Órarend and the full list keep it.
    /// #74: on a fixed clock, so it holds at any hour.
    func testFinishedTestLeavesHome() {
        // Home's clock fixed at 11:45 Budapest today: the fixture's test lesson (10:45–11:30) is over, the next one on
        var budapest = Calendar(identifier: .gregorian)
        budapest.timeZone = TimeZone(identifier: "Europe/Budapest")!
        let day = budapest.startOfDay(for: Date())
        launch(["FIRKA_DEMO": "finishedTest", "FIRKA_HOME_NOW": ISO8601DateFormatter().string(from: day.addingTimeInterval(11 * 3600 + 45 * 60)),
                "FIRKA_TIMETABLE_ENTRY_NOW": ISO8601DateFormatter().string(from: day)])
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        // its row in "Mai órák" (a lesson is still on today, the finished one folded away: opened) marks no test
        let opener = app.buttons["finishedLessons"]
        XCTAssertTrue(shows(opener) || { app.swipeUp(); return shows(opener) }())
        opener.tap()
        let lessonRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'terem: F9'")).firstMatch
        XCTAssertTrue(shows(lessonRow) || { app.swipeUp(); return shows(lessonRow) }())
        XCTAssertFalse((lessonRow.value as? String ?? "").contains("számonkérés"), "the finished lesson's row still marks its test")
        app.swipeDown()
        let finished = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '5-ös tétel'"))
        // down to the end of Home's list (its rows appear only on screen)
        for _ in 0..<6 {
            XCTAssertEqual(finished.count, 0, "the test whose lesson ended is still on Home")
            app.swipeUp()
        }
        XCTAssertEqual(finished.count, 0, "the test whose lesson ended is still on Home")

        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let row = app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "label CONTAINS 'Szóbeli felelet · 5-ös tétel'"))
        if !shows(row.firstMatch) { app.swipeUp() }
        XCTAssertTrue(shows(row.firstMatch), "the timetable keeps the test in its lesson's row")

        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(app.staticTexts["Szóbeli felelet · 5-ös tétel"]), "and the full list keeps it")
    }

    // MARK: - Személyre szabás

    private func openPersonalization() {
        tab("Egyebek")
        if !shows(app.buttons["Beállítások"], timeout: 1) { tab("Egyebek") }  // a second tap goes back to the tab's start
        app.buttons["Beállítások"].tap()
        app.buttons["personalizationLink"].tap()
        XCTAssertTrue(shows(app.navigationBars["Személyre szabás"]))
    }

    /// A row further down a long form: rows appear only once scrolled onto the screen.
    private func reveal(_ e: XCUIElement) -> XCUIElement {
        for _ in 0..<5 where !e.isHittable { app.swipeUp() }
        return e
    }

    /// Home's sections follow the settings at once. The reset is a native, centred alert with both actions (light and
    /// dark): Mégse leaves everything as it was, Visszaállítás brings back the defaults.
    func testPersonalizationHomeSections() {
        launch()
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        keepScreenshot("home-light")
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        keepScreenshot("timetable-light")
        openPersonalization()
        let removed = ["subjectColorsLink", "useSubjectColors", "appIconLink", "hideNotificationContent", "serverPrivacyNote"]
        func noneOfTheRemoved() -> Bool { removed.allSatisfy { !app.descendants(matching: .any)[$0].exists } }
        XCTAssertTrue(noneOfTheRemoved())
        app.buttons["homeLayoutLink"].tap()
        let now = app.switches["homeSection-now"]
        XCTAssertTrue(shows(now))
        now.switches.firstMatch.tap()
        XCTAssertEqual(now.value as? String, "0")
        tab("Kezdőlap")
        XCTAssertTrue(app.buttons["nowCard"].waitForNonExistence(timeout: 3), "hidden at once, no relaunch")

        openPersonalization()
        let alert = app.alerts["Személyre szabás visszaállítása?"]
        // by its identifier (XCUITest then won't find it by its label); iOS nests a second element with it: the first one
        let confirm = alert.buttons["confirmResetPersonalization"].firstMatch
        func openAlert(_ shot: String) {
            reveal(app.buttons["resetPersonalization"]).tap()
            XCTAssertTrue(shows(alert), "a native alert, not a popover")
            XCTAssertTrue(alert.staticTexts["A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak."].exists)
            // both actions, once the alert has settled (its buttons animate in after it appears)
            let cancel = alert.buttons["Mégse"]
            let settled = NSPredicate { _, _ in cancel.isHittable && confirm.isHittable }
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 3)
            XCTAssertTrue(cancel.isHittable && confirm.isHittable && confirm.label == "Visszaállítás", "both actions")
            keepScreenshot(shot)
        }
        openAlert("reset-alert-light")
        XCTAssertTrue(noneOfTheRemoved(), "not further down either")
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))

        // dark: picked here, which Mégse must keep too
        for _ in 0..<4 { app.swipeDown() }
        app.buttons["appearancePicker"].tap()
        app.buttons["Sötét"].tap()
        openAlert("reset-alert-dark")
        alert.buttons["Mégse"].tap()
        tab("Órarend")
        keepScreenshot("timetable-dark")
        tab("Kezdőlap")
        XCTAssertFalse(shows(app.buttons["nowCard"], timeout: 1), "Mégse changed nothing")
        keepScreenshot("home-dark")

        openPersonalization()
        reveal(app.buttons["resetPersonalization"]).tap()
        XCTAssertTrue(shows(alert))
        confirm.tap()
        tab("Kezdőlap")
        XCTAssertTrue(shows(app.buttons["nowCard"]), "the default Home again")
    }

    // MARK: Home section order (#105)

    private var homeSectionRows: [XCUIElement] {
        app.switches.matching(NSPredicate(format: "identifier BEGINSWITH 'homeSection-'")).allElementsBoundByIndex
    }
    /// Kezdőlap szakaszai, top to bottom.
    private var homeSectionOrder: [String] {
        homeSectionRows.sorted { $0.frame.minY < $1.frame.minY }.map { String($0.identifier.dropFirst("homeSection-".count)) }
    }

    /// Waits for the list to settle into `want` (rows animate into place), then checks it.
    private func expectHomeSectionOrder(_ want: [String], _ message: String) {
        let settled = NSPredicate { _, _ in self.homeSectionOrder == want }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 3)
        XCTAssertEqual(homeSectionOrder, want, message)
    }

    /// A real drag by the row's handle, as a finger does it: `press` before moving, onto `target`'s place, the finger
    /// drifting off to the screen's edge on the way, let go after `hold` (0: still moving).
    private func dragHomeSection(_ id: String, onto target: String, press: TimeInterval, velocity: XCUIGestureVelocity,
                                 hold: TimeInterval) {
        let handle = app.descendants(matching: .any)["homeSectionHandle-\(id)"]
        let row = app.switches["homeSection-\(id)"], dest = app.switches["homeSection-\(target)"]
        XCTAssertTrue(shows(handle) && shows(dest))
        let screen = app.windows.firstMatch.frame
        let end = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: screen.maxX - 4, dy: handle.frame.midY + dest.frame.midY - row.frame.midY))
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: press, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: hold)
    }

    /// #105: a section dragged by its handle stays where it's let go: down with a pause, up after a long press and let
    /// go while still moving, a hidden one at once, one slowly with a long hold; the finger drifting to the screen's edge
    /// each time. Switches and preview lengths stay; Home follows at once; the order outlives leaving the
    /// screen and a relaunch.
    func testHomeSectionReordering() {
        launch()
        openPersonalization()
        app.buttons["homeLayoutLink"].tap()
        XCTAssertTrue(shows(app.switches["homeSection-tests"]))
        XCTAssertEqual(homeSectionOrder, ["now", "surprise", "today", "tests", "homework", "grades", "messages", "absences"])
        // Home down to sections the demo always has, whatever the date (grades, absences, and any homework); one preview at 3
        for id in ["now", "surprise", "today", "tests", "absences"] { app.switches["homeSection-\(id)"].switches.firstMatch.tap() }
        let limit = app.buttons["homeLimit-tests"]
        limit.tap()
        app.buttons["3"].firstMatch.tap()
        XCTAssertTrue(limit.label.contains("3") || (limit.value as? String) == "3", "\(limit.label) \(String(describing: limit.value))")
        func switchedOff() -> [String] { homeSectionRows.filter { $0.value as? String == "0" }.map(\.identifier).sorted() }
        let off = switchedOff()
        XCTAssertTrue(Set(["now", "surprise", "today", "tests"].map { "homeSection-\($0)" }).isSubset(of: off))
        XCTAssertFalse(off.contains("homeSection-grades") || off.contains("homeSection-absences"))
        func switchesKept(_ message: String) {
            XCTAssertEqual(switchedOff(), off, message)
            XCTAssertTrue(limit.label.contains("3") || (limit.value as? String) == "3", message)
        }

        dragHomeSection("grades", onto: "absences", press: 0.3, velocity: 500, hold: 1)
        expectHomeSectionOrder(["now", "surprise", "today", "tests", "homework", "messages", "absences", "grades"], "down to the last place")
        dragHomeSection("grades", onto: "today", press: 1.5, velocity: 1500, hold: 0)
        expectHomeSectionOrder(["now", "surprise", "grades", "today", "tests", "homework", "messages", "absences"], "up, let go while moving")
        dragHomeSection("messages", onto: "absences", press: 0.05, velocity: 1500, hold: 0)
        expectHomeSectionOrder(["now", "surprise", "grades", "today", "tests", "homework", "absences", "messages"], "a hidden one, at once")
        dragHomeSection("absences", onto: "now", press: 0.2, velocity: 300, hold: 2)
        let moved = ["absences", "now", "surprise", "grades", "today", "tests", "homework", "messages"]
        expectHomeSectionOrder(moved, "to the first place, slowly, a long hold before letting go")
        switchesKept("the moves")

        // the default puts the grades above the absences: now below them
        func homeFollows(_ message: String) {
            tab("Kezdőlap")
            let grades = app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Legutóbbi jegyek")).firstMatch
            let absences = app.descendants(matching: .any)["homeAbsences"].firstMatch
            XCTAssertTrue(shows(grades) && shows(absences), message)
            XCTAssertLessThan(absences.frame.minY, grades.frame.minY, message)
        }
        homeFollows("Home at once")

        openPersonalization()
        app.buttons["homeLayoutLink"].tap()
        XCTAssertTrue(shows(app.switches["homeSection-tests"]))
        XCTAssertEqual(homeSectionOrder, moved, "reopened")
        switchesKept("reopened")

        // FIRKA_DEMO starts every launch over (Personalization too): without it, the demo account just opens again
        app.terminate()
        app.launchEnvironment["FIRKA_DEMO"] = nil
        app.launch()
        homeFollows("after a relaunch")
        openPersonalization()
        app.buttons["homeLayoutLink"].tap()
        XCTAssertTrue(shows(app.switches["homeSection-tests"]))
        XCTAssertEqual(homeSectionOrder, moved, "after a relaunch")
        switchesKept("after a relaunch")

        // #110 the Home reset asks first, as a centred alert: Mégse keeps everything, Visszaállítás brings the defaults
        let alert = app.alerts["Kezdőlap visszaállítása?"]
        reveal(app.buttons["resetHome"]).tap()
        XCTAssertTrue(shows(alert))
        XCTAssertTrue(alert.staticTexts["A szakaszok sorrendje, láthatósága és az előnézetek hossza visszaáll az alapértékekre."].exists)
        let confirm = alert.buttons["confirmResetHome"].firstMatch
        let settled = NSPredicate { _, _ in alert.buttons["Mégse"].isHittable && confirm.isHittable }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: 3)
        keepScreenshot("home-reset-alert")
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        for _ in 0..<3 { app.swipeDown() }
        XCTAssertEqual(homeSectionOrder, moved, "Mégse: the order stays")
        switchesKept("Mégse")
        reveal(app.buttons["resetHome"]).tap()
        XCTAssertTrue(shows(alert))
        confirm.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        for _ in 0..<3 { app.swipeDown() }
        expectHomeSectionOrder(["now", "surprise", "today", "tests", "homework", "grades", "messages", "absences"], "the default order")
        XCTAssertEqual(switchedOff(), ["homeSection-absences", "homeSection-messages"], "the default visibility")
    }

    // MARK: School break (#106–#109, #117): Saturday 19 December 2026, 22:34; lessons 14–18, the next week loaded and empty;
    // the weeks after download on demand (BreakDemo): 28 December–3 January empty, lessons from Monday 4 January

    private let breakNow = "2026-12-19T22:34:00+01:00"
    private func launchBreak() { launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": breakNow, "FIRKA_TIMETABLE_ENTRY_NOW": breakNow]) }
    private var timetableFree: XCUIElement { app.descendants(matching: .any)["timetableFree"] }
    private var selectedDays: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")) }
    /// A finger across the strip, from day `from` to day `to` (by index): right to left is the next day.
    private func swipeStrip(from: Int, to: Int) {
        let days = app.buttons.matching(identifier: "day")
        days.element(boundBy: from).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: days.element(boundBy: to).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    }

    /// #106 #107: the break's Saturday shows the week it ends, Monday–Friday with nothing picked, and says what the loaded
    /// timetable knows; the empty next week says so as a week; a picked day as a day; "Ma" comes back; swipes go on from
    /// the weekend both ways, back into the lessons. Light and dark.
    func testSchoolBreakOverview() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light; XCUIDevice.shared.orientation = .portrait }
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
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("break-weekend-dark")

        app.buttons["nextWeek"].tap()
        until(NSPredicate(format: "label == %@", "dec. 21–25."), weekTitle, "the empty week")
        XCTAssertEqual(days.count, 5)
        until(NSPredicate(format: "label CONTAINS %@", "Ezen a héten nincs órád"), timetableFree, "the week's state")
        XCTAssertTrue(timetableFree.label.contains("Következő tanítási nap: január 4., hétfő"), timetableFree.label)
        XCTAssertEqual(selectedDays.count, 0, "a whole empty week: no day picked")
        XCTAssertTrue(app.buttons["Ma"].isEnabled)
        keepScreenshot("break-week-dark")
        XCUIDevice.shared.appearance = .light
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
        let headers = app.descendants(matching: .any).matching(identifier: "weekDay").allElementsBoundByIndex
            .filter { window.intersection($0.frame).width > 1 }
        XCTAssertEqual(headers.count, 5, headers.map(\.label).description)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(shows(selectedDay("szombat")), "upright again: the picked Saturday")
        // the toolbar fades back in after the turn: a tap on "Ma" mid-fade is lost
        until(NSPredicate(format: "isHittable == true AND isEnabled == true"), app.buttons["Ma"], "the toolbar back upright")
        app.buttons["Ma"].tap()
        overview("Ma after a picked Saturday")
        XCTAssertTrue(openLink("firka://timetable/2026-12-20", until: selectedDay("vasárnap")), "a linked Sunday: its column")
        XCTAssertEqual(weekTitle.label, "dec. 14–20.")
        app.buttons["Ma"].tap()
        overview("Ma after a linked Sunday")

        // a weekday in a week with no lessons: the week's state; today tapped shows the day, and Ma the week again
        app.terminate()
        launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": breakNow, "FIRKA_TIMETABLE_ENTRY_NOW": "2026-12-22T10:00:00+01:00"])
        tab("Órarend")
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

    /// Package 2 D3, on the break week's Wednesday (its 5th lesson cancelled) and Tuesday (its 3rd taught by a substitute):
    /// the card says what is on and where next; the day's header how many are left and until when; the changes on top;
    /// the finished lessons folded into one row that stays open across the timeline's redraws; the setting turns it off.
    func testHomeDayOverview() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        func at(_ iso: String) { launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": iso, "FIRKA_TIMETABLE_ENTRY_NOW": iso]) }
        at("2026-12-16T11:50:00+01:00")  // after lesson 4, lesson 5 (11:40–12:25) cancelled, lesson 6 at 12:35
        let card = app.buttons["nowCard"]
        XCTAssertTrue(shows(card))
        XCTAssertTrue(card.label.contains("LYUKASÓRA · MÉG 45 PERC") && card.label.contains("12:35–13:20"), card.label)
        let summary = app.staticTexts["daySummary"]
        XCTAssertTrue(shows(summary) && summary.label == "még 1 óra · 13:20-ig", summary.label)
        let change = app.descendants(matching: .any).matching(identifier: "dayChange").firstMatch
        XCTAssertTrue(shows(change) && change.label.contains("Elmarad:") && change.label.contains("11:40–12:25"), change.label)
        let finished = app.buttons["finishedLessons"]
        XCTAssertTrue(shows(finished) && finished.label == "4 befejezett óra", finished.label)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS '08:00–08:45' OR label CONTAINS '8:00–8:45'")).firstMatch
        XCTAssertFalse(first.exists, "folded: the first lesson's row isn't there")
        keepScreenshot("home-d3-free-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("home-d3-free-dark")
        XCUIDevice.shared.appearance = .light
        finished.tap()
        XCTAssertTrue(shows(first), "opened: the finished lessons")
        sleep(32)  // the timeline redraws every 30 s: opened by hand, it stays open
        XCTAssertTrue(first.exists && (finished.value as? String) == "kinyitva", "still open after a redraw")
        keepScreenshot("home-d3-open")

        at("2026-12-16T10:00:00+01:00")  // lesson 3 (9:50–10:35), then lesson 4 at 10:45 in 128
        XCTAssertTrue(shows(card) && card.label.contains("MOST") && card.label.contains("10:35-kor vége"), card.label)
        let then = app.descendants(matching: .any).matching(identifier: "nowCardThen").firstMatch
        XCTAssertTrue(shows(then) && then.label.contains("UTÁNA") && then.label.contains("10:45 · 128"), then.label)
        XCTAssertEqual(summary.label, "még 2 óra · 13:20-ig", "lessons 4 and 6: the cancelled 5 isn't one to go to")
        keepScreenshot("home-d3-lesson-light")
        XCUIDevice.shared.appearance = .dark
        sleep(1)  // the status bar's time is redrawn a moment after the switch (README's screenshot)
        keepScreenshot("home-d3-lesson-dark")
        XCUIDevice.shared.appearance = .light

        at("2026-12-15T10:00:00+01:00")  // Tuesday's lesson 3: a substitute
        XCTAssertTrue(shows(change) && change.label.contains("Fekete Lili helyettesít:") && change.label.contains("9:50"), change.label)
        XCTAssertTrue(card.label.contains("Helyettesít: Fekete Lili"), card.label)

        // the setting: no folding
        openPersonalization()
        let collapse = app.switches["collapseFinished"]
        XCTAssertTrue(shows(collapse) && collapse.value as? String == "1", "on by default")
        collapse.switches.firstMatch.tap()
        keepScreenshot("personalization-simplified")
        tab("Kezdőlap")
        XCTAssertTrue(shows(card))
        XCTAssertFalse(finished.exists, "off: every lesson listed")

        // the largest text: the card and the header wrap, nothing cut
        app.terminate()
        app.launchArguments += Self.largestText
        at("2026-12-16T10:00:00+01:00")
        XCTAssertTrue(shows(card) && card.label.contains("UTÁNA"), card.label)
        keepScreenshot("home-d3-largest")
    }

    /// #128 #129 Személyre szabás without Órarend and Adatvédelem: no weekend, teacher, room or privacy switch; an older
    /// version's Mindig and hidden room change nothing (the timetable keeps Automatikus, rows show the room).
    func testSimplifiedPersonalization() {
        // typed as the old version saved them (a plain "YES" would be a string, which no Bool read accepts)
        app.launchArguments += ["-timetableWeekends", "<true/>", "-timetableRoom", "<false/>", "-timetableTeacher", "<false/>"]
        launch(["FIRKA_LEGACY_HIDES": "room,live"])  // the demo's reset clears saved hides: the upgrade's, set after it
        openPersonalization()
        for id in ["weekendsPicker", "showRoom", "hideWidgetSubject", "hideWidgetRoom", "hideLiveDetails"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].exists, id)
        }
        XCTAssertFalse(app.staticTexts["Órarend"].exists || app.staticTexts["Adatvédelem"].exists)
        XCTAssertTrue(app.switches["collapseFinished"].exists && app.buttons["resetPersonalization"].exists)
        keepScreenshot("personalization")

        // #131 the reset names what the older version's hides (room on the widgets, the Live Activity's details) show again
        let alert = app.alerts.firstMatch, reset = reveal(app.buttons["resetPersonalization"])
        let legacy = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'A widgeteken újra látszik a terem.' AND "
                                                            + "label CONTAINS 'Az Élő tevékenységben újra látszanak az óra részletei.'")).firstMatch
        reset.tap()
        XCTAssertTrue(shows(alert) && legacy.exists, alert.debugDescription)
        XCTAssertFalse(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'tantárgy'")).firstMatch.exists, "only what was hidden")
        keepScreenshot("reset-legacy")
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        reset.tap()
        XCTAssertTrue(shows(alert) && legacy.exists, "Mégse kept them hidden")
        alert.buttons["confirmResetPersonalization"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        reset.tap()
        XCTAssertTrue(shows(alert) && !legacy.exists, "shown again: the short text")
        XCTAssertTrue(alert.staticTexts["A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak."].exists)
        alert.buttons["Mégse"].tap()

        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(row) && row.label.contains("terem:"), "the room, whatever was saved: \(row.label)")
        XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "day").count, 6, "no free weekend columns")
    }

    /// #127 #137 the average chart in its grades' colours at the student's thresholds, the threshold changed in Beállítások
    /// (its stepper, as the student does): Történelem's 4,50 is a 5 by default, a 4 once 5 starts at 4,75, and its chart
    /// loses the green end; Matematika's crossing from green to lime moves left. Light and dark.
    func testChartFollowsRounding() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        // the demo's reset keeps the rounding: start from the defaults (typed, as the app saves them), whatever a run left
        app.launchArguments += (1...4).flatMap { ["-rounding\($0)", "<real>0.5</real>"] }
        launch(["FIRKA_CHART_RUNS": "1"])
        let runs = app.descendants(matching: .any)["chartRuns"], expected = app.descendants(matching: .any)["subjectExpectedGrade"]
        func text(_ e: XCUIElement) -> String { "\(e.label) \(e.value as? String ?? "")" }
        func open(_ subject: String) {
            tab("Jegyek")
            if app.navigationBars.buttons.firstMatch.exists && !app.navigationBars["Jegyek"].exists { app.navigationBars.buttons.firstMatch.tap() }
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(subject),")).firstMatch
            for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
            row.tap()
            XCTAssertTrue(shows(app.navigationBars[subject]))
            XCTAssertTrue(shows(runs))
        }
        func start(of grade: String, _ label: String) -> Double? {
            label.split(separator: " ").first { $0.hasPrefix(grade + "@") }.flatMap { Double($0.dropFirst(2)) }
        }
        open("Matematika")
        let mathDefault = runs.label
        XCTAssertTrue(mathDefault.hasPrefix("5@0.000 4@"), mathDefault)
        open("Történelem")
        XCTAssertTrue(text(expected).contains("5"), text(expected))
        XCTAssertTrue(runs.label.hasPrefix("5@0.000 4@") && runs.label.split(separator: " ").count == 3, "back to 4,50: green again: \(runs.label)")
        keepScreenshot("chart-default-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("chart-default-dark")
        XCUIDevice.shared.appearance = .light

        // Beállítások › Kerekítés: 5 from 4,75
        tab("Egyebek")
        if !shows(app.buttons["Beállítások"], timeout: 1) { tab("Egyebek") }
        app.buttons["Beállítások"].tap()
        let five = app.steppers["rounding5"]
        for _ in 0..<8 where !(five.exists && five.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(text(five).contains("4,50"), text(five))
        for _ in 0..<5 { five.buttons.element(boundBy: 1).tap() }
        XCTAssertTrue(text(five).contains("4,75"), "the threshold changed: \(text(five))")

        tab("Jegyek")  // still on Történelem: changed at once
        XCTAssertTrue(shows(runs))
        XCTAssertTrue(text(expected).contains("4") && !text(expected).contains("5"), text(expected))
        XCTAssertEqual(runs.label.split(separator: " ").count, 2, "4,50 is a 4 now: no green end: \(runs.label)")
        keepScreenshot("chart-custom-light")
        open("Matematika")
        XCTAssertTrue(runs.label.hasPrefix("5@0.000 4@"), runs.label)
        if let before = start(of: "4", mathDefault), let after = start(of: "4", runs.label) {
            XCTAssertLessThan(after, before - 0.02, "lime from 4,75 down, not 4,50: \(mathDefault) → \(runs.label)")
        } else { XCTFail("\(mathDefault) → \(runs.label)") }
        // the defaults saved again for the other tests
        tab("Egyebek")
        reveal(app.buttons["Visszaállítás az alapértékekre"]).tap()
        XCTAssertTrue(text(five).contains("4,50"), text(five))
    }

    /// #108 #117: Home says the next school day, found past the downloaded weeks (not their end, not "two weeks"), once:
    /// in the lesson card's place, or in Mai órák when the card is off; Órarend says the same; a tap opens it. Light and dark.
    func testSchoolBreakHome() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launchBreak()
        let free = app.buttons.matching(identifier: "homeFree")
        XCTAssertTrue(shows(free.firstMatch))
        until(NSPredicate(format: "label CONTAINS %@", "Január 4., hétfő"), free.firstMatch, "the next school day")
        XCTAssertTrue(free.firstMatch.label.contains("Következő tanítási nap") && !free.firstMatch.label.contains("27-ig"), free.firstMatch.label)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'két hétben'")).firstMatch.exists)
        XCTAssertEqual(free.count, 1, "Mai órák doesn't say it again")
        XCTAssertFalse(app.buttons["nowCard"].exists)
        keepScreenshot("break-home-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("break-home-dark")
        XCUIDevice.shared.appearance = .light

        openPersonalization()
        app.buttons["homeLayoutLink"].tap()
        app.switches["homeSection-now"].switches.firstMatch.tap()  // the card off: Mai órák says it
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

    /// #119 Kiemelőszín: Eredeti (Firka green) or Egyéni with the system colour picker; applies at once, kept on reopening;
    /// light and dark.
    func testPersonalizationAccent() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        // #119 Egyéni's colour as if picked before (the system colour picker isn't the app's to drive): málna
        launch(["FIRKA_CUSTOM_ACCENT": "E0457B"])
        openPersonalization()
        let accent = app.buttons["accentPicker"]
        XCTAssertTrue(shows(accent) && accent.label.contains("Eredeti"), "Firka green by default: \(accent.label)")
        let well = app.descendants(matching: .any)["customAccent"]
        XCTAssertFalse(well.exists, "no colour row with Eredeti")
        XCTAssertFalse(app.descendants(matching: .any)["densityPicker"].exists, "#118 no density setting")
        XCTAssertFalse(app.descendants(matching: .any)["accent-purple"].exists, "no preset swatches and no sample row")
        keepScreenshot("personalization-original")
        accent.tap()
        app.buttons["Egyéni"].firstMatch.tap()
        XCTAssertTrue(shows(well), "Egyéni: the colour row")
        XCTAssertTrue(accent.label.contains("Egyéni"), accent.label)
        XCTAssertGreaterThanOrEqual(well.frame.height, 44, "a full-size target")
        keepScreenshot("personalization-custom-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("personalization-custom-dark")
        XCUIDevice.shared.appearance = .light
        // the row's text, not only its colour, opens the system colour picker; a colour picked there applies at once
        let before = well.value as? String
        sleep(1)  // the switch back to light mode redraws the screen: a tap meanwhile is lost
        app.staticTexts["Egyéni szín"].tap()
        let close = app.buttons["close"]
        XCTAssertTrue(shows(close), "the system colour picker")
        let blue = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'blue' AND NOT label CONTAINS 'gray'")).firstMatch
        XCTAssertTrue(shows(blue), "a colour of the grid")
        blue.tap()
        close.tap()
        XCTAssertTrue(shows(accent) && accent.label.contains("Egyéni"), "back from the picker")
        XCTAssertNotEqual(well.value as? String, before, "the picked colour: \(String(describing: well.value))")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["personalizationLink"].tap()
        XCTAssertTrue(shows(accent) && accent.label.contains("Egyéni") && shows(well), "kept")
        // the alert with a custom accent: Mégse neutral, Visszaállítás red, whatever the accent
        reveal(app.buttons["resetPersonalization"]).tap()
        let alert = app.alerts["Személyre szabás visszaállítása?"]
        XCTAssertTrue(shows(alert))
        keepScreenshot("reset-alert-custom")
        alert.buttons["Mégse"].tap()
        tab("Kezdőlap")
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        keepScreenshot("home-custom")
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        keepScreenshot("timetable-custom")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("timetable-custom-dark")
    }

    private func keepScreenshot(_ name: String) {
        // sideways the app's own screenshot comes out cropped on an upright canvas: the screen's then
        let shot = XCTAttachment(screenshot: XCUIDevice.shared.orientation.isLandscape ? XCUIScreen.main.screenshot() : app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    /// #16: nothing ever loaded: the lists say so (with a retry), not "Nincs…", and the absences show no zero counters.
    func testNeverLoadedListsAreNotEmpty() {
        launch(["FIRKA_DEMO": "offlineFirst"])
        let failed = app.staticTexts["Nem sikerült betölteni"]
        tab("Hiányzások")
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.staticTexts["Nincs hiányzásod"].exists)
        XCTAssertFalse(app.staticTexts["Igazolt"].exists, "no zero counters before anything loaded")
        tab("Egyebek")
        app.buttons["Házi feladatok"].tap()
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.staticTexts["Nincs házi feladat"].exists)
        XCTAssertTrue(app.buttons["listRetry"].exists, "the way to try again")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.staticTexts["Nincs bejelentett számonkérés"].exists)
    }

    /// #17: allowing full calendar access turns the export on with its refresh button and no "no access" warning.
    func testCalendarAccessGrantedLeavesNoWarning() {
        app.resetAuthorizationStatus(for: .calendar)
        launch()
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let toggle = app.switches["calendarToggle"]
        for _ in 0..<6 where !toggle.isHittable { app.swipeUp() }
        toggle.switches.firstMatch.tap()
        app.alerts["Hozzáférés a naptárhoz"].buttons["Tovább"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
            .matching(NSPredicate(format: "label CONTAINS[c] 'Full Access' OR label BEGINSWITH[c] 'Teljes'")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "iOS's question")
        // a tap while iOS's prompt still animates in is lost (and the prompt stays for the next test): tap once it
        // takes taps, and again if it's still there
        until(NSPredicate(format: "isHittable == true"), allow, "iOS's prompt settled")
        allow.tap()
        if !allow.waitForNonExistence(timeout: 3) { allow.tap() }
        XCTAssertTrue(allow.waitForNonExistence(timeout: 3), "iOS's prompt answered")
        XCTAssertTrue(shows(app.buttons["calendarRefresh"], timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'A Firkának nincs teljes hozzáférése'")).firstMatch.exists,
                       "access was given: no warning")
    }

    /// #18: at the largest text the week arrows and every day of the strip stay on screen, and the arrows work.
    func testLargestTextKeepsTheWeekNavigable() {
        app.launchArguments += Self.largestText
        launch()
        tab("Órarend")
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

    /// #19: logged out at the largest text: the whole explanation and both login buttons, scrolling if needed.
    func testLargestTextLoginFits() {
        app.launchArguments += Self.largestText
        launch(["FIRKA_DEMO": "loggedOut"])
        let kreta = app.buttons["loginKreta"], neptun = app.buttons["loginNeptun"]
        XCTAssertTrue(shows(kreta))
        let intro = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nem hivatalos KRÉTA'")).firstMatch
        XCTAssertTrue(intro.exists)
        XCTAssertGreaterThan(intro.frame.height, 300, "wrapped in full at this size, not cut to a few lines: \(intro.frame)")
        keepScreenshot("largest text, login")
        for _ in 0..<5 where !neptun.isHittable { app.swipeUp() }
        XCTAssertTrue(neptun.isHittable && app.windows.firstMatch.frame.contains(neptun.frame), "reachable: \(neptun.frame)")
        XCTAssertGreaterThan(neptun.frame.height, 80, "its label wraps instead of \"…\": \(neptun.frame)")
    }

    /// #21: a week that didn't download shows its cached lessons with a note and a retry, in the week and month views.
    func testCachedLessonsOfAFailedWeekSaySo() {
        launch(["FIRKA_DEMO": "offline"])
        tab("Órarend")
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

    // MARK: - Second-pass audit

    /// #1: another account replacing this one (as a reauthentication does) leaves none of the previous student's pages.
    func testAccountSwitchLeavesNoPreviousPage() {
        launch()
        tab("Egyebek")
        app.buttons["messagesMenu"].tap()
        let row = app.buttons.matching(identifier: "messageRow").firstMatch
        XCTAssertTrue(shows(row))
        row.tap()
        XCTAssertTrue(shows(app.buttons["messageStar"]), "a message of the first account is open")
        let other = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Eszter!'")).firstMatch
        XCTAssertTrue(openLink("firka://debug/switch-account", until: other, timeout: 10), "the other account's Home")
        XCTAssertFalse(app.buttons["messageStar"].exists, "the previous account's message is gone")
        XCTAssertTrue(app.tabBars.buttons["Kezdőlap"].isSelected)
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["messagesMenu"]), "Egyebek starts at its list, not on the old page")
    }

    /// #5: a logout the Keychain refuses says so in Settings and keeps the account.
    func testFailedLogoutSaysSoInSettings() {
        launch(["FIRKA_FAIL_KEYCHAIN_DELETE": "1"])
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
        let logout = app.buttons["Kijelentkezés"].firstMatch
        for _ in 0..<6 where !logout.isHittable { app.swipeUp() }
        logout.tap()
        app.alerts.buttons["Kijelentkezés"].tap()
        let failed = app.alerts.matching(NSPredicate(format: "label BEGINSWITH 'Nem sikerült kijelentkezni'")).firstMatch
        XCTAssertTrue(shows(failed), "said, not silently ignored")
        failed.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["loginKreta"].exists, "still signed in")
        XCTAssertTrue(app.tabBars.firstMatch.exists)
    }

    /// #5: the same on the expired-login screen: it stays, with the reason.
    func testFailedLogoutOnTheReauthScreen() {
        launch(["FIRKA_DEMO": "reauth", "FIRKA_FAIL_KEYCHAIN_DELETE": "1"])
        let expired = app.staticTexts["A bejelentkezésed lejárt. Jelentkezz be újra."], refused = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH 'Nem sikerült kijelentkezni'")).firstMatch
        XCTAssertTrue(shows(expired))
        func logout() {
            app.buttons["Kijelentkezés"].firstMatch.tap()
            XCTAssertTrue(shows(app.alerts["Biztosan kijelentkezel?"]), "AUD-005 asked first, as in Settings")
        }
        logout()
        keepScreenshot("reauth-logout-alert")
        app.alerts.buttons["Mégse"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 3) && expired.exists && !refused.exists, "taken back: nothing happened")
        logout()
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(refused))
        XCTAssertTrue(expired.exists, "the screen stays")
    }

    /// AUD-005 "Később": the saved timetable stays in reach, with the reason and the way back; a refresh asks again, not the app itself.
    func testExpiredLoginLater() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "reauth"])
        let expired = app.staticTexts["A bejelentkezésed lejárt. Jelentkezz be újra."], later = app.buttons["loginLater"]
        XCTAssertTrue(shows(expired) && shows(later))
        both("expired-login")
        later.tap()
        let line = app.buttons["homeLogin"]
        XCTAssertTrue(shows(line) && line.label.contains("lejárt") && !expired.exists, "Home says why the data is from before")
        both("expired-login-later")
        tab("Órarend")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch), "the saved lessons")
        tab("Hiányzások")
        XCTAssertTrue(shows(any("listStale")), "from before, said")
        XCUIDevice.shared.press(.home)
        app.activate()
        sleep(2)
        XCTAssertFalse(expired.exists, "not by itself")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(shows(expired), "a refresh asked for")
        later.tap()
        tab("Kezdőlap")
        line.tap()
        XCTAssertTrue(shows(expired), "the line leads to it")
    }

    /// #35: a swipe back into a week not loaded yet lands on Friday, then on its working Saturday once the week loads.
    func testSwipeBackFindsAWorkingSaturday() {
        launch(["FIRKA_DEMO": "slowWeeks"])
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Budapest")!
        if cal.isDateInWeekend(Date()) { app.buttons["previousWeek"].tap() }  // opened on next week: back to this one's Monday
        let days = app.buttons.matching(identifier: "day")
        days.element(boundBy: 0).tap()
        XCTAssertTrue(shows(selectedDay("hétfő")))
        // a finger across the strip, left to right: the previous school day (swipeRight() on one day is too short)
        days.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: days.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        let picked = app.buttons.matching(NSPredicate(format: "identifier == 'day' AND isSelected == true")).firstMatch
        XCTAssertTrue(shows(selectedDay("péntek"), timeout: 2) || selectedDay("szombat").exists, "the week's last known day at once: \(picked.label)")
        XCTAssertTrue(shows(selectedDay("szombat"), timeout: 10), "then its working Saturday, once the week has loaded")
    }

    /// #36: a link to a free Saturday opens Órarend with that Saturday picked in the strip.
    /// #53: and it stays picked through Hét → Hónap → Hét.
    func testLinkedSaturdaySurvivesViewModes() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Budapest")!
        let key = DateFormatter()
        key.locale = Locale(identifier: "en_US_POSIX")
        key.timeZone = cal.timeZone
        key.dateFormat = "yyyy-MM-dd"
        let saturday = cal.date(byAdding: .day, value: 21, to: cal.nextDate(after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)!)!
        launch(["FIRKA_TAPPED_NOTIFICATION": "firka://timetable/\(key.string(from: saturday))"])
        XCTAssertTrue(shows(weekTitle) && app.tabBars.buttons["Órarend"].isSelected)
        XCTAssertTrue(shows(selectedDay("szombat"), timeout: 5), "the linked day is in the strip, picked")
        app.buttons["Hónap"].tap()
        XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier == 'monthDay' AND isSelected == true")).firstMatch))
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(selectedDay("szombat")), "still the Saturday, not Monday")
    }

    // MARK: Package 3: statistics (FIRKA_DEMO=stats: Nagy László's year to 16 April 2027, two grades still hidden)

    private var statsHeader: XCUIElement { app.descendants(matching: .any).matching(identifier: "statsHeader").firstMatch }
    private var monthTitle: XCUIElement { any("monthTitle") }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    private func openStats() {
        tab("Jegyek")
        let button = app.buttons["statsButton"]
        XCTAssertTrue(shows(button), "the chart button on Jegyek")
        button.tap()
        XCTAssertTrue(shows(statsHeader), "the overview")
    }

    /// Swipes up until `e` can be tapped.
    private func scrollTo(_ e: XCUIElement, _ times: Int = 10) {
        for _ in 0..<times where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
    }

    private func back() { app.navigationBars.buttons.firstMatch.tap() }

    private func rows(_ id: String) -> XCUIElementQuery { app.buttons.matching(identifier: id) }

    func testStatisticsOverview() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        XCTAssertTrue(shows(app.buttons["statsButton"]))
        keepScreenshot("readme-grades")
        openStats()
        // 3 hónap: compared from 17 January, said once (#240, #241)
        let change = any("statsChange")
        XCTAssertTrue(statsHeader.label.hasSuffix("Összesített átlag"), statsHeader.label)
        XCTAssertTrue(change.label.contains("Január 17. óta"), change.label)
        XCTAssertEqual(app.staticTexts["statsHiddenNote"].label, "2 felfedetlen jegy a felfedése után számít bele.")
        keepScreenshot("stats-overview-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("stats-overview-dark")
        XCUIDevice.shared.appearance = .light

        // Tanév: from 1 September, compared from 1 October (after the year's 5th grade)
        app.buttons["Tanév"].tap()
        XCTAssertTrue(change.label.contains("+0,25") && change.label.contains("Október 1. óta"), change.label)

        // the months: April so far, its count is its list
        scrollTo(any("monthGrades"))
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: Április, ápr. 1–16.")
        XCTAssertTrue(any("monthGrades").label.contains("7"), any("monthGrades").label)
        keepScreenshot("stats-months")
        any("monthGrades").tap()
        wait(rows("statsGradeRow"), count: "==", 7, "April's 7 grades, the hidden two left out")
        back()
        // a finger on September
        let chart = app.descendants(matching: .any).matching(identifier: "monthsChart").allElementsBoundByIndex.min { $0.frame.width < $1.frame.width }!
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.3, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)))
        until(NSPredicate(format: "label == 'Kiválasztott hónap: Szeptember'"), monthTitle, "September picked")
        XCTAssertTrue(any("monthGrades").label.contains("19"), any("monthGrades").label)
        app.buttons["Átlag"].tap()
        XCTAssertFalse(app.staticTexts["a hónap átlaga"].exists, "bars with their numbers need no key (#237)")
        keepScreenshot("stats-months-averages")

        // every subject, by decline over the year
        scrollTo(app.buttons["statsAllSubjects"])
        app.buttons["statsAllSubjects"].tap()
        app.buttons["Romló"].tap()
        let first = rows("comparisonRow").firstMatch
        XCTAssertTrue(shows(first) && first.label.contains("Biológia") && first.value as? String == "−0,38", "the subjects' own changes are here (#241): \(first.label)")
        keepScreenshot("stats-subjects")
        first.tap()
        XCTAssertTrue(shows(app.navigationBars["Biológia"]), "the subject's own page")
        keepScreenshot("readme-subject")
        back()
        back()

        // the distribution: a count opens exactly its grades
        scrollTo(app.buttons["statsDistribution"])
        app.buttons["statsDistribution"].tap()
        app.buttons["30 nap"].tap()
        let lowest = rows("distributionRow").allElementsBoundByIndex.last!
        let label = lowest.label, n = Int(label.split(separator: " ").last!)!
        lowest.tap()
        wait(rows("statsGradeRow"), count: "==", n, "\(label): its grades")
        back()
        back()
        back()

        // revealed: counted at once
        XCTAssertTrue(shows(app.navigationBars["Jegyek"]))
        app.buttons["Mind felfedése"].firstMatch.tap()
        openStats()
        XCTAssertFalse(app.staticTexts["statsHiddenNote"].exists, "nothing hidden any more")
        app.buttons["Tanév"].tap()
        scrollTo(any("monthGrades"))
        XCTAssertTrue(any("monthGrades").label.contains("9"), "April with the two revealed: \(any("monthGrades").label)")
    }

    func testSubjectStatistics() {
        // 4 from 3,75 (typed, as the app saves it): Kémia's 3,59 is a 3
        app.launchArguments += (1...4).flatMap { ["-rounding\($0)", $0 == 3 ? "<real>0.75</real>" : "<real>0.5</real>"] }
        launch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", Kémia,")).firstMatch
        scrollTo(row)
        row.tap()
        let next = any("subjectNextGrade")
        scrollTo(next)
        XCTAssertTrue(next.label.contains("A négyes határa") && next.label.contains("3,75"), next.label)
        XCTAssertTrue(any("subjectChange").label.contains(" óta") && !any("subjectChange").label.contains("az elmúlt"), "one time, not two: \(any("subjectChange").label)")
        keepScreenshot("stats-subject-section")
        scrollTo(app.buttons["subjectStatsDetails"])
        app.buttons["subjectStatsDetails"].tap()
        XCTAssertTrue(shows(statsHeader) && statsHeader.label.contains("Tantárgyi átlag"), statsHeader.label)
        XCTAssertTrue(any("statsChange").exists, "a subject's change has its own row too")
        scrollTo(any("monthsChart"))
        XCTAssertTrue(any("monthsChart").exists)
        keepScreenshot("stats-subject-details")
    }

    func testAbsenceStatistics() {
        launch(["FIRKA_DEMO": "stats"])
        tab("Hiányzások")
        let button = app.buttons["absenceStatsButton"]
        XCTAssertTrue(shows(button))
        button.tap()
        XCTAssertTrue(shows(monthTitle))
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: Április, ápr. 1–16.")
        keepScreenshot("stats-absences")
        // #143 each row opens exactly its own: 3 lessons to excuse, the lateness apart
        let pending = any("absenceStateRow"), late = any("lateRow")
        scrollTo(late)
        XCTAssertTrue(pending.label.contains("Igazolandó") && pending.label.contains("3 óra"), pending.label)
        XCTAssertTrue(late.label.contains("1 alkalom · 3 perc"), late.label)
        pending.tap()
        wait(rows("statsAbsenceRow"), count: "==", 3)
        back()
        late.tap()
        wait(rows("statsAbsenceRow"), count: "==", 1)
        back()
        let subject = rows("absenceSubjectRow").firstMatch
        scrollTo(subject)
        XCTAssertTrue(subject.label.contains("Matematika") && subject.label.contains("7 perc késés") && subject.label.contains("5 óra"), subject.label)
        subject.tap()
        wait(rows("statsAbsenceRow"), count: "==", 6, "5 missed lessons and the lateness")
    }

    func testStatisticsLargestText() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        app.launchArguments += Self.largestText
        launch(["FIRKA_DEMO": "stats", "FIRKA_CHART_PLOT": "1"])
        openStats()
        XCTAssertTrue(statsHeader.isHittable && statsHeader.label.contains("Összesített átlag"), statsHeader.label)
        keepScreenshot("stats-large")
        checkLargeChart("stats", legend: false)
        scrollTo(app.buttons["nextMonth"], 20)
        XCTAssertTrue(app.buttons["previousMonth"].isHittable && monthTitle.label.hasPrefix("Kiválasztott hónap:"), monthTitle.label)
        keepScreenshot("stats-months-large")
        let all = app.buttons["statsAllSubjects"]
        for _ in 0..<16 where !(all.exists && all.isHittable) { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(all.isHittable)
        all.tap()
        XCTAssertTrue(shows(rows("comparisonRow").firstMatch))
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("stats-subjects-large-dark")
        // #152 the absence card at the largest text: statuses, lateness and month navigation from the same edge
        tab("Hiányzások")
        app.buttons["absenceStatsButton"].tap()
        scrollTo(any("lateRow"), 20)
        keepScreenshot("absences-large-dark")
        XCUIDevice.shared.appearance = .light
        keepScreenshot("absences-large-light")
    }

    /// #140–#150: the owner's 20 December 2026 (FIRKA_DEMO=statsDecember).
    func testStatisticsDecemberCase() {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "statsDecember"])
        openStats()
        let change = any("statsChange")
        // #162 30 nap: no new weighted grade, but the 0% physics 2 moved the cumulative; said so, not "nothing new"
        app.buttons["30 nap"].tap()
        XCTAssertTrue(change.label.contains("−0,35") && change.label.contains("súly nélküli jegy miatt"), change.label)
        keepScreenshot("december-30-days")
        app.buttons["3 hónap"].tap()
        // #140 four equal months; a finger on each lands on that month
        scrollTo(monthTitle)
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: November", "the newest month with grades")
        keepScreenshot("december-months-light")
        // the chart itself (its accessibility container reaches past the screen's edge)
        let chart = app.descendants(matching: .any).matching(identifier: "monthsChart").allElementsBoundByIndex.min { $0.frame.width < $1.frame.width }!
        XCTAssertTrue(chart.frame.minX >= 0 && chart.frame.maxX <= app.frame.maxX, "\(chart.frame)")
        // a tap on a month: four equal slots over the plot (~0,92 of the width, the axis on the right), each ~0,23 wide
        let pick = { (x: Double) in chart.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap() }
        pick(0.1)
        until(NSPredicate(format: "label == 'Kiválasztott hónap: Szeptember, szept. 21–30.'"), monthTitle, "the first slot: 21–30 September")
        XCTAssertEqual(any("monthEmpty").label, "Ebben a hónapban nincs értékelés.")
        pick(0.28)
        until(NSPredicate(format: "label == 'Kiválasztott hónap: Október'"), monthTitle, "the second slot")
        XCTAssertTrue(any("monthGrades").label.contains("5"), any("monthGrades").label)
        // #149 previous / next (VoiceOver: swipe up and down on the title)
        app.buttons["nextMonth"].tap()
        app.buttons["nextMonth"].tap()
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: December, dec. 1–20.")
        XCTAssertEqual(any("monthEmpty").label, "Ebben a hónapban nincs az átlagba beszámító évközi jegy.", "#148 a percentage and a 0% grade only")
        // #148a the cumulative average still there: the 0% physics 2 is fizika's fallback, 4,08 → 3,74
        XCTAssertTrue(any("monthAverage").label.contains("3,74") || (any("monthAverage").value as? String)?.contains("3,74") == true, any("monthAverage").label)
        keepScreenshot("december-dec-detail")
        XCTAssertFalse(app.buttons["nextMonth"].isEnabled, "the last month")
        app.buttons["Átlag"].tap()
        keepScreenshot("december-averages-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("december-averages-dark")
        XCUIDevice.shared.appearance = .light

        // #142 every change is a fall
        scrollTo(app.buttons["statsAllSubjects"])
        app.buttons["statsAllSubjects"].tap()
        app.buttons["Javuló"].tap()
        XCTAssertEqual(any("directionNote").label, "Ebben az időszakban nem volt jelentős javulás.")
        XCTAssertEqual(rows("comparisonRow").count, 0, "no fall or unchanged one among the rises")
        keepScreenshot("december-improving")
        app.buttons["Romló"].tap()
        let falls = rows("comparisonRow")
        wait(falls, count: "==", 2)
        XCTAssertTrue(falls.element(boundBy: 0).label.contains("Matematika") && falls.element(boundBy: 0).value as? String == "−0,83", "\(falls.element(boundBy: 0).label) \(String(describing: falls.element(boundBy: 0).value))")
        XCTAssertTrue(falls.element(boundBy: 1).label.contains("Történelem"))
        // #146a the subject's class average row says it's an earlier sync's
        falls.element(boundBy: 0).tap()
        XCTAssertTrue(shows(app.staticTexts["Korábban letöltött osztályátlag"].firstMatch), "the subject's summary row")
        back()
        // #146a VoiceOver hears what the footer says: the class averages are an earlier sync's
        app.buttons["Átlag"].tap()
        let withClass = rows("comparisonRow").matching(NSPredicate(format: "value CONTAINS 'osztályátlag'")).firstMatch
        XCTAssertTrue(shows(withClass) && (withClass.value as? String ?? "").contains("korábban letöltött osztályátlag")
                      && !(withClass.value as? String ?? "").contains("jelenlegi"), String(describing: withClass.value))
        back()

        // #141 #146 a long name, a negative difference, the class averages of an earlier sync
        scrollTo(app.buttons["statsClasses"])
        XCTAssertTrue(app.buttons["statsClasses"].label.contains("korábban letöltött"), app.buttons["statsClasses"].label)
        app.buttons["statsClasses"].tap()
        let long = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mozgóképkultúra'")).firstMatch
        XCTAssertTrue(shows(long) && long.label.contains("−1,16") && long.label.contains("3,00 · osztály 4,16"), long.label)
        XCTAssertEqual(app.staticTexts["classNote"].label, "Az osztályátlagot nem sikerült frissíteni; a korábban letöltött érték látszik.")
        keepScreenshot("december-classes-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("december-classes-dark")
        XCUIDevice.shared.appearance = .light
        back()

        // #148 30 nap: only evaluations no average counts
        scrollTo(app.buttons["statsDistribution"])
        app.buttons["statsDistribution"].tap()
        app.buttons["30 nap"].tap()
        XCTAssertEqual(any("distributionEmpty").label, "Ebben az időszakban nincs az átlagba beszámító évközi jegy.")
        XCTAssertTrue(any("notCountedRow").label.contains("2"), any("notCountedRow").label)
        back()
        back()

        // #146a Jegyek's and a subject's class average rows
        XCTAssertTrue(app.staticTexts["Korábban letöltött osztályátlag"].firstMatch.exists, "Jegyek's summary")
        // #143 #146 absences: December's 2 lessons and a lateness apart; November late only; the absences of an earlier sync
        tab("Hiányzások")
        app.buttons["absenceStatsButton"].tap()
        XCTAssertTrue(shows(any("absencesStale")), "the last sync couldn't download the absences")
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: December, dec. 1–20.")
        let pending = any("absenceStateRow"), late = any("lateRow")
        scrollTo(late)
        XCTAssertTrue(pending.label.contains("Igazolandó") && pending.label.contains("2 óra"), pending.label)
        XCTAssertTrue(late.label.contains("1 alkalom · 5 perc"), late.label)
        keepScreenshot("december-absences-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("december-absences-dark")
        XCUIDevice.shared.appearance = .light
        late.tap()
        wait(rows("statsAbsenceRow"), count: "==", 1)
        back()
        app.buttons["previousMonth"].tap()
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: November")
        XCTAssertFalse(any("absenceStateRow").exists, "no missed lesson")
        XCTAssertTrue(any("lateRow").label.contains("1 alkalom · 3 perc"), any("lateRow").label)
        keepScreenshot("december-late-only")
        // #151 #152 the separators from the content's edge: an empty month, light and dark
        app.buttons["previousMonth"].tap()
        app.buttons["previousMonth"].tap()
        XCTAssertEqual(monthTitle.label, "Kiválasztott hónap: Szeptember")
        keepScreenshot("december-absences-empty-light")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("december-absences-empty-dark")
        XCUIDevice.shared.appearance = .light
    }

    // MARK: Whole-app QA #153–#179 (each step's screenshot before its check: the state before a fix is kept too)

    /// #176 a notification's link to Jegyek or Hiányzások opens the list itself, whatever was open there.
    func testLinksOpenTheListOverNestedScreens() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "stats"])
        openStats()
        tab("Kezdőlap")
        let grades = openLink("firka://grades", until: app.navigationBars["Jegyek"])
        keepScreenshot("qa-link-grades")
        XCTAssertTrue(grades && !statsHeader.exists, "Jegyek's list, not the statistics left open")
        tab("Hiányzások")
        filterAbsences("Igazolandó")
        app.buttons["absenceStatsButton"].tap()
        XCTAssertTrue(shows(monthTitle))
        tab("Kezdőlap")
        let absences = openLink("firka://absences", until: app.navigationBars["Hiányzások"])
        keepScreenshot("qa-link-absences")
        XCTAssertTrue(absences, "the absences' list")
        XCTAssertFalse(app.buttons["absenceFilterOff"].exists, "every absence: the new one isn't filtered out")
        XCTAssertTrue(openLink("firka://grades/recent", until: app.segmentedControls.buttons["Legutóbbiak"]) && app.segmentedControls.buttons["Legutóbbiak"].isSelected, "the control still works")
    }

    /// Package 4: a notification about one message, test or homework opens it over its list (the real path: a tapped
    /// notification's link handed over at launch, then links while running); one this account doesn't have (deleted
    /// since, another account's) opens just the list.
    func testNotificationOpensItsItem() {
        continueAfterFailure = true
        launch(["FIRKA_TAPPED_NOTIFICATION": "firka://more/messages/p1"])
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]) && app.navigationBars.buttons["Üzenetek"].exists, "the message, over its list")
        keepScreenshot("p4-link-message")
        XCTAssertTrue(openLink("firka://more/tests/t0", until: app.staticTexts["Bejelentve"]), "the test's page")
        XCTAssertTrue(app.navigationBars.buttons["Számonkérések"].exists, "over its list")
        XCTAssertTrue(openLink("firka://more/homework/h1", until: app.navigationBars.buttons["Házi feladatok"]), "the homework, over its list")
        XCTAssertTrue(openLink("firka://more/messages/p404", until: app.navigationBars["Üzenetek"]), "not this account's: the list")
        XCTAssertFalse(app.navigationBars.buttons["Üzenetek"].exists, "and no page of someone else's")
        XCTAssertTrue(openLink("firka://more/tests/x", until: app.navigationBars["Számonkérések"]))
        XCTAssertFalse(app.staticTexts["Bejelentve"].exists)
    }

    /// #157 #171 lists the last sync couldn't refresh say so; absences never downloaded aren't zeros.
    func testStaleListsAreMarked() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "staleLists"])
        _ = shows(app.staticTexts["Közelgő számonkérések"])
        keepScreenshot("qa-home-stale")
        XCTAssertTrue(shows(any("homeStale")), "Home: the tests and homework shown are from before")
        tab("Hiányzások")
        _ = shows(app.buttons["listRetry"])
        keepScreenshot("qa-absences-never-loaded")
        XCTAssertTrue(app.buttons["listRetry"].exists, "never loaded: a failure, with a retry")
        XCTAssertFalse(any("absenceSummary").exists, "no zero counters for absences never downloaded")
        let stale = openLink("firka://more/messages", until: any("messagesStale"))
        keepScreenshot("qa-messages-stale")
        XCTAssertTrue(stale, "the inbox shown is from before")
        XCTAssertTrue(openLink("firka://more/homework", until: app.navigationBars["Házi feladatok"]))
        XCTAssertTrue(shows(app.cells.descendants(matching: .any).matching(identifier: "listStale").firstMatch), "AUD-006 a row of the list, under its title")
        both("stale-homework")
    }

    /// AUD-001 a refresh that fails as a whole is said on the list it was asked for, until one gets that list; AUD-006 as the
    /// list's own first row, so nothing covers the page's title (GradeSyncsDemo: fails; all but the grades fail; fails; whole).
    func testFailedRefreshIsSaidOnEveryList() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_DEMO": "gradeSyncs"]) { $1 })
        func pull() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        }
        func note(_ id: String) -> XCUIElement { app.cells.descendants(matching: .any).matching(identifier: id).firstMatch }
        func stale(_ page: String, _ id: String) {
            XCTAssertTrue(shows(note(id)), "\(page): says it, in a row of its list")
            both("stale-\(page)")
        }
        tab("Jegyek")
        XCTAssertTrue(shows(any("averageChart")) && !any("gradesStale").exists, "nothing failed yet")
        pull()
        stale("grades", "gradesStale")
        app.buttons["statsButton"].tap()
        stale("grade-statistics", "gradeStatsStale")
        back()
        tab("Hiányzások")
        stale("absences", "listStale")
        XCTAssertTrue(any("absenceSummary").exists, "the cached ones keep their counts")
        app.buttons["absenceStatsButton"].tap()
        stale("absence-statistics", "absencesStale")
        back()
        tab("Egyebek")
        for (page, id) in [("Számonkérések", "listStale"), ("Üzenetek, feljegyzések", "messagesStale")] {
            app.buttons[page].firstMatch.tap()
            stale(page, id)
            back()
        }
        app.buttons["Házi feladatok"].firstMatch.tap()
        XCTAssertTrue(shows(app.buttons["listRetry"]) && !app.staticTexts["Nincs házi feladat"].exists, "none cached: not said to be none")
        back()
        // the grades came, the absences didn't
        tab("Jegyek")
        pull()
        XCTAssertTrue(note("gradesStale").waitForNonExistence(timeout: 5), "the grades are this sync's")
        tab("Hiányzások")
        XCTAssertTrue(shows(note("listStale")), "the absences still aren't")
        pull()
        XCTAssertTrue(shows(note("listStale")), "failed as a whole again")
        pull()
        XCTAssertTrue(note("listStale").waitForNonExistence(timeout: 5), "a whole sync")
    }

    /// #172 every section shown has nothing: one line says so, with the way to change them.
    func testHomeWithNothingToShow() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "noMessages", "FIRKA_HOME_SECTIONS": "messages"])
        _ = shows(any("homeNothing"))
        keepScreenshot("qa-home-nothing")
        XCTAssertTrue(any("homeNothing").exists, "not a blank Home")
        XCTAssertTrue(app.buttons["customizeHome"].exists)
    }

    /// #173 #174 sideways: a week whose lessons are all hidden isn't a free week; a week kept from before says so.
    func testLandscapeHiddenAndCachedWeeks() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        launch(["FIRKA_DEMO": "1", "FIRKA_HIDE_ALL": "1"])
        tab("Órarend")
        XCUIDevice.shared.orientation = .landscapeLeft
        let free = any("timetableFree")
        _ = shows(free)
        keepScreenshot("qa-landscape-hidden")
        XCTAssertTrue(free.exists && !free.label.contains("nincs órád"), "every lesson hidden is no free week: \(free.label)")
        XCUIDevice.shared.orientation = .portrait
        app.launchEnvironment["FIRKA_HIDE_ALL"] = nil
        relaunch(["FIRKA_DEMO": "offline"])
        tab("Órarend")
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

    /// #164–#168 at a glance: the month's grades in words, month names for VoiceOver, the next grade's boundary.
    func testStatisticsReadability() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        app.launchArguments += (1...4).flatMap { ["-rounding\($0)", $0 == 3 ? "<real>0.75</real>" : "<real>0.5</real>"] }
        launch(["FIRKA_DEMO": "stats"])
        openStats()
        scrollTo(any("monthGrades"))
        keepScreenshot("qa-months-count")
        // Charts names a month of several bars by its category: the month's name, never its index ("7", "összesen 3")
        let indexed = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '^[0-9]+$' AND value BEGINSWITH 'összesen'"))
        XCTAssertEqual(indexed.count, 0, "\(indexed.allElementsBoundByIndex.map { "\($0.label): \($0.value ?? "")" })")
        XCTAssertTrue(any("monthGrades").label.contains("ötös"), any("monthGrades").label)
        app.buttons["Átlag"].tap()
        keepScreenshot("qa-months-averages")
        back()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", Kémia,")).firstMatch
        scrollTo(row)
        row.tap()
        keepScreenshot("qa-subject-chart")
        let next = any("subjectNextGrade")
        scrollTo(next)
        keepScreenshot("qa-next-grade")
        XCTAssertTrue(next.label.contains("A négyes határa") && next.label.contains("3,75"), next.label)
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("qa-next-grade-dark")
    }

    /// #169 #170 the counters are missed lessons; lateness to excuse, and one of unknown length, said apart.
    func testAbsenceCountersSayWhatTheyCount() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "statsDecember", "FIRKA_LATE_UNKNOWN": "1"])
        tab("Hiányzások")
        _ = shows(any("absenceSummary"))
        keepScreenshot("qa-absence-counters")
        XCTAssertTrue(saying("Igazolandó: 2 óra").exists, "the counter counts lessons")
        let late = any("absenceLates")
        XCTAssertTrue(late.exists && late.label.contains("2 igazolandó") && late.label.contains("legalább 8 perc"), late.label)
    }

    /// #160a an average a weightless grade stands in for doesn't claim to rest on 0 grades: overall and the subject's.
    func testFallbackAverageWording() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "statsDecember"])
        tab("Jegyek")
        let summary = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'jegy alapján'")).firstMatch
        _ = shows(summary)
        keepScreenshot("qa-fallback-overall")
        XCTAssertTrue(summary.label.contains("súly nélküli"), summary.label)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", Fizika,")).firstMatch
        scrollTo(row)
        row.tap()
        _ = shows(app.staticTexts["Az átlag alapja"])
        keepScreenshot("qa-fallback-subject")
        XCTAssertTrue(app.staticTexts["Az átlag alapja"].exists, "the fallback said as such")
        XCTAssertFalse(app.staticTexts["Átlagba számító jegyek"].exists, "not \"0\" grades")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("qa-fallback-subject-dark")
    }

    // MARK: Package 4.6: UI refinement (FIRKA_DEMO=december: 22 December 2026, made-up data)

    private static let december = ["FIRKA_DEMO": "december", "FIRKA_HOME_NOW": "2026-12-22T10:00:00+01:00", "FIRKA_TIMETABLE_ENTRY_NOW": "2026-12-22T10:00:00+01:00"]

    /// An absences filter from the toolbar's menu (#234).
    private func filterAbsences(_ title: String) {
        app.buttons["absenceFilter"].tap()
        let choice = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'absenceFilterOff'", title)).firstMatch
        XCTAssertTrue(shows(choice), title)
        choice.tap()
    }

    /// The current screen in light and dark.
    private func both(_ name: String) {
        for mode in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = mode
            keepScreenshot("p46-\(name)-\(mode == .dark ? "dark" : "light")")
        }
        XCUIDevice.shared.appearance = .light
    }
    private func saying(_ text: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }

    /// #231 #232 Home's "Összes …" rows alike, whole and tappable; messages by title, sender and day, never their text.
    func testP46Home() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades"]) { $1 })
        let grades = app.buttons["allGrades"], messages = app.buttons["allMessages"]
        XCTAssertTrue(shows(messages) && shows(grades))
        both("home")
        XCTAssertEqual(grades.label, "Összes jegy")
        XCTAssertEqual(messages.label, "Összes üzenet")
        XCTAssertEqual(grades.frame.width, messages.frame.width, accuracy: 1, "one row like the other")
        XCTAssertEqual(grades.frame.height, messages.frame.height, accuracy: 2)
        let same = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Téli sportnap'"))
        XCTAssertEqual(same.count, 2, "two messages with one title and day: both there")
        XCTAssertTrue(same.element(boundBy: 0).label.contains("Varga Béla") && same.element(boundBy: 1).label.contains("Igazgatóság"), "told apart by the sender: \(same.element(boundBy: 0).label)")
        XCTAssertFalse(saying("Kedves Szülők").exists, "no text of the message")
        messages.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        XCTAssertTrue(shows(app.navigationBars["Üzenetek"]), "the whole row opens the list")
        back()
        grades.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        XCTAssertTrue(shows(app.navigationBars["Összes jegy"]) && app.tabBars.buttons["Kezdőlap"].isSelected, "#256 like the others, over Home")
    }

    /// #233 #234 #235 the absences: one summary, the list at once, the filters in the toolbar, rows and dates.
    func testP46Absences() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december)
        tab("Hiányzások")
        let row = app.buttons.matching(identifier: "absenceRow")
        XCTAssertTrue(shows(row.firstMatch))
        both("absences")
        XCTAssertFalse(app.segmentedControls.firstMatch.exists, "no permanent filter bar")
        let summary = any("absenceSummary"), late = any("absenceLates")
        XCTAssertTrue(summary.exists && late.exists && late.label.contains("5 perc") && late.label.contains("1 igazolandó"), late.exists ? late.label : "no lateness row")
        XCTAssertEqual(late.label.components(separatedBy: "5 perc").count, 2, "its length once: \(late.label)")
        XCTAssertTrue(late.frame.height < 30 && late.frame.width > summary.frame.width - 2, "#254 one line across the card: \(late.frame) in \(summary.frame)")
        XCTAssertLessThan(summary.frame.maxY - late.frame.maxY, 1, "nothing under it")
        XCTAssertTrue(saying("December 11., péntek").exists && row.firstMatch.label.contains("3. óra") && row.firstMatch.label.contains("5 perc késés"), row.firstMatch.label)
        XCTAssertFalse(row.element(boundBy: 1).label.contains("Hiányzás"), row.element(boundBy: 1).label)
        let menu = app.buttons["absenceFilter"]
        guard shows(menu) else { return XCTFail("the filter in the toolbar") }
        XCTAssertTrue(app.buttons["absenceStatsButton"].exists)
        menu.tap()
        app.buttons["Igazolandó"].tap()
        wait(row, count: "==", 3)
        let active = app.buttons["absenceFilterOff"]
        XCTAssertTrue(shows(active) && active.label.contains("Igazolandó"), "the filter on is said")
        both("absences-filtered")
        active.tap()
        XCTAssertFalse(active.exists)
        menu.tap()
        app.buttons["Tantárgyanként"].tap()
        XCTAssertTrue(shows(app.staticTexts.matching(identifier: "absenceSubject").firstMatch))
        both("absences-subjects")
    }

    /// #236–#241 the statistics' overview: the header, the change, the months' bars and details.
    func testP46Statistics() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december)
        tab("Jegyek")
        both("grades")
        openStats()
        app.buttons["Tanév"].tap()
        both("stats-top")
        XCTAssertFalse(statsHeader.label.contains("dec. 22.") || statsHeader.label.contains("óta"), "the header: the average and its name only: \(statsHeader.label)")
        let change = any("statsChange")
        XCTAssertTrue(shows(change) && change.label.contains("Október 1. óta"), change.exists ? change.label : "no change row")
        XCTAssertFalse(any("statsChangeRow").exists, "no biggest changes here")
        XCTAssertEqual(app.buttons["statsAllSubjects"].label, "Tantárgyanként")
        scrollTo(any("monthGrades"))
        app.buttons["Átlag"].tap()
        both("stats-months")
        XCTAssertTrue(monthTitle.label.contains("December") && monthTitle.label.contains("dec. 1–22."), monthTitle.label)
        XCTAssertTrue(saying("Havi átlag").exists && saying("Összesített átlag változása").exists)
        XCTAssertFalse(app.staticTexts["a hónap átlaga"].exists, "bars need no key")
        XCTAssertTrue(any("monthGrades").label.contains("Jegyek száma") && any("monthGrades").label.contains("3 ötös · 2 négyes · 1 egyes"), any("monthGrades").label)
        app.buttons["previousMonth"].tap()
        XCTAssertTrue(monthTitle.label.hasSuffix("November"), "a whole month: no dates: \(monthTitle.label)")
        app.buttons["Jegyek száma"].firstMatch.tap()
        both("stats-counts")
        for _ in 0..<4 { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(saying("Legmagasabb havi átlag").exists, "#236")
        keepScreenshot("p46-stats-bottom")
        relaunch(["FIRKA_DEMO": "manyMonths"])
        openStats()
        app.buttons["Tanév"].tap()
        scrollTo(any("monthGrades"))
        app.buttons["Átlag"].tap()
        both("stats-many-months")
    }

    /// #239 on Jegyek, a subject's page and the statistics: every date centred under its own grid line, no empty band above the
    /// plot, and the axis' numbers as clear after switching light and dark on screen as on a fresh screen.
    func testP46AverageChart() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        XCUIDevice.shared.appearance = .light
        launch(Self.december.merging(["FIRKA_CHART_PLOT": "1"]) { $1 })
        func check(_ name: String) {
            let plot = any("chartPlot"), chart = any("averageChart"), dates = app.staticTexts.matching(identifier: "chartDate")
            scrollTo(chart)
            guard shows(plot) else { return XCTFail("\(name): no chart") }
            settle(plot)
            let ticks = plot.label.split(separator: " ").compactMap { Double($0) }.map { plot.frame.minX + $0 }
            XCTAssertTrue(ticks.count >= 2 && dates.count == ticks.count, "\(name): \(ticks) \(dates.count)")
            for (i, x) in ticks.enumerated() where i < dates.count {
                let f = dates.element(boundBy: i).frame
                XCTAssertTrue(abs(f.midX - x) < 1.5 || abs(f.maxX - chart.frame.maxX) < 1.5 || abs(f.minX - chart.frame.minX) < 1.5, "\(name): \(f) under \(x)")
                XCTAssertGreaterThan(f.minY, plot.frame.maxY, name)
                if i > 0 { XCTAssertGreaterThan(f.minX, dates.element(boundBy: i - 1).frame.maxX, "\(name): apart") }
            }
            XCTAssertLessThan(plot.frame.minY - chart.frame.minY, 14, "\(name): the room above the plot")
            keepScreenshot("p46-chart-\(name)")
        }
        tab("Jegyek")
        check("overall")
        // the numbers right of the plot: how far their ink is from the card, switched on screen against a fresh dark screen
        let ink = { () -> Double in
            let shot = XCUIScreen.main.screenshot(), p = self.any("chartPlot").frame
            var values: [Double] = []
            for y in stride(from: p.midY - 40, to: p.midY + 40, by: 0.67) { for x in stride(from: p.maxX + 3, to: p.maxX + 14, by: 0.67) { values.append(self.luminance(self.pixel(shot, CGPoint(x: x, y: y)))) } }
            return (values.max() ?? 0) - (values.min() ?? 0)
        }
        XCUIDevice.shared.appearance = .dark
        Thread.sleep(forTimeInterval: 1)
        let switched = ink()
        keepScreenshot("p46-axis-switched")
        tab("Hiányzások")
        app.terminate()
        app.launch()
        tab("Jegyek")
        scrollTo(any("averageChart"))
        _ = shows(any("chartPlot"))
        let fresh = ink()
        keepScreenshot("p46-axis-fresh")
        XCTAssertGreaterThan(switched, fresh * 0.8, "the axis' numbers after the switch \(switched), fresh \(fresh)")
        XCUIDevice.shared.appearance = .light
        openStats()
        app.buttons["Tanév"].tap()
        check("stats")
        back()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Irodalom,'")).firstMatch
        scrollTo(row)
        row.tap()
        check("subject")
    }

    /// #242–#247 the month: one card with its legend, the break as a band, today apart from the picked day; the rows.
    func testP46Timetable() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_ACCENT": "C0185C"]) { $1 })
        tab("Órarend")
        app.buttons["Hónap"].tap()
        app.buttons["Előző hónap"].tap()  // opened on the first school day after the break; December opens on today
        let day = { (n: Int) in self.app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1) }
        XCTAssertTrue(shows(day(22)))
        both("month-break")
        let legend = any("monthLegend")
        XCTAssertTrue(legend.exists && legend.label.contains("Dolgozat"), "the legend")
        let event = any("calendarEvent")
        if legend.exists, event.exists { XCTAssertLessThan(legend.frame.maxY, event.frame.minY, "in the calendar's card, above the day") }
        XCTAssertTrue(event.exists && event.label.contains("Téli szünet") && event.label.contains("December 21. – január 1."), event.exists ? event.label : "no event row")
        XCTAssertFalse(saying("Nem órarendi nap").exists, "no KRÉTA metadata")
        XCTAssertTrue(day(22).label.contains("ma") && day(22).label.contains("Téli szünet"), day(22).label)
        day(16).tap()
        settle(day(16))
        both("month-lessons")
        XCTAssertTrue(shows(saying("terem: F9")), "spoken as before (the words on screen: ScreenLogicTests.rooms)")
        app.swipeUp()
        both("month-rows")
        relaunch(Self.december)
        tab("Órarend")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch))
        both("week-rows")
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(shows(any("calendarEvent")))
        both("week-break")
        app.buttons["Hónap"].tap()
        app.buttons["Következő hónap"].tap()
        both("month-january")
    }

    /// #249 any day under the band has the break's card, once, its weekends too; another event of the day stays; a week inside it
    /// that failed (#248): no whole range until the retry.
    func testP46BreakDays() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let day = { (n: Int) in self.app.buttons.matching(identifier: "monthDay").element(boundBy: n - 1) }
        let cards = app.descendants(matching: .any).matching(identifier: "calendarEvent")
        func open(_ demo: String) {
            relaunch(Self.december.merging(["FIRKA_DEMO": demo]) { $1 })
            tab("Órarend")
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
            if n == 26 { both("month-weekend") }
            if n == 24 { both("month-two-events") }
        }
        day(20).tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs óra"]) && !cards.firstMatch.exists, "a free day outside it")
        day(26).tap()
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(cards.firstMatch) && cards.count == 1, "the week view's same day")
        both("week-weekend")

        // the break's own weekend as it opens: the card, and still what comes after (#107)
        let saturday = "2026-12-26T10:00:00+01:00"
        relaunch(["FIRKA_DEMO": "december", "FIRKA_HOME_NOW": saturday, "FIRKA_TIMETABLE_ENTRY_NOW": saturday])
        tab("Órarend")
        app.buttons["Ma"].tap()
        XCTAssertTrue(shows(cards.firstMatch) && shows(timetableFree), "both")
        XCTAssertTrue(timetableFree.label.contains("Hétvége van") && timetableFree.label.contains("Az órarended január 3-ig érhető el"), timetableFree.exists ? timetableFree.label : "-")
        keepScreenshot("p46-week-open-weekend")

        app.launchEnvironment["FIRKA_ACCENT"] = "C0185C"
        open("breakGap")
        for n in [22, 30] {
            day(n).tap()
            XCTAssertTrue(shows(cards.firstMatch))
            XCTAssertEqual(cards.firstMatch.label, "Téli szünet", "\(n): a week inside it failed: no range")
            XCTAssertEqual(any("timetableStale").exists, n == 30, "\(n)")
        }
        both("month-gap")
        app.buttons["timetableStaleRetry"].tap()
        until(NSPredicate(format: "label == 'Téli szünet, December 21. – január 1.'"), cards.firstMatch, "recovered")
        XCTAssertFalse(any("timetableStale").exists)
        keepScreenshot("p46-month-recovered")
    }

    /// #251 four long dates in four days: none touches the next, each under its own day's line, at ordinary, the largest ordinary and
    /// the largest text; the months' numbers apart too.
    func testP46ShortChart() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let sizes = [("normal", "UICTContentSizeCategoryL"), ("xxxl", "UICTContentSizeCategoryXXXL"), ("ax1", "UICTContentSizeCategoryAccessibilityM"),
                     ("ax5", "UICTContentSizeCategoryAccessibilityXXXL")]
        for (name, size) in sizes {
            app.launchArguments = app.launchArguments.filter { !$0.contains("ContentSizeCategory") } + ["-UIPreferredContentSizeCategoryName", size]
            relaunch(Self.december.merging(["FIRKA_DEMO": "shortSeptember", "FIRKA_CHART_PLOT": "1"]) { $1 })
            tab("Jegyek")
            let plot = any("chartPlot"), chart = any("averageChart"), dates = app.staticTexts.matching(identifier: "chartDate")
            scrollTo(chart)
            guard shows(plot) else { XCTFail("\(name): no chart"); continue }
            settle(plot)
            let ticks = plot.label.split(separator: " ").compactMap { Double($0) }.map { plot.frame.minX + $0 }
            let labels = dates.allElementsBoundByIndex.map { ($0.label, $0.frame) }.sorted { $0.1.minX < $1.1.minX }
            keepScreenshot("p46-short-\(name)")
            if name == "xxxl" { both("short-xxxl") }
            XCTAssertFalse(labels.isEmpty, name)
            for (a, b) in zip(labels, labels.dropFirst()) { XCTAssertGreaterThan(b.1.minX - a.1.maxX, 3, "\(name): \(a) \(b)") }
            for (text, f) in labels {
                // its day's own mark: four daily ones at ordinary sizes, the 10th first
                let n = Int(text.filter(\.isNumber)) ?? 0, at = ticks.count == 4 && (10...13).contains(n) ? ticks[n - 10] : f.midX
                XCTAssertTrue(abs(f.midX - at) < 1.5 || abs(f.maxX - chart.frame.maxX) < 1.5 || abs(f.minX - chart.frame.minX) < 1.5, "\(name): \(text) \(f) under \(at)")
            }
        }
        app.launchArguments = app.launchArguments.filter { !$0.contains("ContentSizeCategory") } + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        for demo in ["december", "manyMonths"] {
            relaunch(["FIRKA_DEMO": demo])
            openStats()
            app.buttons["Tanév"].tap()
            scrollTo(any("monthGrades"), 14)
            app.buttons["Átlag"].tap()
            both("months-xxxl-\(demo.lowercased())")
        }
    }

    /// #253 a grade's row at the largest text: the subject across the row, whole words, all of its details; at ordinary text one line.
    func testP46GradeRow() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let env = Self.december.merging(["FIRKA_HOME_SECTIONS": "grades"]) { $1 }
        let row = { (name: String) in self.app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'Röpdolgozat'", name)).firstMatch }
        relaunch(env)
        var spoken: [String: String] = [:]
        for name in ["Irodalom", "Mozgóképkultúra"] {
            XCTAssertTrue(shows(row(name)), name)
            spoken[name] = row(name).label
        }
        XCTAssertLessThan(row("Irodalom").frame.height, 70, "the compact row at ordinary sizes")
        both("graderow-normal")
        app.launchArguments += Self.largestText
        relaunch(env)
        for name in ["Irodalom", "Mozgóképkultúra"] {
            let r = row(name)
            scrollTo(r, 14)
            XCTAssertTrue(shows(r), name)
            settle(r)
            let title = r.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            both("graderow-large-\(name == "Irodalom" ? "short" : "long")")
            XCTAssertTrue(title.exists && title.frame.width > r.frame.width * 0.5, "\(name): \(title.exists ? "\(title.frame)" : "-") in \(r.frame)")
            if name == "Irodalom" { XCTAssertLessThan(title.frame.height, 90, "one line: \(title.frame)") }
            XCTAssertEqual(r.label, spoken[name], "VoiceOver says the same")
        }
        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        row("Irodalom").tap()
        XCTAssertTrue(shows(app.buttons["BackButton"].firstMatch), "opens the grade")
        // a weight, a half-year grade, and the ones still to reveal, which say nothing of their value
        relaunch(["FIRKA_DEMO": "reportCard", "FIRKA_HOME_SECTIONS": "grades"])
        scrollTo(app.buttons.matching(NSPredicate(format: "label CONTAINS '200%'")).firstMatch, 14)
        both("graderow-large-weight")
    }

    /// #254 the lateness on one centred line, its length once at the end; under each other only where that doesn't fit.
    func testP46Lateness() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let late = any("absenceLates"), card = any("absenceSummary")
        relaunch(Self.december)
        tab("Hiányzások")
        XCTAssertTrue(shows(late))
        both("lates")
        XCTAssertLessThan(late.frame.height, 30, "one line: \(late.frame)")
        XCTAssertGreaterThan(late.frame.width, card.frame.width - 2, "to both edges")
        XCTAssertEqual(late.label, "Késések, 1 igazolandó, 5 perc")
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 })
        tab("Hiányzások")
        XCTAssertTrue(shows(late) && late.label == "Késések, 2 igazolandó, legalább 5 perc", late.label)
        keepScreenshot("p46-lates-unknown")
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 })
        tab("Hiányzások")
        XCTAssertTrue(shows(late))
        keepScreenshot("p46-lates-xxxl")
        app.launchArguments = app.launchArguments.filter { !$0.contains("ContentSizeCategory") } + Self.largestText
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 })
        tab("Hiányzások")
        scrollTo(late)
        XCTAssertTrue(shows(late) && late.label == "Késések, 2 igazolandó, legalább 5 perc", late.label)
        both("lates-large")
    }

    /// iOS's contrast audit of the refined screens, light and dark, with a picked accent.
    func testP46Contrast() throws {
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades", "FIRKA_ACCENT": "FFD60A"]) { $1 })
        try audit([
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Hiányzások szűrve", { self.tab("Hiányzások"); self.filterAbsences("Igazolandó") }, { self.app.buttons["absenceFilterOff"].tap() }),
            ("Órarend, hónap a szünettel", { self.tab("Órarend"); self.app.buttons["Hónap"].tap(); self.app.buttons["Ma"].tap(); self.app.buttons["Előző hónap"].tap() },
             { self.app.buttons["Hét"].tap() }),
            ("Statisztikák", { self.tab("Jegyek"); self.openStats() }, { self.back() }),
        ])
    }

    /// The same screens at the largest text size.
    func testP46LargestText() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        app.launchArguments += Self.largestText
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades", "FIRKA_CHART_PLOT": "1"]) { $1 })
        both("large-home")
        scrollTo(app.buttons["allMessages"], 14)
        keepScreenshot("p46-large-home-link")
        tab("Hiányzások")
        both("large-absences")
        app.swipeUp(velocity: .slow)
        keepScreenshot("p46-large-absences-2")
        app.swipeUp(velocity: .slow)
        keepScreenshot("p46-large-absences-3")
        tab("Jegyek")
        openStats()
        both("large-stats")
        let change = any("statsChange")
        scrollTo(change, 14)
        keepScreenshot("p46-large-stats-change")
        let averages = app.buttons["Átlag"]
        for _ in 0..<14 where !(averages.exists && averages.isHittable) { app.swipeUp(velocity: .slow) }
        averages.tap()
        scrollTo(monthTitle, 14)
        both("large-stats-months")
        app.swipeUp(velocity: .slow)
        keepScreenshot("p46-large-stats-details")
        tab("Órarend")
        app.buttons["Hónap"].tap()
        app.buttons["Előző hónap"].tap()
        both("large-month")
        app.swipeUp(velocity: .slow)
        both("large-month-2")
        app.buttons["Hét"].tap()
        both("large-week")
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch))
        both("large-week-lessons")
    }

    // MARK: Package 4: everyday experience

    /// Search from Home's navigation bar: a subject by a student's word, a room's next lesson, nothing found; back to Home.
    func testSearchFromHome() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        launch(["FIRKA_DEMO": "1"])
        let search = app.buttons["homeSearch"]
        XCTAssertTrue(shows(search), "the search in Home's bar")
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(shows(field))
        field.typeText("matek")
        let first = app.buttons.matching(identifier: "searchResult").firstMatch
        XCTAssertTrue(shows(first) && first.label.contains("Matematika"), first.label)
        keepScreenshot("p4-search-matek")
        XCUIDevice.shared.appearance = .dark
        keepScreenshot("p4-search-matek-dark")
        XCUIDevice.shared.appearance = .light
        first.tap()
        XCTAssertTrue(shows(app.staticTexts["Várható jegy"]), "the subject's own page")
        app.buttons["BackButton"].firstMatch.tap()
        field.buttons.firstMatch.tap()  // clear
        field.typeText("xyzq")
        XCTAssertTrue(shows(any("searchEmpty")), "nothing found, said")
        keepScreenshot("p4-search-empty")
        field.buttons.firstMatch.tap()
        field.typeText("jegy")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "searchResult").firstMatch) && app.staticTexts["Jegyek"].exists, "AUD-011 what its own intro names")
        keepScreenshot("p4-search-kind")
        app.navigationBars.buttons.firstMatch.tap()  // the field's own close: iOS hides Back while it's active
        let backButton = app.buttons["BackButton"].firstMatch
        if shows(backButton) { backButton.tap() }
        XCTAssertTrue(shows(app.buttons["homeSearch"]), "back on Home, as it was")
    }

    func testSearchLargestText() {
        app.launchArguments += Self.largestText
        launch(["FIRKA_DEMO": "1"])
        app.buttons["homeSearch"].tap()
        app.searchFields.firstMatch.typeText("matek")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "searchResult").firstMatch))
        keepScreenshot("p4-search-large")
    }

    /// Concept A: a test's day, and its lesson and time when certain, on Home and in the list alike.
    func testAssessmentTimes() {
        continueAfterFailure = true
        // this week's Monday morning: from Thursday 9:40 on the demo's test is over and Home doesn't list it (#71)
        var budapest = Calendar(identifier: .iso8601)
        budapest.timeZone = TimeZone(identifier: "Europe/Budapest")!
        let monday = budapest.dateInterval(of: .weekOfYear, for: Date())!.start
        launch(["FIRKA_DEMO": "1", "FIRKA_HOME_NOW": ISO8601DateFormatter().string(from: monday.addingTimeInterval(10 * 3600))])
        let when = any("testWhen")
        scrollTo(when)
        XCTAssertTrue(shows(when) && !when.label.isEmpty, "the when line")
        keepScreenshot("p4-home-tests")
        let all = app.buttons["allTests"]
        if all.exists { all.tap() } else { tab("Egyebek"); app.buttons["Számonkérések"].firstMatch.tap() }
        XCTAssertTrue(shows(any("testWhen")))
        keepScreenshot("p4-tests-list")
    }

    /// Concept C: one line when something's wrong, its details and the retry a tap away; the affected section marked.
    func testHomeStatusDetails() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "staleLists"])
        let line = app.buttons["homeStatus"]
        XCTAssertTrue(shows(line))
        let tag = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'korábbi adat'")).firstMatch
        scrollTo(tag)
        XCTAssertTrue(tag.exists, "a section from before says so, quietly")
        keepScreenshot("p4-status-tag")
        for _ in 0..<6 where !line.isHittable { app.swipeDown(velocity: .fast) }
        keepScreenshot("p4-status-line")
        line.tap()
        XCTAssertTrue(shows(app.navigationBars["Adatok állapota"]))
        let has = { (s: String) in self.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", s, s)).firstMatch.exists }
        XCTAssertTrue(has("korábbi adat") && has("nem töltődött le"), "from before vs never downloaded")
        XCTAssertTrue(app.buttons["statusRetry"].exists)
        keepScreenshot("p4-status-details")
    }

    /// #206 #207 the absence counters, the grade distribution and the report card, at the ordinary and the largest text size,
    /// light and dark.
    func testCountersAndReportCardAtLargestText() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        for size in ["standard", "largest"] {
            if size == "largest" { app.launchArguments += Self.largestText }
            relaunch(["FIRKA_DEMO": "reportCard"])
            func shots(_ name: String) {
                for mode in [XCUIDevice.Appearance.light, .dark] {
                    XCUIDevice.shared.appearance = mode
                    keepScreenshot("qa-\(name)-\(size)\(mode == .dark ? "-dark" : "")")
                }
                XCUIDevice.shared.appearance = .light
            }
            tab("Hiányzások")
            XCTAssertTrue(shows(any("absenceSummary")) && saying("Igazolandó: 0 óra").exists)
            shots("absences")
            tab("Jegyek")
            for _ in 0..<4 where !(app.staticTexts["5-ös"].firstMatch.exists && app.staticTexts["5-ös"].firstMatch.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(app.staticTexts["5-ös"].firstMatch.exists)
            shots("distribution")
            let card = app.buttons["Bizonyítvány"]
            for _ in 0..<6 where !(card.exists && card.isHittable) { app.swipeUp(velocity: .slow) }
            card.tap()
            app.swipeUp(velocity: .slow)
            shots("report-card")
        }
    }

    /// #212 at the largest text the chart on screen is one to read: a real plot, its three y labels apart, and the class
    /// average's legend whole and below the chart (`legend`: there is one). Light and dark screenshots.
    private func checkLargeChart(_ name: String, legend: Bool) {
        let chart = any("averageChart"), plot = any("chartPlot"), line = any("classLine")
        let bottom = app.tabBars.firstMatch.frame.minY
        for _ in 0..<14 where !(plot.exists && (legend ? line : chart).exists && (legend ? line : chart).frame.maxY < bottom) { app.swipeUp(velocity: .slow) }
        guard shows(plot) else { return XCTFail("\(name): no chart") }
        settle(plot)
        for mode in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = mode
            keepScreenshot("chart-\(name)-largest\(mode == .dark ? "-dark" : "")")
        }
        XCUIDevice.shared.appearance = .light
        let p = plot.frame, c = chart.frame
        XCTAssertGreaterThan(p.height, 140, "\(name): the plot; its labels 1, 3 and 5 need about 50 pt each")
        XCTAssertGreaterThan(p.width, 200, name)
        XCTAssertTrue(c.insetBy(dx: -1, dy: -1).contains(p), "\(name): plot \(p) in the chart \(c)")
        // Charts hides its axis labels from UI tests: the room they get, a date's line below the y axis' 1 (53 pt: over it)
        XCTAssertGreaterThan(c.maxY - p.maxY, 65, "\(name): the dates' room under the line")
        XCTAssertEqual(line.exists, legend, "\(name): the class average's legend")
        guard legend else { return }
        XCTAssertGreaterThanOrEqual(line.frame.minY, c.maxY - 1, "\(name): the legend under the axis, not over it \(line.frame) \(c)")
        XCTAssertGreaterThan(line.frame.height, 70, "\(name): the legend wraps, not cut to one line")
    }

    /// #212 #213 the average chart (overall, a subject's, with and without a class average) and Jegyek's subject rows, at the
    /// ordinary and the largest text size.
    func testChartsAndSubjectRowsAtLargestText() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        let names = ["Matematika", "Magyar nyelv és irodalom", "Testnevelés"]
        let row = { (name: String) in self.app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(name),")).firstMatch }
        var spoken: [String: String] = [:], heights: [String: CGFloat] = [:]
        func eachRow(_ size: String, _ check: (String, XCUIElement) -> Void) {
            for (i, name) in names.enumerated() {
                let r = row(name)
                for _ in 0..<14 where !(r.exists && r.frame.maxY < app.tabBars.firstMatch.frame.minY) { app.swipeUp(velocity: .slow) }
                guard shows(r) else { XCTFail("\(size): no row \(name)"); continue }
                settle(r)
                for mode in [XCUIDevice.Appearance.light, .dark] {
                    XCUIDevice.shared.appearance = mode
                    keepScreenshot("row-\(i)-\(size)\(mode == .dark ? "-dark" : "")")
                }
                XCUIDevice.shared.appearance = .light
                check(name, r)
            }
        }
        relaunch(["FIRKA_CHART_PLOT": "1"])
        tab("Jegyek")
        eachRow("standard") { name, r in (spoken[name], heights[name]) = (r.label, r.frame.height) }
        XCTAssertTrue(heights.values.allSatisfy { $0 < 90 }, "the compact rows: \(heights)")

        app.launchArguments += Self.largestText
        relaunch(["FIRKA_CHART_PLOT": "1"])
        tab("Jegyek")
        checkLargeChart("overall", legend: true)
        let screen = app.windows.firstMatch.frame
        eachRow("largest") { name, r in
            XCTAssertEqual(r.label, spoken[name], "VoiceOver reads the row as at the ordinary size")
            let texts = r.staticTexts.allElementsBoundByIndex
            XCTAssertFalse(texts.isEmpty, name)
            for t in texts {  // the badge, the name, the grades, the class average: inside the card, clear of the chevron
                XCTAssertTrue(t.frame.minX >= screen.minX + 30 && t.frame.maxX <= screen.maxX - 45, "\(name): '\(t.label)' \(t.frame)")
            }
            let title = r.staticTexts[name].frame  // the whole name, not "Mat…": a short one in its width, a long one wrapped
            if name.count > 20 { XCTAssertGreaterThan(title.height, 100, "\(name) \(title)") } else { XCTAssertGreaterThan(title.width, 200, "\(name) \(title)") }
        }
        // a subject's page: its own chart, with a class average, then in a school without them
        let math = row("Matematika")
        for _ in 0..<14 where !(math.exists && math.isHittable) { app.swipeDown(velocity: .slow) }
        math.tap()
        XCTAssertTrue(shows(app.navigationBars["Matematika"]))
        checkLargeChart("subject", legend: true)
        // without class averages, opened in dark mode, a point picked: its readout above the line, on the screen
        XCUIDevice.shared.appearance = .dark
        relaunch(["FIRKA_CHART_PLOT": "1", "FIRKA_CHART_PICK": "middle", "FIRKA_DEMO": "noClassAverages"])
        tab("Jegyek")
        let readout = any("chartReadout")
        for _ in 0..<14 where !(readout.exists && any("chartPlot").frame.maxY < app.tabBars.firstMatch.frame.minY - 90) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(shows(readout))
        settle(readout)
        keepScreenshot("chart-opened-dark")
        XCTAssertTrue(any("chartPlot").frame.insetBy(dx: -1, dy: -1).contains(readout.frame), "#239 the readout \(readout.frame) inside the plot \(any("chartPlot").frame)")
        checkLargeChart("overall-no-class", legend: false)
    }

    /// #202 the chart on a phone in Los Angeles: its marks and labels are the school's days, as the readout's.
    func testChartDaysInLosAngeles() {
        launch(["TZ": "America/Los_Angeles", "FIRKA_CHART_PICK": "last"])
        tab("Jegyek")
        let readout = any("chartReadout")
        for _ in 0..<4 where !(readout.exists && readout.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(shows(readout))
        app.swipeUp(velocity: .slow)  // the axis under the chart clear of the tab bar
        settle(readout)
        keepScreenshot("qa-chart-los-angeles")
    }

    /// The widget's and the Live Activity's own views (FIRKA_WIDGET_GALLERY), one state each.
    func testWidgetGallery() {
        continueAfterFailure = true
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        for state in ["before", "lesson", "break", "free", "subst", "last", "after", "stale", "hidden", "noMore", "unknown"] {
            app.launchEnvironment["FIRKA_WIDGET_GALLERY"] = state
            if app.state != .notRunning { app.terminate() }
            app.launch()
            XCTAssertTrue(shows(any("galleryState")), state)
            if state == "free" { XCTAssertTrue(any("gallery-systemSmall").label.contains("LYUKASÓRA"), any("gallery-systemSmall").label) }
            // #188a the phone's view (the day's bars) first, the design only marked as such; the last lesson has no gap
            if ["free", "break", "lesson"].contains(state) { XCTAssertTrue(any("galleryActivity").exists && any("galleryActivityDesign").exists, state) }
            if state == "last" { XCTAssertTrue(any("galleryActivity").exists && !any("galleryActivityDesign").exists) }
            if state == "lesson" { XCTAssertFalse(any("gallery-systemSmall").label.contains("LYUKASÓRA")) }
            keepScreenshot("p4-gallery-\(state)")
            if ["lesson", "free", "last"].contains(state) {
                app.swipeUp(velocity: .slow)
                keepScreenshot("p4-gallery-\(state)-large")
            }
            if ["lesson", "free"].contains(state) {
                XCUIDevice.shared.appearance = .dark
                keepScreenshot("p4-gallery-\(state)-dark")
                XCUIDevice.shared.appearance = .light
            }
        }
        app.launchArguments += Self.largestText
        app.launchEnvironment["FIRKA_WIDGET_GALLERY"] = "subst"
        app.terminate()
        app.launch()
        keepScreenshot("p4-gallery-subst-largest")
    }
}
