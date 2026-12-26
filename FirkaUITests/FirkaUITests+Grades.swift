import XCTest

/// Jegyek: subjects, charts, the report card, the statistics, a university's grades.
extension FirkaUITests {
    func testGradesNeverLoadedOfferRetry() {
        launch(["FIRKA_DEMO": "offlineFirst"])
        tab("Jegyek")
        let failed = app.staticTexts["Nem sikerült betölteni"]
        XCTAssertTrue(shows(failed, timeout: 10), "nothing has loaded yet: not \"no grades\"")
        XCTAssertFalse(app.staticTexts["Még nincs jegyed"].exists)
        app.buttons["listRetry"].tap()
        XCTAssertTrue(shows(failed, timeout: 10), "still offline")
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

    func testSubjectAndGradeDetail() {
        launch()
        tab("Jegyek")
        let picker = app.buttons["Legutóbbiak"]
        scrollDown(4) { picker.exists }
        XCTAssertTrue(picker.exists)
        XCTAssertFalse(app.buttons["Bizonyítvány"].exists, "no term grades in the demo: no report card tab")
        tab("Kezdőlap")
        openMath()
        let grade = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Témazáró'")).firstMatch
        scrollTo(grade)  // below the subject's Statisztika section
        grade.tap()
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Kovács Anna'")).firstMatch),
                      "the grade's teacher on the detail screen")
    }

    /// A subject's goal: the grades that reach it, for the weight picked in "Mi lenne, ha…"; saved, and removable.
    func testGoalPlanner() {
        launch()
        openMath()  // 5, 5, 3, 3, all at 200%: 4,00
        let set = app.buttons["goalSet"], stepper = app.steppers["goalStepper"], reached = app.staticTexts["goalReached"]
        let rows = app.staticTexts.matching(identifier: "goalRow"), remove = app.buttons["goalRemove"]
        func says(_ text: [String], _ message: String) {
            XCTAssertTrue(poll(3) { rows.allElementsBoundByIndex.map(\.label) == text }, "\(message): \(rows.allElementsBoundByIndex.map(\.label))")
        }
        scrollTo(set)
        set.tap()
        scrollTo(remove)
        says(["8 db 5-ös"], "the next better grade, 5 from 4,50")
        XCTAssertFalse(app.staticTexts["goalWeight"].exists, "100%: the weight goes unsaid")
        keepScreenshot("goal-light")
        XCUIDevice.shared.appearance = .dark
        Thread.sleep(forTimeInterval: 1)  // the app repaints after the call returns
        keepScreenshot("goal-dark")
        XCUIDevice.shared.appearance = .light
        let heavy = app.buttons["200%"]
        scrollUp(4) { heavy.exists && heavy.isHittable }
        heavy.tap()
        scrollTo(remove)
        says(["4 db 5-ös"], "at 200%")
        XCTAssertEqual(app.staticTexts["goalWeight"].label, "200%-os jegyekkel számolva.")
        stepper.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(shows(reached), "a 4 is there already")
        XCTAssertEqual(rows.count, 0)
        app.buttons["Átlag"].tap()
        XCTAssertTrue(shows(reached), "the same aim as an average: 3,50")
        for _ in 0..<11 { stepper.buttons.element(boundBy: 1).tap() }
        scrollTo(remove)
        says(["1 db 5-ös"], "4,05 at 200%")
        // saved: there again on the page opened anew
        back()
        openMath()
        scrollTo(remove)
        says(["1 db 5-ös"], "4,05 at 100%, the page's weight anew")
        XCTAssertFalse(app.staticTexts["goalWeight"].exists)
        remove.tap()
        XCTAssertTrue(shows(set) && !stepper.exists, "removed")
        // the largest text: nothing cut
        textSize = Self.largestText
        relaunch([:])
        openMath()
        scrollTo(set, 20)
        set.tap()
        scrollTo(app.staticTexts["goalRow"].firstMatch, 8)
        says(["8 db 5-ös"], "at the largest text")
        both("goal-large")
    }

    func testWhatIfWithAWeightAndRemovingOne() {
        launch()
        openMath()
        let weight = app.buttons["200%"]
        scrollDown(4) { weight.exists && weight.isHittable }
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
        XCTAssertTrue(gone(hint), "the last one gone: the hint too")
        XCTAssertTrue(app.buttons["whatIf1"].exists && app.buttons["200%"].exists, "the weights and grades stay")
    }

