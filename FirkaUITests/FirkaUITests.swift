import XCTest

/// The real app, tapped through in demo mode (fake data, no KRÉTA account, no network).
/// Catches what unit tests can't: a screen that crashes, a button that does nothing, wrong navigation.
@MainActor
final class FirkaUITests: XCTestCase {
    /// One for the whole run: the app stays open between tests (`launch`).
    let app = shared
    private static let shared = XCUIApplication()
    /// A demo this run launched is open and well: the next one can start over in it.
    private static var open = false

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait  // a test (or a hand) may have left it sideways
        app.launchArguments = []
        app.launchEnvironment = ["FIRKA_DEMO": "1",  // fresh demo data on every launch
                                 "FIRKA_PUSH_SERVER": "https://push.invalid",  // never the owner's real server (Config/Local.xcconfig)
                                 "FIRKA_TIMETABLE_ENTRY_NOW": iso(Self.budapest.startOfDay(for: Date()))]
    }

    /// The simulator keeps both: leave them as the next test expects, also after a failure.
    override func tearDown() async throws {
        let failed = testRun?.totalFailureCount != 0
        if failed, app.state == .runningForeground { keepScreenshot("failed") }  // Xcode's own recording is off (the scheme): a video all along
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.orientation = .portrait
        if failed { Self.open = false }  // whatever it left: the next one gets a new process
    }

    /// The demo from its start, with its fixture; setUp doesn't start it, so a test pays only for the one it needs.
    /// The open app starts over in place (DemoStart): a launch costs XCTest 5 s. `app.terminate()` before asks for a real one,
    /// for what only a new process shows.
    func launch(_ env: [String: String] = [:]) {
        app.launchEnvironment.merge(env) { $1 }
        if Self.open, app.launchEnvironment["FIRKA_DEMO"] != nil, app.state == .runningForeground, startOver() { return }
        app.launch()
        Self.open = true
    }

    /// false: the app didn't answer; a launch is the way then.
    private func startOver() -> Bool {
        var link = URLComponents(string: "firka://debug/start")!
        let env = app.launchEnvironment.merging(["FIRKA_ARGUMENTS": app.launchArguments.joined(separator: "\n")]) { $1 }
        link.queryItems = env.map { URLQueryItem(name: $0.key, value: $0.value) }
        link.percentEncodedQuery = link.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let started = XCTDarwinNotificationExpectation(notificationName: "firka.demo.started")
        XCUIDevice.shared.system.open(link.url!)
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if XCTWaiter.wait(for: [started], timeout: 2) == .completed { return true }
        guard prompt.exists else { return false }  // iOS's one-time question
        prompt.tap()
        return XCTWaiter.wait(for: [started], timeout: 2) == .completed
    }

    /// The school's calendar, wherever the tests run.
    static let budapest: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Budapest")!
        c.firstWeekday = 2
        return c
    }()
    /// This week's, at midnight.
    static var monday: Date { budapest.dateInterval(of: .weekOfYear, for: Date())!.start }
    /// A moment, as the fixtures' clocks take it.
    func iso(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
    func tab(_ name: String) {
        let button = app.tabBars.buttons[name].firstMatch
        // Negyvenöt's bar shrinks to its selected tab while a lesson is on and a list scrolls down; a tap on it opens it
        if !button.exists { app.tabBars.buttons.matching(NSPredicate(format: "identifier != 'runningLesson'")).firstMatch.tap(); _ = shows(button) }
        button.tap()
    }
    func openSettings() {
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
    }
    var weekTitle: XCUIElement { app.staticTexts["weekTitle"] }

    /// Until `ok`, looked at ten times a second (XCTest's own waits look only once), at most `timeout`; whether it came true.
    func poll(_ timeout: TimeInterval, _ ok: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !ok() {
            if Date() > end { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return true
    }
    func shows(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { poll(timeout) { e.exists } }
    func gone(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { poll(timeout) { !e.exists } }
    /// Lists animate: until the query has `n` matches.
    func wait(_ q: XCUIElementQuery, count op: String, _ n: Int, _ message: String = "") {
        let p = NSPredicate(format: "count \(op) \(n)")
        XCTAssertTrue(poll(5) { p.evaluate(with: q) }, message)
    }
    func until(_ p: NSPredicate, _ e: XCUIElement, _ message: String) { XCTAssertTrue(poll(5) { p.evaluate(with: e) }, message) }

    /// Every element of a type on screen, its label, value and frame read at once: asked one by one, each is a query of its own.
    func all(_ type: XCUIElement.ElementType) -> [XCUIElementSnapshot] {
        func under(_ s: XCUIElementSnapshot) -> [XCUIElementSnapshot] { (s.elementType == type ? [s] : []) + s.children.flatMap(under) }
        return (try? app.snapshot()).map(under) ?? []
    }

    /// Half a screen on, or back, along the lists' margin, where no chart or row takes the drag. The demo's lists stop where
    /// the finger lifts (UIScrollView.withoutFling).
    func scrollDown() { drag(from: 0.8, to: 0.25) }
    func scrollUp() { drag(from: 0.3, to: 0.85) }
    /// Until `done`, looked at only as often as it takes (each look asks the app), at most `most` times; whether it moved.
    @discardableResult func scrollDown(_ most: Int, until done: () -> Bool) -> Bool { scroll(most, scrollDown, done) }
    @discardableResult func scrollUp(_ most: Int, until done: () -> Bool) -> Bool { scroll(most, scrollUp, done) }
    private func scroll(_ most: Int, _ step: () -> Void, _ done: () -> Bool) -> Bool {
        for i in 0..<most {
            if done() { return i > 0 }
            step()
        }
        return most > 0
    }
    private func drag(from: Double, to: Double) {
        let at = { self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: $0)) }
        at(from).press(forDuration: 0, thenDragTo: at(to), withVelocity: 2000, thenHoldForDuration: 0)
    }

    /// Until `e` stops moving (a scroll coming to rest), at most a second.
    func settle(_ e: XCUIElement) {
        var last = e.frame
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.1)
            if e.frame == last { return }
            last = e.frame
        }
    }

    /// A link as a tapped notification brings it: through the system, to the app as it is (XCUIApplication.open starts
    /// a new process). Taps iOS's one-time "Open" prompt if it comes; true once `shown` exists.
    func openLink(_ url: String, until shown: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        XCUIDevice.shared.system.open(URL(string: url)!)
        let prompt = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if shown.exists { return true }
            if prompt.exists { prompt.tap() }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        return shown.exists
    }

    /// Low-contrast text on each screen, in light and dark mode: name, how to get there, how to leave it.
    func audit(_ screens: [(String, () -> Void, () -> Void)]) throws {
        var found: [String] = []
        for mode in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = mode
            for (screen, open, leave) in screens {
                open()
                defer { leave() }
                settle(app.navigationBars.firstMatch)  // a scroll and the large title come to rest
                let tabBar = app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -60)  // with the fade above it
                let barBottom = app.navigationBars.firstMatch.frame.maxY  // rows scrolled up under it or the status bar
                try app.performAccessibilityAudit(for: .contrast) { issue in
                    // Not ours to fix: iOS's own secondary greys ("nearly passed"), disabled controls (meant to be faint),
                    // rows scrolled under the see-through tab bar or into the fade above it.
                    let ignore = issue.compactDescription.contains("nearly") || issue.element?.isEnabled == false
                        || issue.element.map { $0.frame.intersects(tabBar) || $0.frame.minY < barBottom } == true
                    if !ignore {
                        found.append("\(mode == .dark ? "sötét" : "világos") · \(screen): \(issue.element?.label ?? "?") – \(issue.compactDescription)")
                    }
                    return true  // collect all of them, report below
                }
            }
        }
        XCTAssertTrue(found.isEmpty, "low contrast:\n" + found.joined(separator: "\n"))
    }

    /// Start again with more of the fixture changed (or the first time, from a helper).
    func relaunch(_ env: [String: String]) { launch(env) }

    /// Jegyek › Matematika.
    func openMath() {
        tab("Jegyek")
        let math = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Matematika,'")).firstMatch  // "4,00, Matematika, 5, 5…"
        scrollTo(math, 5)  // under the summary; slow: no fling to wait out
        math.tap()
        XCTAssertTrue(shows(app.navigationBars["Matematika"]))
    }

    /// The screenshot's colour at a point (in points), 0…1.
    func pixel(_ shot: XCUIScreenshot, _ p: CGPoint) -> [Double] {
        let cg = shot.image.cgImage!, s = Double(cg.width) / shot.image.size.width
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: -(p.x * s).rounded(.down), y: -(Double(cg.height) - 1 - (p.y * s).rounded(.down)),
                                width: Double(cg.width), height: Double(cg.height)))
        return px.prefix(3).map { Double($0) / 255 }
    }

    func luminance(_ c: [Double]) -> Double { 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] }

    func openPersonalization() {
        tab("Egyebek")
        if !shows(app.buttons["Beállítások"], timeout: 1) { tab("Egyebek") }  // a second tap goes back to the tab's start
        app.buttons["Beállítások"].tap()
        app.buttons["personalizationLink"].tap()
        XCTAssertTrue(shows(app.navigationBars["Személyre szabás"]))
    }

    /// A row further down a long form: rows appear only once scrolled onto the screen.
    func reveal(_ e: XCUIElement) -> XCUIElement {
        scrollDown(5) { e.exists && e.isHittable }
        return e
    }

    func keepScreenshot(_ name: String) {
        // sideways the app's own screenshot comes out cropped on an upright canvas: the screen's then
        let shot = XCTAttachment(screenshot: XCUIDevice.shared.orientation.isLandscape ? XCUIScreen.main.screenshot() : app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    static let largestText = "UICTContentSizeCategoryAccessibilityXXXL"
    /// The text size from the next start on (DemoStart.applyTextSize).
    var textSize: String? {
        get { app.launchEnvironment["FIRKA_TEXT_SIZE"] }
        set { app.launchEnvironment["FIRKA_TEXT_SIZE"] = newValue }
    }

    var statsHeader: XCUIElement { app.descendants(matching: .any).matching(identifier: "statsHeader").firstMatch }
    var monthTitle: XCUIElement { any("monthTitle") }
    func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func openStats() {
        tab("Jegyek")
        let button = app.buttons["statsButton"]
        XCTAssertTrue(shows(button), "the chart button on Jegyek")
        button.tap()
        XCTAssertTrue(shows(statsHeader), "the overview")
    }

    /// Swipes up until `e` can be tapped.
    func scrollTo(_ e: XCUIElement, _ times: Int = 10) {
        scrollDown(times) { e.exists && e.isHittable }
    }

    func back() { app.navigationBars.buttons.firstMatch.tap() }

    func rows(_ id: String) -> XCUIElementQuery { app.buttons.matching(identifier: id) }

    /// The refined screens' fixture: 22 December 2026, made-up data.
    static let december = ["FIRKA_DEMO": "december", "FIRKA_HOME_NOW": "2026-12-22T10:00:00+01:00", "FIRKA_TIMETABLE_ENTRY_NOW": "2026-12-22T10:00:00+01:00"]

    /// An absences filter from the toolbar's menu (#234).
    func filterAbsences(_ title: String) {
        app.buttons["absenceFilter"].tap()
        let choice = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'absenceFilterOff'", title)).firstMatch
        XCTAssertTrue(shows(choice), title)
        choice.tap()
    }

    /// The current screen in light and dark.
    func both(_ name: String) {
        for mode in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = mode
            keepScreenshot("\(name)-\(mode == .dark ? "dark" : "light")")
        }
        XCUIDevice.shared.appearance = .light
    }
    func saying(_ text: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }
}
