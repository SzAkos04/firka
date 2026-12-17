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
                Text("Sorrend, láthatóság, és hány elemet mutasson egy-egy lista.")
            }

            Section {
                Picker(selection: $p.appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                } label: { Label("Megjelenés", systemImage: "circle.lefthalf.filled") }
                    .accessibilityIdentifier("appearancePicker")
                AccentSwatches(selection: $p.accent)
                Picker(selection: $p.density) {
                    ForEach(Density.allCases) { Text($0.title).tag($0) }
                } label: { Label("Megjelenítés sűrűsége", systemImage: "line.3.horizontal") }
                    .accessibilityIdentifier("densityPicker")
                AccentPreview()
            } header: {
                Text("Megjelenés")
            } footer: {
                Text("A kiemelőszín a kiválasztott elemeken, a kapcsolókon és egyes hivatkozásokon jelenik meg. A jegyek és az órarendi változások színei változatlanok. A kompakt nézet nagy betűméretnél nem szűkít.")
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
                Text("Automatikusan a szombat és a vasárnap csak akkor látszik, ha órád van rajta. A helyettesítő tanár neve mindig látszik.")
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

/// The accent colours as circles; the picked one has a check mark (not colour alone), VoiceOver reads the name.
private struct AccentSwatches: View {
    @Binding var selection: AccentChoice

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Kiemelőszín", systemImage: "paintbrush")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 12)], spacing: 12) {
                ForEach(AccentChoice.allCases) { c in
                    Button { selection = c } label: {
                        Circle().fill(c.color)
                            .frame(width: 34, height: 34)
                            .overlay { if selection == c { Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(Color(.systemBackground)) } }
                            .padding(3)
                            .overlay { if selection == c { Circle().strokeBorder(c.color, lineWidth: 2) } }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.title)
                    .accessibilityAddTraits(selection == c ? .isSelected : [])
                    .accessibilityIdentifier("accent-\(c.rawValue)")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A small live sample: a button, a picked date and a link in the current accent.
private struct AccentPreview: View {
    var body: some View {
        HStack(spacing: 14) {
            Text("12").font(.headline.monospacedDigit()).frame(width: 34, height: 34)
                .background(Color.accent, in: Circle()).foregroundStyle(Color(.systemBackground))
            Text("Összes megtekintése").foregroundStyle(Color.accent)
            Spacer()
            Toggle("", isOn: .constant(true)).labelsHidden().allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Előnézet: kiválasztott nap, hivatkozás és kapcsoló a kiemelőszínnel")
    }
}

/// Home's sections: drag to reorder, a switch each, the preview length where a section lists items.
struct HomeLayoutView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var p = Personalization.shared
        List {
            Section {
                ForEach(p.home.order.filter { !(store.data.university && $0.kretaOnly) }) { s in
                    Toggle(isOn: Binding(get: { p.home.shows(s) }, set: { on in
                        if on { p.home.hidden.remove(s) } else { p.home.hidden.insert(s) }
                    })) { Label(s.title, systemImage: s.symbol) }
                        .accessibilityIdentifier("homeSection-\(s.rawValue)")
                }
                .onMove { from, to in
                    // the list may leave out Neptun-less sections: move within the full order by id
                    let shown = p.home.order.filter { !(store.data.university && $0.kretaOnly) }
                    var moved = shown
                    moved.move(fromOffsets: from, toOffset: to)
                    var order = p.home.order
                    for (i, idx) in order.indices.filter({ shown.contains(order[$0]) }).enumerated() { order[idx] = moved[i] }
                    p.home.order = order
                }
            } header: {
                Text("Szakaszok")
            } footer: {
                Text(p.home.hidden.contains(.surprise)
                     ? "A meglepetésjegyek a Jegyek fül tetején is felfedhetők. A hibák és az újrapróbálás gombja mindig látszik."
                     : "Húzd a sorokat a sorrendhez. A hibák és az újrapróbálás gombja mindig látszik.")
            }
            Section {
                ForEach(HomeSection.allCases.filter { $0.defaultLimit != nil && !(store.data.university && $0.kretaOnly) }) { s in
                    Picker(s.title, selection: Binding(get: { p.home.limit(s) }, set: { p.home.limits[s] = $0 })) {
                        ForEach(HomeSection.limits, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .pickerStyle(.menu)  // a menu works in the list's edit mode (kept on for the drag handles)
                    .accessibilityIdentifier("homeLimit-\(s.rawValue)")
                }
            } header: {
                Text("Előnézet hossza")
            } footer: {
                Text("Ennél több elemnél az „Összes megtekintése” a teljes listát nyitja.")
            }
            Section {
                Button("Kezdőlap visszaállítása") { p.resetHome() }.accentAction().accessibilityIdentifier("resetHome")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Kezdőlap")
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
                Label("Nem sikerült frissíteni a widget adatait, így nem biztos, hogy a tantárgy és a terem már rejtve van. A Firka a következő frissítéskor újra megpróbálja.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .accessibilityIdentifier("widgetPrivacyNote")
            }
            Toggle(isOn: $p.hideLiveDetails) { Label("Részletek elrejtése az Élő tevékenységben", systemImage: "lock.rectangle.stack") }
                .accessibilityIdentifier("hideLiveDetails")
        } header: {
            Text("Adatvédelem")
        } footer: {
            Text("A widgetek és az Élő tevékenység megjelenített adatait szabályozhatod. A widgetek frissítése kis időt vehet igénybe.")
        }
        .onAppear { widgetFailed = Snapshot.lastWidgetWrite == .failed }
        .onChange(of: [p.hideWidgetSubject, p.hideWidgetRoom, p.hideLiveDetails]) {
            store.lessonsChanged()  // the widget file and the Live Activity, at once
            widgetFailed = Snapshot.lastWidgetWrite == .failed
        }
    }
}
