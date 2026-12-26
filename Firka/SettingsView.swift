import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmLogout = false
    @State private var logoutFailed = false
    @State private var notifStatus: UNAuthorizationStatus?
    @Environment(\.scenePhase) private var phase
    @AppStorage(Pref.liveActivity) private var liveActivity = true
    @AppStorage(Pref.serverPush) private var serverPush = false
    @AppStorage(Pref.startTab) private var startTab = AppTab.home.rawValue
    @State private var showTutorial = false
    @State private var reader = ServerPush.StatusReader()
    private var serverStatus: Result<ServerPush.Status, Error>? { reader.status }
    @State private var testSent: Bool?  // the test button's outcome
    /// The push server polls KRÉTA only: a university account doesn't see it.
    private var server: URL? { store.data.university ? nil : ServerPush.base }
    /// The switch is on, and there is a server to send.
    private var usesServer: Bool { serverPush && server != nil }

    /// Settings' own blocker check, for whoever sends: the phone, unless the server does right now.
    private var delivery: ServerPush.Delivery? {
        guard let notifStatus else { return nil }
        let blocker = Notifier.blocker(auth: notifStatus, refresh: UIApplication.shared.backgroundRefreshStatus,
                                       lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard usesServer else { return .init(byServer: false, blocker: blocker) }
        return ServerPush.delivery(active: ServerPush.active, status: try? serverStatus?.get(), current: ServerPush.currentAccount, blocker: blocker)
    }

    /// A setting the server reads changed: it goes at once, and the status is read again once it's answered.
    private func settingChanged() {
        guard let save = ServerPush.changed(), serverPush, let base = server else { return }
        Task { await reader.reload(from: base, after: save) }
    }

    /// What there is to say of the server now, if anything.
    private var serverNotice: ServerPush.Notice? {
        guard server != nil else { return nil }
        let current = ServerPush.currentAccount, conflict = ServerPush.conflict != nil
        return serverPush ? ServerPush.notice(serverStatus, current: current, conflict: conflict, unsent: UserDefaults.standard.bool(forKey: Pref.serverUnsent))
            : ServerPush.offNotice(serverStatus, current: current, conflict: conflict, pausing: ServerPush.pausing != nil)
    }
    /// The server says it's paused: nothing else counts as switched off there.
    private var serverPaused: Bool { !serverPush && (try? serverStatus?.get())?.isPaused(ServerPush.currentAccount) == true }

    /// Asks the server again: the settings with the switch on, the pause with it off.
    private func retryServer() {
        guard let base = server else { return }
        if serverPush { settingChanged() } else { ServerPush.pause(base: base, reader: reader) }
    }

    var body: some View {
        let delivery = delivery, serverPaused = serverPaused
        ThemeForm {
            Section {
                NavigationLink(value: MoreView.Page.personalization) {
                    RowLabel("Személyre szabás", systemImage: "paintbrush.pointed")
                }
                .accessibilityIdentifier("personalizationLink")
            } footer: { Note {
                Text("Kezdőlap és megjelenés.")
            } }

            Section {
                if server != nil {
                    Toggle("Értesítések a szerverről", isOn: $serverPush)
                        .accessibilityIdentifier("serverPushToggle")
                        .onChange(of: serverPush) { _, on in ServerPush.switched(on: on, base: server, reader: reader) }
                }
                ForEach(Notifier.kinds(university: store.data.university), id: \.key) { k in NotifToggle(key: k.key, label: k.label, changed: settingChanged) }
                if usesServer, let delivery {
                    LabeledContent("Értesítéseket küld", value: delivery.mode).accessibilityIdentifier("deliveryMode")
                }
                if serverPaused {
                    LabeledContent("Szerveres értesítések", value: "szünetelnek").accessibilityIdentifier("serverPaused")
                }
                if let notice = serverNotice {
                    WarningLabel(text: notice.text)
                        .accessibilityIdentifier("serverNotice")
                    if let action = notice.action {
                        Button(action == .retry ? "Újrapróbálás" : "Kikapcsolás a szerveren", action: retryServer)
                            .accentAction().accessibilityIdentifier("serverRetry")
                    }
                }
                if usesServer {
                    // a full check only: a failed or partial one isn't called successful
                    let st = try? serverStatus?.get()
                    if serverStatus == nil || st?.polls(ServerPush.currentAccount) == true {
                        LabeledContent("Utolsó sikeres ellenőrzés", value: serverStatus == nil ? "…" : st?.lastOk?.hu("MMMd HH:mm") ?? "még nem volt")
                            .accessibilityIdentifier("serverLastOk")
                    }
                    Button("Tesztértesítés küldése") {
                        guard let base = server else { return }
                        testSent = nil
                        Task { testSent = (try? await ServerPush.sendTest(to: base)) != nil }
                    }
                    .accentAction()
                    .accessibilityIdentifier("serverPushTest")
                    if let testSent {
                        Text(testSent ? "A szerver elküldte a tesztértesítést." : "Nem sikerült elküldeni. Ellenőrizd, hogy be van-e kapcsolva a Tailscale.")
                            .font(.footnote).foregroundStyle(.second)
                    }
                }
                if let notifStatus, let why = delivery?.blocker {
                    WarningLabel(text: why)
                        .accessibilityIdentifier("notificationBlocker")
                    Button(notifStatus == .notDetermined ? "Értesítések engedélyezése" : "Megnyitás a Beállításokban") {
                        Task {
                            if notifStatus == .notDetermined {
                                await Notifier.askPermission()
                                self.notifStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                            } else {
                                await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                            }
                        }
                    }
                    .accentAction()
                }
                NavigationLink("Hogyan érkeznek az értesítések?") { NotificationHelp() }
                    .accessibilityIdentifier("notificationHelp")
                if delivery?.byServer != true {
                    LabeledContent("Utolsó háttérfrissítés",
                                   value: (UserDefaults.standard.object(forKey: Pref.lastBackgroundRun) as? Date)?.hu("MMMd HH:mm") ?? "még nem volt")
                }
            } header: {
                SectionTitle("Értesítések")
            } footer: { Note {
                // the gist here, the rest a tap away (Hogyan érkeznek az értesítések?)
                if usesServer {
                    Text("A szervered értesít az ntfy appban; ha nem érhető el, a telefon.")
                } else {
                    VStack(alignment: .leading, spacing: 8) {  // one view: a footer shows only its first
                        Text("Az iOS dönti el, milyen gyakran frissül a Firka a háttérben.")
                        // stays in view until the server itself says it's paused
                        if server != nil, let warning = ServerPush.offWarning(serverStatus, current: ServerPush.currentAccount) {
                            Text(warning)
                                .accessibilityIdentifier("serverOffWarning")
                        }
                    }
                }
            } }

            Section {
                Toggle("Mai órák a zárolt képernyőn", isOn: $liveActivity)
                    .onChange(of: liveActivity) { Task { await LessonLive.sync(store.data.widgetLessons, canStart: true) } }
            } header: {
                SectionTitle("Élő tevékenység")
            } footer: { Note {
                Text("A zárolt képernyőn követheted, hol tartasz a mai óráidban. Az utolsó órán a hátralévő idő is megjelenhet.")
            } }

            CalendarSection()

            Section {
                Toggle("Meglepetésjegyek", isOn: Binding(get: { store.surpriseGrades }, set: { store.surpriseGrades = $0; settingChanged() }))
            } header: {
                SectionTitle("Jegyek")
            } footer: { Note {
                Text("Az új jegyek kérdőjellel jelennek meg a kezdőlapon és a Jegyek fül tetején, amíg rájuk nem koppintasz. Addig az értékük az átlagban és az értesítésekben sem látszik.")
            } }

            if !store.data.university {  // KRÉTA's expected grades; Neptun has none
                Section {
                    ForEach(0..<4, id: \.self) { i in
                        Stepper(value: Binding(get: { store.rounding.t[i] },
                                               set: { store.rounding.t[i] = ($0 * 100).rounded() / 100 }),
                                in: 0.1...0.95, step: 0.05) {
                            LabeledContent("\(i + 2)-\(["es", "as", "es", "ös"][i]) ettől",
                                           value: (Double(i + 1) + store.rounding.t[i]).hu2)
                        }
                        .accessibilityIdentifier("rounding\(i + 2)")
                    }
                    if store.rounding != Rounding() {
                        Button("Visszaállítás az alapértékekre") { store.rounding = Rounding() }.accentAction()
                    }
                } header: {
                    SectionTitle("Kerekítés")
                } footer: { Note {
                    Text("Ettől az átlagtól jár a következő jegy. Ez alapján számolja a Firka a várható jegyeket.")
                } }
            }

            Section {
                Picker("Kezdő fül", selection: Binding(get: { AppTab.opening(startTab) }, set: { startTab = $0.rawValue })) {
                    ForEach(AppTab.allCases, id: \.self) { Text($0.title(university: store.data.university)).tag($0) }
                }
                .accessibilityIdentifier("startTab")
            } footer: { Note {
                Text("A Firka a következő indításakor ezen a fülön nyílik meg.")
            } }

            Section {
                Button(role: .destructive) { confirmLogout = true } label: { DestructiveLabel("Kijelentkezés") }
            }

            Section("Névjegy") {
                Button("Bemutató megtekintése") { showTutorial = true }
                    .accentAction()
                    .accessibilityIdentifier("tutorialAgain")
                // the build number is the install time (scripts/renew-on-iphone.sh), so it shows which build is on the phone
                LabeledContent("Verzió", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                Link("Az eredeti Firka (QwIT Development)", destination: URL(string: "https://github.com/QwIT-Development/firka")!).accentAction()
                Text("Ez a Firka iOS-re átírt, nem hivatalos változata. Licenc: CC BY-NC-SA 4.0. Nem áll kapcsolatban az eKRÉTA Informatikai Zrt.-vel. Betűtípusok: Lexend és Geologica (SIL Open Font License 1.1).")
                    .font(.caption).foregroundStyle(.second)
            }
        }
        .navigationTitle("Beállítások")
        // again on return from the iOS Settings
        .task(id: phase) { notifStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
        // Settings opening, or the app coming back to it: only read, after a save still out; the switch reads on its
        // own. Off too: whether the server is paused.
        .task(id: phase) {
            guard phase == .active, let base = server, ServerPush.asksStatus(on: serverPush, current: ServerPush.currentAccount) else { return }
            await ServerPush.retryPause(to: base)
            await reader.reload(from: base, after: ServerPush.saving)
        }
        .onDisappear { Task { await ServerPush.sync() } }  // renames, toggles: the server should know before the next poll
        .fullScreenCover(isPresented: $showTutorial) {
            TutorialView(university: store.data.university) { showTutorial = false }
        }
        .confirmsLogout($confirmLogout, of: store.parked.isEmpty ? nil : store.label, next: store.parked.first?.label) { logoutFailed = !store.logout() }
        .alert(store.error ?? "", isPresented: $logoutFailed) { Button("OK", role: .cancel) {} }
    }
}

extension View {
    /// Asked before everything downloaded goes: here, where an expired login is renewed, and in the list of accounts.
    /// - of: whose, when there are several accounts; next: the one that comes forward.
    func confirmsLogout(_ asked: Binding<Bool>, of account: AccountLabel? = nil, next: AccountLabel? = nil, logout: @escaping () -> Void) -> some View {
        alert("Biztosan kijelentkezel?", isPresented: asked) {
            Button("Mégse", role: .cancel) {}
            Button("Kijelentkezés", role: .destructive, action: logout)
        } message: {
            let whose = account.map { "\($0.full): a letöltött adatok törlődnek erről a telefonról." } ?? "A letöltött adatok törlődnek erről a telefonról."
            // the next account's Settings can't empty this one's calendar any more
            let calendar = next != nil && UserDefaults.standard.string(forKey: Pref.calendarID) != nil
                ? " A naptárba exportált órái ott maradnak; ha nem kellenek, előbb töröld őket a Beállítások Naptár részében." : ""
            Text(whose + calendar + (next.map { " Ezután ez a fiók nyílik meg: \($0.full)." } ?? ""))
        }
    }
}

/// What keeps a setting from working, in its section.
struct WarningLabel: View {
    let text: String

    var body: some View {
        Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
    }
}

private struct NotifToggle: View {
    let label: String
    let changed: () -> Void
    @AppStorage private var on: Bool

    init(key: String, label: String, changed: @escaping () -> Void) {
        self.label = label
        self.changed = changed
        _on = AppStorage(wrappedValue: true, key)
    }

    var body: some View { Toggle(label, isOn: $on).onChange(of: on) { changed() } }
}

/// Settings' "Hogyan érkeznek az értesítések?": what the footer leaves out.
private struct NotificationHelp: View {
    var body: some View {
        ThemeList {
            Section("A telefon értesítései") {
                Text("Az értesítés akkor érkezik, amikor az iOS a háttérben frissíti a Firkát. Hogy ez milyen gyakran történik, azt az iOS dönti el. Ha az appváltóban bezárod a Firkát, a következő megnyitásig nem frissül.")
            }
            Section("Értesítések a szerverről") {
                Text("A saját szervered néhány percenként ellenőrzi a KRÉTÁ-t, és az ntfy appon keresztül értesít. Amíg a szerver működik, a Firka nem küld saját értesítést; ha nem érhető el, a telefon értesít.")
                Text("Kikapcsoláskor a Firka a szerver szüneteltetését kéri, és a telefon értesít. Amit a szerver szünet közben már feldolgozott, arról a visszakapcsolás után nem küld értesítést.")
            }
            Section("Meglepetésjegyek") {
                Text("Bekapcsolva az értesítés nem mondja meg a jegy értékét, csak hogy új jegyed jött.")
            }
        }
        .navigationTitle("Értesítések")
        .navigationBarTitleDisplayMode(.inline)
    }
}
