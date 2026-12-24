import SwiftUI
import Charts

struct GradesView: View {
    @Environment(AppStore.self) private var store
    @State private var mode = 0
    @State private var path = NavigationPath()
    /// Set by firka://grades/recent: show Legutóbbiak, over whatever was open, scrolled to the list.
    @Binding var showRecent: Bool
    /// Set by a notification's link (#176): the list, over whatever was open.
    @Binding var showList: Bool

    /// #161 the class's over the subjects with both averages, as the comparison counts it
    private var classes: StatsLogic.ClassComparison? { StatsLogic.classComparison(store.visibleGrades, classAverages: store.data.classAverages) }

    var body: some View {
        let grades = store.visibleGrades
        let subjects = GradesLogic.subjects(grades)

        NavigationStack(path: $path) {
          ScrollViewReader { proxy in
            List {
                StaleRow(note: store.staleNote("grades", isEmpty: store.data.grades.isEmpty, what: "jegyek"), id: "gradesStale")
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
                        AverageChart(grades: grades, overall: true, classAverage: classes?.theirs)
                    }

                    let hasTermGrades = grades.contains { $0.term != nil }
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
                    switch ListState.status("grades", data: store.data, loading: store.loading, syncFailed: store.syncFailed) {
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
            .onChange(of: grades.contains { $0.term != nil }, initial: true) { _, has in if !has && mode == 2 { mode = 0 } }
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
            if grades.isEmpty { ContentUnavailableView(ListState.emptyTitle("Nincs megjeleníthető jegy", failed: ListState.status("grades", data: store.data, loading: store.loading, syncFailed: store.syncFailed) == .failed), systemImage: "star") }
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
                AverageChart(grades: grades, classAverage: classAverage, height: 160)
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

struct AverageChart: View {
    let grades: [Grade]
    /// All subjects: the same average as the badge above it (the mean of the subject averages), not all grades pooled.
    var overall = false
    var classAverage: Double?
    /// A statistics period's own points (StatsLogic.chartPoints) instead of the grades'.
    var fixed: [(date: Date, value: Double)]?
    /// All of it, axis and legend included, at ordinary text sizes.
    var height: CGFloat = 150
    @Environment(AppStore.self) private var store
    @State private var selected: Date?
    @State private var readoutSize = CGSize.zero
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    /// Under the line, for the dates (accessibility sizes, #212).
    @ScaledMetric(relativeTo: .caption) private var axisRoom = 20.0

    nonisolated static func points(_ grades: [Grade], overall: Bool) -> [(date: Date, value: Double)] {
        overall ? grades.overallRunning : grades.runningAverage
    }

    /// At accessibility text sizes the labels keep their size and fewer of them fit.
    nonisolated static func yLabels(large: Bool) -> [Double] { large ? [1, 3, 5] : [1, 2, 3, 4, 5] }
    nonisolated static func xLabelCount(large: Bool) -> Int { large ? 2 : 4 }
    /// A day on the chart, its marks' and its readout's alike.
    nonisolated static func xLabel(_ d: Date) -> String { d.hu("MMMd") }
    /// The marked days, at most `count`: Budapest's midnights (#202; Charts' own marks are the phone's, hours off the
    /// school's days in another zone). Every so many days, Mondays, or firsts of months, the densest that fits.
    nonisolated static func xTicks(from a: Date, to b: Date, count: Int) -> [Date] {
        func every(_ unit: Calendar.Component, _ n: Int, from first: Date) -> [Date] {
            var out: [Date] = [], d = first, i = 0
            while d <= b, out.count <= count {  // one more than fits is enough to know
                if d >= a { out.append(d) }
                i += n
                d = Calendar.hu.date(byAdding: unit, value: i, to: first)!
            }
            return out
        }
        let firstDay = a == a.startOfDay ? a : a.startOfDay.adding(days: 1)
        let monday = firstDay == firstDay.startOfWeek ? firstDay : firstDay.startOfWeek.adding(days: 7)
        let choices = (1...6).lazy.map { every(.day, $0, from: firstDay) } + [7, 14].lazy.map { every(.day, $0, from: monday) }
            + [1, 2, 3, 6, 12].lazy.map { every(.month, $0, from: a.startOfMonth) }
        return choices.first { (1...count).contains($0.count) } ?? []
    }

    /// #251 Which of the dates centred at `xs` (`widths` wide, moved inside `width`) are written: all, or every second, third…
    /// so that none comes near the next. Their grid lines all stay.
    nonisolated static func labelled(at xs: [CGFloat], widths: [CGFloat], in width: CGFloat) -> [Int] {
        let spans = zip(xs, widths).map { x, w in (from: min(max(0, x - w / 2), max(0, width - w)), w: w) }
        for step in 1...max(1, xs.count) {
            for first in 0..<step {
                let shown = Array(stride(from: first, to: xs.count, by: step))
                if zip(shown, shown.dropFirst()).allSatisfy({ spans[$1].from - spans[$0].from - spans[$0].w >= 6 }) { return shown }
            }
        }
        return []
    }

    /// The readout's leading edge: centred on the point, kept over the plot so it never covers the y-axis labels;
    /// one wider than the plot starts at its leading edge.
    nonisolated static func readoutX(point: CGFloat, width: CGFloat, plot: CGRect) -> CGFloat {
        max(min(point - width / 2, plot.maxX - width), plot.minX)
    }

    /// #239 Its top edge, inside the plot and away from the line: under a high point, over a low one, so no room has to be
    /// kept free above the chart while nothing is picked.
    nonisolated static func readoutY(value: Double, height: CGFloat, plot: CGRect) -> CGFloat {
        value >= 3 ? plot.maxY - height - 4 : plot.minY + 4
    }

    var body: some View {
        let points = fixed ?? Self.points(grades, overall: overall)
        if typeSize.isAccessibilitySize {
            // #212 in a fixed height the grown readout, dates and legend would leave the line 1 pt: the line keeps its own
            // height, they get theirs on top of it, and the legend wraps in its own place under the chart
            VStack(alignment: .leading, spacing: 8) {
                if points.count < 2 { chart(points) } else {
                    chart(points).frame(height: 180 + axisRoom * 1.4)
                    legend
                }
            }
        } else {
            chart(points)
                .safeAreaInset(edge: .bottom, spacing: 4) { if points.count >= 2 { legend } }
                .frame(height: height)
        }
    }

    /// The class average's dashed line, named. Its number is in the summary's row above (#255), and in the line for VoiceOver.
    @ViewBuilder private var legend: some View {
        if classAverage != nil {
            HStack(spacing: 5) {
                Path { p in p.move(to: CGPoint(x: 0, y: 4)); p.addLine(to: CGPoint(x: 16, y: 4)) }
                    .stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])).frame(width: 16, height: 8)
                Text(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(store.data)).capitalizedFirst)
            }
            .font(.caption2).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("classLine")
        }
    }

    @ViewBuilder private func chart(_ points: [(date: Date, value: Double)]) -> some View {
        // dragging along the chart: the point nearest the finger
        let picked = selected.flatMap { s in points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }
        if points.count < 2 {
            Text("A grafikonhoz legalább két különböző napon kapott jegy szükséges.").font(.caption).foregroundStyle(.secondary)
        } else {
            // #127 coloured by its value at the student's own thresholds: one section per grade, cut where the curve crosses
            let curve = GradeCurve.sample(points.map { .init(x: $0.date.timeIntervalSinceReferenceDate, y: $0.value) })
            let runs = GradeCurve.runs(curve, rounding: store.rounding)
            let large = typeSize.isAccessibilitySize
            let ticks = Self.xTicks(from: points.first!.date, to: points.last!.date, count: Self.xLabelCount(large: large))
            Chart {
                ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                    ForEach(Array(run.points.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Dátum", Date(timeIntervalSinceReferenceDate: p.x)), y: .value("Átlag", p.y),
                                 series: .value("Szakasz", i))
                            .interpolationMethod(.linear)  // the curve is already monotone and dense
                            .foregroundStyle(Color.onGrade(run.grade))
                            .accessibilityHidden(true)  // #165 drawn between the averages, not one of them
                    }
                }
                // what VoiceOver reads: the averages themselves, by their day
                ForEach(points.indices, id: \.self) { i in
                    PointMark(x: .value("Dátum", points[i].date), y: .value("Átlag", points[i].value))
                        .foregroundStyle(.clear)
                        .accessibilityLabel(Self.xLabel(points[i].date))
                        .accessibilityValue(points[i].value.hu2)
                }
                if let picked {
                    RuleMark(x: .value("Dátum", picked.date)).foregroundStyle(.secondary.opacity(0.5))
                }
                if let classAverage {
                    // today's class average: a reference line, not its history (Package 3)
                    // #167 named under the chart, so nothing covers the curve
                    RuleMark(y: .value("Osztályátlag", classAverage))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .accessibilityLabel(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(store.data)).capitalizedFirst)
                        .accessibilityValue(classAverage.hu2)
                }
            }
            .chartBackground { proxy in
                // the fill under the curve in each section's colour, blended only around a crossing (design C), fading down
                GeometryReader { geo in
                    if let plot = proxy.plotFrame.map({ geo[$0] }), let base = proxy.position(forY: 1.0) {
                        let at = curve.compactMap { p in
                            proxy.position(for: (x: Date(timeIntervalSinceReferenceDate: p.x), y: p.y))
                                .map { CGPoint(x: plot.minX + $0.x, y: plot.minY + $0.y) }
                        }
                        if let first = at.first, let last = at.last {
                            Path { path in
                                path.move(to: CGPoint(x: first.x, y: plot.minY + base))
                                at.forEach { path.addLine(to: $0) }
                                path.addLine(to: CGPoint(x: last.x, y: plot.minY + base))
                                path.closeSubpath()
                            }
                            .fill(LinearGradient(stops: GradeCurve.fillStops(runs, soft: 0.015)
                                                    .map { Gradient.Stop(color: Color.grade($0.grade), location: $0.location) },
                                                 startPoint: UnitPoint(x: first.x / max(geo.size.width, 1), y: 0.5),
                                                 endPoint: UnitPoint(x: last.x / max(geo.size.width, 1), y: 0.5)))
                            .mask {
                                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(width: plot.width, height: plot.height).position(x: plot.midX, y: plot.midY)
                            }
                        }
                    }
                }
            }
            .chartXSelection(value: $selected)
            #if DEBUG
            .overlay(alignment: .topLeading) {
                // UI tests (FIRKA_CHART_RUNS): the sections drawn, "grade@start" with the start as a share of the width
                if ProcessInfo.processInfo.environment["FIRKA_CHART_RUNS"] != nil, let x0 = curve.first?.x, let x1 = curve.last?.x {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement()
                        .accessibilityLabel(runs.map { "\($0.grade)@" + String(format: "%.3f", ($0.points[0].x - x0) / (x1 - x0)) }.joined(separator: " "))
                        .accessibilityIdentifier("chartRuns")
                }
            }
            #endif
            .chartOverlay { proxy in
                // Not a Charts annotation: its material rendered black or grey-violet, and UI tests can't see its views.
                GeometryReader { geo in
                    #if DEBUG
                    // UI tests (FIRKA_CHART_PLOT): the plot's own frame, without the axes (#212)
                    if ProcessInfo.processInfo.environment["FIRKA_CHART_PLOT"] != nil, let plot = proxy.plotFrame.map({ geo[$0] }) {
                        Color.clear.frame(width: plot.width, height: plot.height).accessibilityElement()
                            .accessibilityLabel(ticks.compactMap { proxy.position(forX: $0) }.map { String(format: "%.1f", $0) }.joined(separator: " "))
                            .accessibilityIdentifier("chartPlot")
                            .offset(x: plot.minX, y: plot.minY).allowsHitTesting(false)
                    }
                    #endif
                    // #239 the dates, each centred under its own grid line (Charts starts a date's label at the line); one at
                    // the chart's edge moves in as far as it must. The axis keeps their room.
                    if let plot = proxy.plotFrame.map({ geo[$0] }) {
                        let marks = ticks.compactMap { d in proxy.position(forX: d).map { (text: Self.xLabel(d), x: plot.minX + $0) } }
                        ForEach(Self.labelled(at: marks.map(\.x), widths: marks.map { $0.text.width(.caption2, typeSize) }, in: geo.size.width), id: \.self) { i in
                            AxisDate(text: marks[i].text, x: marks[i].x, width: geo.size.width)
                                // at the large sizes below the y axis' 1, which reaches under the line's bottom
                                .offset(y: plot.maxY + (large ? axisRoom * 0.5 : 5))
                        }
                    }
                    if let picked, let plot = proxy.plotFrame.map({ geo[$0] }), let x = proxy.position(forX: picked.date) {
                        Text("\(Self.xLabel(picked.date)): \(picked.value.hu2)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color(.systemBackground), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 0.5))
                            .fixedSize()
                            .onGeometryChange(for: CGSize.self) { $0.size } action: { readoutSize = $0 }
                            .offset(x: Self.readoutX(point: plot.minX + x, width: readoutSize.width, plot: plot),
                                    y: Self.readoutY(value: picked.value, height: readoutSize.height, plot: plot))
                            .allowsHitTesting(false)
                            .accessibilityIdentifier("chartReadout")
                    }
                }
            }
            #if DEBUG
            .onChange(of: ChartPick.shared.at, initial: true) { _, at in
                // UI tests: a point picked without a finger (lifting one clears it), to look at the readout
                if let p = at == "first" ? points.first : at == "middle" ? points[points.count / 2] : at == "last" ? points.last : nil {
                    selected = p.date
                }
            }
            .toolbar {
                if ChartPick.shared.on {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ForEach(["first", "middle", "last"], id: \.self) { at in
                            Button(at) { ChartPick.shared.at = at }.accessibilityIdentifier("chartPick-\(at)")
                        }
                    }
                }
            }
            #endif
            .chartYScale(domain: 1...5)
            .chartYAxis { AxisMarks(values: Self.yLabels(large: typeSize.isAccessibilitySize)) }
            .chartXAxis {
                AxisMarks(values: ticks) { mark in
                    AxisGridLine()
                    AxisValueLabel { if let d = mark.as(Date.self) { Text(Self.xLabel(d)).padding(.top, large ? axisRoom * 0.4 : 0).hidden() } }
                }
            }
            .id(scheme)  // Charts keeps the axis' colours of the appearance it was made in: near invisible after a switch
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("averageChart")
        }
    }
}

