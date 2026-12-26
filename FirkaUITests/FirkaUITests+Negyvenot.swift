import XCTest

extension FirkaUITests {
    /// The lesson that is on, over the tab bar: on the tabs that don't show it, only in Negyvenöt; a theme picked live brings it
    /// and takes it away without starting the tabs over.
    func testRunningLessonBar() {
        let now = iso(Self.monday.addingTimeInterval(34 * 3600))  // Tuesday, 10:00
        launch(["FIRKA_THEME": "negyvenot", "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now])
        let bar = app.buttons["runningLesson"]
        tab("Kezdőlap")
        XCTAssertTrue(shows(app.buttons["nowCard"]) && gone(bar), "Home has its card")
        tab("Órarend")
        XCTAssertTrue(shows(weekTitle) && gone(bar))
        tab("Jegyek")
        XCTAssertTrue(shows(bar))
        XCTAssertEqual(bar.label, "Most: Informatika, 35 perc van hátra")
        bar.tap()
        XCTAssertTrue(shows(app.buttons["nowCard"]) && gone(bar), "a tap opens Kezdőlap")

        openPersonalization()
        app.buttons["themeLink"].tap()
        for (id, there) in [("plakat", false), ("negyvenot", true), ("kihegyezve", false)] {
            app.buttons["theme-\(id)"].tap()
            XCTAssertTrue(poll(3) { app.buttons["theme-\(id)"].isSelected }, id)
            XCTAssertTrue(there ? shows(bar) : gone(bar), id)
            XCTAssertTrue(app.navigationBars["Téma"].exists, "\(id): the page stays open")
            keepScreenshot("bar-\(id)")
        }

        // no lesson on: no bar, and no room kept for one
        launch(["FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(24 * 3600 + 530 * 60))])
        tab("Hiányzások")
        XCTAssertTrue(gone(bar))
        keepScreenshot("bar-break")
    }
}
