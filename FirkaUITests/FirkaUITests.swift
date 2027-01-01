import XCTest

/// The real app, tapped through in demo mode (fake data, no KRÉTA account, no network).
/// Catches what unit tests can't: a screen that crashes, a button that does nothing, wrong navigation.
@MainActor
final class FirkaUITests: XCTestCase {
    /// One for the whole run: the app stays open between tests (`launch`).
    let app = shared
    private static let shared = {
        Pace.boundRest()
        let app = XCUIApplication()
        // XCTest looks before every tap whether an alert is in the way, and closes it by itself: a tenth of each tap, for what
        // these tests answer themselves, or should fail over
        if app.responds(to: NSSelectorFromString("setDoesNotHandleUIInterruptions:")) { app.setValue(true, forKey: "doesNotHandleUIInterruptions") }
        return app
    }()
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

    /// iOS ends the app over it: the next `launch` is a real one at once, not after a link nobody answers.
    func resetCalendarAccess() {
        app.resetAuthorizationStatus(for: .calendar)
        Self.open = false
    }

    /// The simulator keeps both: leave them as the next test expects, also after a failure.
    override func tearDown() async throws {
        let failed = testRun?.totalFailureCount != 0
        if failed, app.state == .runningForeground { attach("failed") }  // Xcode's own recording is off (the scheme): a video all along
        XCUIDevice.shared.appearance = .light
        XCUIDevice.shared.orientation = .portrait
        if failed { Self.open = false }  // whatever it left: the next one gets a new process
    }

    /// The demo from its start, with its fixture; setUp doesn't start it, so a test pays only for the one it needs.
    /// The open app starts over in place (DemoStart): a launch costs XCTest 5 s. `app.terminate()` before asks for a real one,
    /// for what only a new process shows.
    /// `tab`: it opens there (Beállítások › Kezdő fül), for a test that isn't about getting there.
    func launch(_ env: [String: String] = [:], on tab: String? = nil) {
        app.launchEnvironment.merge(env) { $1 }
        if let i = app.launchArguments.firstIndex(of: "-startTab") { app.launchArguments.removeSubrange(i...i + 1) }
        if let tab {
            let ids = ["Kezdőlap": "home", "Órarend": "timetable", "Jegyek": "grades", "Hiányzások": "absences", "Vizsgák": "absences", "Egyebek": "more"]
            app.launchArguments += ["-startTab", ids[tab]!]
        }
        if Self.open, !Pace.lost, app.launchEnvironment["FIRKA_DEMO"] != nil, app.state == .runningForeground, startOver() { return sized() }
        Pace.launching { app.launch() }
        Self.open = true
        sized()
    }

    /// Asked for another phone's screen (FIRKA_SIZE), the app has it: else the test would only repeat this one's.
    private func sized() {
        guard let size = app.launchEnvironment["FIRKA_SIZE"] else { return }
        let ok = { let f = self.app.windows.firstMatch.frame.size; return abs(f.width - self.stage.width) < 1 && abs(f.height - self.stage.height) < 1 }
        XCTAssertTrue(poll(3, ok), "not \(size), \(stage): \(app.windows.firstMatch.frame)")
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
        // the iPhone Duo's bar at the side is no TabBar to XCTest, the one at the bottom is
        let button = (XCUIDevice.shared.hinge == nil || app.tabBars.firstMatch.exists ? app.tabBars : app.toolbars).buttons[name].firstMatch
        // Negyvenöt's bar shrinks to its selected tab while a lesson is on and a list scrolls down; a tap on it opens it
        if app.launchEnvironment["FIRKA_THEME"] == "negyvenot", app.tabBars.firstMatch.exists, !button.exists { app.tabBars.buttons.matching(NSPredicate(format: "identifier != 'runningLesson'")).firstMatch.tap(); _ = shows(button) }
        button.tap()
    }
    /// Egyebek's last row: on a small phone further down.
    func tapSettings() {
        let settings = app.buttons["Beállítások"].firstMatch
        if !shows(settings, timeout: 1) || !settings.isHittable { scrollTo(settings) }
        settings.tap()
    }
    func openSettings() {
        tab("Egyebek")
        tapSettings()
    }
    var weekTitle: XCUIElement { app.staticTexts["weekTitle"] }

