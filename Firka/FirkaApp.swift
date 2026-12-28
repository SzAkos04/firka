import SwiftUI
import UserNotifications

@main
struct FirkaApp: App {
    @UIApplicationDelegateAdaptor(Orientation.self) private var orientation
    @State private var store: AppStore
    @Environment(\.scenePhase) private var phase
    @AppStorage(Pref.tutorial) private var tutorialSeen = false
    #if DEBUG
    @State private var demoStarts = 0
    #endif

    /// UI tests: the widget's and the Live Activity's views in a debug gallery (WidgetGallery), not the app.
    #if DEBUG
    static var widgetGallery: String? {
        ProcessInfo.processInfo.environment["FIRKA_WIDGET_GALLERY"] ?? UserDefaults.standard.string(forKey: "FIRKA_WIDGET_GALLERY")  // or a launch argument
    }
    #endif

    /// Unit tests run inside the app: it stays idle so it doesn't sync or touch the data the tests use.
    nonisolated static let underUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    /// FIRKA_ settings left in the simulator (its launchd, for a demo) aren't the unit tests': a demo would start and wipe the logins.
    /// A test sets its own.
    static func forgetLeftSettings() {
        #if DEBUG
        if underUnitTests { DemoStart.dropSettings() }
        #endif
    }

    init() {
        Self.forgetLeftSettings()  // before the first store
        store = AppStore()
        // iOS keeps no answer of the school systems on disk: it would outlive a logout, and another account asking
        // the same address could be given it. What an earlier version left goes.
        URLCache.shared.removeAllCachedResponses()
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0)
        if Self.underUnitTests {
            // The UI tests share this app's settings on the simulator: start the unit tests without their renames or hidden lessons.
            Renames.shared.subjects = [:]
            Renames.shared.teachers = [:]
            HiddenLessons.shared.rules = []
            Personalization.shared.resetAll()  // ...nor their personalization (a reordered Home)
            Accounts.keys.forEach(UserDefaults.standard.removeObject)  // ...nor what a run that crashed left of an account's settings
        } else {
            Tutorial.atLaunch(loggedIn: store.loggedIn && !store.isDemo)  // before anyone can sign in
        }
        Background.register()
        UNUserNotificationCenter.current().delegate = NotificationTaps.shared  // here: a tap that launched the app arrives right after
        #if DEBUG
        // UI tests: a tapped local notification's content, handed over the way the delegate does
        if let url = ProcessInfo.processInfo.environment["FIRKA_TAPPED_NOTIFICATION"] { NotificationTaps.shared.link = NotificationTaps.link(["url": url]) }
        #endif
    }

    /// Unit tests: idle; otherwise the app (after the first login, its tutorial before it), or its login.
    @ViewBuilder private var root: some View {
        if Self.underUnitTests {
            Color.clear
        } else if !store.loggedIn {
            LoginScreen()
        } else if Tutorial.due(seen: tutorialSeen, demo: store.isDemo) {
            // in the tabs' place, not over them: the closing login sheet can't swallow it
            TutorialView(university: store.data.university) {
                tutorialSeen = true
                if !store.isDemo { Task { await Notifier.askPermission() } }  // what the last page was about
            }
            .onOpenURL { NotificationTaps.shared.link = $0 }  // a widget's link waits for the tabs, as a notification's does
            .onAppear { tutorialSeen = false }  // saved as due: it comes back if the app is closed halfway
        } else {
            MainTabs()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                // the gallery exists in debug builds only: Release never names it
                if !Self.underUnitTests, let gallery = Self.widgetGallery { WidgetGallery(state: gallery) }
                // FIRKA_RECAP=<page>: the year recap opened there, with made-up numbers
                else if !Self.underUnitTests, let page = ProcessInfo.processInfo.environment["FIRKA_RECAP"].flatMap(RecapPage.init(rawValue:)) {
                    RecapPlayer(recap: .sample, start: page) {}
                } else { root }
                #else
                root
                #endif
            }
            .environment(store)
            // not as the tabs disappear: after a change of account the old ones go when the new ones may already show Órarend
            .onChange(of: store.loggedIn, initial: true) { if !store.loggedIn { Orientation.sideways(false) } }
            .fullScreenCover(isPresented: Binding(get: { store.needsReauth }, set: { store.needsReauth = $0 })) {
                LoginScreen(reauth: true).environment(store)
            }
            .personalized()
            #if DEBUG
            .onAppear { if demoStarts > 0 { DemoStart.finished() } else { DemoStart.applyTextSize(); DemoStart.applySize() } }
            .id(demoStarts)
            .onOpenURL { url in
                // only a process launched as a demo: a link never touches a real login
                let own = ProcessInfo.processInfo.environment
                guard own["FIRKA_DEMO"] != nil || own["FIRKA_STILL"] != nil && store.isDemo, let env = DemoStart.environment(url) else { return }
                DemoStart.prepare(env)
                store = AppStore()
                Tutorial.atLaunch(loggedIn: false)  // FIRKA_TUTORIAL, as at a launch
                demoStarts += 1
                if store.loggedIn { Task { await store.refreshIfStale() } }  // as becoming active does at a launch
            }
            #endif
        }
        .onChange(of: phase, initial: true) { _, p in
            guard !Self.underUnitTests else { return }
            if p != .background, store.startedLocked {  // visible: the phone is unlocked now
                store = AppStore(afterLocked: true)
                Tutorial.atLaunch(loggedIn: store.loggedIn && !store.isDemo)
            }
            if p == .active, store.loggedIn { Task { await store.refreshIfStale() } }
            if p != .inactive, store.loggedIn, !store.isDemo { Task { await ServerPush.sync() } }  // settings changed meanwhile
            if p == .background, store.loggedIn, !store.isDemo { store.scheduleRefresh() }
        }
    }
}

