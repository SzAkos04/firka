import SwiftUI
import Charts

// Package 3 (design D): Jegyek's chart button opens the overview; the details are pushed in the same stack. Every number
// comes from StatsLogic over `store.visibleGrades`; a chart's finger selection is its own view's state, so dragging
// redraws the chart, not the statistics.

enum StatsRoute: Hashable {
    case overview
    case subjects(StatsPeriod)
    case distribution(StatsPeriod)
    case classes
    case subject(Subject)
    /// The grades behind a count: a rule (#147), so the list follows corrections, deletions and new grades.
    case grades(title: String, pick: StatsLogic.GradePick)
    case absences
    case absenceList(title: String, pick: StatsLogic.AbsencePick)
}

extension AppStore {
    /// The statistics' last day: the last sync's.
    var statsLastDay: Date { StatsLogic.lastDay(updated: data.updated ?? Date()) }
}

struct StatsDestination: View {
    let route: StatsRoute

    var body: some View {
        switch route {
        case .overview: StatsView()
        case .subjects(let p): SubjectComparisonView(period: p)
        case .distribution(let p): DistributionView(period: p)
        case .classes: ClassComparisonView()
        case .subject(let s): SubjectStatsView(subject: s)
        case .grades(let title, let pick): StatsGradeList(title: title, pick: pick)
        case .absences: AbsenceStatsView()
        case .absenceList(let title, let pick): AbsenceList(title: title, pick: pick)
        }
    }
}

// MARK: - Shared parts

/// The period picker, with "Utoljára frissítve" above it when the data is from an earlier day.
private struct PeriodSection: View {
    @Binding var period: StatsPeriod
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            Picker("Időszak", selection: $period) {
                ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .accessibilityIdentifier("statsPeriod")
        } header: {
            if let u = store.data.updated, StatsLogic.isStale(updated: u, now: Date()) {
                Label("Utoljára frissítve: \(u.hu("MMMd"))", systemImage: "clock.arrow.circlepath")
                    .textCase(nil)
                    .accessibilityIdentifier("statsStale")
            }
        }
        .listSectionSpacing(.compact)
    }
}

/// The badge, the period and its change (or why there isn't one).
private struct ChangeHeader: View {
    let title: String
    let value: Double?
    let range: DayRange
    let change: StatsLogic.Change
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            AverageBadge(value: value, size: 48, corner: Concentric.header)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(range.text).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                if let d = change.delta, let from = change.from {
                    Text(d.signedHu2).font(.headline.monospacedDigit())
                    Text("\(from.hu("MMMd")) óta").font(.caption).foregroundStyle(.secondary)
                    if let note = change.note {  // #162 #162a what moved it, when no weighted mid-year grade did
                        Text(note).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                    }
                } else if let reason = change.reason {
                    Text(reason).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                }
            }
        }
        .headerBadgeRow()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("statsHeader")
    }
}

/// A period's average chart (Package 2's chart, its points fixed to the period); no class line: there's no past one.
private struct PeriodChart: View {
    let points: [(date: Date, value: Double)]
    /// Why there are none (#148).
    var empty: String?

    var body: some View {
        if points.isEmpty {
            Text(empty ?? "Ebben az időszakban nincs értékelés.").font(.caption).foregroundStyle(.secondary)
        } else {
            AverageChart(grades: [], fixed: points)
        }
    }
}

private struct HiddenNote: View {
    var subject: Subject?
    @Environment(AppStore.self) private var store

    var body: some View {
        let n = store.hiddenGrades.filter { subject == nil || $0.subject.id == subject?.id }.count
        if n > 0 { Text("\(n) felfedetlen jegy a felfedése után számít bele.").accessibilityIdentifier("statsHiddenNote") }
    }
}

private let gradeNames = ["", "1-es", "2-es", "3-as", "4-es", "5-ös"]

