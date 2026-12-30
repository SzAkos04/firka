import XCTest

/// Every screen's movements with iOS's animations on (the other tests run without). The app watches itself frame by frame
/// (Firka/Motion.swift) from the tap until it has come to rest. Broken is: a cut where it should move, something else that
/// flashes in between, never at rest, and a screen that doesn't look as it did when the tour is back on it.
extension FirkaUITests {
    /// What MotionRecorder wrote (`Motion`).
    private struct Seen: Decodable {
        var frames: Int, strange: Int, seconds: Double, change: Double, largestStep: Double, way: Double, foreign: Double, longestGap: Double, restless: Bool
        var end: [UInt8]
    }
    /// How a movement should go.
    private enum Kind {
        /// One view fades into the other, or a part changes in its place: nothing that is in neither.
        case fade
        /// A page, a sheet or a row comes in from a side: it covers and uncovers things on its way.
        case slide
        /// iOS's own switch of tabs, and what follows the finger: only that it comes to rest, and nothing flashes.
        case jump
        /// The phone turned: iOS turns the picture, and what it turns is the new screen, whole from the start. Only a few
        /// pictures between the sizes, which iOS holds back and the app sees.
        case turn

        var step: Double { switch self { case .fade: 0.75; case .slide: 0.6; case .jump, .turn: 1.01 } }
        var foreign: Double { switch self { case .fade: 0.08; case .slide: 0.45; case .jump: 0.12; case .turn: 1 } }
        var way: Double { switch self { case .fade: 3; case .slide: .infinity; case .jump: 3; case .turn: .infinity } }
    }
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("motion")
    /// Screens as they looked at rest: the tour must find them the same.
    private static var known: [String: [UInt8]] = [:]

    private func startMotion(_ theme: String, _ more: [String: String] = [:]) {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for ticking in ["FIRKA_HOME_TICKS", "FIRKA_HOME_REDRAW"] { app.launchEnvironment[ticking] = nil }  // the last start's
        // 10:00, in the third lesson; on a Monday that day's: from Tuesday the demo's data would be yesterday's, and the notes on that
        // push the lessons under the tab bar, where nothing is seen to move
        let morning = iso(Self.monday.addingTimeInterval((Date() < Self.monday.addingTimeInterval(24 * 3600) ? 10 : 34) * 3600))
        launch(["FIRKA_ANIMATIONS": "1", "FIRKA_MOTION": Self.folder.path, "FIRKA_THEME": theme, "FIRKA_HOME_NOW": morning, "FIRKA_TIMETABLE_ENTRY_NOW": morning].merging(more) { $1 })
        XCTAssertTrue(poll(5) { self.app.tabBars.buttons["Kezdőlap"].exists || self.app.buttons["tutorialNext"].exists })
    }

