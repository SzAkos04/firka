import XCTest

/// Üzenetek, homework and tests.
extension FirkaUITests {
    private func openMessages() {
        tab("Egyebek")
        let menu = app.buttons["Üzenetek, feljegyzések"]
        scrollTo(menu)  // below the screen at the largest text
        menu.tap()
    }

    /// Opens the messages' filter menu and picks `items` in turn (a submenu's name, then its choice).
    private func filterMenu(_ items: String...) {
        let menu = app.buttons["messageFilterMenu"]
        XCTAssertTrue(shows(menu))
        menu.tap()
        for item in items {
            let b = app.buttons[item].firstMatch
            XCTAssertTrue(shows(b), item)
            b.tap()
        }
    }

    /// The mailbox before anything loaded, loaded and empty, and with one source never loaded: each says which, and
    /// the failed ones offer a retry.
    func testMessagesLoadStates() {
        func open(_ demo: String) {
            relaunch(["FIRKA_DEMO": demo])
            openMessages()
        }
        open("offlineFirst")
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni az üzeneteket"], timeout: 10), "nothing loaded: not \"no messages\"")
        XCTAssertFalse(app.staticTexts["Nincs üzenet"].exists)
        app.buttons["messagesRetry"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni az üzeneteket"], timeout: 10), "still offline")

        open("noMessages")
        XCTAssertTrue(shows(app.staticTexts["Nincs üzenet"]), "every source answered, none has a message")
        XCTAssertFalse(app.buttons["messagesRetry"].exists)

        open("partialMessages")
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült betölteni: Faliújság"]), "the source that never loaded is named")
        XCTAssertTrue(app.buttons["messagesRetry"].exists)
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch), "the loaded ones show")
        XCTAssertTrue(app.descendants(matching: .any)["unreadMessageCount"].exists, "the unread count stays")
    }

    func testMessagesUnreadFilterAndSearch() {
        launch()
        openMessages()
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertTrue(app.descendants(matching: .any)["Olvasatlan"].exists, "the unread teacher message is marked")
        app.buttons["Faliújság"].tap()
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.buttons["Mind"].tap()
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown() }
        search.tap()
        search.typeText("fizika")
        XCTAssertTrue(shows(app.staticTexts["Dicséret"]), "found in the note's text")
        XCTAssertFalse(app.staticTexts["Szalagavatópróba"].exists)
    }

    func testUnreadMessageCountAndFilter() {
        launch()
        openMessages()
        let count = app.staticTexts["unreadMessageCount"]
        XCTAssertTrue(shows(count))
        XCTAssertEqual(count.label, "1 olvasatlan")
        filterMenu("Olvasatlanok")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertFalse(app.staticTexts["Szalagavatópróba"].exists)
        let active = app.buttons["activeMessageFilters"]
        XCTAssertTrue(shows(active), "the filter on is said above the list")
        app.buttons["Faliújság"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nincs találat"]), "the unread one is in another source")
        XCTAssertEqual(count.label, "1 olvasatlan")
        // the way out of an empty combination is where the user looks: in the empty list
        let clear = app.buttons["clearMessageFilters"]
        XCTAssertTrue(shows(clear), "an empty filter result offers to clear the filters")
        clear.tap()
        XCTAssertTrue(shows(app.descendants(matching: .any).matching(identifier: "messageRow").firstMatch), "this source's messages again")
        XCTAssertFalse(app.staticTexts["Nincs találat"].exists)
        XCTAssertFalse(active.exists)
        XCTAssertTrue(app.buttons["Faliújság"].isSelected, "the source stays: only the filters went")
        filterMenu("Olvasatlanok")
        app.buttons["Mind"].tap()
        app.staticTexts["Szülői értekezlet"].tap()
        back()
        XCTAssertTrue(shows(count))
        XCTAssertEqual(count.label, "Mind elolvasva")
        XCTAssertTrue(shows(app.staticTexts["Nincs olvasatlan üzenet"]))
        active.tap()
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]), "cleared: all messages again")
        XCTAssertFalse(active.exists)
        filterMenu("Olvasottak")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
    }

    func testUnreadBadgeInTheMenu() {
        launch(on: "Egyebek")
        let row = app.buttons["messagesMenu"]
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.label, "Üzenetek, feljegyzések", "the row still says what it is")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet", "and how many are unread, before opening it")
        XCTAssertTrue(app.staticTexts["1"].exists, "the badge's number")
        row.tap()
        filterMenu("Csillagozottak")
        app.buttons["Faliújság"].tap()
        tab("Egyebek")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet", "filters don't change the total")
        row.tap()
        app.staticTexts["Szülői értekezlet"].tap()
        tab("Egyebek")
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.value as? String ?? "", "", "read: no badge")
        XCTAssertFalse(app.staticTexts["1"].exists)
    }

    func testNeptunUnreadBadgeInTheMenu() {
        launch(["FIRKA_DEMO": "neptun"], on: "Egyebek")
        let row = app.buttons["messagesMenu"]
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.label, "Üzenetek")
        XCTAssertEqual(row.value as? String, "1 olvasatlan üzenet")
        row.tap()
        app.staticTexts["Megnyílt a vizsgajelentkezés"].tap()
        tab("Egyebek")
        XCTAssertTrue(shows(row))
        XCTAssertEqual(row.value as? String ?? "", "")
    }

    func testMessageSenderFilter() {
        launch()
        openMessages()
        filterMenu("Küldő", "Igazgatóság")
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        filterMenu("Küldő", "Mindegyik")
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]))
    }

    func testStarMessageAndFilter() {
        launch()
        openMessages()
        app.staticTexts["Szalagavatópróba"].tap()
        let star = app.buttons["messageStar"]
        XCTAssertTrue(shows(star))
        star.tap()
        XCTAssertEqual(star.label, "Csillag eltávolítása")
        back()
        filterMenu("Csillagozottak")
        XCTAssertTrue(shows(app.staticTexts["Szalagavatópróba"]))
        XCTAssertFalse(app.staticTexts["Szülői értekezlet"].exists)
        app.staticTexts["Szalagavatópróba"].tap()
        star.tap()
        back()
        XCTAssertTrue(shows(app.staticTexts["Nincs csillagozott üzenet"]))
    }

    /// A university's mailbox: no KRÉTA sources to pick, both messages from the menu and by search, and a search
    /// with no result cleared in one tap.
    func testUniversityMessages() {
        launch(["FIRKA_DEMO": "neptun"], on: "Egyebek")
        app.buttons["Üzenetek"].tap()
        XCTAssertTrue(shows(app.staticTexts["Megnyílt a vizsgajelentkezés"]))
        XCTAssertTrue(app.staticTexts["Órarendváltozás"].exists)
        XCTAssertFalse(app.buttons["Faliújság"].exists, "no KRÉTA sources")
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("zzz")
        XCTAssertTrue(shows(app.staticTexts["Nincs találat"]))
        app.buttons["clearMessageSearch"].tap()
        XCTAssertTrue(shows(app.staticTexts["Órarendváltozás"]))
        search.tap()
        search.typeText("Vizsga")
        XCTAssertTrue(shows(app.staticTexts["Megnyílt a vizsgajelentkezés"]))
        XCTAssertFalse(app.staticTexts["Órarendváltozás"].exists)
    }

    func testMessagesHomeworkAndTests() {
        launch()
        openMessages()
        app.staticTexts["Szalagavatópróba"].tap()
        XCTAssertTrue(shows(app.staticTexts["Pénteken 14:00-tól próba a tornateremben."]))
        tab("Egyebek")  // tapping the open tab goes back to its start
        app.buttons["Házi feladatok"].tap()
        XCTAssertTrue(shows(app.staticTexts["Matematika"]), "the demo homework")
        let done = app.staticTexts["doneHomework"]
        if done.exists { done.tap() }  // until its day, Thursday, it is in "Kész", closed
        XCTAssertTrue(shows(app.staticTexts["Megoldva"]), "the solved one says so")
        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        XCTAssertTrue(shows(app.staticTexts["Írásbeli témazáró · Az Árpád-kor"]))
    }

    func testLessonHomeworkAndTestDetails() {
        launch(on: "Órarend")
        let row = app.buttons.matching(identifier: "lessonRow").firstMatch
        if !shows(row) { app.buttons["nextWeek"].tap() }
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Időpont"]), "lesson detail")
        tab("Egyebek")
        app.buttons["Házi feladatok"].tap()
        app.staticTexts["Matematika"].firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["Feladva"]), "homework detail")
        tab("Egyebek")
        app.buttons["Számonkérések"].tap()
        app.staticTexts["Írásbeli témazáró · Az Árpád-kor"].tap()
        XCTAssertTrue(shows(app.staticTexts["Mód"]), "test detail")
    }

    /// A notification about messages, homework or tests opens that list, also over a page already open.
    func testNotificationOpensItsList() {
        launch()
        XCTAssertTrue(openLink("firka://more/messages", until: app.staticTexts["Szalagavatópróba"]), "the messages")
        app.staticTexts["Szalagavatópróba"].tap()
        XCTAssertTrue(shows(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Igazgatóság · '")).firstMatch), "its page open")
        XCTAssertTrue(openLink("firka://more/homework", until: app.navigationBars["Házi feladatok"]), "from a message's page to the homework list")
        tab("Kezdőlap")
        let more = app.tabBars.buttons.matching(NSPredicate(format: "label == 'Egyebek' AND isSelected == true")).firstMatch
        XCTAssertTrue(openLink("firka://more", until: more), "firka://more still opens the Egyebek tab")
    }

    /// A notification about one message, test or homework opens it over its list (the real path: a tapped
    /// notification's link handed over at launch, then links while running); one this account doesn't have (deleted
    /// since, another account's) opens just the list.
    func testNotificationOpensItsItem() {
        continueAfterFailure = true
        app.terminate()  // the tap starts the app
        launch(["FIRKA_TAPPED_NOTIFICATION": "firka://more/messages/p1"])
        XCTAssertTrue(shows(app.staticTexts["Szülői értekezlet"]) && app.navigationBars.buttons["Üzenetek"].exists, "the message, over its list")
        keepScreenshot("p4-link-message")
        XCTAssertTrue(openLink("firka://more/tests/t0", until: app.staticTexts["Bejelentve"]), "the test's page")
        XCTAssertTrue(app.navigationBars.buttons["Számonkérések"].exists, "over its list")
        XCTAssertTrue(openLink("firka://more/homework/h1", until: app.navigationBars.buttons["Házi feladatok"]), "the homework, over its list")
        XCTAssertTrue(openLink("firka://more/messages/p404", until: app.navigationBars["Üzenetek"]), "not this account's: the list")
        XCTAssertFalse(app.navigationBars.buttons["Üzenetek"].exists, "and no page of someone else's")
        XCTAssertTrue(openLink("firka://more/tests/x", until: app.navigationBars["Számonkérések"]))
        XCTAssertFalse(app.staticTexts["Bejelentve"].exists)
    }

    /// The keyboard covers a searched list's end (keyboardOverList): it still scrolls above it, and so does a field in a row.
    func testRowsReachableAboveTheKeyboard() {
        continueAfterFailure = true
        let search = app.searchFields.firstMatch, list = app.collectionViews.firstMatch, keyboard = app.keyboards.firstMatch
        /// It has slid in, not only begun to.
        func up() -> Bool { poll(3) { keyboard.exists && keyboard.frame.maxY <= app.frame.maxY } }
        launch(["FIRKA_DEMO": "manyMessages"])
        openMessages()
        search.tap()
        XCTAssertTrue(up())  // typed at sooner, it stays away: iOS takes the keys for a real keyboard's
        search.typeText("Értesítés 3")  // 3 and 30…39
        XCTAssertTrue(up())
        for _ in 0..<4 { drag(from: CGVector(dx: 0.985, dy: 0.5), to: CGVector(dx: 0.985, dy: 0.15)) }
        let last = app.staticTexts["Értesítés 39"]
        XCTAssertTrue(shows(last))
        settle(last)
        XCTAssertLessThan(last.frame.maxY, keyboard.frame.minY, "the last message, above the keyboard")
        XCTAssertGreaterThan(last.frame.maxY, keyboard.frame.minY - 150, "right above it, no empty band between")
        keepScreenshot("messages-keyboard-end")

        launch(["FIRKA_DEMO": "manyMessages"], on: "Egyebek")
        app.buttons["Tantárgyak, tanárok átnevezése"].tap()
        XCTAssertTrue(shows(search))
        let bar = app.tabBars.firstMatch.frame.minY
        let field = list.textFields.allElementsBoundByIndex.filter { $0.frame.maxY < bar }.max { $0.frame.minY < $1.frame.minY }!
        let name = field.placeholderValue!
        field.tap()
        XCTAssertTrue(up())
        let edited = list.textFields.matching(NSPredicate(format: "placeholderValue == %@", name)).firstMatch
        settle(edited)
        XCTAssertLessThanOrEqual(edited.frame.maxY, keyboard.frame.minY, "the field being edited isn't under the keyboard")
        keepScreenshot("rename-keyboard-field")
    }

    /// The line being written stays above the keyboard, at the ordinary text size and at the largest.
    func testLongMessageStaysAboveTheKeyboard() {
        continueAfterFailure = true
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityXXXL"] {
            textSize = size
            launch()
            openMessages()
            app.buttons["composeMessage"].tap()
            let text = any("composeText"), keyboard = app.keyboards.firstMatch
            let up = { self.poll(3) { keyboard.exists && keyboard.frame.maxY <= self.app.frame.maxY } }
            XCTAssertTrue(shows(text))
            text.tap()
            XCTAssertTrue(up(), "typed at sooner, the keyboard stays away")
            settle(text)
            let top = text.frame.minY
            // the keyboard's own keys: typeText counts as a real keyboard's, for which iOS leaves the page as if none were on screen.
            // The field's frame ends at the keyboard whatever is behind it, so only its top tells
            let key = { (n: String) in keyboard.descendants(matching: .any).matching(NSPredicate(format: "identifier ==[c] %@ OR label ==[c] %@", n, n)).firstMatch }
            let newLine = key("Return").exists ? key("Return") : key("return")
            for _ in 1...2 { newLine.tap(withNumberOfTaps: 10, numberOfTouches: 1) }  // ten in one event
            key("a").tap()
            XCTAssertTrue(up())
            settle(text)
            // the 21st line's foot, from the field's top; at the largest the frame begins at the screen's edge
            let foot = text.frame.minY + 21 * UIFont.systemFont(ofSize: 17).lineHeight
            if size == "UICTContentSizeCategoryL" { XCTAssertTrue((200...keyboard.frame.minY).contains(foot), "the last line, \(foot), is above the keyboard, \(keyboard.frame.minY)") }
            else { XCTAssertLessThan(text.frame.minY, top - 60, "\(size): the page followed the last line") }
            keepScreenshot("long-message-\(size)")
        }
    }

    /// A message written, left, found again and sent to two teachers, then a reply; a university has none of it.
    func testWriteAndSendMessage() {
        launch()
        openMessages()
        app.buttons["composeMessage"].tap()
        let send = app.buttons["composeSend"], subject = app.textFields["composeSubject"], text = any("composeText")
        XCTAssertTrue(shows(send))
        XCTAssertFalse(send.isEnabled, "nothing written yet")
        app.buttons["composeRecipients"].tap()
        let teacher = { (name: String) in self.app.buttons.matching(NSPredicate(format: "identifier == 'recipientRow' AND label CONTAINS %@", name)).firstMatch }
        XCTAssertTrue(shows(teacher("Kovács Anna")))
        teacher("Kovács Anna").tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("péter")
        XCTAssertTrue(gone(teacher("Kovács Anna")) && shows(teacher("Nagy Péter")))
        teacher("Nagy Péter").tap()
        XCTAssertTrue(teacher("Nagy Péter").isSelected)
        keepScreenshot("compose-recipients")
        app.navigationBars.buttons["Bezárás"].tap()  // the search, which hides the way back
        XCTAssertTrue(shows(teacher("Kovács Anna")))
        XCTAssertTrue(teacher("Kovács Anna").isSelected, "picked before the search")
        back()
        XCTAssertTrue(shows(subject))
        subject.tap()
        subject.typeText("Hiányzás")
        back()
        let draft = app.buttons["messageDraft"]
        XCTAssertTrue(shows(draft), "left, not lost")
        XCTAssertEqual(draft.label, "Piszkozat: Hiányzás")
        draft.tap()
        XCTAssertTrue(shows(subject))
        XCTAssertEqual(subject.value as? String, "Hiányzás")
        XCTAssertFalse(send.isEnabled, "no text yet")
        text.tap()
        text.typeText("Holnap nem leszek.")
        both("compose")
        send.tap()
        let ask = app.alerts["Elküldöd 2 címzettnek?"], keyboard = app.keyboards.firstMatch
        XCTAssertTrue(shows(ask))
        // the field has let go of the keyboard before the question: iOS would give it back as an alert closes, over the pages after this one too
        ask.buttons["Mégse"].tap()
        XCTAssertTrue(gone(ask))
        XCTAssertFalse(poll(1) { keyboard.exists }, "the keyboard doesn't come back")
        send.tap()
        XCTAssertTrue(shows(ask))
        XCTAssertTrue(ask.staticTexts["Kovács Anna, Nagy Péter"].exists, "who gets it, before it goes")
        ask.buttons["Küldés"].tap()
        XCTAssertTrue(shows(app.alerts["Az üzenet elment"]))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(shows(app.buttons["sentMessages"]))
        XCTAssertFalse(draft.exists)
        keepScreenshot("messages-with-sent")
        app.buttons["sentMessages"].tap()
        let row = app.buttons["sentRow"].firstMatch
        XCTAssertTrue(shows(row))
        row.tap()
        XCTAssertTrue(shows(app.staticTexts["Holnap nem leszek."]))
        XCTAssertFalse(app.buttons["messageReply"].exists || app.buttons["messageStar"].exists)
        tab("Egyebek")

        openMessages()
        app.staticTexts["Szülői értekezlet"].tap()
        app.buttons["messageReply"].tap()
        XCTAssertTrue(shows(subject))
        XCTAssertEqual(subject.value as? String, "Re: Szülői értekezlet")
        XCTAssertTrue(poll(3) { self.app.buttons["composeRecipients"].label.contains("Kovács Anna") }, "its sender")
        text.tap()
        text.typeText("Ott leszünk.")
        let discard = app.buttons["composeDiscard"], delete = app.buttons["Törlés"].firstMatch
        let place = discard.frame.midY
        discard.tap()
        XCTAssertTrue(shows(delete))
        settle(delete)
        XCTAssertLessThan(abs(delete.frame.midY - place), 200, "asked at the button, not at the top of the page")
        delete.tap()
        XCTAssertTrue(shows(app.buttons["messageReply"]), "thrown away: back on the message")

        launch(["FIRKA_DEMO": "neptun"], on: "Egyebek")
        app.buttons["Üzenetek"].tap()
        XCTAssertTrue(shows(app.staticTexts["Megnyílt a vizsgajelentkezés"]))
        XCTAssertFalse(app.buttons["composeMessage"].exists || app.buttons["sentMessages"].exists)
    }
}
