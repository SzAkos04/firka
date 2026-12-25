import SwiftUI

struct GradesView: View {
    @Environment(AppStore.self) private var store
    @State private var mode = 0
    @State private var path = NavigationPath()
    /// Set by firka://grades/recent: show Legutóbbiak, over whatever was open, scrolled to the list.
    @Binding var showRecent: Bool
    /// Set by a notification's link (#176): the list, over whatever was open.
    @Binding var showList: Bool

    var body: some View {
        let grades = store.visibleGrades
        let subjects = GradesLogic.subjects(grades)
        // #161 the class's over the subjects with both averages, as the comparison counts it
        let classes = StatsLogic.classComparison(grades, classAverages: store.data.classAverages)
        let hasTermGrades = grades.contains { $0.term != nil }

        NavigationStack(path: $path) {
          ScrollViewReader { proxy in
            List {
                StaleRow(note: store.gradesNote, id: "gradesStale")
                NewGradesSection { path.append($0) }

                // no grades at all: an empty summary would only sit under the overlay's message
                if !store.data.grades.isEmpty {
                    Section {
                        HStack(spacing: 12) {
                            AverageBadge(value: grades.overallAverage, size: 56, corner: Concentric.header)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Összesített átlag").font(.headline)
                                if let basis = GradesLogic.basis(grades) { Text(basis).font(.subheadline).foregroundStyle(.secondary) }
                            }
                        }
                        .headerBadgeRow()
                        if let r = grades.reportCardAverage(store.rounding) {
                            LabeledContent("Várható bizonyítvány", value: r.hu2)
                        }
                        if let c = classes {
                            // #146a an earlier sync's, when this one couldn't download them; #161 its subjects when not all yours
                            LabeledContent {
                                Text(c.theirs.hu2)
                            } label: {
                                Text(StatsLogic.classAverageTitle(current: StatsLogic.classAveragesCurrent(store.data)))
                                if c.rows.count < c.subjects { Text(c.scope) }
                            }
                            .accessibilityIdentifier("gradesClassAverage")
                        }
                        Distribution(grades: grades)
                        // the same average as the badge above it (the mean of the subject averages), not all grades pooled
                        AverageChart(points: grades.overallRunning, classAverage: classes?.theirs)
                    }

                    // its own section: the subjects' card keeps its rounded top corners, no separator above it
                    Section {
                        Picker("Nézet", selection: $mode) {
                            Text("Tantárgyak").tag(0)
                            Text("Legutóbbiak").tag(1)
                            if hasTermGrades { Text("Bizonyítvány").tag(2) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                    .listSectionSpacing(.compact)
                    .id("views")

                    if mode == 0 {
                        ForEach(subjects) { s in
                            NavigationLink(value: s.subject) {
                                SubjectAverageRow(subject: s.subject, grades: s.grades, classAverage: store.data.classAverages?[s.subject.id])
                            }
                        }
                    } else if mode == 1 {
                        RecentGradeRows(grades: grades)
                    } else if hasTermGrades {
                        ReportCardSection(grades: grades)
                    }
                }
            }
            // hidden grades aren't "no grades": their rows to flip are in the list
            .overlay {
                if store.data.grades.isEmpty {
                    switch store.listStatus("grades") {
                    case .loaded: ContentUnavailableView("Még nincs jegyed", systemImage: "star")
                    case .loading: ProgressView()
                    // nothing there and the last sync failed: not "no grades", and the way to try again
                    case .failed:
                        ContentUnavailableView {
                            Label("Nem sikerült betölteni", systemImage: "wifi.exclamationmark")
                        } actions: {
                            Button("Újrapróbálás") { Task { await store.refresh() } }.buttonStyle(.bordered).accessibilityIdentifier("gradesRetry")
                        }
                    }
                }
            }
            .navigationTitle("Jegyek")
            .toolbar {
                // Package 3: the statistics, once a grade counts in them
                if grades.contains(where: StatsLogic.eligible) {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: StatsRoute.overview) { Image(systemName: "chart.bar.xaxis") }
                            .accessibilityLabel("Statisztikák")
                            .accessibilityIdentifier("statsButton")
                    }
                }
            }
            .onChange(of: hasTermGrades, initial: true) { _, has in if !has && mode == 2 { mode = 0 } }
            .refreshable { await store.refresh() }
            .navigationDestination(for: Grade.self) { GradeDetail(grade: $0) }
            .navigationDestination(for: Subject.self) { SubjectView(subject: $0) }
            .navigationDestination(for: StatsRoute.self) { StatsDestination(route: $0) }
            .onChange(of: showList, initial: true) { _, show in
                guard show else { return }
                showList = false
                path = NavigationPath()
            }
            .onChange(of: showRecent, initial: true) { _, show in
                guard show else { return }
                showRecent = false
                mode = 1
                path = NavigationPath()
                Task { proxy.scrollTo("views", anchor: .top) }  // after the list has its rows
            }
          }
        }
    }
}

/// Every grade given, newest first, each opening its detail.
private struct RecentGradeRows: View {
    let grades: [Grade]

