import SwiftUI

/// Beállítások › Naptár: the timetable in Apple Calendar, opt-in and refreshed by hand.
struct CalendarSection: View {
    @Environment(AppStore.self) private var store
    @AppStorage(Pref.calendarSync) private var on = false
    @State private var export = CalendarExport(backend: EventKitCalendars())
    @State private var explaining = false
    @State private var confirmRemove = false
    @State private var running = false
    @State private var note: String?
    @State private var seen = 0  // EventKit isn't observable: read again after each change

    /// This week and the next three: the sync has two of them, the other two are downloaded.
    static let weeks = 4

    var body: some View {
        let _ = seen
        let access = export.backend.access, calendar = access == .full ? export.calendar : nil
        Section {
            Toggle("Órarend az Apple Naptárban", isOn: Binding(get: { on }, set: { want in
                note = nil
                if want && access == .notAsked { explaining = true } else { export.enabled = want }  // a new period: see CalendarExport.enabled
            }))
            .accessibilityIdentifier("calendarToggle")
            if on && access != .full {
                Label(CalendarExport.noAccess, systemImage: "exclamationmark.triangle.fill")
                Button("Megnyitás a Beállításokban") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    .accentAction()
            } else if on {
                let sources = export.backend.sources
                if calendar == nil && sources.count > 1 {
                    Picker("Fiók", selection: Binding(get: { export.source ?? "" }, set: { export.source = $0; seen += 1 })) {
                        ForEach(sources) { Text($0.title).tag($0.id) }
                    }
                } else if let calendar, let name = export.backend.source(of: calendar) {
                    LabeledContent("Fiók", value: name)
                }
                Button(running ? "Frissítés…" : "Naptár frissítése") { Task { await refresh() } }
                    .disabled(running)
                    .accessibilityIdentifier("calendarRefresh")
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("calendarNote") }
            if calendar != nil {
                Button("A Firka óráinak törlése a naptárból", role: .destructive) { confirmRemove = true }
            }
        } header: {
            Text("Naptár")
        } footer: {
            Text("Az aktuális és a következő \(Self.weeks - 1) hét órái (tantárgy, kezdés, vége, terem) a „\(CalendarExport.title)” naptárba kerülnek. A Firka csak ezt a naptárat olvassa és írja. A naptár a fiókjával együtt a többi eszközödre is átkerülhet, és kijelentkezés után is megmarad, amíg itt nem törlöd. Nem frissül magától: a gombbal frissítheted.")
        }
        .alert("Hozzáférés a naptárhoz", isPresented: $explaining) {
            Button("Tovább") {
                Task {
                    note = await export.askAndEnable()
                    seen += 1
                }
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("Az iOS most teljes hozzáférést kér a naptáradhoz. Erre azért van szükség, hogy a Firka a saját bejegyzéseit később módosítani és törölni tudja. Csak a „\(CalendarExport.title)” naptárat olvassa és írja, a többi naptáradat nem módosítja.\n\nAz órák (tantárgy, kezdés, vége, terem) a választott naptárfiókkal (például iCloud) a többi eszközödre is szinkronizálódhatnak, és a Firkából kijelentkezve is megmaradnak, amíg itt nem törlöd őket.")
        }
        .confirmationDialog("A Firka óráinak törlése", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Törlés", role: .destructive) {
                note = export.remove() ?? "A Firka órái törölve."
                seen += 1
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("A Firka órái törlődnek a „\(CalendarExport.title)” naptárból, a te bejegyzéseid megmaradnak. Magát a naptárat a Naptár appban törölheted.")
        }
    }

    private func refresh() async {
        running = true
        defer { running = false; seen += 1 }
        let monday = Date().startOfWeek
        note = await export.refresh(store: store, starts: (0..<Self.weeks).map { monday.adding(days: 7 * $0) },
                                    hidden: HiddenLessons.shared.isHidden)?.text
    }
}
