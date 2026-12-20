import SwiftUI

/// Egyebek › Beállítások › Személyre szabás.
struct PersonalizationView: View {
    @Environment(AppStore.self) private var store
    @State private var confirmReset = false

    var body: some View {
        @Bindable var p = Personalization.shared
        Form {
            Section {
                NavigationLink { HomeLayoutView() } label: {
                    LabeledContent { Text("\(p.home.visible(university: store.data.university).count) szakasz") } label: {
                        Label("Kezdőlap szakaszai", systemImage: "rectangle.grid.1x2")
                    }
                }
                .accessibilityIdentifier("homeLayoutLink")
            } header: {
                Text("Kezdőlap")
            } footer: {
                Text("A szakaszok sorrendje, láthatósága és az előnézetek hossza.")
            }

            Section {
                Picker(selection: $p.appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                } label: { Label("Megjelenés", systemImage: "circle.lefthalf.filled") }
                    .accessibilityIdentifier("appearancePicker")
                // #119 Firka green, or the student's own colour from the system picker (only shown with Egyéni)
                Picker(selection: $p.accent) {
                    Text("Eredeti").tag(AccentMode.original)
                    Text("Egyéni").tag(AccentMode.custom)
                } label: { Label("Kiemelőszín", systemImage: "paintbrush") }
                    .accessibilityIdentifier("accentPicker")
                if p.accent == .custom {
                    // the whole row opens the system colour picker (SwiftUI's ColorPicker answers only on its 28 pt well)
                    Button { SystemColorPicker.shared.open(p.customAccent) { Personalization.shared.customAccent = $0 } } label: {
                        LabeledContent {
                            Circle().fill(Color.accent).frame(width: 28, height: 28)  // the colour in use, its readable shade
                                .overlay { Circle().strokeBorder(.quaternary) }
                        } label: {
                            Label { Text("Egyéni szín") } icon: { Image(systemName: "paintbrush").hidden() }  // under Kiemelőszín's text
                        }
                    }
                    .accessibilityValue(UIColor(Color(hex: p.customAccent)).accessibilityName)
                    .accessibilityIdentifier("customAccent")
                }
            } header: {
                Text("Megjelenés")
            } footer: {
                Text("A kiemelőszín a kiválasztott elemeken, a kapcsolókon és egyes hivatkozásokon jelenik meg. A jegyek és az órarendi változások színe nem változik."
                     + (p.accent == .custom ? " Az egyéni színből világos és sötét módban is jól olvasható árnyalat lesz." : ""))
            }

            Section {
                Picker(selection: $p.alwaysWeekends) {
                    Text("Automatikus").tag(false)
                    Text("Mindig").tag(true)
                } label: { Label("Hétvégék megjelenítése", systemImage: "calendar.badge.clock") }
                    .accessibilityIdentifier("weekendsPicker")
                Toggle(isOn: $p.showTeacher) { Label("Tanár nevének megjelenítése", systemImage: "person") }
                Toggle(isOn: $p.showRoom) { Label("Terem megjelenítése", systemImage: "door.left.hand.open") }
                    .accessibilityIdentifier("showRoom")
            } header: {
                Text("Órarend")
            } footer: {
                Text("Automatikus beállításnál a szombat és a vasárnap akkor jelenik meg, ha órád van, vagy ha kifejezetten azt a napot nyitod meg. A helyettesítő tanár neve mindig látszik.")
            }

            PrivacySection()

            Section {
                Button("Személyre szabás visszaállítása", role: .destructive) { confirmReset = true }
                    .accessibilityIdentifier("resetPersonalization")
            } header: {
                Text("Alapértékek visszaállítása")
            } footer: {
                Text("A visszaállítás nem érinti a fiókodat, a letöltött adatokat és az egyéb beállításaidat.")
            }
        }
        .navigationTitle("Személyre szabás")
        // a standard centred alert (a confirmation dialog shows as a popover anchored to an unrelated row on iPhone)
        .alert("Személyre szabás visszaállítása?", isPresented: $confirmReset) {
            Button("Mégse", role: .cancel) {}
            Button("Visszaállítás", role: .destructive) {
                Personalization.shared.resetAll()
                store.lessonsChanged()  // the widget and the Live Activity show the details again
            }
            .accessibilityIdentifier("confirmResetPersonalization")
        } message: {
            Text("Az összes személyre szabási beállítás visszaáll az alapértékére. Adataid megmaradnak.")
        }
    }
}

