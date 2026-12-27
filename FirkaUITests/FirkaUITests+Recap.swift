import XCTest

/// The year recap: the card on Home, the story, and where it stays.
extension FirkaUITests {
    /// In June 2027, whatever the day: from the next September on the card is no longer on Home.
    static let june = ["FIRKA_DEMO": "yearEnd", "FIRKA_HOME_NOW": "2027-06-18T10:00:00+02:00"]
    static let recap = june.merging(["FIRKA_RECAP_STILL": "1"]) { $1 }

    /// The card opens the story; every page turns; once closed the card is still on top of Home, and at the report card too.
    func testYearRecap() {
        launch(Self.recap)
        let card = app.buttons["recapOpen"]
        XCTAssertTrue(shows(card), "a finished year on Home")
        keepScreenshot("recap-card")
        card.tap()
        let page = app.descendants(matching: .any)["recapPage"].firstMatch, next = app.buttons["recapNext"]
        XCTAssertTrue(shows(page))
        var seen: [String] = []
        for _ in 0..<14 {
            let now = page.value as? String ?? ""
            seen.append(now)
            if Self.pictures { Thread.sleep(forTimeInterval: 0.4) }  // the cross-fade
            keepScreenshot("recap-\(now)")
            guard next.isEnabled else { break }
            next.tap()
            XCTAssertTrue(poll(3) { page.value as? String != now }, "on from \(now)")
        }
        XCTAssertEqual(seen.first, "intro")
        XCTAssertEqual(seen.last, "summary")
        XCTAssertEqual(Set(seen).count, seen.count, "\(seen)")
        XCTAssertGreaterThan(seen.count, 10, "a whole year has something for most pages: \(seen)")
        let share = app.buttons["recapShare"], leave = app.buttons["recapShareClose"]
        share.tap()
        XCTAssertTrue(shows(leave), "what to share")
        XCTAssertTrue(shows(app.buttons["recapShareSend"]), "its picture is ready")
        XCTAssertTrue(app.buttons["recapPicture-summary"].isSelected, "the whole year is offered first")
        XCTAssertEqual(app.switches["recapShareGrades"].firstMatch.value as? String, "1", "with the grades on it")
        keepScreenshot("recap-share")
        leave.tap()
        XCTAssertTrue(gone(leave))
        XCTAssertEqual(page.value as? String, "summary", "back where it was opened from")
        app.buttons["recapClose"].tap()
        XCTAssertTrue(gone(page))
        XCTAssertTrue(shows(card), "watched, and still on Home")
        XCTAssertTrue(card.isHittable)

        tab("Jegyek")
        let report = app.buttons["Bizonyítvány"]
        scrollDown(4) { report.isHittable }
        report.tap()
        scrollDown(4) { card.isHittable }
        XCTAssertTrue(card.isHittable, "it stays at the report card")
        card.tap()
        XCTAssertTrue(shows(page), "and opens again from the first page")
        XCTAssertEqual(page.value as? String, "intro")
    }

    /// Playing by itself, as in any story: the arrow and a tap on the right go on, a tap on the left third and a swipe to the
    /// right go back, and what was seen is there again.
    func testRecapGoesBack() {
        launch(Self.june)
        let card = app.buttons["recapOpen"], page = app.descendants(matching: .any)["recapPage"].firstMatch
        XCTAssertTrue(shows(card))
        card.tap()
        XCTAssertTrue(shows(page))
        let on = { (value: String) in XCTAssertTrue(self.poll(3) { page.value as? String == value }, "\(value), not \(page.value ?? "")") }
        on("intro")
        app.buttons["recapOn"].tap()
        on("numbers")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.6)).tap()
        on("intro")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)).tap()
        on("numbers")
        drag(from: CGVector(dx: 0.3, dy: 0.6), to: CGVector(dx: 0.8, dy: 0.6))
        on("intro")
    }

    /// The guess is answered on the page itself and is still there when the student comes back to it.
    func testRecapRemembersTheGuess() {
        launch(Self.recap)
        XCTAssertTrue(shows(app.buttons["recapOpen"]))
        app.buttons["recapOpen"].tap()
        let next = app.buttons["recapNext"], back = app.buttons["recapBack"]
        XCTAssertTrue(shows(next))
        next.tap()
        next.tap()
        XCTAssertTrue(shows(app.buttons["recapGuess5"]))
        app.buttons["recapGuess5"].tap()
        let told = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Te ötösre tippeltél'")).firstMatch
        XCTAssertTrue(shows(told))
        XCTAssertTrue(told.label.contains("Egyes: "), "VoiceOver hears the bars too: \(told.label)")
        keepScreenshot("recap-guessed")
        next.tap()
        XCTAssertTrue(gone(told))
        back.tap()
        XCTAssertTrue(shows(told), "not asked again")
    }

    /// A final grade still behind its "?": the card says so and opens nothing, until it is revealed.
    func testRecapWaitsForReveals() {
        launch(Self.recap.merging(["FIRKA_HIDE_NEWEST": "2"]) { $1 })
        let waits = app.descendants(matching: .any)["recapWaits"].firstMatch
        XCTAssertTrue(shows(waits))
        XCTAssertFalse(app.buttons["recapOpen"].exists)
        app.buttons["Mind felfedése"].tap()
        XCTAssertTrue(shows(app.buttons["recapOpen"], timeout: 5))
    }
}