struct MainTabs: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    // the chosen opening tab; a notification that launched the app decides over it, a link arriving later through `open`
    @State private var tab = AppTab.first(saved: UserDefaults.standard.string(forKey: Pref.startTab), link: NotificationTaps.shared.link)
    @State private var morePath = NavigationPath()
    @State private var timetableDay: Date?  // a timetable notification's day, until the timetable shows it
    @State private var recentGrades = false  // firka://grades/recent, until the Jegyek tab shows Legutóbbiak
    @State private var gradesList = false  // a link to Jegyek, until it shows its list over what was open
    @State private var absencesList = false  // the same for Hiányzások

    var body: some View {
        let university = store.data.university
        let name = { (t: AppTab) in t.title(university: university) }
        TabView(selection: $tab) {
            Tab(name(.home), systemImage: "house", value: .home) { HomeView().tint(.primary) }
            Tab(name(.timetable), systemImage: "calendar", value: .timetable) { TimetableView(opening: $timetableDay).tint(.primary) }
            if university {
                Tab(name(.grades), systemImage: "chart.line.uptrend.xyaxis", value: .grades) { UniversityGradesView().tint(.primary) }
                Tab(name(.absences), systemImage: "pencil.and.list.clipboard", value: .absences) { ExamsView().tint(.primary) }
            } else {
                Tab(name(.grades), systemImage: "chart.line.uptrend.xyaxis", value: .grades) { GradesView(showRecent: $recentGrades, showList: $gradesList).tint(.primary) }
                Tab(name(.absences), systemImage: "person.badge.clock", value: .absences) { AbsencesView(showList: $absencesList).tint(.primary) }
            }
            Tab(name(.more), systemImage: "ellipsis.circle", value: AppTab.more) { MoreView(path: $morePath).tint(.primary) }
        }
        // the selected tab in the accent; each tab's own content (set above) is neutral again, so its toolbars, alerts and
        // bordered buttons don't take it
        .tint(tab == .timetable ? theme.style.timetable ?? .accent : .accent)
        .modifier(RunningLesson(tab: $tab))
        .background { TurnsWhole().accessibilityHidden(true) }
        // another account (a reauthentication included): every screen starts over, no previous student's page stays
        // (on the tabs, not MainTabs: its onOpenURL must stay in place)
        .id(store.accountGeneration)
        .onChange(of: store.accountGeneration) {
            (tab, morePath, timetableDay, recentGrades, gradesList, absencesList) = (.home, NavigationPath(), nil, false, false, false)
        }
        .onChange(of: tab, initial: true) { Orientation.sideways(tab == .timetable) }
        .onOpenURL(perform: open)  // a tapped server notification, the widget, the Live Activity
        .onChange(of: NotificationTaps.shared.link, initial: true) { _, url in  // a tapped local one, also the one that launched the app
            guard let url else { return }
            NotificationTaps.shared.link = nil
            open(url)
        }
        // While the app is open, move the Live Activity headline along at lesson changes, and once the last lesson known
        // is over look past the break: the store asks once per sync, this only gives it the chance.
        .modifier(EveryHalfMinute { phase in
            // starting is only allowed in the foreground
            await LessonLive.sync(store.data.widgetLessons, canStart: phase == .active)
            if phase == .active { store.searchAhead(from: HomeLogic.now(Date())) }
        })
    }

    private func open(_ url: URL) {
        #if DEBUG
        if url.absoluteString == "firka://debug/switch-account" { store.demoSwitchAccount(); return }
        if store.isDemo, DemoStart.resize(url) { return }
        #endif
        guard let t = AppTab(url: url) else { return }
        tab = t
        if let page = AppTab.page(url) {  // that list, over whatever was open; the item on it when this account has it
            var path = NavigationPath([page])
            if let item = store.linkedItem(url) { path.append(item) }
            morePath = path
        }
        if let day = AppTab.day(url) { timetableDay = day }  // the day whose lesson changed
        // a list's link opens that list over a page left open there; a tab switch by hand keeps it
        if AppTab.isRecentGrades(url) { recentGrades = true } else if t == .grades { gradesList = true }
        if t == .absences { absencesList = true }
    }
}

