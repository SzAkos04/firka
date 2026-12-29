import SwiftUI

struct AbsencesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var filter = AbsenceFilter.all
    @State private var path = NavigationPath()
    /// Set by a notification's link: the list itself, every absence, over whatever was open.
    @Binding var showList: Bool

    var body: some View {
        let all = store.shown.absences.sorted { $0.date > $1.date }
        let stats = AbsenceStats(all)
        let byDay = Dictionary(grouping: filter.apply(all)) { $0.date.startOfDay }.sorted { $0.key > $1.key }

        HalvesView(path: $path, returns: true) { two in
            ThemeList {
                StaleRow(note: store.staleNote("absences", isEmpty: all.isEmpty))
                // never downloaded (a sync that failed only for them too): no zero counters
                if HomeLogic.absenceCounters(store.shown, syncFailed: store.syncFailed) { Section { AbsenceSummary(stats: stats) }.listSectionSpacing(filter == .all ? .default : .compact) }

                // the filter is in the toolbar's menu; one that is on is said here, a tap from every absence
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
                        .listRowInsets(EdgeInsets(top: 0, leading: max(16, theme.style.edge), bottom: 0, trailing: 16))
                    }
                    .listSectionSpacing(.compact)
                }

                if !all.isEmpty && byDay.isEmpty {
                    ContentUnavailableView(filter.emptyText, systemImage: "checkmark.seal")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("absencesEmpty")
                } else if filter == .subjects {
                    let range = DayRange(start: all[all.count - 1].date.startOfDay, last: all[0].date.startOfDay)  // every one of them: newest first
                    Section {
                        ForEach(StatsLogic.absenceSubjects(all), id: \.subject.id) { s in
                            let route = StatsRoute.absenceList(title: s.subject.name, pick: .init(kind: .all, range: range, subjectID: s.subject.id))
                            NavigationLink(value: route) { AbsenceSubjectRow(name: s.subject.name, stats: s.stats) }.opens(route)
                                .accessibilityIdentifier("absenceSubject")
                        }
                    } footer: { Note { Text("Mulasztott órák tantárgyanként, a késések percben.") } }
                } else {
                    ForEach(byDay, id: \.key) { day, items in
                        Section(Absence.dayHeader(day, now: HomeLogic.now(Date()))) {
                            ForEach(items.sorted { ($0.lessonNumber ?? 0) < ($1.lessonNumber ?? 0) }) { a in
                                NavigationLink(value: a) { AbsenceRow(absence: a) }.opens(a)
                                    .accessibilityIdentifier("absenceRow")
                            }
                        }
                    }
                }
            }
            .skeleton(store.firstSync, grey: true)
            .listState("absences", isEmpty: all.isEmpty, empty: "Nincs hiányzásod", image: "checkmark.seal")
            .navigationTitle("Hiányzások")
            .toolbar {
                if !store.data.absences.isEmpty {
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
                    if !two {  // else they are beside the list
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink(value: StatsRoute.absences) { Image(systemName: "chart.bar.xaxis") }
                                .accessibilityLabel("Hiányzások statisztikája")
                                .accessibilityIdentifier("absenceStatsButton")
                        }
                    }
                }
            }
            .refreshable { await store.pulled() }
            .onChange(of: showList, initial: true) { _, show in
                guard show else { return }
                showList = false
                filter = .all
                path = NavigationPath()
            }
        } other: { StatsDestination(route: .absences) }
        .environment(\.posterTop, PosterTop(color: Plakat.absences))
    }
}

/// A missed lesson or a lateness in a list: its subject, lesson and length, and state.
struct AbsenceRow: View {
    let absence: Absence
    /// In a list across days (the statistics' drill-downs): the day too.
    var showsDate = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    var body: some View {
        let a = absence
        // the state beside the subject; under it at the largest text, so a long name keeps its width
        let layout = AnyLayout.beside(typeSize)
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.subject.name).fontWeight(theme.style.lead)
                if let detail = a.rowDetail(day: showsDate) { Text(detail).font(.subheadline).foregroundStyle(.second) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(a.state.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(a.state.color)
                .fixedSize()
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(a.state.color.opacity(0.15), in: Capsule())
        }
        .accessibilityElement(children: .combine)
    }
}

struct AbsenceDetail: View {
    let absence: Absence

    var body: some View {
        let a = absence
        ThemeList {
            LabeledContent("Dátum", value: a.date.hu("yMMMMd EEEE"))
            if let start = a.lessonStart, let end = a.lessonEnd {
                LabeledContent("Óra", value: [a.lessonNumber.map { "\($0)." }, "\(start.time)–\(end.time)"].compactMap { $0 }.joined(separator: " "))
            }
            LabeledContent("Típus", value: a.late ? "Késés (\(Absence.validLateMinutes(a.lateMinutes).map { "\($0) perc" } ?? "ismeretlen időtartam"))" : "Hiányzás")
            LabeledContent("Állapot", value: a.state.name, color: a.state.color)
            if a.state == .excused, let t = a.excuse { LabeledContent("Igazolás", value: t) }
            if let t = a.recordedBy { LabeledContent("Rögzítette", value: t.renamedTeacher) }
        }
        .fullTitle(a.subject.name)
    }
}

/// Missed lessons by state, and the lateness apart, its length said once. At the largest text a line each.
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
                let name = Text("Késések"), length = Text(late.length).monospacedDigit().foregroundStyle(.second)
                let pending = late.pending.map { Text($0).font(.subheadline).foregroundStyle(Color.pending) }
                // one line while it fits, then the pending ones under it, then everything under each other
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
            Text(label).font(.subheadline).foregroundStyle(.second).lineLimit(1).minimumScaleFactor(0.8)
            if large { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(n) óra")
    }
}