    /// Until `ok`, looked at again and again (XCTest's own waits look only once a second), at most `timeout`; whether it came true.
    func poll(_ timeout: TimeInterval, _ ok: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while !ok() {
            if Date() > end { return false }
            Thread.sleep(forTimeInterval: 0.03)
        }
        return true
    }
    /// By its first match, which is there exactly when it is: XCTest then stops looking, a third sooner.
    func shows(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { let e = e.firstMatch; return poll(timeout) { e.exists } }
    func gone(_ e: XCUIElement, timeout: TimeInterval = 3) -> Bool { let e = e.firstMatch; return poll(timeout) { !e.exists } }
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
    /// the finger lifts (UIScrollView.withoutFling). They move 500 of the 700 points between the bars: nothing is jumped over.
    func scrollDown() { drag(from: 0.83, to: 0.2) }
    func scrollUp() { drag(from: 0.22, to: 0.85) }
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
    private func drag(from: Double, to: Double) { drag(from: CGVector(dx: 0.985, dy: from), to: CGVector(dx: 0.985, dy: to)) }
    /// The screen, held upright.
    private static let upright = {
        let size = XCUIScreen.main.screenshot().image.size
        return CGSize(width: min(size.width, size.height), height: max(size.width, size.height))
    }()
    /// The part of it the app has: all, or another phone's screen on it (FIRKA_SIZE), a larger one drawn smaller.
    private var stage: CGSize {
        let all = Self.upright
        guard let size = app.launchEnvironment["FIRKA_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 else { return all }
        let scale = min(1, all.width / size[0], all.height / size[1])
        return CGSize(width: size[0] * scale, height: size[1] * scale)
    }
    /// Between two points of the screen, 0…1.
    func drag(from: CGVector, to: CGVector, seconds: Double = 0.25) {
        let screen = stage, point = { (v: CGVector) in CGPoint(x: screen.width * v.dx, y: screen.height * v.dy) }
        if XCUIDevice.shared.orientation.isLandscape || !Finger.drag(from: point(from), to: point(to), seconds: seconds) {
            app.coordinate(withNormalizedOffset: from).press(forDuration: 0, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: 2000, thenHoldForDuration: 0)
        }
    }
    /// From one element's middle to another's.
    func drag(_ a: XCUIElement, to b: XCUIElement, seconds: Double = 0.25) {
        let (from, to, screen) = (a.frame, b.frame, stage)
        drag(from: CGVector(dx: from.midX / screen.width, dy: from.midY / screen.height), to: CGVector(dx: to.midX / screen.width, dy: to.midY / screen.height), seconds: seconds)
    }
    /// The pull to refresh, over the list's middle: slow enough for iOS to take it as one. Until the refresh is over: a second
    /// pull meanwhile would only join it.
    func pullDown() {
        drag(from: CGVector(dx: 0.5, dy: 0.35), to: CGVector(dx: 0.5, dy: 0.9), seconds: 0.6)
        idle()
    }
    /// XCTest waits for an app at rest (no spinner turning) before it sets this, which changes nothing.
    func idle() { XCUIDevice.shared.orientation = .portrait }

    /// `e` can be tapped, its middle clear of the see-through bars: a tap there goes to the bar.
    func reachable(_ e: XCUIElement) -> Bool {
        guard e.exists, e.isHittable, let middle = middle(e) else { return false }
        return !under(app.tabBars.firstMatch, middle, bottom: true) && !under(app.navigationBars.firstMatch, middle, bottom: false)
    }
    /// nil: it has just gone (a list being replaced), which its `frame` would fail the test over.
    private func middle(_ e: XCUIElement) -> CGFloat? { (try? e.snapshot())?.frame.midY }
    private func under(_ bar: XCUIElement, _ middle: CGFloat, bottom: Bool) -> Bool {
        guard bottom ? middle > stage.height - 250 : middle < 250 else { return false }  // nowhere near it
        return bar.exists && (bottom ? middle >= bar.frame.minY : middle <= bar.frame.maxY)
    }

    /// Until two pictures of the screen in a row are the same, at most a second: a fade inside a page moves no frame, and XCTest
    /// doesn't wait for it.
    func still() { Pace.still(1) }

    /// Until `e` stops moving (a scroll coming to rest), at most a second.
    func settle(_ e: XCUIElement) {
        var last = e.frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.05)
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
                    if issue.compactDescription.contains("nearly") { return true }
                    let e = try? issue.element?.snapshot()  // read at once: asked one by one, each is a query of its own
                    let ignore = e.map { !$0.isEnabled || $0.frame.intersects(tabBar) || $0.frame.minY < barBottom } == true
                    if !ignore {
                        found.append("\(mode == .dark ? "sötét" : "világos") · \(screen): \(e?.label ?? "?") – \(issue.compactDescription)")
                    }
                    return true  // collect all of them, report below
                }
            }
        }
        XCTAssertTrue(found.isEmpty, "low contrast:\n" + found.joined(separator: "\n"))
    }

    /// Start again with more of the fixture changed (or the first time, from a helper).
    func relaunch(_ env: [String: String], on tab: String? = nil) { launch(env, on: tab) }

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
        let settings = app.buttons["Beállítások"].firstMatch, inside = app.navigationBars.buttons["BackButton"].firstMatch
        _ = poll(1) { settings.exists || inside.exists }
        if !settings.exists || inside.exists { tab("Egyebek") }  // a page left open there: a second tap goes back to the tab's start
        tapSettings()
        app.buttons["personalizationLink"].tap()
        XCTAssertTrue(shows(app.navigationBars["Személyre szabás"]))
    }

    /// A row further down a long form: rows appear only once scrolled onto the screen.
    func reveal(_ e: XCUIElement) -> XCUIElement {
        scrollDown(5) { reachable(e) }
        return e
    }

    /// Someone looks at them: not in a run of every test (scripts/test.sh, ui.sh all and smoke), which takes 600 in three minutes.
    static let pictures = ProcessInfo.processInfo.environment["FIRKA_NO_PICTURES"] == nil

    func keepScreenshot(_ name: String) {
        if Self.pictures { attach(name) }
    }
    /// The same in dark mode, and light again. `fade`: the app repaints a moment after each switch.
    func keepDark(_ name: String, fade: TimeInterval = 0.5) {
        guard Self.pictures else { return }
        XCUIDevice.shared.appearance = .dark
        Thread.sleep(forTimeInterval: fade)
        attach(name)
        XCUIDevice.shared.appearance = .light
        Thread.sleep(forTimeInterval: fade)
    }
    /// The one the app is on: an iPhone Duo's main screen is the outer one, dark while it is open.
    private func screen() -> XCUIScreenshot {
        guard XCUIDevice.shared.hinge != nil else { return XCUIScreen.main.screenshot() }
        let window = app.windows.firstMatch.frame.size
        return XCUIScreen.screens.lazy.map { $0.screenshot() }.first { min($0.image.size.width, $0.image.size.height) == min(window.width, window.height) } ?? app.screenshot()
    }
    /// The screen's, not the app's: that one looks the app up first, and sideways comes out cropped on an upright canvas.
    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: screen())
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

    /// Scrolls on until `e` can be tapped; back when it is just above.
    func scrollTo(_ e: XCUIElement, _ times: Int = 10) {
        for _ in 0..<times {
            if reachable(e) { return }
            if e.exists, let middle = middle(e), under(app.navigationBars.firstMatch, middle, bottom: false) { scrollUp() } else { scrollDown() }
        }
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
        if XCUIDevice.shared.appearance != .light { XCUIDevice.shared.appearance = .light }
        keepScreenshot("\(name)-light")
        keepDark("\(name)-dark")
    }
    func saying(_ text: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }
}