    /// #255 the class average's number once: in its row; the chart's key names the line (VoiceOver reads the line's value),
    /// the comparison gives the difference. An earlier sync's said as such; nothing where a school hides them.
    func testClassAverageSaidOnce() {
        continueAfterFailure = true
        let key = any("classLine"), mark = { (name: String) in self.app.otherElements.matching(NSPredicate(format: "label == %@", name)).firstMatch }
        func shown(_ number: String) -> [String] { all(.staticText).map(\.label).filter { $0.contains(number) } }
        func open(_ subject: String) {
            let r = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(subject),")).firstMatch
            scrollTo(r)
            r.tap()
            XCTAssertTrue(shows(app.navigationBars[subject]))
        }
        relaunch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        XCTAssertTrue(shows(any("gradesClassAverage")) && app.staticTexts["9 közös tantárgy alapján"].exists, "the summary's row, with what it covers")
        both("p46-class-summary")
        XCTAssertEqual(key.label, "Jelenlegi osztályátlag")
        XCTAssertEqual(shown("3,78").count, 1, "\(shown("3,78"))")
        XCTAssertEqual(mark("Jelenlegi osztályátlag").value as? String, "3,78", "VoiceOver has the line's value")
        open("Biológia")
        XCTAssertTrue(shows(app.staticTexts["Átlagba számító jegyek"]), "the page is all there")
        XCTAssertTrue(any("subjectClassAverage").label.contains("3,76"), any("subjectClassAverage").label)
        XCTAssertEqual(key.label, "Jelenlegi osztályátlag")
        let difference = any("subjectClass")
        scrollTo(difference)
        both("p46-class-subject")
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
        XCTAssertTrue(shows(app.staticTexts["Átlagba számító jegyek"]), "the page is all there")
        XCTAssertFalse(any("subjectClassAverage").exists, "no class average row")
        scrollTo(any("subjectNextGrade"))
        XCTAssertFalse(any("subjectClassAverage").exists || key.exists || difference.exists)
        // the largest text
        textSize = Self.largestText
        relaunch(["FIRKA_DEMO": "stats"])
        tab("Jegyek")
        scrollTo(key, 14)
        both("p46-class-large")
        open("Biológia")
        scrollTo(difference, 20)
        both("p46-class-large-subject")
    }