/// The system colour picker for Egyéni (#119), presented as ColorPicker presents it (its own sheet), from a whole row:
/// no opacity; the accent follows the colour as it is picked.
@MainActor private final class SystemColorPicker: NSObject, UIColorPickerViewControllerDelegate {
    static let shared = SystemColorPicker()
    private var picked: ((UInt32) -> Void)?

    func open(_ rgb: UInt32, picked: @escaping (UInt32) -> Void) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let shown = top.presentedViewController { top = shown }
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(Color(hex: rgb))
        picker.delegate = self
        self.picked = picked
        top.present(picker, animated: true)
    }

    func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        picked?(AccentColor.rgb(Color(uiColor: color)))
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
        List {
            Section {
                // #105: one card of rows rather than List.onMove. Its native drag cancelled a move let go outside a row,
                // landed short when let go while moving, and snapped back under the owner's finger on the iPhone. Here
                // only the handle's vertical distance counts.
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
                Text("Szakaszok")
            } footer: {
                Text(p.home.hidden.contains(.surprise)
                     ? "A meglepetésjegyeket a Jegyek fül tetején is felfedheted. A hibaüzenetek és az újrapróbálás gombja mindig megjelennek."
                     : "A sorrend módosításához húzd a sorok jobb szélén lévő fogantyút. A hibaüzenetek és az újrapróbálás gombja mindig megjelennek.")
            }
            Section {
                ForEach(HomeSection.allCases.filter { $0.defaultLimit != nil && !(university && $0.kretaOnly) }) { s in
                    Picker(s.title, selection: Binding(get: { p.home.limit(s) }, set: { p.home.limits[s] = $0 })) {
                        ForEach(HomeSection.limits, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("homeLimit-\(s.rawValue)")
                }
            } header: {
                Text("Előnézet hossza")
            } footer: {
                Text("Ha több elem van, az „Összes megtekintése” megnyitja a teljes listát.")
            }
            Section {
                Button("Kezdőlap visszaállítása", role: .destructive) { confirmReset = true }.accessibilityIdentifier("resetHome")
            }
        }
        .scrollDisabled(drag != nil)
        .navigationTitle("Kezdőlap")
        // #110 as the personalization reset: a centred native alert; only Home's order, visibility and preview lengths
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
            })) { Label(s.title, systemImage: s.symbol) }
                .accessibilityIdentifier("homeSection-\(s.rawValue)")
                .accessibilityAction(named: "Mozgatás feljebb") { if i > 0 { move(-1) } }
                .accessibilityAction(named: "Mozgatás lejjebb") { if i < count - 1 { move(1) } }
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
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
        .background(Color(.secondarySystemGroupedBackground))  // the dragged row covers the ones it passes
    }
}

/// Adatvédelem: what the widget and the Live Activity may show. All off: as before.
private struct PrivacySection: View {
    @Environment(AppStore.self) private var store
    /// The widget's file couldn't be replaced or removed: hidden details aren't confirmed gone.
    @State private var widgetFailed = false

    var body: some View {
        @Bindable var p = Personalization.shared
        Section {
            Toggle(isOn: $p.hideWidgetSubject) { Label("Tantárgyak elrejtése a widgeteken", systemImage: "rectangle.on.rectangle.slash") }
                .accessibilityIdentifier("hideWidgetSubject")
            Toggle(isOn: $p.hideWidgetRoom) { Label("Terem elrejtése a widgeteken", systemImage: "door.left.hand.closed") }
                .accessibilityIdentifier("hideWidgetRoom")
            if widgetFailed, p.hideWidgetSubject || p.hideWidgetRoom {
                Label("Nem sikerült frissíteni a widgetet, ezért lehet, hogy még látszik rajta a tantárgy vagy a terem. A Firka a következő frissítéskor újra megpróbálja.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .accessibilityIdentifier("widgetPrivacyNote")
            }
            Toggle(isOn: $p.hideLiveDetails) { Label("Részletek elrejtése az Élő tevékenységben", systemImage: "lock.rectangle.stack") }
                .accessibilityIdentifier("hideLiveDetails")
        } header: {
            Text("Adatvédelem")
        } footer: {
            Text("Itt döntheted el, mi látsszon a widgeteken és az Élő tevékenységben. A widgetek frissülése eltarthat egy ideig.")
        }
        .onAppear { widgetFailed = Snapshot.lastWidgetWrite == .failed }
        .onChange(of: [p.hideWidgetSubject, p.hideWidgetRoom, p.hideLiveDetails]) {
            store.lessonsChanged()  // the widget file and the Live Activity, at once
            widgetFailed = Snapshot.lastWidgetWrite == .failed
        }
    }
}
