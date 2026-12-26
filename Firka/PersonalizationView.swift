import SwiftUI

/// Egyebek › Beállítások › Személyre szabás.
struct PersonalizationView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmReset = false

    var body: some View {
        @Bindable var p = Personalization.shared
        ThemeForm {
            Section {
                NavigationLink { HomeLayoutView() } label: {
                    LabeledContent { Text("\(p.home.visible(university: store.data.university).count) szakasz") } label: {
                        RowLabel("Kezdőlap szakaszai", systemImage: "rectangle.grid.1x2")
                    }
                }
                .accessibilityIdentifier("homeLayoutLink")
                Toggle(isOn: $p.collapseFinished) { RowLabel("Befejezett órák összecsukása", systemImage: "rectangle.compress.vertical") }
                    .accessibilityIdentifier("collapseFinished")
            } header: {
                SectionTitle("Kezdőlap")
            } footer: { Note {
                Text("A szakaszok sorrendje, láthatósága és az előnézetek hossza. A véget ért órák egy kinyitható sorba kerülnek.")
            } }

            Section {
                Picker(selection: $p.appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                } label: { RowLabel("Megjelenés", systemImage: "circle.lefthalf.filled") }
                    .accessibilityIdentifier("appearancePicker")
                NavigationLink { ThemePicker() } label: {
                    LabeledContent { Text(p.theme.title) } label: { RowLabel("Téma", systemImage: "paintpalette") }
                }
                .accessibilityIdentifier("themeLink")
            } header: {
                SectionTitle("Megjelenés")
            } footer: { Note {
                Text("A téma a színeket, a betűket és a kártyákat váltja. A jegyek és az órarendi változások színe minden témában ugyanaz.")
            } }

            Section {
                Button(role: .destructive) { confirmReset = true } label: { DestructiveLabel("Személyre szabás visszaállítása") }
                    .accessibilityIdentifier("resetPersonalization")
            } header: {
                SectionTitle("Alapértékek visszaállítása")
            } footer: { Note {
                Text("A kezdőlap és a megjelenés beállításai visszaállnak. A fiókodat és a letöltött adatokat nem érinti.")
            } }
        }
        .navigationTitle("Személyre szabás")
        // a standard centred alert (a confirmation dialog shows as a popover anchored to an unrelated row on iPhone)
        .alert("Személyre szabás visszaállítása?", isPresented: $confirmReset) {
            Button("Mégse", role: .cancel) {}
            Button("Visszaállítás", role: .destructive) { Personalization.shared.resetAll() }
                .accessibilityIdentifier("confirmResetPersonalization")
        } message: {
            Text("A kezdőlap és a megjelenés beállításai visszaállnak az alapértékükre. Adataid megmaradnak.")
        }
    }
}

/// Home's sections: drag to reorder, a switch each, the preview length where a section lists items.
struct HomeLayoutView: View {
    @Environment(AppStore.self) private var store
    /// The row being dragged by its handle and how far (vertical points); the system resets it if the drag is cancelled.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.2))) private var drag: Drag?
    @State private var heights: [HomeSection: CGFloat] = [:]
    @State private var confirmReset = false

    struct Drag { var section: HomeSection; var dy: CGFloat }