/// #141 A title (wrapping as it needs) with a subtitle, and a value that keeps its place on the right; stacked at the
/// largest text sizes.
private struct ValueRow: View {
    let title: String
    var subtitle: String?
    let value: String
    var prominent = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).font(.body.monospacedDigit()).foregroundStyle(prominent ? .primary : .secondary).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Months (#140, #144, #149)

/// One month of a monthly chart: an equal slot whatever part of the month the period covers.
struct MonthSlot: Identifiable {
    /// Its index: the chart's category.
    var id: Int
    var range: DayRange
    /// Stacked from the bottom.
    var bars: [(value: Double, color: Color, name: String)] = []
    /// The month's own average.
    var point: (value: Double, color: Color)?
    /// The average at its end.
    var line: Double?
    /// Lateness and no missed lesson: a ring on the axis, so the month isn't blank.
    var marker = false
    /// What VoiceOver says about the month.
    var spoken: String
    var hasData: Bool
    /// The chart's category: the month's name, which VoiceOver reads for a month of several bars (#165), never its index.
    var key: String { title }
    var title: String { StatsLogic.monthTitle(range).capitalizedFirst }
}

/// Which slot is picked: the month containing `picked`, else the newest with data, else the newest.
private func slotIndex(_ slots: [MonthSlot], _ picked: Date?) -> Int {
    picked.flatMap { p in slots.firstIndex { $0.range.contains(p) } } ?? slots.lastIndex(where: \.hasData) ?? max(0, slots.count - 1)
}

private struct MonthSlotChart: View {
    let slots: [MonthSlot]
    let averages: Bool
    @Binding var selected: Int
    @State private var touching: String?
    /// The plot's frame, for a tap (equal slots across it).
    @State private var plot = CGRect.zero
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let axis = StatsLogic.countAxis(max: Int(slots.map { $0.bars.reduce(0) { $0 + $1.value } }.max() ?? 0))
        Chart {
            if slots.indices.contains(selected) {
                // the picked month: a soft band behind it, the others stay readable
                RectangleMark(x: .value("Hónap", slots[selected].key), width: .ratio(0.92))
                    .foregroundStyle(.primary.opacity(0.07))
                    .cornerRadius(6)
            }
            ForEach(slots) { s in
                let x = PlottableValue.value("Hónap", s.key), on = s.id == selected
                // every month a mark, so a finger can pick an empty or late-only one too
                RectangleMark(x: x, width: .ratio(1))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                if averages {
                    if let p = s.point {
                        // a point, not a bar from 1: a month at exactly 1,00 is still seen
                        PointMark(x: x, y: .value("A hónap átlaga", p.value))
                            .foregroundStyle(p.color)
                            .symbolSize(on ? 110 : 70)
                            .opacity(on ? 1 : 0.65)
                            .accessibilityLabel(s.title)
                            .accessibilityValue(s.spoken)
                    }
                    if let a = s.line {
                        LineMark(x: x, y: .value("Átlag", a), series: .value("Sor", "vég"))
                            .foregroundStyle(.primary.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                        PointMark(x: x, y: .value("Átlag", a))
                            .symbol { Circle().strokeBorder(.primary, lineWidth: 1.5).background(Circle().fill(Color(.secondarySystemGroupedBackground))).frame(width: 7, height: 7) }
                            .accessibilityHidden(true)
                    }
                } else {
                    ForEach(Array(s.bars.enumerated()), id: \.offset) { _, b in
                        BarMark(x: x, y: .value("Darab", b.value), width: .ratio(0.55))
                            .foregroundStyle(b.color)
                            .opacity(on ? 1 : 0.6)
                            .accessibilityLabel("\(s.title), \(b.name)")
                            .accessibilityValue("\(Int(b.value))")
                    }
                    if s.marker {
                        PointMark(x: x, y: .value("Darab", 0.0))
                            .symbol { Circle().strokeBorder(.secondary, lineWidth: 1.5).frame(width: 8, height: 8) }
                            .accessibilityLabel(s.title)
                            .accessibilityValue(s.spoken)
                    }
                }
            }
        }
        .chartXScale(domain: slots.map(\.key))
        .chartYScale(domain: averages ? 0.75...5.25 : 0...Double(axis.top))
        .chartYAxis {
            if averages {
                AxisMarks(position: .trailing, values: large ? [1.0, 3, 5] : [1.0, 2, 3, 4, 5]) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.35))
                    AxisValueLabel()
                }
            } else {
                AxisMarks(position: .trailing, values: axis.ticks.map(Double.init)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.35))
                    AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0)))
                }
            }
        }
        .chartXAxis {
            // every month keeps its slot; a label only where it fits (decided here: a category axis shows them all)
            let capacity = StatsLogic.labelCapacity(width: plot.width, large: large)
            AxisMarks { v in
                AxisValueLabel {
                    if let k = v.as(String.self), let i = slots.firstIndex(where: { $0.key == k }), StatsLogic.labelled(i, count: slots.count, capacity: capacity) {
                        Text(StatsLogic.slotLabel(slots[i].range)).fontWeight(i == selected ? .semibold : .regular)
                    }
                }
            }
        }
        // a finger dragging across (leftwards: rightwards is iOS's swipe back), or a tap on a month
        .chartXSelection(value: $touching)
        .onChange(of: touching) { _, t in if let t, let i = slots.firstIndex(where: { $0.key == t }) { selected = i } }
        // Package 4: a light tick as a dragging finger crosses into another month (not on a tap or the arrows)
        .sensoryFeedback(.selection, trigger: touching) { (old: String?, new: String?) -> Bool in
            guard let old, let new else { return false }
            return old != new
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let frame = proxy.plotFrame.map { geo[$0] } ?? .zero
                Color.clear
                    .onChange(of: frame, initial: true) { _, f in plot = f }  // the labels that fit, and where a tap lands
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
            if let i = StatsLogic.slot(at: tap.location.x, in: plot.minX...plot.maxX, count: slots.count) { selected = i }
        })
        .accessibilityIdentifier("monthsChart")
    }
}

