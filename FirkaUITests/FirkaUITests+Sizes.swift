import XCTest

/// The app on other iPhones' screens, on the one simulator (FIRKA_SIZE): the pictures say the most (`scripts/ui.sh testOtherPhones`).
extension FirkaUITests {
    /// Zoomed (Display Zoom: 320 pt), an iPhone SE and the largest: no text reaches out of the screen, and the theme picker's cards stand
    /// apart. Everything was once drawn for no less than 375 pt.
    func testOtherPhones() {
        continueAfterFailure = true
        let now = iso(Self.monday.addingTimeInterval((24 + 10) * 3600))
        for (size, themes) in [("320x568", ["kihegyezve", "kockas", "plakat", "negyvenot"]), ("375x667", ["kihegyezve", "negyvenot"]), ("440x956", ["kihegyezve"])] {
            for theme in themes {
                launch(["FIRKA_SIZE": size, "FIRKA_THEME": theme, "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Kezdőlap")
                XCTAssertTrue(shows(app.buttons["nowCard"]), "\(size) \(theme)")
                let width = app.windows.firstMatch.frame.width
                func inside(_ screen: String) {
                    still()
                    let out = all(.staticText).filter { $0.frame.width > 0 && ($0.frame.minX < -0.5 || $0.frame.maxX > width + 0.5) }.map { "\($0.label) \($0.frame)" }
                    XCTAssertEqual(out, [], "\(size) \(theme) \(screen)")
                    keepScreenshot("phone-\(size)-\(theme)-\(screen)")
                }
                inside("Kezdőlap")
                for name in ["Órarend", "Jegyek", "Hiányzások", "Egyebek"] {
                    tab(name)
                    inside(name)
                }
            }
            openPersonalization()
            scrollTo(app.buttons["themeLink"])
            app.buttons["themeLink"].tap()
            let (one, other) = (app.buttons["theme-kihegyezve"], app.buttons["theme-kockas"])
            XCTAssertTrue(shows(other))
            XCTAssertLessThan(one.frame.maxX, other.frame.minX, "\(size): side by side, not over each other")
            XCTAssertLessThanOrEqual(other.frame.maxX, app.windows.firstMatch.frame.maxX, size)
            keepScreenshot("phone-\(size)-themes")
        }
    }

    /// The iPhone Duo's displays: the outer, and the inner upright and sideways.
    private static let duo = ["466x678", "669x951", "951x669"]

    /// Every main screen on them, in every theme: no text reaches out of the screen; the pictures say the rest.
    func testDuoDisplays() {
        continueAfterFailure = true
        let now = iso(Self.monday.addingTimeInterval((24 + 10) * 3600))
        for theme in ["kihegyezve", "kockas", "plakat", "negyvenot"] {
            for size in Self.duo {
                launch(["FIRKA_SIZE": size, "FIRKA_THEME": theme, "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Kezdőlap")
                XCTAssertTrue(shows(app.buttons["nowCard"]), "\(size) \(theme)")
                func look(_ screen: String) {
                    still()
                    let width = app.windows.firstMatch.frame.width
                    let out = all(.staticText).filter { $0.frame.width > 0 && ($0.frame.minX < -0.5 || $0.frame.maxX > width + 0.5) }.map { "\($0.label) \($0.frame)" }
                    XCTAssertEqual(out, [], "\(size) \(theme) \(screen)")
                    keepScreenshot("duo-\(theme)-\(size)-\(screen)")
                }
                look("1-kezdolap")
                tab("Órarend")
                look("2-orarend")
                app.buttons["weekOverview"].tap()
                look("3-het")
                app.buttons["Hónap"].firstMatch.tap()
                look("4-honap")
                openMath()
                look("6-targy")
                app.navigationBars.buttons["BackButton"].firstMatch.tap()
                scrollUp(4) { reachable(app.buttons["statsButton"]) }
                look("5-jegyek")
                tab("Hiányzások")
                look("7-hianyzasok")
                tab("Egyebek")
                look("8-egyebek")
                app.buttons["messagesMenu"].tap()
                look("9-uzenetek")
                app.buttons["messageRow"].firstMatch.tap()
                look("10-uzenet")
            }
        }
    }
}
