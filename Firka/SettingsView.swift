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
    @State private var reader = ServerPush.StatusReader()
    private var serverStatus: Result<ServerPush.Status, Error>? { reader.status }
    @State private var testSent: Bool?  // the test button's outcome
    /// The push server polls KRÉTA only: a university account doesn't see it.
    private var server: URL? { store.data.university ? nil : ServerPush.base }

    /// Settings' own blocker check, for whoever sends: the phone, unless the server does right now.
    private var delivery: ServerPush.Delivery? {
        guard let notifStatus else { return nil }
        let blocker = Notifier.blocker(auth: notifStatus, refresh: UIApplication.shared.backgroundRefreshStatus,
                                       lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard serverPush, server != nil else { return .init(mode: "ez a telefon", blocker: blocker) }
        return ServerPush.delivery(active: ServerPush.active, status: try? serverStatus?.get(), current: ServerPush.currentAccount, blocker: blocker)
    }

    /// A setting the server reads changed: it goes at once, and the status is read again once it's answered.
    private func settingChanged() {
        guard let save = ServerPush.changed(), serverPush, let base = server else { return }
        Task { await reader.reload(from: base, after: save) }
    }

    var body: some View {
        let delivery = delivery
        Form {
            Section {
                NavigationLink(value: MoreView.Page.personalization) {
                    Label("Személyre szabás", systemImage: "paintbrush.pointed")
                }
                .accessibilityIdentifier("personalizationLink")
            } footer: {
                Text("Kezdőlap és megjelenés.")
            }

            Section {
                if server != nil {
                    Toggle("Értesítések a szerverről", isOn: $serverPush)
                        .accessibilityIdentifier("serverPushToggle")
                        .onChange(of: serverPush) { _, on in ServerPush.switched(on: on, base: server, reader: reader) }
                }
                ForEach(Notifier.kinds, id: \.key) { k in NotifToggle(key: k.key, label: k.label, changed: settingChanged) }
                if serverPush, server != nil, let delivery {
                    LabeledContent("Értesítéseket küld", value: delivery.mode).accessibilityIdentifier("deliveryMode")
                }
                if serverPush, server != nil {
                    switch serverStatus {
                    case .success where ServerPush.conflict != nil:
                        Label(ServerPush.conflict ?? "", systemImage: "exclamationmark.triangle.fill")
                    case .success(let st) where st.note(current: ServerPush.currentAccount) != nil:
                        Label(st.note(current: ServerPush.currentAccount) ?? "", systemImage: "exclamationmark.triangle.fill")
                    case .success(let st) where !st.loggedIn:
                        Label("A szerver nincs bejelentkezve a KRÉTÁ-ba", systemImage: "exclamationmark.triangle.fill")
                    case .success(let st):
                        LabeledContent("Szerver utolsó lekérdezése", value: st.lastPoll?.hu("MMMd. HH:mm") ?? "még nem volt")
                    case .failure:
                        Label("A szerver nem érhető el. Ellenőrizd, hogy be van-e kapcsolva a Tailscale.", systemImage: "exclamationmark.triangle.fill")
                    case nil:
                        LabeledContent("Szerver utolsó lekérdezése", value: "…")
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
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let notifStatus, let why = delivery?.blocker {
                    Label { Text(why) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        .accessibilityIdentifier("notificationBlocker")
                    Button(notifStatus == .notDetermined ? "Értesítések engedélyezése" : "Megnyitás a Beállításokban") {
                        Task {
                            if notifStatus == .notDetermined {
                                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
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
                if delivery?.mode != "a szerver (ntfy)" {
                    LabeledContent("Utolsó háttérfrissítés",
                                   value: (UserDefaults.standard.object(forKey: Pref.lastBackgroundRun) as? Date)?.hu("MMMd. HH:mm") ?? "még nem volt")
                }
            } header: {
                Text("Értesítések")
            } footer: {
                // Package 4: the gist here, the rest a tap away (Hogyan érkeznek az értesítések?)
                if serverPush, server != nil {
                    Text("A szervered értesít az ntfy appban; ha nem érhető el, a telefon.")
                } else {
                    Text("Az iOS dönti el, milyen gyakran frissül a Firka a háttérben.")
                    // #179 #185 stays in view: the switch stops this phone's part only, the server keeps its last settings
                    if server != nil {
                        Text("A szerveres értesítések kikapcsolása csak ezt a telefont érinti: a szervered a korábban elküldött beállításokkal (meglepetésjegyek is) tovább értesíthet az ntfy appban. Ezt a szerveren vagy az ntfy-feliratkozás törlésével állíthatod le.")
                            .accessibilityIdentifier("serverOffWarning")
                    }
                }
            }

            Section {
                Toggle("Mai órák a zárolt képernyőn", isOn: $liveActivity)
                    .onChange(of: liveActivity) { Task { await LessonLive.sync(store.data.widgetLessons, canStart: true) } }
            } header: {
                Text("Élő tevékenység")
            } footer: {
                Text("A zárolt képernyőn követheted, hol tartasz a mai óráidban. Az utolsó órán a hátralévő idő is megjelenhet.")
            }

            CalendarSection()

            Section {
                Toggle("Meglepetésjegyek", isOn: Binding(get: { store.surpriseGrades }, set: { store.surpriseGrades = $0; settingChanged() }))
            } header: {
                Text("Jegyek")
            } footer: {
                Text("Az új jegyek kérdőjellel jelennek meg a kezdőlapon és a Jegyek fül tetején, amíg rájuk nem koppintasz. Addig az értékük az átlagban és az értesítésekben sem látszik.")
            }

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
                    Button("Visszaállítás (x,50)") { store.rounding = Rounding() }.accentAction()
                }
            } header: {
                Text("Kerekítés")
            } footer: {
                Text("Ettől az átlagtól jár a következő jegy. Ez alapján számolja a Firka a várható jegyeket.")
            }

            Section {
                Button("Kijelentkezés", role: .destructive) { confirmLogout = true }
            }

            Section("Névjegy") {
                // the build number is the install time (scripts/renew-on-iphone.sh), so it shows which build is on the phone
                LabeledContent("Verzió", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                Link("Az eredeti Firka (QwIT Development)", destination: URL(string: "https://github.com/QwIT-Development/firka")!).accentAction()
                Text("Ez a Firka iOS-re átírt, nem hivatalos változata. Licenc: CC BY-NC-SA 4.0. Nem áll kapcsolatban az eKRÉTA Informatikai Zrt.-vel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Beállítások")
        // again on return from the iOS Settings
        .task(id: phase) { notifStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
        // Settings opening with the switch on: only read, after a save still out; the switch reads on its own (#200)
        .task {
            guard serverPush, let base = server else { return }
            await reader.reload(from: base, after: ServerPush.saving)
        }
        .onDisappear { Task { await ServerPush.sync() } }  // renames, toggles: the server should know before the next poll
        .alert("Biztosan kijelentkezel?", isPresented: $confirmLogout) {
            Button("Mégse", role: .cancel) {}
            Button("Kijelentkezés", role: .destructive) { logoutFailed = !store.logout() }
        } message: {
            Text("A letöltött adatok törlődnek erről a telefonról.")
        }
        .alert(store.error ?? "", isPresented: $logoutFailed) { Button("OK", role: .cancel) {} }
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
        List {
            Section("A telefon értesítései") {
                Text("Az értesítés akkor érkezik, amikor az iOS a háttérben frissíti a Firkát. Hogy ez milyen gyakran történik, azt az iOS dönti el. Ha az appváltóban bezárod a Firkát, a következő megnyitásig nem frissül.")
            }
            Section("Értesítések a szerverről") {
                Text("A saját szervered néhány percenként ellenőrzi a KRÉTÁ-t, és az ntfy appon keresztül értesít. Amíg a szerver működik, a Firka nem küld saját értesítést; ha nem érhető el, a telefon értesít.")
            }
            Section("Meglepetésjegyek") {
                Text("Bekapcsolva az értesítés nem mondja meg a jegy értékét, csak hogy új jegyed jött.")
            }
        }
        .navigationTitle("Értesítések")
        .navigationBarTitleDisplayMode(.inline)
    }
}
