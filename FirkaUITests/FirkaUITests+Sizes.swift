import XCTest

/// The app on other iPhones' screens, on the one simulator (FIRKA_SIZE): the pictures say the most (`scripts/ui.sh testOtherPhones`).
extension FirkaUITests {
    /// Zoomed (Display Zoom: 320 pt), an iPhone SE and the largest: no text reaches out of the screen, and the theme picker's cards stand
    /// apart. Everything was once drawn for no less than 375 pt.
    func testOtherPhones() {
        continueAfterFailure = true
        let now = iso(Self.monday.addingTimeInterval((24 + 10) * 3600))
        for (size, themes) in [("320x568", ["kihegyezve", "kockas", "negyvenot", "merleg"]), ("375x667", ["kihegyezve", "negyvenot"]), ("440x956", ["kihegyezve"])] {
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

    /// On the Duo's own simulator (only by hand: the scripts' one is another phone) the display that is lit, as it is held, with iOS's
    /// bars at its side: XCTest can neither fold nor turn it. Elsewhere all of them, by their sizes (FIRKA_SIZE).
    private var displays: [String] {
        guard XCUIDevice.shared.hinge != nil else { return Self.duo }
        launch()
        let window = app.windows.firstMatch.frame
        return ["\(Int(window.width))x\(Int(window.height))"]
    }

    /// Every main screen on them, in every theme: no text reaches out of the screen; the pictures say the rest.
    func testDuoDisplays() {
        continueAfterFailure = true
        let now = iso(Self.monday.addingTimeInterval((24 + 10) * 3600))
        for size in displays {
            for theme in ["kihegyezve", "kockas", "negyvenot", "merleg"] {
                if XCUIDevice.shared.hinge == nil { app.launchEnvironment["FIRKA_SIZE"] = size }
                launch(["FIRKA_THEME": theme, "FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Kezdőlap")
                XCTAssertTrue(shows(app.buttons["nowCard"]), "\(size) \(theme)")
                func look(_ screen: String) {
                    still()
                    let width = app.windows.firstMatch.frame.width
                    let out = all(.staticText).filter { $0.frame.width > 0 && ($0.frame.minX < -0.5 || $0.frame.maxX > width + 0.5) }.map { "\($0.label) \($0.frame)" }
                    XCTAssertEqual(out, [], "\(size) \(theme) \(screen)")
                    let under = size == Self.duo[1] ? [] : all(.cell).filter { $0.frame.maxX > width * (1 - 70 / (Double(size.prefix(3)) ?? 0)) }.map { "\($0.label) \($0.frame)" }
                    XCTAssertEqual(under, [], "\(size) \(theme) \(screen): under the bar at the side")
                    keepScreenshot("duo-\(size)-\(theme)-\(screen)")
                }
                look("1-kezdolap")
                for (i, name) in ["Órarend", "Jegyek", "Hiányzások", "Egyebek"].enumerated() {
                    tab(name)
                    look("\(i + 2)-\(name)")
                }
                app.buttons["messagesMenu"].tap()
                look("6-uzenetek")
            }
        }
    }

    /// The Duo's inner display, upright, in its two halves; folded and opened again with a page open. (Its right half is past this
    /// phone's screen: only looked at, not tapped.)
    func testDuoHalves() {
        app.launchEnvironment["FIRKA_SIZE"] = "669x951"
        launch(["FIRKA_HIDE_NEWEST": "0"], on: "Jegyek")
        func fold(_ size: String, until shown: XCUIElement) { XCTAssertTrue(openLink("firka://debug/size?\(size)", until: shown), size) }
        func subject(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", \(name),")).firstMatch }
        let list = app.navigationBars["Jegyek"], whole = app.buttons["wholeAverage"]
        XCTAssertTrue(shows(app.navigationBars["Összesített átlag"]) && list.exists, "the average beside the subjects")
        XCTAssertTrue(whole.isSelected)
        for name in ["Matematika", "Magyar nyelv és irodalom"] {
            subject(name).tap()
            XCTAssertTrue(shows(app.navigationBars[name]) && list.exists, name)
            until(NSPredicate(format: "isSelected == true"), subject(name), "\(name): its row is marked")
        }
        XCTAssertFalse(subject("Matematika").isSelected || whole.isSelected || app.navigationBars["Matematika"].exists, "one at a time")
        subject("Magyar nyelv és irodalom").tap()  // the open one again: it once opened in the left half too
        still()
        XCTAssertTrue(list.exists && subject("Matematika").exists)
        keepScreenshot("duo-halves-jegyek")

        fold("466x678", until: app.navigationBars.buttons["BackButton"].firstMatch)
        XCTAssertTrue(app.navigationBars["Magyar nyelv és irodalom"].exists && !whole.exists, "folded: the open page alone")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(shows(list) && gone(app.navigationBars["Magyar nyelv és irodalom"]), "and the list under it")
        fold("669x951", until: whole)

        // a list of Egyebek's takes the menu's place; back closes it with what is open
        XCTAssertTrue(openLink("firka://more/messages", until: rows("messageRow").firstMatch))
        rows("messageRow").element(boundBy: 1).tap()
        XCTAssertTrue(shows(app.buttons["messageStar"]) && rows("messageRow").firstMatch.exists)
        until(NSPredicate(format: "isSelected == true"), rows("messageRow").element(boundBy: 1), "marked, though reading it changes it")
        keepScreenshot("duo-halves-uzenetek")
        fold("466x678", until: app.buttons["messageReply"])
        XCTAssertFalse(rows("messageRow").firstMatch.exists)
        fold("669x951", until: rows("messageRow").firstMatch)
        XCTAssertTrue(app.buttons["messageStar"].exists, "opened: the message is still there")
        app.navigationBars["Üzenetek"].buttons.firstMatch.tap()
        XCTAssertTrue(shows(app.buttons["messagesMenu"]) && gone(app.buttons["messageStar"]))
    }

    /// Órarend there: the day and its lesson, the month and its day; the whole week alone. (The right half: as above, only looked at.)
    func testDuoTimetable() {
        let now = iso(Self.monday.addingTimeInterval((24 + 10) * 3600))
        app.launchEnvironment["FIRKA_SIZE"] = "669x951"
        launch(["FIRKA_HOME_NOW": now, "FIRKA_TIMETABLE_ENTRY_NOW": now], on: "Órarend")
        func display(_ size: String, until shown: XCUIElement) { XCTAssertTrue(openLink("firka://debug/size?\(size)", until: shown), size) }
        func lesson(_ name: String) -> XCUIElement { rows("lessonRow").matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        func page(_ name: String) -> XCUIElement { app.navigationBars[name] }
        let back = app.navigationBars.buttons["BackButton"].firstMatch, marked = NSPredicate(format: "isSelected == true")
        XCTAssertTrue(shows(page("Informatika")) && lesson("Informatika").isSelected, "the lesson that is on beside its day")
        XCTAssertFalse(app.staticTexts["Terem"].exists || back.exists, "nothing its row says already, nowhere back to")
        lesson("Matematika").tap()
        until(marked, lesson("Matematika"), "the tapped lesson is marked")
        XCTAssertTrue(shows(page("Matematika")) && gone(page("Informatika")) && !lesson("Informatika").isSelected)
        keepScreenshot("duo-halves-orarend")

        display("466x678", until: back)
        XCTAssertTrue(page("Matematika").exists && app.staticTexts["Terem"].exists, "folded: the lesson's whole page")
        XCTAssertFalse(lesson("Matematika").exists)
        display("669x951", until: lesson("Matematika"))
        XCTAssertTrue(page("Matematika").exists && lesson("Matematika").isSelected, "opened: still beside its day")
        app.buttons.matching(identifier: "day").element(boundBy: 3).tap()
        XCTAssertTrue(shows(page("Történelem")) && gone(page("Matematika")), "another day: its own first lesson")

        let overview = app.navigationBars.buttons["weekOverview"], fold = page("Történelem").frame.minX
        overview.tap()
        XCTAssertTrue(shows(app.buttons["weekBlock"]) && gone(page("Történelem")), "the whole week has all the room")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "weekBlock").allElementsBoundByIndex.map(\.frame.maxX).max() ?? 0, fold + 50, "over both halves")
        keepScreenshot("duo-halves-orarend-week")
        overview.tap()
        XCTAssertTrue(shows(page("Történelem")))

        app.buttons["Hónap"].tap()
        XCTAssertTrue(shows(any("monthLegend")) && gone(page("Történelem")))
        let day = app.navigationBars.matching(NSPredicate(format: "identifier ENDSWITH 'csütörtök'")).firstMatch
        XCTAssertTrue(shows(day), "the picked day named beside the month")
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fizika'")).firstMatch
        still()
        keepScreenshot("duo-halves-orarend-month")
        XCTAssertGreaterThan(first.frame.minX, any("monthLegend").frame.maxX, "its lessons beside the calendar, not under it")
        display("466x678", until: any("monthLegend"))
        XCTAssertTrue(gone(day), "folded: the day under the calendar again")
        app.buttons["Hét"].tap()
        XCTAssertTrue(shows(lesson("Történelem")))
    }
}