/// The picked month's title between previous and next: a tap, or VoiceOver's swipe up and down (#149).
private struct MonthHeader: View {
    let slots: [MonthSlot]
    @Binding var selected: Int

    var body: some View {
        let s = slots[selected]
        HStack {
            Button { selected -= 1 } label: { Image(systemName: "chevron.left") }
                .disabled(selected == 0)
                .accessibilityLabel("Előző hónap")
                .accessibilityIdentifier("previousMonth")
            Text(s.title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Kiválasztott hónap: \(s.title)")
                .accessibilityValue(s.spoken)
                .accessibilityAdjustableAction { d in
                    switch d {
                    case .increment: if selected < slots.count - 1 { selected += 1 }
                    case .decrement: if selected > 0 { selected -= 1 }
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("monthTitle")
            Button { selected += 1 } label: { Image(systemName: "chevron.right") }
                .disabled(selected == slots.count - 1)
                .accessibilityLabel("Következő hónap")
                .accessibilityIdentifier("nextMonth")
        }
        .buttonStyle(.borderless)
        .font(.headline)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // #151 the line from the row's edge, not the title's
    }
}

/// The key under a chart: in one line when it fits, else one per line.
private struct Legend: View {
    let items: [(name: String, icon: AnyView)]

    var body: some View {
        // one line each: if they don't fit side by side, one per line (never a word broken)
        let row = { (i: (name: String, icon: AnyView)) in HStack(spacing: 5) { i.icon; Text(i.name).lineLimit(1) }.fixedSize() }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { ForEach(items.indices, id: \.self) { row(items[$0]) } }
            VStack(alignment: .leading, spacing: 4) { ForEach(items.indices, id: \.self) { row(items[$0]) } }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

private func dot(_ c: Color) -> AnyView { AnyView(Circle().fill(c).frame(width: 8, height: 8)) }
private var ring: AnyView { AnyView(Circle().strokeBorder(.secondary, lineWidth: 1.5).frame(width: 8, height: 8)) }

// MARK: - Overview

struct StatsView: View {
    @Environment(AppStore.self) private var store
    @State private var period = StatsPeriod.months3

    var body: some View {
        let grades = store.visibleGrades
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let running = grades.overallRunning
        let change = StatsLogic.overallChange(grades, running: running, in: r)
        let rows = StatsLogic.subjectRows(grades, classAverages: store.data.classAverages, in: r)
        let top = StatsLogic.biggest(rows)
        let months = StatsLogic.months(grades, in: r, average: { StatsLogic.overall(running, atEndOf: $0) }, minBefore: StatsLogic.minOverallBefore)
        let classes = StatsLogic.classComparison(grades, classAverages: store.data.classAverages)

        List {
            PeriodSection(period: $period)
            Section {
                ChangeHeader(title: "Összesített átlag", value: StatsLogic.overall(running, atEndOf: r.last), range: r, change: change)
                PeriodChart(points: StatsLogic.chartPoints(running, r), empty: StatsLogic.emptyNote(grades, in: r))
            } footer: { HiddenNote() }

            Section("Átlagváltozás") {
                if let note = StatsLogic.changesNote(rows) {
                    Text(note).foregroundStyle(.secondary).accessibilityIdentifier("statsChangesNote")
                }
                ForEach(top.up) { ChangeRow(row: $0, label: "Legnagyobb javulás") }
                ForEach(top.down) { ChangeRow(row: $0, label: "Legnagyobb csökkenés") }
                NavigationLink("Összes tantárgy", value: StatsRoute.subjects(period)).accessibilityIdentifier("statsAllSubjects")
            }

            MonthsSection(months: months, scope: grades)

            if let e = StatsLogic.extremes(months) {
                Section {
                    LabeledContent("Legmagasabb havi átlag", value: Self.months(e.best))
                    LabeledContent("Legalacsonyabb havi átlag", value: Self.months(e.worst))
                } footer: { Text("A legalább 5 jegyes hónapok közül.") }
            }

            Section {
                if let classes {
                    NavigationLink(value: StatsRoute.classes) {
                        ValueRow(title: "Osztályátlaghoz képest",
                                 subtitle: classes.scope + (StatsLogic.classAveragesCurrent(store.data) ? "" : ", a korábban letöltött osztályátlaggal"),
                                 value: classes.difference.signedHu2)
                    }
                    .accessibilityIdentifier("statsClasses")
                }
                NavigationLink("Jegyek megoszlása", value: StatsRoute.distribution(period)).accessibilityIdentifier("statsDistribution")
            }
        }
        .navigationTitle("Statisztikák")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// "március · 4,52", ties together: "március, április · 4,52".
    static func months(_ ms: [StatsLogic.Month]) -> String {
        "\(ms.map(\.title).joined(separator: ", ")) · \(ms[0].own!.hu2)"
    }
}

private struct ChangeRow: View {
    let row: StatsLogic.SubjectRow
    let label: String

    var body: some View {
        NavigationLink(value: row.subject) {
            ValueRow(title: row.subject.name, subtitle: "\(label) · \(row.change.from!.hu("MMMd")) óta", value: row.change.delta!.signedHu2, prominent: true)
        }
        .accessibilityIdentifier("statsChangeRow")
    }
}

/// A period's months: grade counts or the averages; a month picked by finger, tap or VoiceOver, its figures below.
struct MonthsSection: View {
    let months: [StatsLogic.Month]
    /// The visible grades the months were counted from (what a month without counted grades had).
    let scope: [Grade]
    var subject: Subject?
    var title = "Havi összesítés"
    @State private var mode = 0
    @State private var picked: Date?
    @Environment(AppStore.self) private var store

    var body: some View {
        let slots = months.enumerated().map { i, m in
            MonthSlot(id: i, range: m.range,
                      bars: [5, 4, 3, 2, 1].compactMap { n in m.distribution[n] > 0 ? (Double(m.distribution[n]), Color.grade(n), gradeNames[n]) : nil },
                      point: m.own.map { ($0, Color.onGrade(store.rounding.grade($0))) }, line: m.average,
                      spoken: (m.grades.isEmpty ? (StatsLogic.emptyNote(scope, in: m.range, month: true) ?? "")
                        : "\(m.grades.count) jegy, a hónap átlaga \(m.own.map(\.hu2) ?? "–")")
                        + (m.average.map { ", \(subject == nil ? "összesített átlag" : "átlag") a végén \($0.hu2)" } ?? ""),
                      hasData: !m.grades.isEmpty)
        }
        let selected = Binding(get: { slotIndex(slots, picked) }, set: { picked = slots[$0].range.start })
        Section(title) {
            Picker("Nézet", selection: $mode) {
                Text("Jegyek száma").tag(0)
                Text("Átlag").tag(1)
            }
            .pickerStyle(.segmented)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .accessibilityIdentifier("monthsMode")
            if !slots.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    MonthSlotChart(slots: slots, averages: mode == 1, selected: selected).frame(height: 160)
                    if mode == 1 {
                        // #166 a neutral key: the points themselves keep their grades' colours
                        Legend(items: [("a hónap átlaga", dot(.secondary)), (subject == nil ? "összesített (hó vége)" : "átlag (hó vége)", ring)])
                    }
                }
                .padding(.vertical, 8)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                MonthHeader(slots: slots, selected: selected)
                MonthDetail(month: months[selected.wrappedValue], subject: subject, scope: scope)
            }
        }
    }
}

private struct MonthDetail: View {
    let month: StatsLogic.Month
    let subject: Subject?
    let scope: [Grade]

    var body: some View {
        let m = month, average = subject == nil ? "Összesített átlag" : "Átlag"
        if m.grades.isEmpty {
            Text(StatsLogic.emptyNote(scope, in: m.range, month: true) ?? "").foregroundStyle(.secondary).accessibilityIdentifier("monthEmpty")
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        } else {
            LabeledContent("A hónap jegyeinek átlaga", value: m.own.map(\.hu2) ?? "–")
        }
        // #148a the cumulative one is there even when the month's own average has nothing (a 0% grade can move it)
        if let a = m.average {
            LabeledContent(m.isWhole ? "\(average) a hónap végén" : "\(average) \(StatsLogic.until(m.range.last))", value: a.hu2)
                .accessibilityIdentifier("monthAverage")
        }
        if let c = m.change { LabeledContent("Változás a hónapban", value: c.signedHu2) }
        if !m.grades.isEmpty {
            NavigationLink(value: StatsRoute.grades(title: m.title.capitalizedFirst + (subject.map { " · \($0.name)" } ?? ""),
                                                    pick: .init(kind: .counted, range: m.range, subjectID: subject?.id))) {
                // #164 the bars in words
                ValueRow(title: "A hónap jegyei", subtitle: StatsLogic.breakdown(m.distribution), value: "\(m.grades.count)")
            }
            .accessibilityIdentifier("monthGrades")
        }
    }
}

// MARK: - Subjects

struct SubjectComparisonView: View {
    @State var period: StatsPeriod
    @State private var sort = StatsLogic.Sort.average
    @Environment(AppStore.self) private var store

    var body: some View {
        let grades = store.visibleGrades
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let rows = StatsLogic.subjectRows(grades, classAverages: store.data.classAverages, in: r)
        let (ranked, unranked) = StatsLogic.sorted(rows, by: sort)
        let directional = sort == .improvement || sort == .decline
        let scale = max(0.5, ranked.compactMap { $0.change.delta.map(abs) }.max() ?? 0), most = max(1, rows.map(\.count).max() ?? 1)
        let current = StatsLogic.classAveragesCurrent(store.data)

        List {
            Section {
                Picker("Rendezés", selection: $sort) {
                    ForEach(StatsLogic.Sort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("statsSort")
                // the averages are today's: no period to pick for them
                if sort != .average {
                    Picker("Időszak", selection: $period) {
                        ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("statsPeriod")
                }
            } footer: {
                switch sort {
                case .average:
                    Text(rows.contains { $0.classAverage != nil } ? "Jelenlegi átlagok. A vonal a \(StatsLogic.classAverageName(current: current))." : "Jelenlegi átlagok.")
                case .count: Text("\(r.text) jegyei.")
                case .improvement, .decline:
                    if let from = rows.lazy.compactMap(\.change.from).first { Text("Változás \(from.hu("MMMd")) óta.") }
                }
            }
            Section {
                if let note = StatsLogic.directionNote(rows, sort) {
                    Text(note).foregroundStyle(.secondary).accessibilityIdentifier("directionNote")
                }
                ForEach(ranked) { row in
                    NavigationLink(value: row.subject) { ComparisonRow(row: row, sort: sort, scale: scale, most: most, rounding: store.rounding, current: current) }
                        .accessibilityIdentifier("comparisonRow")
                }
            }
            if directional && !unranked.isEmpty {
                // one shared reason, the subjects behind a disclosure
                Section {
                    DisclosureGroup("Nem összevethető: \(unranked.count) tantárgy") {
                        ForEach(unranked) { row in NavigationLink(row.subject.name, value: row.subject) }
                    }
                    .accessibilityIdentifier("unranked")
                } footer: {
                    Text("Az összevetéshez az időszak előtt legalább 3, és benne legalább 1 súlyozott évközi jegy kell.")
                }
            }
        }
        .navigationTitle("Tantárgyak")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ComparisonRow: View {
    let row: StatsLogic.SubjectRow
    let sort: StatsLogic.Sort
    let scale: Double
    let most: Int
    let rounding: Rounding
    /// Whether the class averages are this sync's (#146a).
    let current: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(row.subject.name).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                bar.frame(width: typeSize.isAccessibilitySize ? nil : 96, height: 8).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil)
                Text(value).font(.body.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 46, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.subject.name)
        .accessibilityValue(value + (sort == .average ? row.classAverage.map { ", \(StatsLogic.classAverageName(current: current)) \($0.hu2)" } ?? "" : ""))
    }

    private var value: String {
        switch sort {
        case .average: row.average.hu2
        case .count: "\(row.count)"
        case .improvement, .decline: row.change.delta.map(\.signedHu2) ?? "–"
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                switch sort {
                case .average:
                    Capsule().fill(Color.grade(rounding.grade(row.average))).frame(width: w * min(1, max(0, (row.average - 1) / 4)))
                    if let c = row.classAverage {
                        Rectangle().fill(.primary.opacity(0.6)).frame(width: 2, height: 14).offset(x: w * min(1, max(0, (c - 1) / 4)) - 1)
                    }
                case .count:
                    Capsule().fill(.secondary).frame(width: w * Double(row.count) / Double(most))
                case .improvement, .decline:
                    let d = row.change.delta ?? 0, f = w / 2 * min(1, abs(d) / scale)
                    Rectangle().fill(.secondary.opacity(0.6)).frame(width: 1, height: 14).offset(x: w / 2)
                    Capsule().fill(.secondary).frame(width: f).offset(x: d >= 0 ? w / 2 : w / 2 - f)
                }
            }
        }
    }
}

struct ClassComparisonView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let current = StatsLogic.classAveragesCurrent(store.data)
        List {
            if let c = StatsLogic.classComparison(store.visibleGrades, classAverages: store.data.classAverages) {
                Section {
                    LabeledContent("Átlagod ezekből", value: c.mine.hu2)
                    LabeledContent(StatsLogic.classAverageName(current: current).capitalizedFirst, value: c.theirs.hu2)
                    LabeledContent("Különbség", value: c.difference.signedHu2).accessibilityIdentifier("classDifference")
                } footer: {
                    // #161 one set of subjects for both: yours and the class's average in each
                    Text(c.rows.count < c.subjects ? "\(c.scope), amelyeknek van osztályátlaga. Az összesített átlagod minden tantárgyadból számol."
                         : "\(c.scope).")
                }
                Section {
                    ForEach(c.rows, id: \.subject.id) { r in
                        NavigationLink(value: r.subject) {
                            ValueRow(title: r.subject.name, subtitle: "\(r.mine.hu2) · osztály \(r.theirs.hu2)", value: (r.mine - r.theirs).signedHu2, prominent: true)
                        }
                        .accessibilityIdentifier("classRow")
                    }
                } header: { Text("Tantárgyanként") } footer: {
                    Text(current ? "Az osztályátlag a legutóbbi frissítés szerinti érték; korábbi értékei nem ismertek." : StatsLogic.classAveragesNote)
                        .accessibilityIdentifier("classNote")
                }
            }
        }
        .navigationTitle("Osztályátlaghoz képest")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Subject page: the compact section between the chart and "Mi lenne, ha…".
struct SubjectStatsSection: View {
    let subject: Subject
    let grades: [Grade]
    @Environment(AppStore.self) private var store

    var body: some View {
        let r = StatsLogic.range(.months3, lastDay: store.statsLastDay)
        let change = StatsLogic.subjectChange(grades, all: store.visibleGrades, in: r)
        Section {
            ValueRow(title: "Változás",
                     subtitle: change.from.map { "az elmúlt 3 hónapban · \($0.hu("MMMd")) óta" } ?? "az elmúlt 3 hónapban · \(change.reason ?? "")",
                     value: change.delta.map(\.signedHu2) ?? "–", prominent: change.delta != nil)
                .accessibilityIdentifier("subjectChange")
            if let c = store.data.classAverages?[subject.id], let a = grades.average {
                ValueRow(title: "Osztályátlaghoz képest",
                         subtitle: "\(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(store.data))): \(c.hu2)",
                         value: (a - c).signedHu2)
                    .accessibilityIdentifier("subjectClass")
            }
            if let next = StatsLogic.nextGrade(grades, rounding: store.rounding) {
                // #168 the target itself; a distance only where the shown average would hide it
                ValueRow(title: next.title, subtitle: next.justBelow ? "Az átlagod még épp a határ alatt van." : nil, value: next.threshold.hu2, prominent: true)
                    .accessibilityIdentifier("subjectNextGrade")
            }
            NavigationLink("Részletek", value: StatsRoute.subject(subject)).accessibilityIdentifier("subjectStatsDetails")
        } header: {
            Text("Statisztika")
        } footer: { HiddenNote(subject: subject) }
    }
}

struct SubjectStatsView: View {
    let subject: Subject
    @State private var period = StatsPeriod.months3
    @Environment(AppStore.self) private var store

    var body: some View {
        let all = store.visibleGrades, grades = all.filter { $0.subject.id == subject.id }
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let average = { (day: Date) in grades.filter { $0.date < day.adding(days: 1).startOfDay }.average }
        List {
            PeriodSection(period: $period)
            Section {
                ChangeHeader(title: "Átlag", value: average(r.last), range: r, change: StatsLogic.subjectChange(grades, all: all, in: r))
                PeriodChart(points: StatsLogic.chartPoints(grades.runningAverage, r), empty: StatsLogic.emptyNote(grades, in: r))
            } footer: { HiddenNote(subject: subject) }
            MonthsSection(months: StatsLogic.months(grades, in: r, average: average, minBefore: StatsLogic.minSubjectBefore), scope: grades,
                          subject: subject, title: "Havi bontás")
            DistributionSections(grades: grades, range: r, subject: subject)
        }
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Distribution

struct DistributionView: View {
    @State var period: StatsPeriod
    @Environment(AppStore.self) private var store

    var body: some View {
        List {
            PeriodSection(period: $period)
            DistributionSections(grades: store.visibleGrades, range: StatsLogic.range(period, lastDay: store.statsLastDay))
        }
        .navigationTitle("Jegyek megoszlása")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 1–5 and weights in `range`, each row opening exactly its grades.
private struct DistributionSections: View {
    let grades: [Grade]
    let range: DayRange
    var subject: Subject?

    var body: some View {
        let counted = StatsLogic.eligible(grades, in: range), d = StatsLogic.distribution(counted)
        let weights = StatsLogic.weights(counted), other = StatsLogic.notCounted(grades, in: range)
        let most = max(1, d.max() ?? 1), heaviest = max(1, weights.map(\.count).max() ?? 1)
        let suffix = subject.map { " · \($0.name)" } ?? ""
        let pick = { (k: StatsLogic.GradePick.Kind) in StatsLogic.GradePick(kind: k, range: range, subjectID: subject?.id) }
        Section {
            if let note = StatsLogic.emptyNote(grades, in: range) {
                Text(note).foregroundStyle(.secondary).accessibilityIdentifier("distributionEmpty")
            }
            ForEach([5, 4, 3, 2, 1].filter { d[$0] > 0 }, id: \.self) { n in
                NavigationLink(value: StatsRoute.grades(title: "\(gradeNames[n]) jegyek" + suffix, pick: pick(.grade(n)))) {
                    CountRow(label: { GradeBadge(text: "\(n)", grade: n, size: 30) }, count: d[n], of: most, color: Color.grade(n))
                }
                .accessibilityLabel("\(gradeNames[n]): \(d[n])")
                .accessibilityIdentifier("distributionRow")
            }
        } header: { Text("Jegyek megoszlása") } footer: { Text("\(range.text) · \(counted.count) súlyozott évközi jegy") }  // #160a the statistics' own scope
        if !weights.isEmpty || !other.isEmpty {
            Section("Súlyozás") {
                ForEach(weights, id: \.weight) { w in
                    NavigationLink(value: StatsRoute.grades(title: "\(w.weight)%-os jegyek" + suffix, pick: pick(.weight(w.weight)))) {
                        CountRow(label: { Text("\(w.weight)%").monospacedDigit().frame(minWidth: 48, alignment: .leading) }, count: w.count, of: heaviest, color: .secondary)
                    }
                    .accessibilityLabel("\(w.weight)%: \(w.count)")
                }
                if !other.isEmpty {
                    NavigationLink(value: StatsRoute.grades(title: "Súlyozott átlagba nem számít" + suffix, pick: pick(.notCounted))) {
                        LabeledContent("Súlyozott átlagba nem számít", value: "\(other.count)")
                    }
                    .accessibilityIdentifier("notCountedRow")
                }
            }
        }
    }
}

private struct CountRow<L: View>: View {
    @ViewBuilder let label: L
    let count: Int, of: Int
    let color: Color

    var body: some View {
        HStack(spacing: 12) {
            label
            GeometryReader { geo in
                Capsule().fill(color).frame(width: max(4, geo.size.width * Double(count) / Double(of)))
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 8)
            Text("\(count)").monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 32, alignment: .trailing)
        }
    }
}

/// The grades behind a count, as the data is now (#147).
struct StatsGradeList: View {
    let title: String
    let pick: StatsLogic.GradePick
    @Environment(AppStore.self) private var store

    var body: some View {
        let grades = GradesLogic.newestFirst(StatsLogic.grades(store.visibleGrades, pick))
        List {
            ForEach(grades) { g in NavigationLink(value: g) { GradeRow(grade: g) }.accessibilityIdentifier("statsGradeRow") }
        }
        .overlay { if grades.isEmpty { ContentUnavailableView("Nincs ilyen jegy", systemImage: "star") } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Absences

struct AbsenceStatsView: View {
    @State private var period = StatsPeriod.year
    @Environment(AppStore.self) private var store

    var body: some View {
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let subjects = StatsLogic.absenceSubjects(store.data.absences, in: r)
        List {
            PeriodSection(period: $period)
            if let note = StatsLogic.absencesNote(store.data) {
                Section {
                    Label(note, systemImage: "exclamationmark.triangle").foregroundStyle(Color.pending).font(.footnote)
                        .accessibilityIdentifier("absencesStale")
                }
            }
            AbsenceMonthsSection(months: StatsLogic.absenceMonths(store.data.absences, in: r))
            Section("Tantárgyanként") {
                if subjects.isEmpty { Text("Ebben az időszakban nincs hiányzás.").foregroundStyle(.secondary) }
                ForEach(subjects, id: \.subject.id) { s in
                    let missed = s.stats.justified + s.stats.unjustified + s.stats.pending
                    NavigationLink(value: StatsRoute.absenceList(title: s.subject.name, pick: .init(kind: .all, range: r, subjectID: s.subject.id))) {
                        ValueRow(title: s.subject.name, value: [missed > 0 ? "\(missed) óra" : nil, s.stats.lateLine].compactMap { $0 }.joined(separator: " · "))
                    }
                    .accessibilityIdentifier("absenceSubjectRow")
                }
            }
        }
        .navigationTitle("Hiányzások statisztikája")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Missed lessons by month and state; lateness apart (#143): each row opens exactly its own entries.
private struct AbsenceMonthsSection: View {
    let months: [StatsLogic.AbsenceMonth]
    @State private var picked: Date?
    private let states: [Absence.State] = [.excused, .unexcused, .pending]

    var body: some View {
        let slots = months.enumerated().map { i, m in
            MonthSlot(id: i, range: m.range,
                      bars: states.compactMap { k in m.stats.count(k) > 0 ? (Double(m.stats.count(k)), k.color, k.name) : nil },
                      marker: m.missed == 0 && m.stats.lates > 0,
                      spoken: m.items.isEmpty ? "nincs hiányzás"
                        : (states.compactMap { k in m.stats.count(k) > 0 ? "\(k.name) \(m.stats.count(k)) óra" : nil }
                           + (m.stats.lates > 0 ? ["késés \(m.stats.lates) alkalom, \(m.stats.lateLength)"] : [])).joined(separator: ", "),
                      hasData: !m.items.isEmpty)
        }
        let selected = Binding(get: { slotIndex(slots, picked) }, set: { picked = slots[$0].range.start })
        Section {
            if !slots.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    MonthSlotChart(slots: slots, averages: false, selected: selected).frame(height: 150)
                    Legend(items: states.map { ($0.name, dot($0.color)) } + (slots.contains(where: \.marker) ? [("csak késés", ring)] : []))
                }
                .padding(.vertical, 8)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                MonthHeader(slots: slots, selected: selected)
                let m = months[selected.wrappedValue], title = slots[selected.wrappedValue].title
                if m.items.isEmpty {
                    Text("Ebben a hónapban nincs hiányzás.").foregroundStyle(.secondary)
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                }
                ForEach(states, id: \.self) { k in
                    if m.stats.count(k) > 0 {
                        NavigationLink(value: StatsRoute.absenceList(title: "\(title) · \(k.name)", pick: .init(kind: .missed(k), range: m.range))) {
                            LabeledContent {
                                Text("\(m.stats.count(k)) óra")
                            } label: {
                                Label { Text(k.name) } icon: { Circle().fill(k.color).frame(width: 9, height: 9) }
                            }
                        }
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // #152 from the dot, like the others
                        .accessibilityIdentifier("absenceStateRow")
                    }
                }
                if m.stats.lates > 0 {
                    NavigationLink(value: StatsRoute.absenceList(title: "\(title) · Késés", pick: .init(kind: .late, range: m.range))) {
                        LabeledContent("Késés", value: "\(m.stats.lates) alkalom · \(m.stats.lateLength)")
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    .accessibilityIdentifier("lateRow")
                }
            }
        } header: {
            Text("Mulasztott órák havonta")
        } footer: {
            Text("A késések percben, a mulasztott óráktól külön.")
        }
    }
}

/// The absences behind a count, as the data is now (#147).
struct AbsenceList: View {
    let title: String
    let pick: StatsLogic.AbsencePick
    @Environment(AppStore.self) private var store

    var body: some View {
        let items = StatsLogic.absences(store.data.absences, pick).sorted { ($0.date, $1.lessonNumber ?? 0) > ($1.date, $0.lessonNumber ?? 0) }
        List {
            ForEach(items) { a in NavigationLink(value: a) { AbsenceRow(absence: a, showsDate: true) }.accessibilityIdentifier("statsAbsenceRow") }
        }
        .overlay { if items.isEmpty { ContentUnavailableView("Nincs ilyen hiányzás", systemImage: "checkmark.seal") } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension Absence.State {
    var name: String {
        switch self {
        case .excused: "Igazolt"
        case .unexcused: "Igazolatlan"
        case .pending: "Igazolandó"
        }
    }
    var color: Color {
        switch self {
        case .excused: .justified
        case .unexcused: .unjustified
        case .pending: .pending
        }
    }
}

private extension AbsenceStats {
    /// "5 perc", "legalább 5 perc", "ismeretlen időtartam" (#170)
    var lateLength: String { Self.minutes(lateMinutes, unknown: unknownLates, of: lates) }

    /// Missed lessons in one state.
    func count(_ s: Absence.State) -> Int {
        switch s {
        case .excused: justified
        case .unexcused: unjustified
        case .pending: pending
        }
    }
}