/// `step` at once and then every 30 seconds, with the app's phase; over again when that changes: a running task keeps the
/// phase it started with, at a launch "inactive" for good.
struct EveryHalfMinute: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let step: @MainActor (ScenePhase) async -> Void

    func body(content: Content) -> some View {
        content.task(id: phase) {
            // not in the background: iOS waking the app for a refresh would hand the Live Activity this process's old
            // lessons; Background.run updates it with the downloaded ones
            while !Task.isCancelled, phase != .background {
                await step(phase)
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// Személyre szabás at the root: the appearance, the theme and its accent on switches. Everything else is neutral unless it
/// marks something (see `accentAction`). A view of its own, so a change shows at once.
private struct Personalized: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type

    func body(content: Content) -> some View {
        let p = Personalization.shared
        content
            .toggleStyle(AccentSwitch())
            .labeledContentStyle(ThemedLabeledContent())
            .preferredColorScheme(p.appearance.scheme)
            .environment(\.theme, p.theme)
            .onChange(of: p.theme, initial: true) { ThemeBars.apply(p.theme, type) }
            .onChange(of: type) { ThemeBars.apply(p.theme, type) }
    }
}

extension View {
    func personalized() -> some View { modifier(Personalized()) }
}

/// Only the Órarend tab turns sideways (to its week view); every other screen stays upright.
final class Orientation: NSObject, UIApplicationDelegate {
    @MainActor static var allowed: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.allowed
    }

    /// Leaving the tab sideways (a notification's link) turns the screen back upright; opening it sideways turns it.
    @MainActor static func sideways(_ on: Bool) {
        allowed = on ? .allButUpsideDown : .portrait
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // the phone already held sideways turns the screen now, not at its next move
            let device = UIDevice.current.orientation
            if on, device.isLandscape {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: device == .landscapeLeft ? .landscapeRight : .landscapeLeft))
            }
            if !on { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
        }
    }
}

/// iOS turns the picture of the screen by itself; what is in it is the new layout, whole from the start. Animated as well, the
/// week's pages slid through hundreds of others on their way to the new width: an empty screen, then a wrong week.
struct TurnsWhole: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_: Controller, context: Context) {}

    final class Controller: UIViewController {
        private var turning = false, stopped = false

        override func viewDidLoad() {
            super.viewDidLoad()
            // inside iOS's own animation, before anything is laid out in the new size
            registerForTraitChanges([UITraitVerticalSizeClass.self]) { (self: Self, _) in
                guard self.turning, UIView.areAnimationsEnabled else { return }  // the UI tests' demo has none
                self.stopped = true
                UIView.setAnimationsEnabled(false)
                // what holds the screen has been given its size already; the window, which iOS 18 turns, keeps its own
                var view = self.view.superview
                while let v = view, !(v is UIWindow) { v.layer.removeAllAnimations(); view = v.superview }
            }
        }
        override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
            super.viewWillTransition(to: size, with: coordinator)
            turning = true
            coordinator.animate(alongsideTransition: nil) { _ in
                if self.stopped { UIView.setAnimationsEnabled(true) }
                (self.turning, self.stopped) = (false, false)
            }
        }
    }
}

/// Taps on the phone's own notifications: a timetable change opens its day, the others their list (Notifier.link).
@MainActor @Observable final class NotificationTaps: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationTaps()
    /// The last tapped notification's link, until MainTabs opens it (it may not be on screen yet: a launch, the login).
    var link: URL?

    nonisolated static func link(_ userInfo: [AnyHashable: Any]) -> URL? { (userInfo["url"] as? String).flatMap(URL.init(string:)) }

    /// The completion handler, not the async variant: that one returns off the main thread, and UIKit's work after
    /// it then aborts the app (seen on a real tap).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping @Sendable () -> Void) {
        let url = Self.link(response.notification.request.content.userInfo)
        Task { @MainActor in
            if let url { link = url }
            done()
        }
    }
}