    /// One movement: what `act` starts, until the screen is at rest. `at`: the screen it leads to, the same every time.
    private func move(_ name: String, _ kind: Kind, at screen: String? = nil, _ act: () -> Void) {
        let ready = XCTDarwinNotificationExpectation(notificationName: "firka.motion.ready"), done = XCTDarwinNotificationExpectation(notificationName: "firka.motion.done")
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("firka.motion.start" as CFString), nil, nil, true)
        guard XCTWaiter.wait(for: [ready], timeout: 5) == .completed else { return XCTFail("\(name): the app doesn't record") }
        act()
        guard XCTWaiter.wait(for: [done], timeout: 8) == .completed,
              let m = try? JSONDecoder().decode(Seen.self, from: Data(contentsOf: Self.folder.appendingPathComponent("last.json"))) else { return XCTFail("\(name): nothing recorded") }
        var wrong: [String] = []
        if m.seconds == 0 { wrong.append("nothing moved") }
        if case .turn = kind, m.strange > 6 { wrong.append("something else in between, for \(m.strange) pictures") }
        if m.restless { wrong.append("not at rest after 4 s") }
        if m.change > 0.01, m.largestStep > kind.step { wrong.append(String(format: "a cut: %.0f%% of it in one step", m.largestStep * 100)) }
        if m.foreign > kind.foreign { wrong.append(String(format: "something else in between, on %.0f%% of the screen", m.foreign * 100)) }
        if m.change > 0.01, m.way > kind.way { wrong.append(String(format: "a detour of %.1f times the way", m.way)) }
        if let screen {
            if let before = Self.known[screen] {
                let pixels = stride(from: 0, to: min(before.count, m.end.count) - 2, by: 3)
                let other = Double(pixels.count { p in (0..<3).contains { abs(Int(before[p + $0]) - Int(m.end[p + $0])) > 24 } }) / Double(before.count / 3)
                if other > 0.07 { wrong.append(String(format: "%@ isn't as it was, on %.1f%% of the screen", screen, other * 100)) }
            } else { Self.known[screen] = m.end }
        }
        guard !wrong.isEmpty else { return }
        if let picture = UIImage(contentsOfFile: Self.folder.appendingPathComponent("last.png").path) {
            let sheet = XCTAttachment(image: picture)
            sheet.name = "motion-\(name)"; sheet.lifetime = .keepAlways
            add(sheet)
        }
        XCTFail("\(name): \(wrong.joined(separator: "; "))")
    }
    private func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }
    private func row(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    /// XCTest waits before and after every touch until the app seems idle, a second and more with animations on. Here every
    /// movement is waited for by what is on the screen (`move`). An XCTest without the method waits as ever.
    private func withoutIdleWaits(_ work: () -> Void) {
        var undo: [() -> Void] = []
        if let type = NSClassFromString("XCUIApplicationProcess") {
            var n: UInt32 = 0
            let methods = class_copyMethodList(type, &n)
            for i in 0..<Int(n) {
                guard let m = methods?[i], NSStringFromSelector(method_getName(m)).hasPrefix("waitForQuiescence") else { continue }
                let was = method_setImplementation(m, imp_implementationWithBlock({ _ in } as @convention(block) (AnyObject) -> Void))
                undo.append { method_setImplementation(m, was) }
            }
            free(methods)
        }
        defer {
            // ended before XCTest waits again: a turn has left an animation that never ends, and each wait took its whole minute
            app.terminate()
            undo.forEach { $0() }
        }
        work()
    }

    /// What each theme draws in its own way, then a change of theme on another tab: every tab as if it had started in it.
    func testMotionInEveryTheme() { withoutIdleWaits(themesMove) }
    /// Every screen and every kind of button once.
    func testMotionOnEveryScreen() { withoutIdleWaits(screensMove) }

    /// The statistics scrolled to their end, on to a month with fewer rows and back: the arrows stay near the finger.
    func testMonthsStayInPlaceAtTheListsEnd() { withoutIdleWaits(monthsAtTheEnd) }

    /// The timetable turned sideways and back, from each of its views.
    func testMotionWhenTurned() { withoutIdleWaits(turns) }

    private func monthsAtTheEnd() {
        continueAfterFailure = true
        let press = { (_ way: String, _ most: CGFloat, _ place: String) in
            let before = self.monthTitle.frame.midY
            self.move("\(place), \(way)", .jump) { self.app.buttons[way].tap() }
            let moved = self.monthTitle.frame.midY - before
            XCTAssertLessThan(abs(moved), most, "\(place), \(way): the month's title moved by \(moved)")
        }
        startMotion("kihegyezve", ["FIRKA_DEMO": "yearEnd", "FIRKA_HOME_NOW": "2027-06-18T10:00:00+02:00"])
        openStats()
        button("Tanév").tap()
        for mode in ["Jegyek száma", "Átlag"] {
            scrollTo(button(mode))
            button(mode).tap()
            for _ in 0..<3 { scrollDown() }
            settle(monthTitle)
            XCTAssertTrue(monthTitle.label.hasSuffix("Május"), monthTitle.label)  // June has no grade yet
            press("nextMonth", 80, mode)  // the rows gone: the list's end comes down
            press("previousMonth", 15, mode)
            press("nextMonth", 15, mode)
            press("previousMonth", 15, mode)
        }
    }

    private func turns() {
        continueAfterFailure = true
        Self.known = [:]
        defer { XCUIDevice.shared.orientation = .portrait }
        for t in ["kihegyezve", "kockas", "negyvenot", "merleg"] {
            startMotion(t)
            tab("Órarend")
            let turned = { (view: String) in
                self.move("\(t): \(view), turned sideways", .turn, at: "\(t) sideways") { XCUIDevice.shared.orientation = .landscapeLeft }
                self.move("\(t): \(view), turned back", .turn, at: "\(t) \(view)") { XCUIDevice.shared.orientation = .portrait }
            }
            turned("day list")
            app.navigationBars.buttons["weekOverview"].tap()
            turned("whole week")
            button("Hónap").tap()
            turned("month")
        }
    }

    private func themesMove() {
        continueAfterFailure = true
        Self.known = [:]
        let themes = ["kihegyezve", "kockas", "negyvenot", "merleg"], tabs = ["Órarend", "Jegyek", "Hiányzások", "Kezdőlap"]
        for t in themes {
            startMotion(t)
            for name in tabs { move("\(t): \(name)", .jump, at: "\(t) \(name)") { tab(name) } }
            move("\(t): one grade revealed", .fade) { row("newGradeRow").tap() }
            move("\(t): the others revealed", .fade) { button("Mind felfedése").tap() }
            tab("Órarend")
            let overview = app.navigationBars.buttons["weekOverview"]
            move("\(t): the whole week", .fade, at: "\(t) whole week") { overview.tap() }
            move("\(t): its next week", .slide) { button("nextWeek").tap() }
            move("\(t): Ma", .slide, at: "\(t) whole week") { app.navigationBars.buttons["Ma"].tap() }
            move("\(t): the day list", .fade, at: "\(t) Órarend") { overview.tap() }
            move("\(t): the month", .fade, at: "\(t) month") { button("Hónap").tap() }
            move("\(t): the week", .fade, at: "\(t) Órarend") { button("Hét").tap() }
            move("\(t): a lesson", .slide) { row("lessonRow").tap() }
            move("\(t): back", .slide, at: "\(t) Órarend") { back() }
            // a minute passes every second
            startMotion(t, ["FIRKA_HOME_TICKS": "\(Date().timeIntervalSince1970)", "FIRKA_HOME_REDRAW": "1"])
            _ = shows(app.buttons["nowCard"])
            move("\(t): a minute passes", .fade) {}
        }
        // picked in another theme, with every tab open
        startMotion("merleg")
        for name in tabs { tab(name) }
        openPersonalization()
        button("themeLink").tap()
        for t in ["kockas", "negyvenot", "merleg", "kihegyezve"] {
            if t != "kockas" { tab("Egyebek") }
            move("the theme picker: \(t)", .slide) { button("theme-\(t)").tap() }
            for name in tabs { move("\(t), picked: \(name)", .jump, at: "\(t) \(name)") { tab(name) } }
        }
    }

    private func screensMove() {
        continueAfterFailure = true
        Self.known = [:]
        startMotion("kihegyezve")
        let there = { (name: String, screen: String, from: String, open: XCUIElement) in
            self.move("\(name)", .slide, at: screen) { open.tap() }
            self.move("\(name), back", .slide, at: from) { self.back() }
        }
        // Kezdőlap
        tab("Órarend")
        move("Kezdőlap", .jump, at: "Kezdőlap") { tab("Kezdőlap") }
        there("the lesson on now", "lesson", "Kezdőlap", app.buttons["nowCard"])
        there("Utána", "next lesson", "Kezdőlap", app.buttons["nowCardThen"])
        move("Keresés", .slide) { app.buttons["homeSearch"].tap() }
        move("Keresés, the field closed", .slide) { app.navigationBars.buttons.firstMatch.tap() }  // iOS hides Back while it is open
        move("Keresés, back", .slide, at: "Kezdőlap") { app.buttons["BackButton"].firstMatch.tap() }
        move("finished lessons opened", .slide) { app.buttons["finishedLessons"].tap() }
        move("finished lessons closed", .slide, at: "Kezdőlap") { app.buttons["finishedLessons"].tap() }
        // slowly: `scrollDown()` covers half a screen between two frames
        move("Kezdőlap scrolled", .slide) { drag(from: CGVector(dx: 0.985, dy: 0.8), to: CGVector(dx: 0.985, dy: 0.25), seconds: 0.7) }
        move("Kezdőlap scrolled back", .slide) { drag(from: CGVector(dx: 0.985, dy: 0.3), to: CGVector(dx: 0.985, dy: 0.85), seconds: 0.7) }

        // Órarend
        move("Órarend", .jump, at: "Órarend") { tab("Órarend") }
        move("the next week", .jump) { button("nextWeek").tap() }
        move("the previous week", .jump) { button("previousWeek").tap() }
        button("nextWeek").tap()
        move("Ma", .jump, at: "Órarend") { app.navigationBars.buttons["Ma"].tap() }
        move("another day", .jump) { app.buttons.matching(identifier: "day").element(boundBy: 3).tap() }
        move("Ma again", .jump, at: "Órarend") { app.navigationBars.buttons["Ma"].tap() }
        move("a lesson pulled aside", .slide) { row("lessonRow").swipeLeft() }
        move("Elrejtés", .slide) { button("Elrejtés").tap() }
        move("hidden", .slide) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Csak ez az óra'")).firstMatch.tap() }
        XCTAssertTrue(shows(button("Visszavonás")))
        Thread.sleep(forTimeInterval: 0.6)  // the row leaves once the menu has closed
        move("Visszavonás", .slide, at: "Órarend") { button("Visszavonás").tap() }
        move("Hónap", .fade, at: "Hónap") { button("Hónap").tap() }
        let days = app.descendants(matching: .any).matching(identifier: "monthDay"), other = days.element(boundBy: days.element(boundBy: 22).isSelected ? 21 : 22)
        move("a day in the month", .jump) { other.tap() }
        move("the next month", .jump) { button("Következő hónap").tap() }
        move("Ma in the month", .jump, at: "Hónap") { app.navigationBars.buttons["Ma"].tap() }
        move("Hét", .fade, at: "Órarend") { button("Hét").tap() }

        // Jegyek
        move("Jegyek", .jump, at: "Jegyek") { tab("Jegyek") }
        there("Statisztikák", "Statisztikák", "Jegyek", app.buttons["statsButton"])
        scrollDown()
        move("Legutóbbiak", .jump, at: "Legutóbbiak") { button("Legutóbbiak").tap() }
        there("a grade", "grade", "Legutóbbiak", row("recentGradeRow"))
        move("Tantárgyak", .jump, at: "Tantárgyak") { button("Tantárgyak").tap() }
        there("a subject", "subject", "Tantárgyak", app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matematika,'")).firstMatch)
        app.buttons["statsButton"].tap()
        // not "30 nap": on the 30th and 31st it is within one month, with none before it to go to
        move("another period", .jump) { app.segmentedControls["statsPeriod"].buttons["Tanév"].tap() }
        there("Tantárgyanként", "Tantárgyanként", "Statisztikák, the year", app.buttons["statsAllSubjects"])
        scrollTo(row("monthsMode"))
        move("the months' averages", .jump) { app.segmentedControls.buttons["Átlag"].tap() }
        scrollTo(app.buttons["previousMonth"])
        move("the previous month", .jump) { app.buttons["previousMonth"].tap() }
        scrollTo(app.buttons["statsDistribution"])
        settle(app.buttons["statsDistribution"])  // a list still moving takes a tap as a stop
        there("Jegyek megoszlása", "Jegyek megoszlása", "Statisztikák, its end", app.buttons["statsDistribution"])

        // Hiányzások
        move("Hiányzások", .jump, at: "Hiányzások") { tab("Hiányzások") }
        there("an absence", "absence", "Hiányzások", row("absenceRow"))
        there("its statistics", "absence statistics", "Hiányzások", app.buttons["absenceStatsButton"])
        move("the filter's menu", .slide) { app.buttons["absenceFilter"].tap() }
        move("filtered", .jump) { app.buttons.matching(NSPredicate(format: "label == 'Tantárgyanként' AND identifier != 'absenceFilterOff'")).firstMatch.tap() }
        move("the filter off", .jump, at: "Hiányzások") { app.buttons["absenceFilterOff"].tap() }

        // Egyebek
        move("Egyebek", .jump, at: "Egyebek") { tab("Egyebek") }
        for page in ["Házi feladatok", "Számonkérések", "Tantárgyak, tanárok átnevezése", "Elrejtett órák"] { there(page, page, "Egyebek", button(page)) }
        move("Üzenetek", .slide, at: "Üzenetek") { app.buttons["messagesMenu"].tap() }
        move("a new message", .slide) { app.buttons["composeMessage"].tap() }
        move("a new message, back", .slide, at: "Üzenetek") { back() }
        move("a message", .slide) { row("messageRow").tap() }
        back(); back()
        move("Beállítások", .slide, at: "Beállítások") { button("Beállítások").tap() }
        move("Személyre szabás", .slide, at: "Személyre szabás") { app.buttons["personalizationLink"].tap() }
        there("Kezdőlap szakaszai", "sections", "Személyre szabás", app.buttons["homeLayoutLink"])
        there("Téma", "themes", "Személyre szabás", app.buttons["themeLink"])
        let fold = app.switches["collapseFinished"].switches.firstMatch
        move("a switch off", .fade) { fold.flip() }
        move("a switch on", .fade, at: "Személyre szabás") { fold.flip() }
        move("a question", .jump) { app.buttons["resetPersonalization"].tap() }
        move("a question, no", .jump, at: "Személyre szabás") { app.alerts.buttons["Mégse"].tap() }

        // the tutorial, over the settings
        Thread.sleep(forTimeInterval: 0.3)  // the question's window goes a moment after its picture, and takes a tap till then
        back()
        scrollTo(app.buttons["tutorialAgain"])
        move("the tutorial", .slide) { app.buttons["tutorialAgain"].tap() }
        for page in 2...6 { move("the tutorial's page \(page)", .slide) { app.buttons["tutorialNext"].tap() } }
        move("the tutorial closed", .slide) { app.buttons["tutorialNext"].tap() }
    }
}
