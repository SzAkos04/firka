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
                if want && access == .notAsked { explaining = true } else { on = want }
            }))
            .accessibilityIdentifier("calendarToggle")
            if on && access != .full {
                Label(CalendarExport.noAccess, systemImage: "exclamationmark.triangle.fill")
                Button("Megnyitás a Beállításokban") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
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
                Button("A Firka naptárának eltávolítása", role: .destructive) { confirmRemove = true }
            }
        } header: {
            Text("Naptár")
        } footer: {
            Text("A következő \(Self.weeks) hét órái (tantárgy, kezdés, vége, terem) a „\(CalendarExport.title)” naptárba kerülnek; a Firka csak ezt a naptárat olvassa és írja. Magától nem frissül: a gombbal frissítsd.")
        }
        .alert("Hozzáférés a naptárhoz", isPresented: $explaining) {
            Button("Tovább") {
                Task {
                    on = await export.backend.requestAccess()
                    if !on { note = CalendarExport.noAccess }
                    seen += 1
                }
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("Az iOS most teljes hozzáférést kér a naptáradhoz. Erre azért van szükség, hogy a Firka a saját bejegyzéseit később módosítani és törölni tudja. Csak a „\(CalendarExport.title)” naptárat olvassa és írja, a többihez nem nyúl.")
        }
        .confirmationDialog("A Firka naptárának eltávolítása", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Eltávolítás", role: .destructive) {
                note = export.remove() ?? "Eltávolítva."
                seen += 1
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("A Firka órái törlődnek a „\(CalendarExport.title)” naptárból. Ha te is tettél bele valamit, a naptár azzal együtt megmarad.")
        }
    }

    private func refresh() async {
        running = true
        defer { running = false; seen += 1 }
        await store.refreshIfStale()
        let monday = Date().startOfWeek
        var weeks: [CalendarExport.Week] = []
        for i in 0..<Self.weeks {
            let w = monday.adding(days: 7 * i)
            let lessons = await store.lessons(week: w)
            weeks.append(.init(start: w, lessons: lessons, loaded: store.isLoaded(week: w)))
        }
        note = export.refresh(weeks, hidden: HiddenLessons.shared.isHidden).text
    }
}
