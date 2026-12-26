import XCTest

/// Beállítások: the calendar, the owner's server; signing in and out.
extension FirkaUITests {
    /// Beállítások › Naptár: off by default; turning it on first says why full calendar access is asked for, what goes
    /// in, and that it syncs through the calendar's account and stays after signing out; "Mégse" leaves it off (no
    /// system prompt, nothing written).
    func testCalendarExportExplainsBeforeAsking() {
        app.resetAuthorizationStatus(for: .calendar)
        launch()
        openSettings()
        let toggle = app.switches["calendarToggle"]
        scrollDown(6) { toggle.exists && toggle.isHittable }
        XCTAssertEqual(toggle.value as? String, "0", "opt-in")
        toggle.switches.firstMatch.tap()
        let why = app.alerts["Hozzáférés a naptárhoz"]
        XCTAssertTrue(shows(why), "the reason before the system's question")
        let says = { (text: String) in why.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists }
        XCTAssertTrue(says("tantárgy, kezdés, vége, terem") && says("szinkronizálódhatnak") && says("kijelentkezve is megmaradnak"),
                      "what goes in, that it syncs through the account, and that it stays after signing out")
        why.buttons["Mégse"].tap()
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["calendarRefresh"].exists)
    }

    /// #17: allowing full calendar access turns the export on with its refresh button and no "no access" warning.
    func testCalendarAccessGrantedLeavesNoWarning() {
        app.resetAuthorizationStatus(for: .calendar)
        launch()
        openSettings()
        let toggle = app.switches["calendarToggle"]
        scrollDown(6) { toggle.exists && toggle.isHittable }
        toggle.switches.firstMatch.tap()
        app.alerts["Hozzáférés a naptárhoz"].buttons["Tovább"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
            .matching(NSPredicate(format: "label CONTAINS[c] 'Full Access' OR label BEGINSWITH[c] 'Teljes'")).firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "iOS's question")
        // a tap while iOS's prompt still animates in is lost (and the prompt stays for the next test): tap once it
        // takes taps, and again if it's still there
        until(NSPredicate(format: "isHittable == true"), allow, "iOS's prompt settled")
        allow.tap()
        if !gone(allow) { allow.tap() }
        XCTAssertTrue(gone(allow), "iOS's prompt answered")
        XCTAssertTrue(shows(app.buttons["calendarRefresh"], timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'A Firkának nincs teljes hozzáférése'")).firstMatch.exists,
                       "access was given: no warning")
    }

    func testLiveActivitySwitchFlips() {
        launch()
        openSettings()
        let toggle = reveal(app.switches["Mai órák a zárolt képernyőn"])
        XCTAssertTrue(shows(toggle))
        let before = toggle.value as? String
        toggle.switches.firstMatch.tap()
        XCTAssertNotEqual(toggle.value as? String, before, "the switch shows the new setting")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, before)
    }

    func testRenameASubject() {
        launch()
        tab("Egyebek")
        app.buttons["Tantárgyak, tanárok átnevezése"].tap()
        let field = app.textFields["Matematika"]
        XCTAssertTrue(shows(field))
        field.tap()
        field.typeText("Matek\n")  // Return puts the on-screen keyboard away: it covers the tab bar where the simulator shows it
        XCTAssertTrue(gone(app.keyboards.firstMatch))
        tab("Jegyek")
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matek,'")).firstMatch
        scrollDown(5) { renamed.exists }
        XCTAssertTrue(renamed.exists, "the new name shows up on the grades screen")
    }

    // MARK: The server

    /// Scrolls until all of `e` is above the tab bar.
    private func bringUp(_ e: XCUIElement) {
        scrollDown(6) { !(e.frame.maxY > app.tabBars.firstMatch.frame.minY) }
    }

    /// Settings with the fake server in `state` and its switch on.
    private func openServerSettings(_ state: String) {
        launch(["FIRKA_PUSH_SERVER": "https://push.invalid", "FIRKA_SERVER": state])
        tab("Egyebek")
        reveal(app.buttons["Beállítások"]).tap()
        let toggle = app.switches["serverPushToggle"]
        XCTAssertTrue(shows(toggle))
        scrollDown(4) { toggle.exists && toggle.isHittable }
        if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
    }

    func testServerNotificationSettings() {
        launch(["FIRKA_PUSH_SERVER": "https://push.invalid"])
        openSettings()
        let toggle = app.switches["serverPushToggle"]
        XCTAssertTrue(shows(toggle), "shown only when the app has a server's address")
        if (toggle.value as? String) != "1" { toggle.switches.firstMatch.tap() }
        XCTAssertTrue(shows(app.staticTexts["A szerver nem érhető el. Ellenőrizd, hogy be van-e kapcsolva a Tailscale."]), "no server there")
        // the server can't send: the phone does (its blocker, if any, shows too: ServerPushTests.deliveryMode)
        let mode = app.descendants(matching: .any)["deliveryMode"]
        XCTAssertTrue(shows(mode) && mode.label == "Értesítéseket küld, ez a telefon", mode.label)
        app.buttons["serverPushTest"].tap()
        XCTAssertTrue(shows(app.staticTexts["Nem sikerült elküldeni. Ellenőrizd, hogy be van-e kapcsolva a Tailscale."]))
        toggle.switches.firstMatch.tap()  // off again: the setting outlives the launch
        XCTAssertFalse(app.buttons["serverPushTest"].exists)
    }

    /// #219 #220 Settings with the owner's server (a fake one, FIRKA_SERVER): who sends, its last full check; off pauses it,
    /// says so only when the server does, keeps the warning and offers a retry otherwise; on resumes.
    func testServerPauseInSettings() {
        openServerSettings("busy")
        let toggle = app.switches["serverPushToggle"], mode = any("deliveryMode")
        until(NSPredicate(format: "label == 'Értesítéseket küld, a szerver (ntfy)'"), mode, "healthy")
        XCTAssertTrue(shows(any("serverLastOk")) && !any("serverNotice").exists, "all well: nothing to explain")
        keepScreenshot("server-on")
        toggle.switches.firstMatch.tap()  // this server refuses the first pause
        XCTAssertTrue(shows(app.staticTexts["A szerveres értesítéseket nem sikerült kikapcsolni."]))
        XCTAssertTrue(app.buttons["serverRetry"].exists && !any("serverPaused").exists)
        keepScreenshot("server-off-failed")
        XCTAssertEqual(reveal(app.staticTexts["serverOffWarning"]).label,
                       "A szerver továbbra is küldhet értesítéseket az ntfy appban a legutóbbi beállításokkal (meglepetésjegyek is).",
                       "not confirmed: the warning stays, and doesn't say the switch is this phone's alone (#230)")
        bringUp(app.staticTexts["serverOffWarning"])
        keepScreenshot("server-off-failed-footer")
        app.swipeDown()
        app.buttons["serverRetry"].tap()
        XCTAssertTrue(shows(any("serverPaused")), "the server says it's paused")
        XCTAssertEqual(any("serverPaused").label, "Szerveres értesítések, szünetelnek")
        XCTAssertFalse(app.staticTexts["serverOffWarning"].exists || any("serverNotice").exists || mode.exists)
        keepScreenshot("server-paused")
        app.swipeDown()
        toggle.switches.firstMatch.tap()
        until(NSPredicate(format: "label == 'Értesítéseket küld, a szerver (ntfy)'"), mode, "resumed")
        toggle.switches.firstMatch.tap()  // off again: the setting outlives the launch
        XCTAssertTrue(shows(any("serverPaused")))
    }

    /// #220 What's wrong in one line with the last full check, in dark mode and at the largest text; an older server can't be paused.
    func testServerProblemsInSettings() {
        XCUIDevice.shared.appearance = .dark
        openServerSettings("partial")
        XCTAssertTrue(shows(app.staticTexts["A szerver nem kapott meg minden adatot a KRÉTÁ-ból. Addig a telefon értesít."]))
        XCTAssertEqual(any("deliveryMode").label, "Értesítéseket küld, ez a telefon")
        XCTAssertTrue(any("serverLastOk").exists)
        keepScreenshot("server-partial-dark")
        textSize = Self.largestText
        openServerSettings("partial")
        scrollTo(any("serverLastOk"))
        XCTAssertTrue(any("serverNotice").frame.maxX <= app.frame.maxX && any("serverNotice").frame.minX >= 0)
        keepScreenshot("server-partial-largest")
        openServerSettings("old")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        let warning = app.staticTexts["serverOffWarning"]
        scrollDown(10) { warning.exists }
        XCTAssertTrue(warning.exists && !any("serverPaused").exists, "an older server can't be paused")
        XCTAssertTrue(warning.label.hasPrefix("A szerveres értesítések kikapcsolása csak ezt a telefont érinti"), "and how to stop it there")
        bringUp(warning)
        keepScreenshot("server-old-largest")
    }

    /// #230 The switch off with the server signed out (a session that expired while paused ends there): said, not guessed why.
    func testServerSignedOutInSettings() {
        openServerSettings("loggedOut")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        XCTAssertTrue(shows(app.staticTexts["A szerver nincs bejelentkezve a KRÉTÁ-ba. Jelentkeztesd be újra."]))
        XCTAssertFalse(any("serverPaused").exists || app.buttons["serverRetry"].exists, "not known to be paused, nothing to try from here")
        keepScreenshot("server-signedout")
        XCTAssertEqual(reveal(app.staticTexts["serverOffWarning"]).label,
                       "A szerver most nem értesít, de újra bejelentkeztetve ismét küldhet értesítéseket az ntfy appban.")
        bringUp(app.staticTexts["serverOffWarning"])
        keepScreenshot("server-signedout-footer")
        XCUIDevice.shared.appearance = .dark
        textSize = Self.largestText
        openServerSettings("loggedOut")
        app.switches["serverPushToggle"].switches.firstMatch.tap()
        let warning = app.staticTexts["serverOffWarning"], notice = any("serverNotice")
        scrollTo(notice)
        bringUp(notice)
        keepScreenshot("server-signedout-largest")
        scrollDown(10) { warning.exists }
        bringUp(warning)
        XCTAssertTrue(warning.frame.minX >= 0 && warning.frame.maxX <= app.frame.maxX)
        keepScreenshot("server-signedout-footer-largest")
    }

    // MARK: Signing in and out

    /// Logged out: KRÉTA or a university; the university list finds BME without accents, and an address can be typed.
    func testLoginChoosesKretaOrUniversity() {
        launch(["FIRKA_DEMO": "loggedOut"])
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
        XCTAssertEqual(app.buttons["loginNeptun"].label, "Neptun (egyetem)", "named like KRÉTA (iskola)")
        XCTAssertEqual(app.buttons["loginKreta"].label, "KRÉTA (iskola)", "primary schools use it too")
        app.buttons["loginNeptun"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(shows(search))
        search.tap()
        search.typeText("muszaki")
        XCTAssertTrue(shows(app.buttons["Budapesti Műszaki és Gazdaságtudományi Egyetem"]))
        XCTAssertFalse(app.buttons["Szegedi Tudományegyetem"].exists, "the search narrows the list")
        XCTAssertTrue(app.buttons["neptunAddress"].exists, "a university not on the list: type its Neptun address")
    }

    /// A typed Neptun address is checked before any lookup; a bad one or a failed lookup says why, and the dialog,
    /// its cancel, the list and the sheet's cancel still work after it.
    func testNeptunAddressSaysWhatIsWrong() {
        launch(["FIRKA_DEMO": "loggedOut"])
        app.buttons["loginNeptun"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(shows(search))
        search.tap()
        search.typeText("muszaki")   // a short list, so the address button is on screen
        func type(_ text: String) {
            XCTAssertTrue(shows(app.buttons["neptunAddress"]))
            app.buttons["neptunAddress"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(shows(field))
            field.tap()
            let old = (field.value as? String).flatMap { $0 == field.placeholderValue ? nil : $0 } ?? ""
            if !old.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
            field.typeText(text)
            app.alerts.buttons["Tovább"].tap()
            // under XCUITest the first tap after typing only ends the editing (by hand one tap does it)
            if app.alerts["Neptun címe"].waitForExistence(timeout: 1) { app.alerts["Neptun címe"].buttons["Tovább"].tap() }
        }
        func error(_ text: String) {
            let alert = app.alerts["Nem sikerült"]
            XCTAssertTrue(shows(alert, timeout: 20), "an error instead of nothing")
            XCTAssertTrue(alert.staticTexts[text].exists, alert.debugDescription)
            alert.buttons["OK"].tap()
        }
        type("https://[")
        error("Ez nem érvényes webcím. Például: https://neptun.egyetem.hu/hallgato/")
        type("   ")
        error("Add meg a Neptun webes címét.")

        app.buttons["neptunAddress"].tap()
        app.alerts.buttons["Mégse"].tap()
        XCTAssertTrue(gone(app.alerts.firstMatch), "cancel just closes it")

        type("https://127.0.0.1:9/hallgato/")   // nothing listens there: the lookup fails
        error("A Neptun nem érhető el. Próbáld újra később.")

        XCTAssertTrue(shows(app.buttons["Budapesti Műszaki és Gazdaságtudományi Egyetem"]), "the list still works")
        app.buttons["Bezárás"].tap()   // the search's close first, then the sheet's cancel
        XCTAssertTrue(shows(app.buttons["Mégse"]))
        app.buttons["Mégse"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]), "the sheet's cancel goes back to the login")
    }

    /// #19: logged out at the largest text: the whole explanation and both login buttons, scrolling if needed.
    func testLargestTextLoginFits() {
        textSize = Self.largestText
        launch(["FIRKA_DEMO": "loggedOut"])
        let kreta = app.buttons["loginKreta"], neptun = app.buttons["loginNeptun"]
        XCTAssertTrue(shows(kreta))
        let intro = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Nem hivatalos KRÉTA'")).firstMatch
        XCTAssertTrue(intro.exists)
        XCTAssertGreaterThan(intro.frame.height, 300, "wrapped in full at this size, not cut to a few lines: \(intro.frame)")
        keepScreenshot("largest text, login")
        scrollDown(5) { neptun.exists && app.windows.firstMatch.frame.contains(neptun.frame) }
        XCTAssertTrue(neptun.isHittable && app.windows.firstMatch.frame.contains(neptun.frame), "reachable: \(neptun.frame)")
        XCTAssertGreaterThan(neptun.frame.height, 80, "its label wraps instead of \"…\": \(neptun.frame)")
    }

    func testLogoutGoesToLogin() {
        launch()
        openSettings()
        keepScreenshot("settings")
        reveal(app.buttons["Kijelentkezés"].firstMatch).tap()
        XCTAssertTrue(shows(app.alerts.firstMatch))
        keepScreenshot("logout-alert")
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]))
    }

    /// #5: a logout the Keychain refuses says so in Settings and keeps the account.
    func testFailedLogoutSaysSoInSettings() {
        launch(["FIRKA_FAIL_KEYCHAIN_DELETE": "1"])
        openSettings()
        let logout = app.buttons["Kijelentkezés"].firstMatch
        scrollDown(6) { logout.exists && logout.isHittable }
        logout.tap()
        app.alerts.buttons["Kijelentkezés"].tap()
        let failed = app.alerts.matching(NSPredicate(format: "label BEGINSWITH 'Nem sikerült kijelentkezni'")).firstMatch
        XCTAssertTrue(shows(failed), "said, not silently ignored")
        failed.buttons["OK"].tap()
        XCTAssertFalse(app.buttons["loginKreta"].exists, "still signed in")
        XCTAssertTrue(app.tabBars.firstMatch.exists)
    }

    /// #5: the same on the expired-login screen: it stays, with the reason.
    func testFailedLogoutOnTheReauthScreen() {
        launch(["FIRKA_DEMO": "reauth", "FIRKA_FAIL_KEYCHAIN_DELETE": "1"])
        let expired = app.staticTexts["A bejelentkezésed lejárt. Jelentkezz be újra."], refused = app.staticTexts
            .matching(NSPredicate(format: "label BEGINSWITH 'Nem sikerült kijelentkezni'")).firstMatch
        XCTAssertTrue(shows(expired))
        func logout() {
            app.buttons["Kijelentkezés"].firstMatch.tap()
            XCTAssertTrue(shows(app.alerts["Biztosan kijelentkezel?"]), "AUD-005 asked first, as in Settings")
        }
        logout()
        keepScreenshot("reauth-logout-alert")
        app.alerts.buttons["Mégse"].tap()
        XCTAssertTrue(gone(app.alerts.firstMatch) && expired.exists && !refused.exists, "taken back: nothing happened")
        logout()
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(refused))
        XCTAssertTrue(expired.exists, "the screen stays")
    }

    /// AUD-005 "Később": the saved timetable stays in reach, with the reason and the way back; a refresh asks again, not the app itself.
    func testExpiredLoginLater() {
        continueAfterFailure = true
        launch(["FIRKA_DEMO": "reauth"])
        let expired = app.staticTexts["A bejelentkezésed lejárt. Jelentkezz be újra."], later = app.buttons["loginLater"]
        XCTAssertTrue(shows(expired) && shows(later))
        both("p46-expired-login")
        later.tap()
        let line = app.buttons["homeLogin"]
        XCTAssertTrue(shows(line) && line.label.contains("lejárt") && !expired.exists, "Home says why the data is from before")
        both("p46-expired-login-later")
        tab("Órarend")
        XCTAssertTrue(shows(app.buttons.matching(identifier: "lessonRow").firstMatch), "the saved lessons")
        tab("Hiányzások")
        XCTAssertTrue(shows(any("listStale")), "from before, said")
        XCUIDevice.shared.press(.home)
        app.activate()
        sleep(2)
        XCTAssertFalse(expired.exists, "not by itself")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(shows(expired), "a refresh asked for")
        later.tap()
        tab("Kezdőlap")
        line.tap()
        XCTAssertTrue(shows(expired), "the line leads to it")
    }

    /// #1: another account replacing this one (as a reauthentication does) leaves none of the previous student's pages.
    func testAccountSwitchLeavesNoPreviousPage() {
        launch()
        tab("Egyebek")
        app.buttons["messagesMenu"].tap()
        let row = app.buttons.matching(identifier: "messageRow").firstMatch
        XCTAssertTrue(shows(row))
        row.tap()
        XCTAssertTrue(shows(app.buttons["messageStar"]), "a message of the first account is open")
        let other = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Eszter!'")).firstMatch
        XCTAssertTrue(openLink("firka://debug/switch-account", until: other, timeout: 10), "the other account's Home")
        XCTAssertFalse(app.buttons["messageStar"].exists, "the previous account's message is gone")
        XCTAssertTrue(app.tabBars.buttons["Kezdőlap"].isSelected)
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["messagesMenu"]), "Egyebek starts at its list, not on the old page")
    }

    /// Several accounts: Egyebek lists them, a tap switches with the data at once, adding one can be cancelled, a logout says
    /// whose it is and brings the next one, and an expired one's login page says whose it is and leads out.
    func testSeveralAccounts() throws {
        launch(["FIRKA_DEMO": "accounts"])
        let active = any("activeAccount"), rows = app.buttons.matching(identifier: "accountRow"), row = rows.firstMatch
        let greets = { (name: String) in self.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name + "!")).firstMatch }
        tab("Egyebek")
        XCTAssertTrue(shows(active) && active.label.contains("Nagy László") && active.isSelected, active.debugDescription)
        XCTAssertTrue(rows.count == 1 && row.label.contains("Kiss Eszter") && row.label.contains("Minta Általános Iskola"))
        both("accounts-list")
        try audit([("Fiókok", {}, {})])

        app.buttons["addAccount"].tap()
        XCTAssertTrue(shows(app.buttons["loginKreta"]) && app.navigationBars["Fiók hozzáadása"].exists)
        both("accounts-add")
        app.buttons["Mégse"].tap()
        XCTAssertTrue(gone(app.buttons["loginKreta"]) && active.label.contains("Nagy László") && rows.count == 1, "cancelled: as it was")

        row.tap()
        XCTAssertTrue(shows(greets("Eszter")) && app.tabBars.buttons["Kezdőlap"].isSelected, "the other account's Home")
        tab("Egyebek")
        XCTAssertTrue(shows(active) && active.label.contains("Kiss Eszter") && row.label.contains("Nagy László"))
        app.buttons["Beállítások"].tap()
        reveal(app.buttons["Kijelentkezés"].firstMatch).tap()
        XCTAssertTrue(shows(app.alerts.firstMatch))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kiss Eszter' AND label CONTAINS 'Nagy László'")).firstMatch.exists)
        keepScreenshot("accounts-logout")
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(shows(greets("László")), "the next one comes forward")
        tab("Egyebek")
        XCTAssertTrue(shows(app.buttons["addAccount"]) && !row.exists && !active.exists, "one account: the list as ever")
        keepScreenshot("accounts-one")
        // the login that ends the adding: the sheets go with the screen they were on
        app.buttons["addAccount"].tap()
        XCTAssertTrue(shows(app.buttons["loginNeptun"]))
        app.buttons["loginNeptun"].tap()
        XCTAssertTrue(shows(app.searchFields.firstMatch))
        XCTAssertTrue(openLink("firka://debug/switch-account", until: greets("Eszter"), timeout: 10))
        XCTAssertTrue(gone(app.searchFields.firstMatch) && gone(app.buttons["loginNeptun"]) && app.tabBars.buttons["Kezdőlap"].isHittable)

        textSize = Self.largestText
        launch(["FIRKA_DEMO": "accountsExpired"])
        tab("Egyebek")
        scrollDown(3) { row.exists && row.isHittable }
        keepScreenshot("accounts-list-largest")
        row.tap()
        let whose = any("expiredAccount")
        XCTAssertTrue(shows(whose, timeout: 5) && whose.label.contains("Kiss Eszter"), "whose login it is")
        both("accounts-expired-largest")
        let other = app.buttons["switchAccount"]
        scrollDown(6) { other.exists && other.isHittable }
        other.tap()
        app.buttons["Nagy László, Demó Gimnázium"].tap()
        XCTAssertTrue(gone(whose) && shows(greets("László")))

        textSize = nil
        launch(["FIRKA_DEMO": "accountsExpired"])
        tab("Egyebek")
        row.tap()
        XCTAssertTrue(shows(whose, timeout: 5))
        both("accounts-expired")
        other.tap()
        app.buttons["Nagy László, Demó Gimnázium"].tap()
        XCTAssertTrue(shows(greets("László")))
        tab("Egyebek")
        row.swipeLeft()
        app.buttons["Kijelentkezés"].firstMatch.tap()
        XCTAssertTrue(shows(app.alerts.firstMatch))
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kiss Eszter'")).firstMatch.exists)
        app.alerts.buttons["Kijelentkezés"].tap()
        XCTAssertTrue(gone(row) && !active.exists, "only the active one is left")
    }

    /// The first-use tutorial (FIRKA_TUTORIAL=1: as after a first login): through its pages to Home, again from
    /// Beállítások, and every button still in reach at the largest text.
    func testTutorialAfterLoginAndAgain() throws {
        let next = app.buttons["tutorialNext"], skip = app.buttons["tutorialSkip"]
        let through = { (first: Int) in
            for page in first...6 {
                XCTAssertTrue(skip.isHittable && next.isHittable, "page \(page)")
                XCTAssertEqual(next.label, page == 6 ? "Kezdjük" : "Tovább")
                next.tap()
            }
            XCTAssertTrue(self.shows(self.app.tabBars.buttons["Kezdőlap"]))
            XCTAssertTrue(self.gone(skip))
        }
        launch(["FIRKA_TUTORIAL": "1"])
        XCTAssertTrue(shows(next))
        for mode in [XCUIDevice.Appearance.light, .dark] {  // not `audit`: there is no tab bar here
            XCUIDevice.shared.appearance = mode
            Thread.sleep(forTimeInterval: 1)  // drawn again
            keepScreenshot("tutorial-\(mode == .dark ? "dark" : "light")")
            try app.performAccessibilityAudit(for: .contrast) { $0.compactDescription.contains("nearly") }  // as `audit`: not iOS's own greys
        }
        XCUIDevice.shared.appearance = .light
        // the look once the app is known: picked here, the last page is in it, and so is the app
        XCTAssertTrue(shows(app.staticTexts["Kezdőlap"]))
        for _ in 1...4 { next.tap() }
        XCTAssertTrue(shows(app.buttons["theme-kihegyezve"]) && app.buttons["theme-kihegyezve"].isSelected)
        app.buttons["theme-plakat"].tap()
        XCTAssertTrue(poll(3) { self.app.buttons["theme-plakat"].isSelected })
        next.tap()
        XCTAssertTrue(shows(app.staticTexts["Értesítések"]))
        keepScreenshot("tutorial-plakat")
        app.swipeRight()
        XCTAssertTrue(shows(app.buttons["theme-plakat"]) && poll(3) { self.app.buttons["theme-plakat"].isHittable }, "a swipe leads back")
        through(5)
        XCTAssertTrue(app.tabBars.buttons["Kezdőlap"].isSelected)
        openPersonalization()
        XCTAssertTrue(app.buttons["themeLink"].label.contains("Plakát"), app.buttons["themeLink"].label)
        back(); back()
        openSettings()
        let start = app.buttons["startTab"]
        scrollTo(start)
        XCTAssertTrue(start.exists, "Kezdő fül")
        keepScreenshot("settings-start-tab")
        let again = app.buttons["tutorialAgain"]
        scrollTo(again)
        again.tap()
        XCTAssertTrue(shows(skip))
        skip.tap()
        XCTAssertTrue(gone(skip))
        XCTAssertTrue(again.exists, "back where it was asked for")

        launch()  // FIRKA_TUTORIAL still set: a first installation again
        XCTAssertTrue(shows(skip))
        XCTAssertFalse(openLink("firka://absences", until: app.tabBars.firstMatch, timeout: 2), "a widget's or an Apple Calendar link waits")
        skip.tap()
        XCTAssertTrue(shows(app.tabBars.buttons["Hiányzások"]) && app.tabBars.buttons["Hiányzások"].isSelected, "and opens after it")

        textSize = Self.largestText
        launch()
        XCTAssertTrue(shows(next))
        keepScreenshot("tutorial-largest-first")
        for _ in 1...5 { next.tap() }
        keepScreenshot("tutorial-largest-last")
        app.scrollViews.firstMatch.swipeUp()
        keepScreenshot("tutorial-largest-scrolled")
        next.tap()
        XCTAssertTrue(shows(app.tabBars.buttons["Kezdőlap"]))
    }
}