extension XCUIElement {
    /// XCTest's own tap holds the finger down for 0.05 s and takes 0.07 s longer; 0.01 s is a tap to iOS all the same.
    func tap() { press(forDuration: 0.01) }
    /// A switch needs the longer one.
    func flip() { perform(NSSelectorFromString("tap")) }
}

/// XCTest's own pauses, no longer than what they are for. Private parts of it, in the test runner only: one that is gone from
/// another Xcode leaves that pause as it was.
@MainActor enum Pace {
    /// This process has lost count of its animations: XCTest, inside the app, counts every start and end, and an end iOS never told
    /// it of (a keyboard leaving, a turn) makes it wait its whole minute before and after each touch, until the process ends.
    private(set) static var lost = false
    private static let setLimit = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_XCTSetApplicationStateTimeout")
        .map { unsafeBitCast($0, to: (@convention(c) (Double) -> Void).self) }

    /// The app at rest comes within 3 s in every test. After 10 the count is lost: from there on two pictures alike say that it
    /// rests, and the next `launch` is a new process.
    static func boundRest() {
        typealias Wait = @convention(c) (NSObject, Selector, Bool, Bool) -> Void
        let wait = NSSelectorFromString("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:")
        guard let setLimit, let type = NSClassFromString("XCUIApplicationProcess"), let method = class_getInstanceMethod(type, wait),
              type.instancesRespond(to: NSSelectorFromString("animationsHaveFinished")) else { return }
        setLimit(10)
        let original = unsafeBitCast(method_getImplementation(method), to: Wait.self)
        let bounded: @convention(block) (NSObject, Bool, Bool) -> Void = { process, animations, before in
            MainActor.assumeIsolated {
                original(process, wait, animations && !lost, before)
                if animations, !lost, process.value(forKey: "foreground") as? Bool == true, process.value(forKey: "animationsHaveFinished") as? Bool == false {
                    lost = true
                    XCTContext.runActivity(named: "iOS lost an animation's end: at rest is what two pictures show from here on") { _ in }
                }
                if lost { still(5) }
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(bounded))
    }

    /// A launch may take its minute.
    static func launching(_ launch: () -> Void) {
        setLimit?(60)
        lost = false
        launch()
        setLimit?(10)
    }

    /// Until two pictures of the screen in a row are the same.
    static func still(_ most: TimeInterval) {
        let end = Date().addingTimeInterval(most)
        var last = XCUIScreen.main.screenshot().pngRepresentation
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.03)
            let now = XCUIScreen.main.screenshot().pngRepresentation
            if now == last { return }
            last = now
        }
    }
}

