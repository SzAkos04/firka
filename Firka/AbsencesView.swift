import SwiftUI

struct AbsencesView: View {
    @Environment(AppStore.self) private var store
    @State private var filter = AbsenceFilter.all
    @State private var path = NavigationPath()
    /// Set by a notification's link (#176): the list itself, every absence, over whatever was open.
    @Binding var showList: Bool

    var body: some View {
        let all = store.data.absences.sorted { $0.date > $1.date }
        let stats = AbsenceStats(all)
        let byDay = Dictionary(grouping: filter.apply(all)) { $0.date.startOfDay }.sorted { $0.key > $1.key }

        NavigationStack(path: $path) {
            List {
                StaleRow(note: store.staleNote("absences", isEmpty: all.isEmpty))
                // never downloaded (#171: a sync that failed only for them too): no zero counters
                if HomeLogic.absenceCounters(store.data, syncFailed: store.syncFailed) { Section { AbsenceSummary(stats: stats) }.listSectionSpacing(filter == .all ? .default : .compact) }

                // #234 the filter is in the toolbar's menu; one that is on is said here, a tap from every absence
                if !all.isEmpty && filter != .all {
                    Section {
                        Button { filter = .all } label: {
                            HStack(spacing: 6) {
                                Text(filter.title).font(.subheadline.weight(.semibold))
                                Image(systemName: "xmark.circle.fill").imageScale(.small)
                            }
                        }
                        .accentAction()
                        .accessibilityLabel("Szűrő: \(filter.title). Minden hiányzás mutatása")
                        .accessibilityIdentifier("absenceFilterOff")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    }
                    .listSectionSpacing(.compact)
                }

                if !all.isEmpty && byDay.isEmpty {
                    ContentUnavailableView(filter.emptyText, systemImage: "checkmark.seal")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("absencesEmpty")
                } else if filter == .subjects {
                    Section {
                        ForEach(AbsenceFilter.bySubject(all), id: \.subject.id) { s in
                            LabeledContent(s.subject.name, value: ["\(s.absences) óra", s.late].compactMap { $0 }.joined(separator: " · "))
                                .accessibilityIdentifier("absenceSubject")
                        }
                    } footer: { Text("Mulasztott órák tantárgyanként, a késések percben.") }
                } else {
                    ForEach(byDay, id: \.key) { day, items in
                        Section(Absence.dayHeader(day, now: HomeLogic.now(Date()))) {
                            ForEach(items.sorted { ($0.lessonNumber ?? 0) < ($1.lessonNumber ?? 0) }) { a in
                                NavigationLink(value: a) { AbsenceRow(absence: a) }
                                .accessibilityIdentifier("absenceRow")
                            }
                        }
                    }
                }
            }
            .listState("absences", isEmpty: all.isEmpty, empty: "Nincs hiányzásod", image: "checkmark.seal")
            .navigationTitle("Hiányzások")
            .toolbar {
                if !all.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Szűrés", selection: $filter) {
                                ForEach(AbsenceFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.inline)
                        } label: {
                            Label("Szűrés", systemImage: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        }
                        .accessibilityValue(filter.title)
                        .accessibilityIdentifier("absenceFilter")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: StatsRoute.absences) { Image(systemName: "chart.bar.xaxis") }
                            .accessibilityLabel("Hiányzások statisztikája")
                            .accessibilityIdentifier("absenceStatsButton")
                    }
                }
            }
            .navigationDestination(for: Absence.self) { AbsenceDetail(absence: $0) }
            .navigationDestination(for: StatsRoute.self) { StatsDestination(route: $0) }
            .refreshable { await store.refresh() }
            .onChange(of: showList, initial: true) { _, show in
                guard show else { return }
                showList = false
                filter = .all
                path = NavigationPath()
            }
        }
    }
}

/// A missed lesson or a lateness in a list: its subject, lesson and length, and state (#235).
struct AbsenceRow: View {
    let absence: Absence
    /// In a list across days (the statistics' drill-downs): the day too.
    var showsDate = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let a = absence
        // the state beside the subject; under it at the largest text, so a long name keeps its width
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.subject.name)
                if let detail = a.rowDetail(day: showsDate) { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(a.stateShort)
                .font(.caption.weight(.semibold))
                .foregroundStyle(a.stateColor)
                .fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(a.stateColor.opacity(0.15), in: Capsule())
        }
        .accessibilityElement(children: .combine)
    }
}

struct AbsenceDetail: View {
    let absence: Absence

    var body: some View {
        let a = absence
        List {
            LabeledContent("Dátum", value: a.date.hu("yMMMMd EEEE"))
            if let start = a.lessonStart, let end = a.lessonEnd {
                LabeledContent("Óra", value: [a.lessonNumber.map { "\($0)." }, "\(start.time)–\(end.time)"].compactMap { $0 }.joined(separator: " "))
            }
            LabeledContent("Típus", value: a.late ? "Késés (\(Absence.validLateMinutes(a.lateMinutes).map { "\($0) perc" } ?? "ismeretlen időtartam"))" : "Hiányzás")
            LabeledContent("Állapot", value: a.stateShort).foregroundStyle(a.stateColor)
            if a.state == .excused, let t = a.excuse { LabeledContent("Igazolás", value: t) }
            if let t = a.recordedBy { LabeledContent("Rögzítette", value: t.renamedTeacher) }
        }
        .fullTitle(a.subject.name)
    }
}

/// #233 Missed lessons by state (#169), and the lateness apart, its length said once. At the largest text a line each (#206).
private struct AbsenceSummary: View {
    let stats: AbsenceStats
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        VStack(spacing: 12) {
            (large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))) {
                count(stats.justified, "Igazolt", .justified, large)
                count(stats.unjustified, "Igazolatlan", .unjustified, large)
                count(stats.pending, "Igazolandó", .pending, large)
            }
            if let late = stats.lateSummary {
                Divider()
                let name = Text("Késések"), length = Text(late.length).monospacedDigit().foregroundStyle(.secondary)
                let pending = late.pending.map { Text($0).font(.subheadline).foregroundStyle(Color.pending) }
                // #254 one line while it fits, then the pending ones under it, then everything under each other
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { name; pending; Spacer(minLength: 6); length }.lineLimit(1)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 10) { name; Spacer(minLength: 6); length }.lineLimit(1)
                        pending
                    }
                    VStack(alignment: .leading, spacing: 4) { name; pending; length }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(["Késések", late.pending, late.length].compactMap { $0 }.joined(separator: ", "))
                .accessibilityIdentifier("absenceLates")
            }
        }
        .padding(.top, 4)
        .padding(.bottom, stats.lateSummary == nil ? 4 : 0)  // as much room under the lateness as above it
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("absenceSummary")
    }

    private func count(_ n: Int, _ label: String, _ color: Color, _ large: Bool) -> some View {
        (large ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 2))) {
            // a zero is there, not in the state's colour
            Text("\(n)").font(.title.weight(n > 0 ? .semibold : .regular).monospacedDigit()).foregroundStyle(n > 0 ? color : .secondary)
                .frame(minWidth: large ? 44 : nil, alignment: .leading)
            Text(label).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            if large { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(n) óra")
    }
}
