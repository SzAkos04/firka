import XCTest

extension FirkaUITests {
    /// Before a lesson the room's number stands on the beam, which VoiceOver skips: "terem" says which.
    func testMerlegCardSaysTheRoom() {
        launch(["FIRKA_THEME": "merleg", "FIRKA_HOME_NOW": iso(Self.monday.addingTimeInterval(7 * 3600))], on: "Kezdőlap")
        let card = app.buttons["nowCard"]
        XCTAssertTrue(shows(card))
        XCTAssertNotNil(card.label.range(of: "[0-9]+-[a-zöá]+ terem", options: .regularExpression), card.label)
    }

    /// "Mi lenne, ha…" on the beam: the line under it says what the falling grade made of the average, and "Vissza" takes it off.
    func testMerlegWhatIf() {
        launch(["FIRKA_THEME": "merleg", "FIRKA_HIDE_NEWEST": "0"], on: "Jegyek")
        openMath()
        let line = any("whatIfLine"), undo = app.buttons["whatIfUndo"]
        XCTAssertTrue(shows(line) && !undo.exists)
        let own = line.label
        XCTAssertTrue(own.hasPrefix("Átlag, "), own)
        app.buttons["whatIf1"].tap()
        XCTAssertTrue(shows(undo) && poll(3) { line.label.contains("helyett") }, line.label)
        keepScreenshot("merleg-whatif-falling")
        _ = poll(5) { false }
        keepScreenshot("merleg-whatif-1")
        app.buttons["300%"].tap()
        app.buttons["whatIf5"].tap()
        _ = poll(5) { false }
        keepScreenshot("merleg-whatif-5")
        undo.tap()
        undo.tap()
        XCTAssertTrue(gone(undo) && poll(3) { line.label == own }, "back to the own average: \(line.label)")
    }
}