    var body: some View {
        @Bindable var p = Personalization.shared
        let university = store.data.university
        let listed = p.home.listed(university: university)
        let hs = listed.map { heights[$0] ?? 0 }
        let from = drag.flatMap { listed.firstIndex(of: $0.section) }
        let to = from.map { Reorder.destination(from: $0, dy: drag?.dy ?? 0, heights: hs) }
        ThemeList {
            Section {
                // not List.onMove: it dropped or misplaced moves on the iPhone. Only the handle's vertical distance
                // counts here.
                VStack(spacing: 0) {
                    ForEach(Array(listed.enumerated()), id: \.element) { i, s in
                        row(s, at: i, of: listed.count, heights: hs, university: university)
                            .overlay(alignment: .bottom) { if i < listed.count - 1 { Divider().padding(.leading, 60) } }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[s] = $0 }
                            .offset(y: from.map { Reorder.offset(of: i, from: $0, to: to ?? $0, dy: drag?.dy ?? 0, heights: hs) } ?? 0)
                            .animation(drag?.section == s ? nil : .snappy(duration: 0.2), value: to)  // the others make room
                            .zIndex(drag?.section == s ? 1 : 0)
                    }
                }
                .listRowInsets(EdgeInsets())
            } header: {
                SectionTitle("Szakaszok")
            } footer: { Note {
                Text(p.home.hidden.contains(.surprise)
                     ? "A meglepetésjegyeket a Jegyek fül tetején is felfedheted. A hibaüzenetek és az újrapróbálás gombja mindig megjelennek."
                     : "A sorrend módosításához húzd a sorok jobb szélén lévő fogantyút. A hibaüzenetek és az újrapróbálás gombja mindig megjelennek.")
            } }
            Section {
                ForEach(HomeSection.allCases.filter { $0.defaultLimit != nil && !(university && $0.kretaOnly) }) { s in
                    Picker(s.title, selection: Binding(get: { p.home.limit(s) }, set: { p.home.limits[s] = $0 })) {
                        ForEach(HomeSection.limits, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("homeLimit-\(s.rawValue)")
                }
            } header: {
                SectionTitle("Előnézet hossza")
            } footer: { Note {
                Text("Ha több elem van, az „Összes…” sorral nyithatod meg a teljes listát.")
            } }
            Section {
                Button(role: .destructive) { confirmReset = true } label: { DestructiveLabel("Kezdőlap visszaállítása") }.accessibilityIdentifier("resetHome")
            }
        }
        .scrollDisabled(drag != nil)
        .modifier(ReorderFeel(picked: drag?.section, place: drag == nil ? nil : to))
        .navigationTitle("Kezdőlap")
        // as the personalization reset: a centred native alert; only Home's order, visibility and preview lengths
        .alert("Kezdőlap visszaállítása?", isPresented: $confirmReset) {
            Button("Mégse", role: .cancel) {}
            Button("Visszaállítás", role: .destructive) { p.resetHome() }
                .accessibilityIdentifier("confirmResetHome")
        } message: {
            Text("A szakaszok sorrendje, láthatósága és az előnézetek hossza visszaáll az alapértékekre.")
        }
    }

    /// A section's switch, and its drag handle; moving up and down also from VoiceOver's actions. No long-press menu: in a
    /// List row it lifts the whole card, and a held handle would open it instead of dragging.
    private func row(_ s: HomeSection, at i: Int, of count: Int, heights: [CGFloat], university: Bool) -> some View {
        let p = Personalization.shared
        func move(_ by: Int) { withAnimation(.snappy(duration: 0.2)) { p.home.move(s, to: i + by, university: university) } }
        return HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { p.home.shows(s) }, set: { on in
                if on { p.home.hidden.remove(s) } else { p.home.hidden.insert(s) }
            })) { RowLabel(s.title, systemImage: s.symbol) }
                .accessibilityIdentifier("homeSection-\(s.rawValue)")
                .accessibilityAction(named: "Mozgatás feljebb") { if i > 0 { move(-1) } }
                .accessibilityAction(named: "Mozgatás lejjebb") { if i < count - 1 { move(1) } }
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.second)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)  // global: the row itself moves
                    .updating($drag) { v, state, _ in state = Drag(section: s, dy: v.translation.height) }
                    .onEnded { v in
                        let to = Reorder.destination(from: i, dy: v.translation.height, heights: heights)
                        if to != i { withAnimation(.snappy(duration: 0.2)) { p.home.move(s, to: to, university: university) } }
                    })
                .accessibilityElement()
                .accessibilityLabel("\(s.title) áthelyezése")
                .accessibilityIdentifier("homeSectionHandle-\(s.rawValue)")
                .accessibilityAction(named: "Mozgatás feljebb") { if i > 0 { move(-1) } }
                .accessibilityAction(named: "Mozgatás lejjebb") { if i < count - 1 { move(1) } }
        }
        .padding(.leading, 20).padding(.trailing, 4).padding(.vertical, 4)
        .background(p.theme.style.rows)  // the dragged row covers the ones it passes
    }
}

/// A light tap when a section is picked up by its handle, a tick at each place it moves to (not for VoiceOver's actions).
private struct ReorderFeel: ViewModifier {
    let picked: HomeSection?
    let place: Int?

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .light), trigger: picked) { (old: HomeSection?, new: HomeSection?) -> Bool in old == nil && new != nil }
            .sensoryFeedback(.selection, trigger: place) { (old: Int?, new: Int?) -> Bool in
                guard let old, let new else { return false }
                return old != new
            }
    }
}
