import SwiftUI

struct AbsencesView: View {
    @Environment(AppStore.self) private var store
    @State private var filter = AbsenceFilter.all
    @State private var path = NavigationPath()
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Set by a notification's link (#176): the list itself, every absence, over whatever was open.
    @Binding var showList: Bool

    var body: some View {
        let all = store.data.absences.sorted { $0.date > $1.date }
        let stats = AbsenceStats(all)
        let byDay = Dictionary(grouping: filter.apply(all)) { $0.date.startOfDay }.sorted { $0.key > $1.key }

        NavigationStack(path: $path) {
            List {
                // never downloaded (#171: a sync that failed only for them too): no zero counters
                if HomeLogic.absenceCounters(store.data) { Section {
                    // missed lessons by state (#169); lateness apart, in minutes
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                        Stat(value: stats.justified, label: "Igazolt óra", color: .justified)
                        Stat(value: stats.unjustified, label: "Igazolatlan óra", color: .unjustified)
                        Stat(value: stats.pending, label: "Igazolandó óra", color: .pending)
                        Stat(value: stats.lateMinutes, text: stats.lateMinutesText, label: "Késés (perc)", color: nil,
                             spoken: stats.lates == 0 ? "Késés: 0 perc" : "Késés: \(AbsenceStats.minutes(stats.lateMinutes, unknown: stats.unknownLates, of: stats.lates))")
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    if let late = stats.pendingLateText {
                        Label(late, systemImage: "clock.badge.exclamationmark").font(.footnote).foregroundStyle(.secondary)
                            .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 0, trailing: 4))
                            .accessibilityIdentifier("pendingLates")
                    }
                } }

                if !all.isEmpty {
                    Picker("Szűrő", selection: $filter) {
                        ForEach(AbsenceFilter.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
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
                        Section(day.hu("yMMMMd EEEE")) {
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

/// A missed lesson or a lateness in a list: its lesson number, subject, kind and state.
struct AbsenceRow: View {
    let absence: Absence
    /// In a list across days (the statistics' drill-downs): the day too.
    var showsDate = false

    var body: some View {
        let a = absence
        HStack(spacing: 12) {
            Text(a.lessonNumber.map { "\($0)." } ?? "")
                .font(.headline.monospacedDigit()).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.subject.name)
                Text([showsDate ? a.date.hu("MMMd") : nil, a.late ? a.lateText.capitalizedFirst : "Hiányzás",
                      a.state == .excused ? a.excuse : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(a.stateShort)
                .font(.caption.weight(.semibold))
                .foregroundStyle(a.stateColor)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(a.stateColor.opacity(0.15), in: Capsule())
        }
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

private struct Stat: View {
    let value: Int
    /// What's shown, when not the number itself ("5+", "?": lateness of unknown length, #170).
    var text: String?
    let label: String
    let color: Color?  // only non-zero counts get their color
    var spoken: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shown = text ?? "\(value)"
        let number = Text(shown).font(.title2.bold().monospacedDigit())
            .foregroundStyle(value > 0 || shown != "0" ? color ?? .primary : .secondary)
            .accessibilityLabel(spoken ?? shown)
        Group {
            if typeSize.isAccessibilitySize {  // #206 four in a row would leave "Igazo…" three times: a line each
                HStack(spacing: 12) {
                    Text(label).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    number.fixedSize()
                }
                .padding(.horizontal, 16)
            } else {
                VStack(spacing: 2) {
                    number
                    Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
