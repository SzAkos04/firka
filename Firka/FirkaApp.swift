import SwiftUI
import UserNotifications

@main
struct FirkaApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var phase

    /// Unit tests run inside the app: it stays idle so it doesn't sync or touch the data the tests use.
    static let underUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        if Self.underUnitTests {
            // The UI tests share this app's settings on the simulator: start the unit tests without their renames or hidden lessons.
            Renames.shared.subjects = [:]
            Renames.shared.teachers = [:]
            HiddenLessons.shared.rules = []
        }
        Background.register()
        UNUserNotificationCenter.current().delegate = NotificationTaps.shared  // here: a tap that launched the app arrives right after
        #if DEBUG
        // UI tests: a tapped local notification's content, handed over the way the delegate does
        if let url = ProcessInfo.processInfo.environment["FIRKA_TAPPED_NOTIFICATION"] { NotificationTaps.shared.link = NotificationTaps.link(["url": url]) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if Self.underUnitTests { Color.clear }
                else if store.loggedIn { MainTabs() } else { LoginScreen() }
            }
            .environment(store)
            .fullScreenCover(isPresented: Binding(get: { store.needsReauth }, set: { store.needsReauth = $0 })) {
                LoginScreen(reauth: true).environment(store)
            }
        }
        .onChange(of: phase, initial: true) { _, p in
            guard !Self.underUnitTests else { return }
            if p == .active, store.loggedIn { Task { await store.refreshIfStale() } }
            if p != .inactive, store.loggedIn, !store.isDemo { Task { await ServerPush.sync() } }  // settings changed meanwhile
            if p == .background, store.loggedIn, !store.isDemo { Background.schedule() }
        }
    }
}

struct MainTabs: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var tab = AppTab.home
    @State private var morePath = NavigationPath()
    @State private var timetableDay: Date?  // a timetable notification's day, until the timetable shows it
    @State private var recentGrades = false  // Home's "Összes jegy", until the Jegyek tab shows Legutóbbiak

    var body: some View {
        TabView(selection: $tab) {
            Tab("Kezdőlap", systemImage: "house", value: .home) { HomeView() }
            Tab("Órarend", systemImage: "calendar", value: .timetable) { TimetableView(opening: $timetableDay) }
            if store.data.university {
                Tab("Jegyek", systemImage: "chart.line.uptrend.xyaxis", value: .grades) { UniversityGradesView() }
                Tab("Vizsgák", systemImage: "pencil.and.list.clipboard", value: .absences) { ExamsView() }
            } else {
                Tab("Jegyek", systemImage: "chart.line.uptrend.xyaxis", value: .grades) { GradesView(showRecent: $recentGrades) }
                Tab("Hiányzások", systemImage: "person.badge.clock", value: .absences) { AbsencesView() }
            }
            Tab("Egyebek", systemImage: "ellipsis.circle", value: AppTab.more) { MoreView(path: $morePath) }
        }
        .onOpenURL(perform: open)  // a tapped server notification, the widget, the Live Activity
        .onChange(of: NotificationTaps.shared.link, initial: true) { _, url in  // a tapped local one, also the one that launched the app
            guard let url else { return }
            NotificationTaps.shared.link = nil
            open(url)
        }
        // While the app is open, move the Live Activity headline along at lesson changes.
        .task {
            while !Task.isCancelled {
                // starting is only allowed in the foreground
                await LessonLive.sync(store.data.widgetLessons, canStart: phase == .active)
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func open(_ url: URL) {
        guard let t = AppTab(url: url) else { return }
        tab = t
        if let page = AppTab.page(url) { morePath = NavigationPath([page]) }  // that list, over whatever was open
        if let day = AppTab.day(url) { timetableDay = day }  // the day whose lesson changed
        if AppTab.isRecentGrades(url) { recentGrades = true }
    }
}

/// Taps on the phone's own notifications: a timetable change opens its day, like the server's link does.
/// Without a link (the other kinds) a tap only opens the app. Not shown while the app is in front, as before.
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