    /// #160a an average a weightless grade stands in for doesn't claim to rest on 0 grades: overall and the subject's.
    func testFallbackAverageWording() {
        continueAfterFailure = true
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

    func testReportCard() {
        launch(["FIRKA_DEMO": "reportCard"])
        tab("Jegyek")
        let card = app.buttons["Bizonyítvány"]
        scrollDown(4) { card.exists }  // the picker sits under the chart
        card.tap()
        XCTAssertTrue(shows(app.staticTexts["Félév"]))
        XCTAssertTrue(shows(app.staticTexts["Év vége"]))
        // AUD-015 three subjects have their half-year grade, the others still their half-year forecast
        let expected = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'várható '")), half = app.staticTexts["Félév"].frame
        XCTAssertTrue(shows(expected.firstMatch))
        scrollDown()
        let columns = Set(expected.allElementsBoundByIndex.filter { $0.exists }.map { abs($0.frame.midX - half.midX) < 12 })
        XCTAssertEqual(columns, [true, false], "forecasts in both columns, each subject's own")
        both("p46-report-card-forecast")
    }

    /// #206 #207 the absence counters, the grade distribution and the report card, at the ordinary and the largest text size,
    /// light and dark.
    func testCountersAndReportCardAtLargestText() {
        continueAfterFailure = true
        for size in ["standard", "largest"] {
            if size == "largest" { textSize = Self.largestText }
            relaunch(["FIRKA_DEMO": "reportCard"])
            tab("Hiányzások")
            XCTAssertTrue(shows(any("absenceSummary")) && saying("Igazolandó: 0 óra").exists)
            both("qa-absences-\(size)")
            tab("Jegyek")
            scrollTo(app.staticTexts["5-ös"].firstMatch, 4)
            XCTAssertTrue(app.staticTexts["5-ös"].firstMatch.exists)
            both("qa-distribution-\(size)")
            let card = app.buttons["Bizonyítvány"]
            scrollTo(card, 6)
            card.tap()
            scrollDown()
            both("qa-report-card-\(size)")
        }
    }

    /// #253 a grade's row at the largest text: the subject across the row, whole words, all of its details; at ordinary text one line.
    func testP46GradeRow() {
        continueAfterFailure = true
        let env = Self.december.merging(["FIRKA_HOME_SECTIONS": "grades"]) { $1 }
        let row = { (name: String) in self.app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'Röpdolgozat'", name)).firstMatch }
        relaunch(env)
        var spoken: [String: String] = [:]
        for name in ["Irodalom", "Mozgóképkultúra"] {
            XCTAssertTrue(shows(row(name)), name)
            spoken[name] = row(name).label
        }
        XCTAssertLessThan(row("Irodalom").frame.height, 70, "the compact row at ordinary sizes")
        both("p46-graderow-normal")
        textSize = Self.largestText
        relaunch(env)
        for name in ["Irodalom", "Mozgóképkultúra"] {
            let r = row(name)
            scrollTo(r, 14)
            XCTAssertTrue(shows(r), name)
            settle(r)
            let title = r.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            both("p46-graderow-large-\(name == "Irodalom" ? "short" : "long")")
            XCTAssertTrue(title.exists && title.frame.width > r.frame.width * 0.5, "\(name): \(title.exists ? "\(title.frame)" : "-") in \(r.frame)")
            if name == "Irodalom" { XCTAssertLessThan(title.frame.height, 90, "one line: \(title.frame)") }
            XCTAssertEqual(r.label, spoken[name], "VoiceOver says the same")
        }
        for _ in 0..<3 { scrollUp() }
        row("Irodalom").tap()
        XCTAssertTrue(shows(app.buttons["BackButton"].firstMatch), "opens the grade")
        // a weight, a half-year grade, and the ones still to reveal, which say nothing of their value
        relaunch(["FIRKA_DEMO": "reportCard", "FIRKA_HOME_SECTIONS": "grades"])
        scrollTo(app.buttons.matching(NSPredicate(format: "label CONTAINS '200%'")).firstMatch, 14)
        both("p46-graderow-large-weight")
    }

    // MARK: The average chart

    /// The chart readout keeps one even background (light and dark, first, middle and last point, large text) and
    /// stays inside the chart. The point is picked at launch (FIRKA_CHART_PICK).
    func testChartReadoutReadable() {
        launch(["FIRKA_CHART_PICK": "last"])  // each pick below then changes the readout: first, middle, last, first…
        var problems: [String] = []
        func check(_ name: String) {
            let readout = app.descendants(matching: .any)["chartReadout"], chart = app.otherElements["averageChart"].firstMatch
            let swiped = scrollDown(4) { readout.exists && readout.isHittable }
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
        textSize = "UICTContentSizeCategoryAccessibilityL"
        relaunch(["FIRKA_CHART_PICK": "last"])
        XCUIDevice.shared.appearance = .light
        tab("Jegyek")
        check("összesített, last, nagy betű")
        openMath()
        check("matematika, last, nagy betű")
        XCTAssertEqual(problems, [])
    }

    /// #127 #137 the average chart in its grades' colours at the student's thresholds, the threshold changed in Beállítások
    /// (its stepper, as the student does): Történelem's 4,50 is a 5 by default, a 4 once 5 starts at 4,75, and its chart
    /// loses the green end; Matematika's crossing from green to lime moves left. Light and dark.
    func testChartFollowsRounding() {
        // the demo's reset keeps the rounding: start from the defaults (typed, as the app saves them), whatever a run left
        app.launchArguments += (1...4).flatMap { ["-rounding\($0)", "<real>0.5</real>"] }
        launch(["FIRKA_CHART_RUNS": "1"])
        let runs = app.descendants(matching: .any)["chartRuns"], expected = app.descendants(matching: .any)["subjectExpectedGrade"]
        func text(_ e: XCUIElement) -> String { "\(e.label) \(e.value as? String ?? "")" }
        func open(_ subject: String) {
            tab("Jegyek")
            if app.navigationBars.buttons.firstMatch.exists && !app.navigationBars["Jegyek"].exists { back() }
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(subject),")).firstMatch
            scrollTo(row, 6)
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
        scrollTo(five, 8)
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

    /// #239 on Jegyek, a subject's page and the statistics: every date centred under its own grid line, no empty band above the
    /// plot, and the axis' numbers as clear after switching light and dark on screen as on a fresh screen.
    func testP46AverageChart() {
        continueAfterFailure = true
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
        launch()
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

    /// #251 four long dates in four days: none touches the next, each under its own day's line, at ordinary, the largest ordinary and
    /// the largest text; the months' numbers apart too.
    func testP46ShortChart() {
        continueAfterFailure = true
        let sizes = [("normal", "UICTContentSizeCategoryL"), ("xxxl", "UICTContentSizeCategoryXXXL"), ("ax1", "UICTContentSizeCategoryAccessibilityM"),
                     ("ax5", "UICTContentSizeCategoryAccessibilityXXXL")]
        for (name, size) in sizes {
            textSize = size
            relaunch(Self.december.merging(["FIRKA_DEMO": "shortSeptember", "FIRKA_CHART_PLOT": "1"]) { $1 })
            tab("Jegyek")
            let plot = any("chartPlot"), chart = any("averageChart")
            scrollTo(chart)
            guard shows(plot) else { XCTFail("\(name): no chart"); continue }
            settle(plot)
            let ticks = plot.label.split(separator: " ").compactMap { Double($0) }.map { plot.frame.minX + $0 }
            let labels = all(.staticText).filter { $0.identifier == "chartDate" }.map { ($0.label, $0.frame) }.sorted { $0.1.minX < $1.1.minX }
            keepScreenshot("p46-short-\(name)")
            if name == "xxxl" { both("p46-short-xxxl") }
            XCTAssertFalse(labels.isEmpty, name)
            for (a, b) in zip(labels, labels.dropFirst()) { XCTAssertGreaterThan(b.1.minX - a.1.maxX, 3, "\(name): \(a) \(b)") }
            for (text, f) in labels {
                // its day's own mark: four daily ones at ordinary sizes, the 10th first
                let n = Int(text.filter(\.isNumber)) ?? 0, at = ticks.count == 4 && (10...13).contains(n) ? ticks[n - 10] : f.midX
                XCTAssertTrue(abs(f.midX - at) < 1.5 || abs(f.maxX - chart.frame.maxX) < 1.5 || abs(f.minX - chart.frame.minX) < 1.5, "\(name): \(text) \(f) under \(at)")
            }
        }
        textSize = "UICTContentSizeCategoryXXXL"
        for demo in ["december", "manyMonths"] {
            relaunch(["FIRKA_DEMO": demo])
            openStats()
            app.buttons["Tanév"].tap()
            scrollTo(any("monthGrades"), 14)
            app.buttons["Átlag"].tap()
            both("p46-months-xxxl-\(demo.lowercased())")
        }
    }

    /// #212 at the largest text the chart on screen is one to read: a real plot, its three y labels apart, and the class
    /// average's legend whole and below the chart (`legend`: there is one). Light and dark screenshots.
    private func checkLargeChart(_ name: String, legend: Bool) {
        let chart = any("averageChart"), plot = any("chartPlot"), line = any("classLine")
        let bottom = app.tabBars.firstMatch.frame.minY
        scrollDown(14) { plot.exists && (legend ? line : chart).exists && (legend ? line : chart).frame.maxY < bottom }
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
        let names = ["Matematika", "Magyar nyelv és irodalom", "Testnevelés"]
        let row = { (name: String) in self.app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(name),")).firstMatch }
        var spoken: [String: String] = [:], heights: [String: CGFloat] = [:]
        func eachRow(_ size: String, _ check: (String, XCUIElement) -> Void) {
            for (i, name) in names.enumerated() {
                let r = row(name)
                scrollDown(14) { r.exists && r.frame.maxY < app.tabBars.firstMatch.frame.minY }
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
        XCTAssertTrue(heights.values.allSatisfy { $0 < 100 }, "the compact rows: \(heights)")

        textSize = Self.largestText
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
        scrollUp(14) { math.exists && math.isHittable }
        math.tap()
        XCTAssertTrue(shows(app.navigationBars["Matematika"]))
        checkLargeChart("subject", legend: true)
        // without class averages, opened in dark mode, a point picked: its readout above the line, on the screen
        XCUIDevice.shared.appearance = .dark
        relaunch(["FIRKA_CHART_PLOT": "1", "FIRKA_CHART_PICK": "middle", "FIRKA_DEMO": "noClassAverages"])
        tab("Jegyek")
        let readout = any("chartReadout")
        scrollDown(14) { readout.exists && any("chartPlot").frame.maxY < app.tabBars.firstMatch.frame.minY - 90 }
        XCTAssertTrue(shows(readout))
        settle(readout)
        keepScreenshot("chart-opened-dark")
        XCTAssertTrue(any("chartPlot").frame.insetBy(dx: -1, dy: -1).contains(readout.frame), "#239 the readout \(readout.frame) inside the plot \(any("chartPlot").frame)")
        checkLargeChart("overall-no-class", legend: false)
    }

    // MARK: Statistics (FIRKA_DEMO=stats: Nagy László's year to 16 April 2027, two grades still hidden)

    func testStatisticsOverview() {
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
        XCTAssertTrue(any("subjectChange").label.contains("az elmúlt 3 hónapban") && !any("subjectChange").label.contains(" óta"), "one time, not two: \(any("subjectChange").label)")
        keepScreenshot("stats-subject-section")
        scrollTo(app.buttons["subjectStatsDetails"])
        app.buttons["subjectStatsDetails"].tap()
        XCTAssertTrue(shows(statsHeader) && statsHeader.label.contains("Tantárgyi átlag"), statsHeader.label)
        XCTAssertTrue(any("statsChange").exists, "a subject's change has its own row too")
        scrollTo(any("monthsChart"))
        XCTAssertTrue(any("monthsChart").exists)
        keepScreenshot("stats-subject-details")
    }

    func testStatisticsLargestText() {
        textSize = Self.largestText
        launch(["FIRKA_DEMO": "stats", "FIRKA_CHART_PLOT": "1"])
        openStats()
        XCTAssertTrue(statsHeader.isHittable && statsHeader.label.contains("Összesített átlag"), statsHeader.label)
        keepScreenshot("stats-large")
        checkLargeChart("stats", legend: false)
        scrollTo(app.buttons["nextMonth"], 20)
        XCTAssertTrue(app.buttons["previousMonth"].isHittable && monthTitle.label.hasPrefix("Kiválasztott hónap:"), monthTitle.label)
        keepScreenshot("stats-months-large")
        let all = app.buttons["statsAllSubjects"]
        scrollUp(16) { all.exists && all.isHittable }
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

    /// #164–#168 at a glance: the month's grades in words, month names for VoiceOver.
    func testStatisticsReadability() {
        continueAfterFailure = true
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
    }

    /// #236–#241 the statistics' overview: the header, the change, the months' bars and details.
    func testP46Statistics() {
        continueAfterFailure = true
        launch(Self.december)
        tab("Jegyek")
        both("p46-grades")
        openStats()
        app.buttons["Tanév"].tap()
        both("p46-stats-top")
        XCTAssertFalse(statsHeader.label.contains("dec. 22.") || statsHeader.label.contains("óta"), "the header: the average and its name only: \(statsHeader.label)")
        let change = any("statsChange")
        XCTAssertTrue(shows(change) && change.label.contains("Október 1. óta"), change.exists ? change.label : "no change row")
        XCTAssertFalse(any("statsChangeRow").exists, "no biggest changes here")
        XCTAssertEqual(app.buttons["statsAllSubjects"].label, "Tantárgyanként")
        scrollTo(any("monthGrades"))
        app.buttons["Átlag"].tap()
        both("p46-stats-months")
        XCTAssertTrue(monthTitle.label.contains("December") && monthTitle.label.contains("dec. 1–22."), monthTitle.label)
        XCTAssertTrue(saying("Havi átlag").exists && saying("Összesített átlag változása").exists)
        XCTAssertFalse(app.staticTexts["a hónap átlaga"].exists, "bars need no key")
        XCTAssertTrue(any("monthGrades").label.contains("Jegyek száma") && any("monthGrades").label.contains("3 ötös · 2 négyes · 1 egyes"), any("monthGrades").label)
        app.buttons["previousMonth"].tap()
        XCTAssertTrue(monthTitle.label.hasSuffix("November"), "a whole month: no dates: \(monthTitle.label)")
        app.buttons["Jegyek száma"].firstMatch.tap()
        both("p46-stats-counts")
        for _ in 0..<4 { scrollDown() }
        XCTAssertFalse(saying("Legmagasabb havi átlag").exists, "#236")
        keepScreenshot("p46-stats-bottom")
        relaunch(["FIRKA_DEMO": "manyMonths"])
        openStats()
        app.buttons["Tanév"].tap()
        scrollTo(any("monthGrades"))
        app.buttons["Átlag"].tap()
        both("p46-stats-many-months")
    }

    // MARK: University (FIRKA_DEMO=neptun)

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
        XCTAssertFalse(app.buttons["homeSearch"].exists, "#197 the search is KRÉTA's")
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
        back()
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
}
