import XCTest

/// Hiányzások: the list, its filters and counters, the statistics.
extension FirkaUITests {
    func testAbsenceFilterDetailAndSubjects() {
        launch(on: "Hiányzások")
        filterAbsences("Igazolandó")
        let rows = app.buttons.matching(identifier: "absenceRow")
        XCTAssertTrue(shows(rows.firstMatch))
        XCTAssertEqual(rows.count, 1, "only the one to excuse")
        rows.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Rögzítette"]), "the detail says who recorded it")
        back()
        filterAbsences("Tantárgyanként")
        let subject = app.buttons.matching(identifier: "absenceSubject").firstMatch
        XCTAssertTrue(shows(subject))
        subject.tap()
        XCTAssertTrue(shows(self.rows("statsAbsenceRow").firstMatch), "a subject opens its absences, as in the statistics")
        keepScreenshot("absences-of-a-subject")
        back()
        filterAbsences("Igazolatlan")
        XCTAssertTrue(shows(app.staticTexts["Nincs igazolatlan hiányzásod"]), "an empty tab says so, not a blank page")
    }

    /// #233 #234 #235 the absences: one summary, the list at once, the filters in the toolbar, rows and dates.
    func testP46Absences() {
        continueAfterFailure = true
        launch(Self.december, on: "Hiányzások")
        let row = app.buttons.matching(identifier: "absenceRow")
        XCTAssertTrue(shows(row.firstMatch))
        both("p46-absences")
        XCTAssertFalse(app.segmentedControls.firstMatch.exists, "no permanent filter bar")
        let summary = any("absenceSummary"), late = any("absenceLates")
        XCTAssertTrue(summary.exists && late.exists && late.label.contains("5 perc") && late.label.contains("1 igazolandó"), late.exists ? late.label : "no lateness row")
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
        both("p46-absences-filtered")
        active.tap()
        XCTAssertFalse(active.exists)
        menu.tap()
        app.buttons["Tantárgyanként"].tap()
        XCTAssertTrue(shows(app.buttons.matching(identifier: "absenceSubject").firstMatch))
        both("p46-absences-subjects")
    }

    /// #254 the lateness on one centred line, its length once at the end; under each other only where that doesn't fit.
    func testP46Lateness() {
        continueAfterFailure = true
        let late = any("absenceLates"), card = any("absenceSummary")
        relaunch(Self.december, on: "Hiányzások")
        XCTAssertTrue(shows(late))
        both("p46-lates")
        XCTAssertLessThan(late.frame.height, 30, "one line: \(late.frame)")
        XCTAssertGreaterThan(late.frame.width, card.frame.width - 2, "to both edges")
        XCTAssertEqual(late.label, "Késések, 1 igazolandó, 5 perc")
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 }, on: "Hiányzások")
        XCTAssertTrue(shows(late) && late.label == "Késések, 2 igazolandó, legalább 5 perc", late.label)
        keepScreenshot("p46-lates-unknown")
        textSize = "UICTContentSizeCategoryXXXL"
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 }, on: "Hiányzások")
        XCTAssertTrue(shows(late))
        keepScreenshot("p46-lates-xxxl")
        textSize = Self.largestText
        relaunch(Self.december.merging(["FIRKA_LATE_UNKNOWN": "1"]) { $1 }, on: "Hiányzások")
        scrollTo(late)
        XCTAssertTrue(shows(late) && late.label == "Késések, 2 igazolandó, legalább 5 perc", late.label)
        both("p46-lates-large")
    }

    /// #169 #170 the counters are missed lessons; lateness to excuse, and one of unknown length, said apart.
    func testAbsenceCountersSayWhatTheyCount() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "statsDecember", "FIRKA_LATE_UNKNOWN": "1"], on: "Hiányzások")
        _ = shows(any("absenceSummary"))
        keepScreenshot("qa-absence-counters")
        XCTAssertTrue(saying("Igazolandó: 2 óra").exists, "the counter counts lessons")
        let late = any("absenceLates")
        XCTAssertTrue(late.exists && late.label.contains("2 igazolandó") && late.label.contains("legalább 8 perc"), late.label)
    }

    func testAbsenceStatistics() {
        launch(["FIRKA_DEMO": "stats"], on: "Hiányzások")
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
}