/// A date under the chart, its middle at `x`, inside `width`.
private struct AxisDate: View {
    let text: String
    let x: CGFloat, width: CGFloat
    @State private var own: CGFloat = 0

    var body: some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { own = $0 }
            .offset(x: min(max(0, x - own / 2), max(0, width - own)))
            .allowsHitTesting(false)
            .accessibilityHidden(!Self.tested)  // the points say their own days
            .accessibilityIdentifier("chartDate")
    }

    #if DEBUG
    private static let tested = ProcessInfo.processInfo.environment["FIRKA_CHART_PLOT"] != nil
    #else
    private static let tested = false
    #endif
}

struct Distribution: View {
    let grades: [Grade]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let counted = grades.filter { $0.countsInAverage && $0.weight! > 0 }  // #160 the grades "N jegy alapján" counts
        let large = typeSize.isAccessibilitySize  // #207 five columns would break "13" and "5-ös" in two: a line each
        (large ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))) {
            ForEach(1...5, id: \.self) { n in
                let count = counted.filter { $0.number == n }.count
                let number = Text("\(count)").font(.system(.headline, design: .rounded).monospacedDigit())
                let name = Text(["1-es", "2-es", "3-as", "4-es", "5-ös"][n - 1]).font(.caption2)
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

#if DEBUG
/// UI tests: the chart point to pick, "first", "middle" or "last": FIRKA_CHART_PICK at launch, then buttons in the
/// chart's navigation bar (only with FIRKA_CHART_PICK set), so a test changes it without relaunching.
@MainActor @Observable final class ChartPick {
    static let shared = ChartPick()
    var at = ProcessInfo.processInfo.environment["FIRKA_CHART_PICK"]
    let on = ProcessInfo.processInfo.environment["FIRKA_CHART_PICK"] != nil
}
#endif
