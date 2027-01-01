import XCTest

/// Kezdőlap: its cards and sections, search, Személyre szabás; the widgets' gallery.
extension FirkaUITests {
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

    /// The day passes while Home is open: homework due tomorrow says "Ma" after midnight, nothing else having changed.
    func testDueDayFollowsMidnight() {
        // this week's Thursday, 23:58: the demo's open maths homework is due on Friday; the clock starts 15 s from now,
        // a minute of it a second, so midnight comes a little after the launch
        let late = Self.monday.addingTimeInterval(3 * 86400 + 23 * 3600 + 58 * 60)
        launch(["FIRKA_DEMO": "1", "FIRKA_HOME_SECTIONS": "homework", "FIRKA_HOME_NOW": iso(late),
                "FIRKA_HOME_TICKS": "\(Date().timeIntervalSince1970 + 15)", "FIRKA_HOME_REDRAW": "1"])
        let due = any("homeworkDue")
        XCTAssertTrue(shows(due))
        XCTAssertTrue(due.label.hasSuffix("Határidő: holnap"), due.label)  // the row's words, its day last
        XCTAssertTrue(poll(40) { due.label.hasSuffix("Határidő: ma") }, due.label)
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
        back()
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

    /// On the break week's Wednesday (its 5th lesson cancelled) and Tuesday (its 3rd taught by a substitute):
    /// the card says what is on and where next; the day's header how many are left and until when; the changes on top;
    /// the finished lessons folded into one row that stays open across the timeline's redraws; the setting turns it off.
    func testHomeDayOverview() {
        func at(_ iso: String) { launch(["FIRKA_DEMO": "schoolBreak", "FIRKA_HOME_NOW": iso, "FIRKA_TIMETABLE_ENTRY_NOW": iso, "FIRKA_HOME_REDRAW": "1"]) }
        at("2026-12-16T11:50:00+01:00")  // after lesson 4, lesson 5 (11:40–12:25) cancelled, lesson 6 at 12:35
        let card = app.buttons["nowCard"]
        XCTAssertTrue(shows(card))
        XCTAssertTrue(card.label.contains("Lyukasóra, még 45 perc") && card.label.contains("12:35–13:20"), card.label)
        let summary = app.staticTexts["daySummary"]
        XCTAssertTrue(shows(summary) && summary.label == "még 1 óra · 13:20-ig", summary.label)
        let change = app.descendants(matching: .any).matching(identifier: "dayChange").firstMatch
        XCTAssertTrue(shows(change) && change.label.contains("Elmarad:") && change.label.contains("11:40–12:25"), change.label)
        let finished = app.buttons["finishedLessons"]
        XCTAssertTrue(shows(finished) && finished.label == "4 befejezett óra", finished.label)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS '08:00–08:45' OR label CONTAINS '8:00–8:45'")).firstMatch
        XCTAssertFalse(first.exists, "folded: the first lesson's row isn't there")
        keepScreenshot("home-d3-free-light")
        keepDark("home-d3-free-dark")
        finished.tap()
        XCTAssertTrue(shows(first), "opened: the finished lessons")
        sleep(3)  // the timeline redraws every second here (30 in the app): opened by hand, it stays open
        XCTAssertTrue(first.exists && (finished.value as? String) == "kinyitva", "still open after a redraw")
        keepScreenshot("home-d3-open")

        at("2026-12-16T10:00:00+01:00")  // lesson 3 (9:50–10:35), then lesson 4 at 10:45 in 128
        XCTAssertTrue(shows(card) && card.label.contains("Most") && card.label.contains("10:35-kor vége"), card.label)
        let then = app.descendants(matching: .any).matching(identifier: "nowCardThen").firstMatch
        XCTAssertTrue(shows(then) && then.label.contains("Utána") && then.label.contains("10:45 · 128"), then.label)
        XCTAssertEqual(summary.label, "még 2 óra · 13:20-ig", "lessons 4 and 6: the cancelled 5 isn't one to go to")
        keepScreenshot("home-d3-lesson-light")
        // "Utána" opens that lesson, the rest of the card the one on now
        let time = { (span: String) in self.app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", span)).firstMatch }
        then.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]) && time("10:45–11:30").exists, "the next lesson")
        back()
        XCTAssertTrue(shows(card))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]) && time("9:50–10:35").exists, "the lesson on now")
        back()
        XCTAssertTrue(shows(card))
        keepDark("home-d3-lesson-dark", fade: 1)  // the status bar's time is redrawn a moment later (README's screenshot)

        at("2026-12-15T10:00:00+01:00")  // Tuesday's lesson 3: a substitute
        XCTAssertTrue(shows(change) && change.label.contains("Fekete Lili helyettesít:") && change.label.contains("9:50"), change.label)
        XCTAssertTrue(card.label.contains("Helyettesít: Fekete Lili"), card.label)

        // the setting: no folding
        openPersonalization()
        let collapse = app.switches["collapseFinished"]
        XCTAssertTrue(shows(collapse) && collapse.value as? String == "1", "on by default")
        collapse.switches.firstMatch.flip()
        keepScreenshot("personalization-simplified")
        tab("Kezdőlap")
        XCTAssertTrue(shows(card))
        XCTAssertFalse(finished.exists, "off: every lesson listed")

        // the largest text: the card and the header wrap, nothing cut
        textSize = Self.largestText
        at("2026-12-16T10:00:00+01:00")
        XCTAssertTrue(shows(card) && shows(app.buttons["nowCardThen"]) && then.label.contains("Utána"), "a button of its own: \(then.label)")
        keepScreenshot("home-d3-largest")
    }

    /// #71: a test whose lesson is over leaves Home at once (not at midnight); Órarend and the full list keep it.
    /// #74: on a fixed clock, so it holds at any hour.
    func testFinishedTestLeavesHome() {
        // Home's clock fixed at 11:45 Budapest today: the fixture's test lesson (10:45–11:30) is over, the next one on
        let day = Self.budapest.startOfDay(for: Date())
        launch(["FIRKA_DEMO": "finishedTest", "FIRKA_HOME_NOW": iso(day.addingTimeInterval(11 * 3600 + 45 * 60)),
                "FIRKA_TIMETABLE_ENTRY_NOW": iso(day)])
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        // its row in "Mai órák" (a lesson is still on today, the finished one folded away: opened) marks no test
        let opener = app.buttons["finishedLessons"]
        XCTAssertTrue(shows(opener, timeout: 0.5) || { scrollDown(); return shows(opener) }())
        opener.tap()
        let lessonRow = app.buttons.matching(NSPredicate(format: "label CONTAINS 'terem: F9'")).firstMatch
        XCTAssertTrue(shows(lessonRow, timeout: 0.5) || { scrollDown(); return shows(lessonRow) }())
        XCTAssertFalse((lessonRow.value as? String ?? "").contains("számonkérés"), "the finished lesson's row still marks its test")
        app.swipeDown()
        let finished = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '5-ös tétel'"))
        // down to the end of Home's list (its rows appear only on screen)
        for _ in 0..<6 {
            XCTAssertEqual(finished.count, 0, "the test whose lesson ended is still on Home")
            scrollDown()
        }
        XCTAssertEqual(finished.count, 0, "the test whose lesson ended is still on Home")

        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let row = app.buttons.matching(identifier: "lessonRow").matching(NSPredicate(format: "label CONTAINS 'Szóbeli felelet · 5-ös tétel'"))
        if !shows(row.firstMatch) { scrollDown() }
        XCTAssertTrue(shows(row.firstMatch), "the timetable keeps the test in its lesson's row")

        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(app.staticTexts["Szóbeli felelet · 5-ös tétel"]), "and the full list keeps it")
    }

    /// A test's day, and its lesson and time when certain, on Home and in the list alike.
    func testAssessmentTimes() {
        continueAfterFailure = true
        // this week's Monday morning: from Thursday 8:45 on the demo's test is over and Home doesn't list it (#71)
        launch(["FIRKA_DEMO": "1", "FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(10 * 3600))])
        let when = any("testWhen")
        scrollTo(when)
        XCTAssertTrue(shows(when) && !when.label.isEmpty, "the when line")
        keepScreenshot("p4-home-tests")
        let all = app.buttons["allTests"]
        if all.exists { all.tap() } else { tab("Egyebek"); app.buttons["Számonkérések"].firstMatch.tap() }
        XCTAssertTrue(shows(any("testWhen")))
        keepScreenshot("p4-tests-list")
    }

    /// The warning on top has the retry a tap away: no second one stands alone further down.
    func testHomeWarningHasTheOnlyRetry() {
        launch(["FIRKA_DEMO": "offlineFirst"], on: "Kezdőlap")
        XCTAssertTrue(shows(app.buttons["homeStatus"], timeout: 10))
        XCTAssertFalse(app.buttons["homeRetry"].exists)
    }

    /// One line when something's wrong, its details and the retry a tap away; the affected section marked.
    func testHomeStatusDetails() {
        continueAfterFailure = true
        // Monday: at the weekend the demo's test and homework are over, and no section is left to say it
        launch(["FIRKA_DEMO": "staleLists", "FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(10 * 3600))])
        let line = app.buttons["homeStatus"]
        XCTAssertTrue(shows(line))
        let tag = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'korábbi adat'")).firstMatch
        scrollTo(tag)
        XCTAssertTrue(tag.exists, "a section from before says so, quietly")
        keepScreenshot("p4-status-tag")
        scrollUp(6) { reachable(line) }
        keepScreenshot("p4-status-line")
        line.tap()
        XCTAssertTrue(shows(app.navigationBars["Adatok állapota"]))
        let has = { (s: String) in self.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", s, s)).firstMatch.exists }
        XCTAssertTrue(has("korábbi adat") && has("nem töltődött le"), "from before vs never downloaded")
        XCTAssertTrue(app.buttons["statusRetry"].exists)
        keepScreenshot("p4-status-details")
    }

    /// #172 every section shown has nothing: one line says so, with the way to change them.
    func testHomeWithNothingToShow() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "noMessages", "FIRKA_HOME_SECTIONS": "messages"])
        _ = poll(5) { self.any("homeNothing").isHittable }  // the last test's sheet is gone
        keepScreenshot("qa-home-nothing")
        XCTAssertTrue(any("homeNothing").exists, "not a blank Home")
        XCTAssertTrue(app.buttons["customizeHome"].exists)
    }

    /// #231 #232 Home's "Összes …" rows alike, whole and tappable; messages by title, sender and day, never their text.
    func testP46Home() {
        continueAfterFailure = true
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades"]) { $1 })
        let grades = app.buttons["allGrades"], messages = app.buttons["allMessages"]
        XCTAssertTrue(shows(messages) && shows(grades))
        both("p46-home")
        XCTAssertEqual(grades.label, "Összes jegy")
        XCTAssertEqual(messages.label, "Összes üzenet")
        XCTAssertEqual(grades.frame.width, messages.frame.width, accuracy: 1, "one row like the other")
        XCTAssertEqual(grades.frame.height, messages.frame.height, accuracy: 2)
        let same = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Téli sportnap'"))
        XCTAssertEqual(same.count, 2, "two messages with one title and day: both there")
        XCTAssertTrue(same.element(boundBy: 0).label.contains("Varga Béla") && same.element(boundBy: 1).label.contains("Igazgatóság"), "told apart by the sender: \(same.element(boundBy: 0).label)")
        XCTAssertFalse(saying("Kedves Szülők").exists, "no text of the message")
        let onHome = rows("homeMessage").firstMatch.label
        messages.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        XCTAssertTrue(shows(app.navigationBars["Üzenetek"]), "the whole row opens the list")
        let inList = rows("messageRow").firstMatch
        XCTAssertTrue(shows(inList) && inList.label.hasPrefix(onHome), "the list's row, only without the text: \(onHome) / \(inList.label)")
        back()
        grades.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        XCTAssertTrue(shows(app.navigationBars["Összes jegy"]) && app.tabBars.buttons["Kezdőlap"].isSelected, "#256 like the others, over Home")
    }

    // MARK: Összes jegy

    /// #256 Home's "Összes jegy" is a page of Home's own: every visible grade, newest first, over a list that waits where it
    /// was; Jegyek keeps whatever was open there. The newest two grades are still to reveal (FIRKA_HIDE_NEWEST).
    func testHomeAllGrades() {
        continueAfterFailure = true
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "surprise,grades,messages", "FIRKA_HIDE_NEWEST": "2"]) { $1 })
        let all = app.buttons["allGrades"], home = app.tabBars.buttons["Kezdőlap"], page = app.navigationBars["Összes jegy"], row = rows("recentGradeRow")
        func reach() { scrollDown(6) { all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY } }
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
        both("p46-all-grades-home")
        all.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        guard shows(page) else { return XCTFail("the page over Home, not another tab") }
        XCTAssertTrue(home.isSelected, "still Kezdőlap")
        XCTAssertFalse(app.segmentedControls.firstMatch.exists || any("averageChart").exists || app.buttons["statsButton"].exists, "a list, nothing else")
        XCTAssertTrue(row.firstMatch.isHittable)
        let first = row.allElementsBoundByIndex.prefix(4).map { $0.label.replacingOccurrences(of: "\u{A0}", with: " ") }  // a date never breaks
        XCTAssertTrue(zip(first, ["dec. 5.", "dec. 4.", "dec. 3.", "dec. 2."]).allSatisfy { $0.contains($1) }, "newest first, without the two to reveal: \(first)")
        both("p46-all-grades")
        row.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítve"]) && home.isSelected, "the grade's detail")
        both("p46-all-grades-detail")
        back()
        XCTAssertTrue(shows(page) && row.firstMatch.isHittable, "back to the list")
        back()
        atHome(y, "back on Home")
        // a finger from the edge, and again and again
        for i in 1...3 {
            all.tap()
            XCTAssertTrue(shows(page) && shows(row.firstMatch), "opened \(i)")
            drag(from: CGVector(dx: 0, dy: 0.5), to: CGVector(dx: 0.9, dy: 0.5))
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
        for _ in 0..<3 { scrollUp() }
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
        textSize = Self.largestText
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "grades"]) { $1 })
        let all = app.buttons["allGrades"], row = rows("recentGradeRow").firstMatch
        scrollDown(14) { all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY }
        all.tap()
        guard shows(app.navigationBars["Összes jegy"]) else { return XCTFail("the page") }
        XCTAssertTrue(shows(row) && row.isHittable && row.label.contains("dec.\u{A0}7."), "the newest grade at once")
        both("p46-all-grades-large")
        scrollDown()
        rows("recentGradeRow").allElementsBoundByIndex.first { $0.isHittable }?.tap()
        XCTAssertTrue(shows(app.navigationBars.buttons["BackButton"].firstMatch))
        back()
        XCTAssertTrue(shows(app.navigationBars["Összes jegy"]))
    }

    /// #257 "Összes jegy" after a failed sync: said over the grades kept, until one succeeds (GradeSyncsDemo); a sync without
    /// everything but the grades is no failure of theirs; only grades still to reveal: nothing about them.
    func testAllGradesFailedRefresh() throws {
        continueAfterFailure = true
        launch(Self.december.merging(["FIRKA_DEMO": "gradeSyncs", "FIRKA_HOME_SECTIONS": "grades", "FIRKA_HIDE_NEWEST": "2"]) { $1 })
        let all = app.buttons["allGrades"], page = app.navigationBars["Összes jegy"], row = rows("recentGradeRow").firstMatch
        let warnings = app.staticTexts.matching(NSPredicate(format: "label == 'Nem sikerült frissíteni. A korábban letöltött jegyek láthatók.'"))
        func pull() {
            drag(row, to: app.tabBars.firstMatch, seconds: 0.6)
            idle()  // the refresh is over
        }
        func open() {
            scrollDown(14) { all.exists && all.frame.maxY < app.tabBars.firstMatch.frame.minY }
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
        both("p46-all-grades-failed")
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
        both("p46-all-grades-none")

        // the largest text
        textSize = Self.largestText
        relaunch([:])
        XCTAssertTrue(shows(app.tabBars.firstMatch))
        open()
        pull()
        XCTAssertTrue(shows(warnings.firstMatch))
        both("p46-all-grades-failed-large")
        let note = warnings.firstMatch.frame
        XCTAssertTrue(note.minX >= 0 && note.maxX <= app.frame.maxX && note.minY >= page.frame.maxY - 1, "whole: \(note)")
        scrollDown()
        XCTAssertTrue(rows("recentGradeRow").allElementsBoundByIndex.contains { $0.isHittable }, "the grades reachable under it")
    }

    // MARK: Search

    /// Search from Home's navigation bar: a subject by a student's word, a room's next lesson, nothing found; back to Home.
    func testSearchFromHome() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "1"])
        let search = app.buttons["homeSearch"]
        XCTAssertTrue(shows(search), "the search in Home's bar")
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(shows(field))
        field.typeText("matek")
        let first = app.buttons.matching(identifier: "searchResult").firstMatch
        // the results follow the typing a moment later
        until(NSPredicate(format: "label CONTAINS 'Matematika'"), first, "the subject first")
        keepScreenshot("p4-search-matek")
        keepDark("p4-search-matek-dark")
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
        field.buttons.firstMatch.tap()
        field.typeText("testnevelés jegy")  // the demo's newest two of that subject are still surprises
        // the grades alone: three rows, which is all a group shows, and with more of them "Mind (…)" beside its title
        XCTAssertTrue(poll(3) { self.app.staticTexts["Jegyek"].exists && !self.app.staticTexts["Órák"].exists }, "the typed words' results")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mind ('")).firstMatch.exists, "no hidden grade")
        app.navigationBars.buttons.firstMatch.tap()  // the field's own close: iOS hides Back while it's active
        let backButton = app.buttons["BackButton"].firstMatch
        if shows(backButton) { backButton.tap() }
        XCTAssertTrue(shows(app.buttons["homeSearch"]), "back on Home, as it was")
    }

    func testSearchLargestText() {
        textSize = Self.largestText
        launch(["FIRKA_DEMO": "1"])
        app.buttons["homeSearch"].tap()
        app.searchFields.firstMatch.typeText("matek")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "searchResult").firstMatch))
        keepScreenshot("p4-search-large")
    }

    // MARK: Személyre szabás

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
        now.switches.firstMatch.flip()
        XCTAssertEqual(now.value as? String, "0")
        tab("Kezdőlap")
        XCTAssertTrue(gone(app.buttons["nowCard"]), "hidden at once, no relaunch")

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
            _ = poll(3) { cancel.isHittable && confirm.isHittable }
            XCTAssertTrue(cancel.isHittable && confirm.isHittable && confirm.label == "Visszaállítás", "both actions")
            keepScreenshot(shot)
        }
        openAlert("reset-alert-light")
        XCTAssertTrue(noneOfTheRemoved(), "not further down either")
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(gone(alert))

        // dark: picked here, which Mégse must keep too
        let picker = app.buttons["appearancePicker"]
        scrollUp(4) { reachable(picker) }
        picker.tap()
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

    /// #128 #129 Személyre szabás without Órarend and Adatvédelem: no weekend, teacher, room or privacy switch; an older
    /// version's Mindig and hidden room change nothing (the timetable keeps Automatikus, rows show the room).
    func testSimplifiedPersonalization() {
        // typed as the old version saved them (a plain "YES" would be a string, which no Bool read accepts)
        app.launchArguments += ["-timetableWeekends", "<true/>", "-timetableRoom", "<false/>", "-timetableTeacher", "<false/>"]
        launch()
        openPersonalization()
        for id in ["weekendsPicker", "showRoom"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].exists, id)
        }
        XCTAssertFalse(app.staticTexts["Órarend"].exists || app.staticTexts["Adatvédelem"].exists)
        XCTAssertTrue(app.switches["collapseFinished"].exists && app.buttons["resetPersonalization"].exists)
        keepScreenshot("personalization")

        let alert = app.alerts.firstMatch
        reveal(app.buttons["resetPersonalization"]).tap()
        XCTAssertTrue(shows(alert))
        XCTAssertTrue(alert.staticTexts["A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak."].exists)
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(gone(alert))

        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        XCTAssertTrue(shows(row) && row.label.contains("terem:"), "the room, whatever was saved: \(row.label)")
        XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "day").count, 6, "no free weekend columns")
    }

    /// In every theme: a lesson still swipes open to be hidden, the week still pages by its strip, and a message's page stands
    /// on the theme's ground.
    func testListsWorkInEveryTheme() {
        continueAfterFailure = true
        let now = iso(Self.monday.addingTimeInterval(34 * 3600))
        for theme in ["kihegyezve", "kockas", "negyvenot", "merleg"] {
            launch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Órarend")
            let row = rows("lessonRow").element(boundBy: 3)
            XCTAssertTrue(shows(row), theme)
            row.swipeLeft()
            let hide = app.buttons["Elrejtés"].firstMatch
            XCTAssertTrue(shows(hide), "\(theme): the swipe's action")
            keepScreenshot("\(theme)-huzas")
            row.swipeRight()
            let before = rows("day").matching(NSPredicate(format: "isSelected == true")).firstMatch.label
            rows("day").element(boundBy: 2).swipeLeft()
            XCTAssertTrue(poll(3) { self.rows("day").matching(NSPredicate(format: "isSelected == true")).firstMatch.label != before }, "\(theme): the strip's swipe")
            rows("lessonRow").element(boundBy: 1).tap()
            XCTAssertTrue(shows(app.staticTexts["Időpont"]), "\(theme): a tap opens the lesson")
            _ = poll(2) { clockContrast() > 0.4 }  // the bar's colours come with the page
            XCTAssertGreaterThan(clockContrast(), 0.4, "\(theme): the status bar's clock reads on the page")
            keepScreenshot("\(theme)-ora")
            back()
            tab("Egyebek")
            app.buttons["Üzenetek, feljegyzések"].tap()
            keepScreenshot("\(theme)-uzenetek")
            app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch.tap()
            XCTAssertTrue(shows(app.buttons["messageStar"]), theme)
            if Self.pictures { sleep(1) }  // its text
            keepScreenshot("\(theme)-uzenet")
        }
    }

    /// How far the status bar's clock stands out from the ground beside it (luminance, 0…1).
    private func clockContrast() -> Double {
        let shot = XCUIScreen.main.screenshot(), ground = luminance(pixel(shot, CGPoint(x: 100, y: 22)))
        return stride(from: 34.0, to: 76, by: 0.7).map { abs(luminance(pixel(shot, CGPoint(x: $0, y: 22))) - ground) }.max() ?? 0
    }

    /// Téma: the four of them, each applied at once to the page's own bar, the lists and the tabs behind it, and kept.
    func testThemePicker() {
        launch()
        openPersonalization()
        let link = app.buttons["themeLink"]
        XCTAssertTrue(shows(link) && link.label.contains("Kihegyezve"), "the default: \(link.label)")
        XCTAssertFalse(app.buttons["accentPicker"].exists, "the theme brings the accent")
        link.tap()
        XCTAssertTrue(shows(app.buttons["theme-kihegyezve"]) && app.buttons["theme-kihegyezve"].isSelected)
        keepScreenshot("theme-picker")
        for (id, title) in [("negyvenot", "Negyvenöt"), ("merleg", "Mérleg"), ("kockas", "Kockás füzet")] {
            app.buttons["theme-\(id)"].tap()
            XCTAssertTrue(poll(3) { app.buttons["theme-\(id)"].isSelected } && !app.buttons["theme-kihegyezve"].isSelected, title)
            keepScreenshot("theme-picker-\(id)")
        }
        back()
        XCTAssertTrue(shows(link) && link.label.contains("Kockás füzet"), link.label)
        tab("Kezdőlap")
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        keepScreenshot("theme-applied")
        // lists already on screen get the new cards too, not only the new ground
        let row = app.buttons.matching(identifier: "newGradeRow").firstMatch, shot = XCUIScreen.main.screenshot()
        let card = luminance(pixel(shot, CGPoint(x: row.frame.midX, y: row.frame.minY + 4)))
        XCTAssertGreaterThan(card, luminance(pixel(shot, CGPoint(x: 4, y: row.frame.midY))) + 0.03, "a white card on the paper")

        // a row darkens under the finger, as iOS's own do: the theme's card must not cover that
        tab("Egyebek")
        XCTAssertTrue(shows(link))
        settle(link)
        let at = CGPoint(x: link.frame.midX, y: link.frame.midY)
        let before = luminance(pixel(XCUIScreen.main.screenshot(), at))
        nonisolated(unsafe) var during: XCUIScreenshot?
        let timer = Timer(timeInterval: 0.7, repeats: false) { _ in MainActor.assumeIsolated { during = XCUIScreen.main.screenshot() } }
        RunLoop.main.add(timer, forMode: .common)
        link.press(forDuration: 1.4)
        if let during { XCTAssertLessThan(luminance(pixel(during, at)), before - 0.05) } else { XCTFail("no picture while pressed") }
    }

    // A theme's screens to put beside its design, light and dark: the design's own day and moment, then what it doesn't show.
    // Nothing but those pictures: skipped in a run that takes none.
    func testScreensKihegyezve() throws { try themeScreens("kihegyezve") }
    /// The lesson card ends round: what follows is a card of its own, not one cut off at it. (Kockás füzet's rows are tiles, each apart;
    /// Mérleg has no card, only lines.)
    func testRetryStandsApartFromTheLessonCard() {
        for theme in ["kihegyezve", "negyvenot"] {
            launch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(7 * 86400 + 10 * 3600))], on: "Kezdőlap")  // next week's Monday, not synced since
            let retry = app.buttons["homeRetry"], card = app.cells.containing(.button, identifier: "nowCard").firstMatch
            XCTAssertTrue(shows(retry) && shows(card))
            // a note may come first, on when the timetable is from
            let end = card.frame.maxY, next = app.cells.allElementsBoundByIndex.map(\.frame.minY).filter { $0 >= end - 1 }.min()
            XCTAssertGreaterThanOrEqual((next ?? end) - end, 8, theme)
        }
    }

    /// Without cards only the room between them tells two groups apart: a title's, or as much before one without a title.
    func testNegyvenotSetsGroupsApart() {
        func gap(_ above: XCUIElement, _ below: XCUIElement) -> CGFloat {
            XCTAssertTrue(shows(above) && shows(below))
            let cells = app.cells, a = cells.containing(NSPredicate(format: "identifier == %@", above.identifier)).firstMatch, b = cells.containing(NSPredicate(format: "identifier == %@", below.identifier)).firstMatch
            return b.frame.minY - a.frame.maxY
        }
        launch(["FIRKA_THEME": "negyvenot"], on: "Egyebek")
        XCTAssertGreaterThanOrEqual(gap(app.buttons["addAccount"], app.buttons["messagesMenu"]) - 2 * app.buttons["Számonkérések"].frame.height, 20, "Egyebek")
        app.buttons["messagesMenu"].tap()
        XCTAssertGreaterThanOrEqual(gap(app.buttons["sentMessages"], rows("messageRow").firstMatch), 20, "Üzenetek")
        app.buttons["composeMessage"].tap()
        XCTAssertGreaterThanOrEqual(gap(any("composeSubject"), any("composeText")), 20, "Új üzenet")
    }

    /// The black average card goes under Jegyek's bar without a trace; sideways the line of the time now goes under the lessons.
    func testNegyvenotBarAndTimeLine() {
        let now = iso(Self.monday.addingTimeInterval(34 * 3600))
        launch(["FIRKA_THEME": "negyvenot", "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Jegyek")
        XCTAssertTrue(shows(app.buttons["Legutóbbiak"]))
        drag(from: CGVector(dx: 0.985, dy: 0.78), to: CGVector(dx: 0.985, dy: 0.4), seconds: 0.6)
        still()
        keepScreenshot("negyvenot-bar")
        let shot = XCUIScreen.main.screenshot(), bar = app.navigationBars.firstMatch.frame
        let ground = luminance(pixel(shot, CGPoint(x: 4, y: app.frame.midY)))
        XCTAssertLessThan(luminance(pixel(shot, CGPoint(x: app.frame.midX, y: bar.maxY + 14))), 0.1, "the card reaches under the bar")
        for x in [0.15, 0.3, 0.7] { XCTAssertEqual(luminance(pixel(shot, CGPoint(x: app.frame.width * x, y: bar.minY + 6))), ground, accuracy: 0.03, "\(x)") }
        tab("Órarend")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(shows(any("weekGrid")))
        still()
        keepScreenshot("negyvenot-sideways")
    }

    func testScreensKockas() throws { try themeScreens("kockas") }
    func testScreensNegyvenot() throws { try themeScreens("negyvenot") }
    func testScreensMerleg() throws { try themeScreens("merleg") }

    private func themeScreens(_ theme: String) throws {
        try XCTSkipUnless(Self.pictures, "a run without pictures")
        continueAfterFailure = true
        let tuesday = Self.monday.addingTimeInterval(24 * 3600)
        let at = { (minute: Double) in self.iso(tuesday.addingTimeInterval(minute * 60)) }
        let start = { (minute: Double, more: [String: String]) in
            self.launch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": at(minute), "FIRKA_TIMETABLE_ENTRY_NOW": at(minute)].merging(more) { $1 })
        }
        let keep = { (name: String) in
            for dark in [false, true] {
                XCUIDevice.shared.appearance = dark ? .dark : .light
                Thread.sleep(forTimeInterval: 0.4)  // the switch's fade
                self.keepScreenshot("\(theme)-\(name)-\(dark ? "dark" : "light")")
            }
            XCUIDevice.shared.appearance = .light
        }
        // the design's five, at 10:00 in the third lesson
        start(600, [:])
        tab("Kezdőlap")
        XCTAssertTrue(shows(app.buttons["nowCard"]))
        keep("home")
        scrollDown()
        keep("home-lejjebb")
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        keep("orarend")
        start(600, ["FIRKA_HIDE_NEWEST": "0"])
        tab("Jegyek")
        keep("jegyek")
        openMath()
        keep("biologia")
        scrollDown()
        keep("biologia-lejjebb")
        back()
        openPersonalization()
        keep("beallitas")
        back()
        keep("beallitasok")
        // the rest
        tab("Hiányzások")
        keep("hianyzasok")
        tab("Egyebek")
        tab("Egyebek")
        keep("egyebek")
        tab("Órarend")
        app.buttons["Hónap"].tap()
        keep("honap")
        app.buttons["Hét"].tap()
        for (name, minute) in [("szunet", 530.0), ("elotte", 450), ("utana", 900)] {  // a break, before school, after it
            start(minute, [:])
            tab("Kezdőlap")
            XCTAssertTrue(shows(app.buttons["nowCard"]), name)
            keep("home-\(name)")
        }
        start(530, [:])
        tab("Órarend")
        keep("orarend-szunet")
        textSize = Self.largestText
        relaunch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": at(600), "FIRKA_TIMETABLE_ENTRY_NOW": at(600)], on: "Kezdőlap")
        keep("nagy-home")
        tab("Órarend")
        keep("nagy-orarend")
        tab("Jegyek")
        scrollDown()
        keep("nagy-jegyek")
    }

    // MARK: Home section order (#105)

    private var homeSectionRows: [XCUIElementSnapshot] { all(.switch).filter { $0.identifier.hasPrefix("homeSection-") } }

    /// Kezdőlap szakaszai, top to bottom.
    private var homeSectionOrder: [String] {
        homeSectionRows.sorted { $0.frame.minY < $1.frame.minY }.map { String($0.identifier.dropFirst("homeSection-".count)) }
    }

    /// Waits for the list to settle into `want` (rows animate into place), then checks it.
    private func expectHomeSectionOrder(_ want: [String], _ message: String) {
        _ = poll(3) { homeSectionOrder == want }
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
        for id in ["now", "surprise", "today", "tests", "absences"] { app.switches["homeSection-\(id)"].switches.firstMatch.flip() }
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
        launch(["FIRKA_STILL": "1"])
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
        _ = poll(3) { alert.buttons["Mégse"].isHittable && confirm.isHittable }
        keepScreenshot("home-reset-alert")
        alert.buttons["Mégse"].tap()
        XCTAssertTrue(gone(alert))
        for _ in 0..<3 { scrollUp() }
        XCTAssertEqual(homeSectionOrder, moved, "Mégse: the order stays")
        switchesKept("Mégse")
        reveal(app.buttons["resetHome"]).tap()
        XCTAssertTrue(shows(alert))
        confirm.tap()
        XCTAssertTrue(gone(alert))
        for _ in 0..<3 { scrollUp() }
        expectHomeSectionOrder(["now", "surprise", "today", "tests", "homework", "grades", "messages", "absences"], "the default order")
        XCTAssertEqual(switchedOff(), ["homeSection-absences", "homeSection-messages"], "the default visibility")
    }

    // MARK: Widgets and the Live Activity

    /// The widget's and the Live Activity's own views (FIRKA_WIDGET_GALLERY), one state each.
    func testWidgetGallery() {
        continueAfterFailure = true
        for state in ["before", "lesson", "break", "free", "subst", "last", "after", "stale", "hidden", "noMore", "unknown"] {
            relaunch(["FIRKA_WIDGET_GALLERY": state])
            XCTAssertTrue(shows(any("galleryState")), state)
            if state == "free" { XCTAssertTrue(any("gallery-systemSmall").label.contains("LYUKASÓRA"), any("gallery-systemSmall").label) }
            // #188a the phone's view (the day's bars) first, the design only marked as such; the last lesson has no gap
            if ["free", "break", "lesson"].contains(state) { XCTAssertTrue(any("galleryActivity").exists && any("galleryActivityDesign").exists, state) }
            if state == "last" { XCTAssertTrue(any("galleryActivity").exists && !any("galleryActivityDesign").exists) }
            if state == "lesson" { XCTAssertFalse(any("gallery-systemSmall").label.contains("LYUKASÓRA")) }
            keepScreenshot("p4-gallery-\(state)")
            if ["lesson", "free", "last"].contains(state) {
                scrollDown()
                keepScreenshot("p4-gallery-\(state)-large")
            }
            if ["lesson", "free"].contains(state) {
                XCUIDevice.shared.appearance = .dark
                // the app follows a moment later: until the page's margin, its background, is dark on screen
                let dark = { self.luminance(self.pixel(XCUIScreen.main.screenshot(), CGPoint(x: 6, y: self.app.frame.midY))) < 0.1 }
                XCTAssertTrue(poll(3, dark), "\(state): the gallery in dark mode")
                keepScreenshot("p4-gallery-\(state)-dark")
                XCUIDevice.shared.appearance = .light
            }
        }
        textSize = Self.largestText
        relaunch(["FIRKA_WIDGET_GALLERY": "subst"])
        XCTAssertTrue(shows(app.staticTexts["subst"]))
        settle(any("gallery-systemSmall"))
        keepScreenshot("p4-gallery-subst-largest")
    }

    /// Homework ticked off on its page leaves Home and folds into the list's "Kész"; taken back, it returns;
    /// a swipe on its row ticks it too.
    func testHomeworkTick() {
        // Monday: the demo's maths homework is due that week's Friday, past on a weekend
        let monday = Calendar(identifier: .iso8601).dateInterval(of: .weekOfYear, for: Date())!.start
        launch(["FIRKA_HOME_NOW": ISO8601DateFormatter().string(from: monday.addingTimeInterval(8 * 3600))])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tankönyv 42'")).firstMatch
        XCTAssertTrue(reveal(row).exists, "the open homework on Home")
        row.tap()
        let tick = app.buttons["homeworkTick"]
        XCTAssertTrue(shows(tick) && tick.label == "Kész vagyok vele", tick.label)
        tick.tap()
        XCTAssertEqual(tick.label, "Mégsincs kész")
        both("homework-page")
        back()
        XCTAssertTrue(gone(row), "gone from Home")

        tab("Egyebek")
        app.buttons["Házi feladatok"].tap()
        let done = app.staticTexts["doneHomework"]
        XCTAssertTrue(shows(done))
        XCTAssertFalse(row.exists, "Kész starts closed")
        done.tap()
        XCTAssertTrue(shows(row) && row.label.contains("Kész"), row.label)
        both("homework-list")
        row.tap()
        tick.tap()
        XCTAssertEqual(tick.label, "Kész vagyok vele")
        back()
        XCTAssertTrue(shows(row) && !row.label.contains("Kész"), "back among the upcoming ones")
        row.swipeLeft()
        app.buttons["Kész vagyok vele"].tap()
        tab("Kezdőlap")
        XCTAssertTrue(gone(row), "ticked by the swipe")
    }
}
