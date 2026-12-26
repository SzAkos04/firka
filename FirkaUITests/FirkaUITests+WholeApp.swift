import XCTest

/// Every screen at once: tabs, contrast, the largest text, links, lists that failed to load.
extension FirkaUITests {
    func testEveryTabOpens() {
        launch()
        XCTAssertTrue(app.staticTexts["Szia, László!"].exists || app.staticTexts["Jó reggelt, László!"].exists || app.staticTexts["Jó estét, László!"].exists)
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle))
        tab("Jegyek")
        scrollDown(3) { app.buttons["Tantárgyak"].exists }  // the picker is under the summary
        XCTAssertTrue(shows(app.buttons["Tantárgyak"]))
        tab("Hiányzások")
        XCTAssertTrue(shows(any("absenceSummary")))
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["Beállítások"]))
    }

    /// Text must stand out from its background in light and dark mode alike (a colour that only works on one of them
    /// is invisible on the other). iOS's own accessibility audit measures it on every main screen.
    func testContrastInLightAndDarkMode() throws {
        launch(["FIRKA_DEMO": "reportCard"])  // with half-year grades, so the report card is there to check
        let gradesPicker = { self.scrollDown(4) { self.app.buttons["Legutóbbiak"].exists } }
        // name, how to get there, how to leave it as the next one expects
        let screens: [(String, () -> Void, () -> Void)] = [
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Órarend", { self.tab("Órarend") }, {}),
            ("Órarend, egész hét", { self.tab("Órarend"); self.app.navigationBars.buttons["weekOverview"].tap(); self.still() },
             { self.app.navigationBars.buttons["weekOverview"].tap() }),
            ("Órarend, hónap", { self.tab("Órarend"); self.app.buttons["Hónap"].tap(); self.still() }, { self.app.buttons["Hét"].tap() }),
            // from its top: where Matematika left it, iOS's audit never came to an end in dark mode
            ("Jegyek", { self.tab("Jegyek"); if self.dark { for _ in 0..<3 { self.scrollUp() } } }, {}),
            // audited where the picker leaves it: the report card's rows under it; Tantárgyak (and Matematika) right there
            ("Bizonyítvány", { self.tab("Jegyek"); _ = gradesPicker(); self.app.buttons["Bizonyítvány"].tap() },
             { self.app.buttons["Tantárgyak"].firstMatch.tap() }),
            ("Matematika", { self.openMath() }, { self.tab("Jegyek") }),
            ("Hiányzások", { self.tab("Hiányzások") }, {}),
            ("Hiányzások, tantárgyak", { self.tab("Hiányzások"); self.filterAbsences("Tantárgyanként") }, { self.app.buttons["absenceFilterOff"].tap() }),
            ("Egyebek", { self.tab("Egyebek") }, {}),
            ("Beállítások", { self.openSettings() }, { self.tab("Egyebek") }),
        ]
        try audit(screens)
    }

    /// The university screens (FIRKA_DEMO=neptun), light and dark.
    func testUniversityContrastInLightAndDarkMode() throws {
        launch(["FIRKA_DEMO": "neptun"])
        try audit([
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Órarend", { self.tab("Órarend") }, {}),
            ("Jegyek", { self.tab("Jegyek") }, {}),
            ("Vizsgák", { self.tab("Vizsgák") }, {}),
            ("Egyebek", { self.tab("Egyebek") }, {}),
        ])
    }

    /// iOS's contrast audit of the refined screens, light and dark, in Plakát.
    func testP46Contrast() throws {
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades", "FIRKA_THEME": "plakat"]) { $1 })
        try audit([
            ("Kezdőlap", { self.tab("Kezdőlap") }, {}),
            ("Hiányzások szűrve", { self.tab("Hiányzások"); self.filterAbsences("Igazolandó") }, { self.app.buttons["absenceFilterOff"].tap() }),
            ("Órarend, hónap a szünettel", { self.tab("Órarend"); self.app.buttons["Hónap"].tap(); self.app.buttons["Ma"].tap(); self.app.buttons["Előző hónap"].tap(); self.still() },
             { self.app.buttons["Hét"].tap() }),
            ("Statisztikák", { self.tab("Jegyek"); self.openStats() }, { self.back() }),
        ])
    }

    private var dark: Bool { XCUIDevice.shared.appearance == .dark }

    /// iOS's contrast audit of the other themes, on the screens a theme changes most (the default's are all of them, above).
    func testThemesContrast() throws {
        for theme in ["kockas", "plakat", "negyvenot"] {
            launch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(34 * 3600))])  // a lesson is on
            try audit([
                ("\(theme): Kezdőlap", { self.tab("Kezdőlap") }, {}),
                ("\(theme): Órarend", { self.tab("Órarend") }, {}),
                ("\(theme): Órarend, egész hét", { self.app.navigationBars.buttons["weekOverview"].tap(); self.still() }, { self.app.navigationBars.buttons["weekOverview"].tap() }),
                // Jegyek's top in light mode, its end in dark: not where Matematika leaves it, as in `testContrastInLightAndDarkMode`
                ("\(theme): Jegyek", { self.tab("Jegyek"); if self.dark { self.scrollDown(); self.scrollDown() } },
                 { if self.dark { for _ in 0..<3 { self.scrollUp() } } }),
                ("\(theme): Matematika", { self.openMath() }, { self.back() }),
                ("\(theme): Hiányzások", { self.tab("Hiányzások") }, {}),
                ("\(theme): Személyre szabás", { self.openPersonalization() }, { self.back(); self.back() }),
            ])
        }
    }

    /// The same screens at the largest text size.
    func testP46LargestText() {
        continueAfterFailure = true
        textSize = Self.largestText
        launch(Self.december.merging(["FIRKA_HOME_SECTIONS": "messages,grades", "FIRKA_CHART_PLOT": "1"]) { $1 })
        both("p46-large-home")
        scrollTo(app.buttons["allMessages"], 14)
        keepScreenshot("p46-large-home-link")
        tab("Hiányzások")
        both("p46-large-absences")
        scrollDown()
        keepScreenshot("p46-large-absences-2")
        scrollDown()
        keepScreenshot("p46-large-absences-3")
        tab("Jegyek")
        openStats()
        both("p46-large-stats")
        let change = any("statsChange")
        scrollTo(change, 14)
        keepScreenshot("p46-large-stats-change")
        let averages = app.buttons["Átlag"]
        scrollTo(averages, 14)
        averages.tap()
        scrollTo(monthTitle, 14)
        both("p46-large-stats-months")
        scrollDown()
        keepScreenshot("p46-large-stats-details")
        tab("Órarend")
        app.buttons["Hónap"].tap()
        app.buttons["Előző hónap"].tap()
        both("p46-large-month")
        scrollDown()
        both("p46-large-month-2")
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(weekTitle))
        still()  // the month faded out over it: it would take the tap
        both("p46-large-week")
        app.buttons["nextWeek"].tap()
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch))
        both("p46-large-week-lessons")
    }

    // MARK: Links and lists that didn't load #153–#179 (each step's screenshot before its check: the state before a fix is kept too)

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
        back()
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(failed, timeout: 10))
        XCTAssertFalse(app.staticTexts["Nincs bejelentett számonkérés"].exists)
    }

    /// #157 #171 lists the last sync couldn't refresh say so; absences never downloaded aren't zeros.
    func testStaleListsAreMarked() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "staleLists"])
        XCTAssertTrue(shows(any("homeStale")), "Home: the tests and homework shown are from before")
        keepScreenshot("qa-home-stale")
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
        both("p46-stale-homework")
    }

    /// AUD-001 a refresh that fails as a whole is said on the list it was asked for, until one gets that list; AUD-006 as the
    /// list's own first row, so nothing covers the page's title (GradeSyncsDemo: fails; all but the grades fail; fails; whole).
    func testFailedRefreshIsSaidOnEveryList() {
        continueAfterFailure = true
        launch(Self.december.merging(["FIRKA_DEMO": "gradeSyncs"]) { $1 })
        func note(_ id: String) -> XCUIElement { app.cells.descendants(matching: .any).matching(identifier: id).firstMatch }
        func stale(_ page: String, _ id: String) {
            XCTAssertTrue(shows(note(id)), "\(page): says it, in a row of its list")
            both("p46-stale-\(page)")
        }
        tab("Jegyek")
        XCTAssertTrue(shows(any("averageChart")) && !any("gradesStale").exists, "nothing failed yet")
        pullDown()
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
        pullDown()
        XCTAssertTrue(gone(note("gradesStale"), timeout: 5), "the grades are this sync's")
        tab("Hiányzások")
        XCTAssertTrue(shows(note("listStale")), "the absences still aren't")
        pullDown()
        XCTAssertTrue(shows(note("listStale")), "failed as a whole again")
        pullDown()
        XCTAssertTrue(gone(note("listStale"), timeout: 5), "a whole sync")
    }
}