    var body: some View {
        ForEach(GradesLogic.newestFirst(grades)) { g in
            NavigationLink(value: g) { GradeRow(grade: g) }.accessibilityIdentifier("recentGradeRow")
        }
    }
}

/// #256 Home's "Összes jegy": a page over Home, as its other lists; Jegyek stays as it was left.
struct AllGradesList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let grades = store.visibleGrades
        List {
            StaleRow(note: store.staleNote("grades", isEmpty: grades.isEmpty, what: "jegyek"), id: "gradesStale")
            Section { RecentGradeRows(grades: grades) }
        }
        .overlay {
            // it may be that only grades still to reveal are left: neither "no grades" nor a word about them
            if grades.isEmpty { ContentUnavailableView(ListState.emptyTitle("Nincs megjeleníthető jegy", failed: store.listStatus("grades") == .failed), systemImage: "star") }
        }
        .navigationTitle("Összes jegy")
        .refreshable { await store.refresh() }
    }
}

struct SubjectView: View {
    let subject: Subject
    @Environment(AppStore.self) private var store
    @State private var whatIf: [WhatIf] = []  // "mi lenne ha" grades
    @State private var weight = 100  // the weight the next one gets

    var body: some View {
        // from the store, so a refresh while the page is open shows up here too
        let grades = store.visibleGrades.filter { $0.subject.id == subject.id }
        let classAverage = store.data.classAverages?[subject.id]
        let sorted = GradesLogic.newestFirst(grades)
        List {
            Section {
                HStack(spacing: 16) {
                    AverageBadge(value: grades.average, size: 64, corner: Concentric.header)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Átlag").font(.headline)
                        if let t = grades.teacher { Text(t.renamedTeacher).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                .headerBadgeRow()
                if let a = grades.average {
                    LabeledContent("Várható jegy", value: "\(store.rounding.grade(a))").accessibilityIdentifier("subjectExpectedGrade")
                }
                if grades.countedInAverage == 0, grades.average != nil {
                    LabeledContent("Az átlag alapja", value: "súly nélküli jegy")  // #160a its 0% or half-year grade, not "0"
                } else {
                    LabeledContent("Átlagba számító jegyek", value: "\(grades.countedInAverage)")  // #160 a 0% one isn't
                }
                if let c = classAverage {
                    LabeledContent(StatsLogic.classAverageTitle(current: StatsLogic.classAveragesCurrent(store.data)), value: c.hu2)
                        .accessibilityIdentifier("subjectClassAverage")
                }
                AverageChart(points: grades.runningAverage, classAverage: classAverage, height: 160)
            }

            if grades.contains(where: StatsLogic.eligible) { SubjectStatsSection(subject: subject, grades: grades) }

            Section {
                Picker("Súly", selection: $weight) {
                    ForEach([50, 100, 200, 300], id: \.self) { Text("\($0)%") }
                }
                .pickerStyle(.segmented)
                HStack {
                    ForEach(1...5, id: \.self) { n in
                        Button { whatIf.append(WhatIf(n, weight: weight)) } label: { GradeBadge(text: "\(n)", grade: n) }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("whatIf\(n)")
                    }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // the line from the row's edge, not the 1's badge
                if !whatIf.isEmpty {
                    HStack {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(whatIf.enumerated()), id: \.offset) { i, w in
                                    // tap one to take it back
                                    Button { whatIf.remove(at: i) } label: {
                                        Text(w.weight == 100 ? "\(w.grade)" : "\(w.grade) · \(w.weight)%")
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 10).padding(.vertical, 4)
                                            .background(Color.grade(w.grade).opacity(0.2), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(w.grade), \(w.weight)%, törlés")
                                    .accessibilityIdentifier("whatIfChip")
                                }
                            }
                        }
                        if let a = grades.average {
                            Text("\(a.hu2) →").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                .fixedSize().accessibilityIdentifier("whatIfBefore")
                        }
                        AverageBadge(value: grades.average(adding: whatIf))
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    Button("Mind törlése", role: .destructive) { whatIf = [] }
                }
            } header: { Text("Mi lenne, ha…") } footer: {
                // only about the grades added here (#130): never as if a recorded one could be deleted
                if !whatIf.isEmpty { Text("A hozzáadott jegyre koppintva törölheted.").accessibilityIdentifier("whatIfHint") }
            }

            Section("Jegyek") {
                ForEach(sorted) { g in NavigationLink(value: g) { GradeRow(grade: g) } }
            }
        }
        .fullTitle(subject.name)
    }
}

/// Jegyek's subject row: your average, the name and the last grades, the class average.
struct SubjectAverageRow: View {
    let subject: Subject
    let grades: [Grade]
    let classAverage: Double?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // #213 side by side they don't fit (the badge was cut to ",00", the name to "Mat…"): one under the other, read
            // in the same order
            VStack(alignment: .leading, spacing: 8) {
                AverageBadge(value: grades.average, size: 42)
                Text(subject.name)
                GradeStrip(grades: grades)
                if let c = classAverage {
                    HStack { Text("osztály"); Text(c.hu2).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            HStack(spacing: 12) {
                AverageBadge(value: grades.average, size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text(subject.name)
                    GradeStrip(grades: grades)
                }
                Spacer(minLength: 0)
                if let c = classAverage {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("osztály")
                        Text(c.hu2).monospacedDigit()
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
            }
        }
    }
}

struct Distribution: View {
    let grades: [Grade]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let counted = grades.filter(\.isWeighted)  // #160 the grades "N jegy alapján" counts
        let large = typeSize.isAccessibilitySize  // #207 five columns would break "13" and "5-ös" in two: a line each
        (large ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))) {
            ForEach(1...5, id: \.self) { n in
                let count = counted.filter { $0.number == n }.count
                let number = Text("\(count)").font(.system(.headline, design: .rounded).monospacedDigit())
                let name = Text(gradeNames[n]).font(.caption2)
                Group {
                    if large {
                        HStack { name; Spacer(); number }.padding(.horizontal, 14)
                    } else {
                        VStack(spacing: 1) { number; name }
                    }
                }
                .foregroundStyle(Color.onGrade(n))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.grade(n), in: RoundedRectangle(cornerRadius: 9))
                .opacity(count == 0 ? 0.45 : 1)
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // the line from the row's edge, not the first label
    }
}

/// A subject's last 8 grades as small chips, oldest to newest; width shows weight (200% wide, 50% narrow).
struct GradeStrip: View {
    let grades: [Grade]

    /// The chip's width shows the weight. A percentage doesn't fit that: it drops the "%" and takes the widest chip.
    static func chip(_ g: Grade) -> (text: String, width: CGFloat, font: CGFloat) {
        if g.value == .percent { return (g.display.replacingOccurrences(of: "%", with: ""), 24, 11) }
        let w = g.weight ?? 100
        return (g.display, w > 100 ? 24 : w < 100 ? 12 : 17, w < 100 ? 10 : 11)
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(grades.filter { $0.level != nil }.sorted { $0.date < $1.date }.suffix(8)) { g in
                let chip = Self.chip(g)
                Text(chip.text)
                    .font(.system(size: chip.font, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.onGrade(g.level!))
                    .frame(width: chip.width, height: 17)
                    .background(Color.grade(g.level!), in: RoundedRectangle(cornerRadius: 4))
                    .accessibilityLabel(g.display)
            }
        }
    }
}

/// Half-year and year-end grades per subject; the next term without grades shows the expected grade.
struct ReportCardSection: View {
    let grades: [Grade]
    @Environment(AppStore.self) private var store
    @ScaledMetric private var column = 56.0
    @ScaledMetric private var scale = 1.0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let rows = grades.reportCard(store.rounding)
        let half = GradesLogic.termAverage(rows, .half), end = GradesLogic.termAverage(rows, .end)
        Section {
            if typeSize.isAccessibilitySize {
                // #207 two columns would leave the names no room: the values under each name, labelled
                ForEach(rows) { row in
                    stacked(row.subject.name) { cell(row.half, expected: row.expected(.half)) }
                        end: { cell(row.end, expected: row.expected(.end)) }
                }
                stacked("Átlag") { Text(half) } end: { Text(end) }.font(.headline.monospacedDigit())
            } else {
                HStack {
                    Text("Tantárgy")
                    Spacer()
                    Text("Félév").frame(width: column)
                    Text("Év vége").frame(width: column)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                ForEach(rows) { row in
                    HStack {
                        Text(row.subject.name).lineLimit(2)
                        Spacer()
                        cell(row.half, expected: row.expected(.half)).frame(width: column)
                        cell(row.end, expected: row.expected(.end)).frame(width: column)
                    }
                }

                HStack {
                    Text("Átlag").font(.headline)
                    Spacer()
                    Text(half).frame(width: column)
                    Text(end).frame(width: column)
                }
                .font(.headline.monospacedDigit())
            }
        } footer: {
            if rows.contains(where: { $0.expected != nil }) {
                Text("A halvány, szaggatott keretes jegy a jelenlegi átlagod alapján várható jegy.")
            }
        }
    }

    private func stacked(_ name: String, @ViewBuilder half: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
            HStack { Text("Félév").font(.caption).foregroundStyle(.secondary); Spacer(); half() }
            HStack { Text("Év vége").font(.caption).foregroundStyle(.secondary); Spacer(); end() }
        }
    }

    @ViewBuilder
    private func cell(_ g: Grade?, expected: Int?) -> some View {
        if let g {
            GradeBadge(text: g.display, grade: g.level, size: 34)
        } else if let e = expected {
            let s = typeSize.isAccessibilitySize ? scale : 1  // as big as the given grades beside it
            Text("\(e)")
                .font(.system(size: 15 * s, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.onGrade(e).opacity(0.8))
                .frame(width: 34 * s, height: 34 * s)
                .background(Color.grade(e).opacity(0.35), in: RoundedRectangle(cornerRadius: 8 * s))
                .overlay(RoundedRectangle(cornerRadius: 8 * s).strokeBorder(Color.onGrade(e).opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .accessibilityLabel("várható \(e)")
        } else {
            Text("–").foregroundStyle(.tertiary)
        }
    }
}