/// A drag as one event of XCTest's. Its public one looks the app up four times and rests after it: 0.7 s, this 0.3.
@MainActor private enum Finger {
    private static func method<F>(_ o: NSObject, _ name: String, _ type: F.Type) -> (Selector, F)? {
        let s = NSSelectorFromString(name)
        return o.responds(to: s) ? (s, unsafeBitCast(o.method(for: s), to: type)) : nil
    }

    /// false: this Xcode has no such event any more. The public drag is the way then.
    static func drag(from: CGPoint, to: CGPoint, seconds: Double = 0.25) -> Bool {
        typealias NewEvent = @convention(c) (NSObject, Selector, NSString, Int) -> NSObject
        typealias NewPath = @convention(c) (NSObject, Selector, CGPoint, Double) -> NSObject
        typealias Move = @convention(c) (NSObject, Selector, CGPoint, Double) -> Void
        typealias Lift = @convention(c) (NSObject, Selector, Double) -> Void
        let alloc = { (name: String) in (NSClassFromString(name) as? NSObject.Type)?.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject }
        let device = XCUIDevice.shared, synthesizer = NSSelectorFromString("eventSynthesizer")
        guard device.responds(to: synthesizer), let sender = device.perform(synthesizer)?.takeUnretainedValue() as? NSObject,
              let newEvent = alloc("XCSynthesizedEventRecord"), let newPath = alloc("XCPointerEventPath"),
              let initEvent = method(newEvent, "initWithName:interfaceOrientation:", NewEvent.self),
              let initPath = method(newPath, "initForTouchAtPoint:offset:", NewPath.self),
              let move = method(newPath, "moveToPoint:atOffset:", Move.self), let lift = method(newPath, "liftUpAtOffset:", Lift.self) else { return false }
        let event = initEvent.1(newEvent, initEvent.0, "drag", UIInterfaceOrientation.portrait.rawValue), path = initPath.1(newPath, initPath.0, from, 0)
        let add = NSSelectorFromString("addPointerEventPath:"), send = NSSelectorFromString("synthesizeEvent:completion:")
        guard event.responds(to: add), sender.responds(to: send) else { return false }
        let steps = Int(seconds * 60)
        for i in 1...steps {
            let part = Double(i) / Double(steps)
            move.1(path, move.0, CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), seconds * part)
        }
        lift.1(path, lift.0, seconds + 0.005)
        event.perform(add, with: path)
        let sent = XCTestExpectation(description: "the drag")
        nonisolated(unsafe) var failed = false
        let done: @convention(block) (Bool, NSError?) -> Void = { _, error in failed = error != nil; sent.fulfill() }
        sender.perform(send, with: event, with: done)
        return XCTWaiter.wait(for: [sent], timeout: 5) == .completed && !failed
    }
}
