import XCTest

/// The real app, tapped through in demo mode (fake data, no KRÉTA account, no network).
/// Catches what unit tests can't: a screen that crashes, a button that does nothing, wrong navigation.
@MainActor
final class FirkaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait  // a test (or a hand) may have left it sideways
        app = XCUIApplication()
        app.launchEnvironment["FIRKA_DEMO"] = "1"  // fresh demo data on every launch
        app.launchEnvironment["FIRKA_PUSH_SERVER"] = "https://push.invalid"  // never the owner's real server (Config/Local.xcconfig)
        app.launchEnvironment["FIRKA_TIMETABLE_ENTRY_NOW"] = iso(Self.budapest.startOfDay(for: Date()))
    }

    /// The simulator keeps both: leave them as the next test expects, also after a failure.
    override func tearDown() async throws {
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.orientation = .portrait
    }

    /// Each test's first launch, with its fixture: setUp doesn't launch, so a test that needs another fixture than the
    /// default demo doesn't pay for a launch it throws away.
    func launch(_ env: [String: String] = [:]) {
        app.launchEnvironment.merge(env) { $1 }
        app.launch()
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
    func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
    func openSettings() {
        tab("Egyebek")
        app.buttons["Beállítások"].tap()
    }
    var weekTitle: XCUIElement { app.staticTexts["weekTitle"] }

    /// Lists animate: wait until the query has `n` matches. Checks right away first, since XCTest's
    /// predicate waits look only once a second.
    func wait(_ q: XCUIElementQuery, count op: String, _ n: Int, _ message: String = "") {
        let p = NSPredicate(format: "count \(op) \(n)")
        if p.evaluate(with: q) { return }
        let e = expectation(for: p, evaluatedWith: q)
        e.expectationDescription = message
        wait(for: [e], timeout: 5)
    }

    /// Waits for `p` on `e`; checks right away first (XCTest's predicate waits look only once a second).
    func until(_ p: NSPredicate, _ e: XCUIElement, _ message: String) {
        if p.evaluate(with: e) { return }
        let x = expectation(for: p, evaluatedWith: e)
        x.expectationDescription = message
        wait(for: [x], timeout: 5)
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

    /// `waitForExistence`, but without its first second of waiting when the element is already there.
    func shows(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }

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

    /// Launch again with more of the fixture changed (or the first time, from a helper).
    func relaunch(_ env: [String: String]) {
        if app.state != .notRunning { app.terminate() }
        app.launchEnvironment.merge(env) { $1 }
        app.launch()
    }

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
        for _ in 0..<5 where !e.isHittable { app.swipeUp() }
        return e
    }

    func keepScreenshot(_ name: String) {
        // sideways the app's own screenshot comes out cropped on an upright canvas: the screen's then
        let shot = XCTAttachment(screenshot: XCUIDevice.shared.orientation.isLandscape ? XCUIScreen.main.screenshot() : app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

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
        for _ in 0..<times where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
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
