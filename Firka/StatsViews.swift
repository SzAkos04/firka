import SwiftUI
import Charts

// Jegyek's chart button opens the overview; the details are pushed in the same stack. Every number
// comes from StatsLogic over `store.visibleGrades`; a chart's finger selection is its own view's state, so dragging
// redraws the chart, not the statistics.

enum StatsRoute: Hashable {
    case overview
    case subjects(StatsPeriod)
    case distribution(StatsPeriod)
    case classes
    case subject(Subject)
    /// The grades behind a count: a rule, so the list follows corrections, deletions and new grades.
    case grades(title: String, pick: StatsLogic.GradePick)
    case absences
    case absenceList(title: String, pick: StatsLogic.AbsencePick)
}

extension AppStore {
    /// The last day the statistics cover: the last sync's (never past what's downloaded).
    var statsLastDay: Date { (data.updated ?? Date()).startOfDay }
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

private struct PeriodPicker: View {
    @Binding var period: StatsPeriod

    var body: some View {
        Picker("Időszak", selection: $period) {
            ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
        }
    }
}

/// The period picker, with "Utoljára frissítve" above it when the data is from an earlier day.
private struct PeriodSection: View {
    @Binding var period: StatsPeriod
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            PeriodPicker(period: $period)
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: theme.style.edge, bottom: 0, trailing: theme.style.edge))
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

/// The badge and what it is; the period is picked above it, its change has a section of its own.
private struct AverageHeader: View {
    let title: String
    let value: Double?

    var body: some View {
        AverageSummary(value: value, title: title, note: nil, size: 48)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("statsHeader")
    }
}

/// How the average moved, since when (once), or why that can't be said: never a made-up date or a zero for a change.
private struct ChangeRow: View {
    let title: String
    let change: StatsLogic.Change

    var body: some View {
        let words = StatsLogic.changeWords(change)
        ValueRow(title: title, subtitle: words.note, value: words.value)
            .accessibilityIdentifier("statsChange")
    }
}

/// A period's average chart (Jegyek's chart, its points fixed to the period); no class line: there's no past one.
private struct PeriodChart: View {
    let points: [(date: Date, value: Double)]
    /// Why there are none.
    var empty: String?

    var body: some View {
        if points.isEmpty {
            Text(empty ?? "Ebben az időszakban nincs értékelés.").font(.caption).foregroundStyle(.second)
        } else {
            AverageChart(points: points)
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

/// A title (wrapping as it needs) with a subtitle, and a value that keeps its place on the right, in the row's middle as
/// iOS's own and the chevron; stacked at the largest text sizes.
struct ValueRow: View {
    let title: String
    var subtitle: String?
    let value: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.second).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value { Text(value).themeFont(theme.style.value, .bold, as: .body).monospacedDigit().foregroundStyle(Color.primary).fixedSize() }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Months

/// One month of a monthly chart: an equal slot whatever part of the month the period covers.
struct MonthSlot: Identifiable {
    /// Its place among the slots.
    var id: Int
    var range: DayRange
    /// Stacked from the bottom.
    var bars: [(value: Double, color: Color, name: String)] = []
    /// The month's own average, in its grade's colour.
    var average: (value: Double, color: Color)?
    /// Lateness and no missed lesson: a ring on the axis, so the month isn't blank.
    var marker = false
    /// What VoiceOver says about the month.
    var spoken: String
    var hasData: Bool
    /// The chart's category: the month's name, which VoiceOver reads for a month of several bars, never its index.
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme

    var body: some View {
        let large = typeSize.isAccessibilitySize, second = theme.style.second
        let everyValue = StatsLogic.everyValueFits(width: plot.width, count: slots.count, value: "4,40".width(.caption2, min(typeSize, .accessibility1)))
        let axis = StatsLogic.countAxis(max: Int(slots.map { $0.bars.reduce(0) { $0 + $1.value } }.max() ?? 0))
        Chart {
            if slots.indices.contains(selected) {
                // the picked month: a soft band behind it, the others stay readable
                RectangleMark(x: .value("Hónap", slots[selected].title), width: .ratio(0.92))
                    .foregroundStyle(.primary.opacity(0.07))
                    .cornerRadius(6)
            }
            ForEach(slots) { s in
                let x = PlottableValue.value("Hónap", s.title), on = s.id == selected
                // every month a mark, so a finger can pick an empty or late-only one too
                RectangleMark(x: x, width: .ratio(1))
                    .foregroundStyle(.clear)
                    .accessibilityHidden(true)
                if averages {
                    // one bar from the axis' foot, so a month at exactly 1,00 is one too; none without eligible grades
                    if let a = s.average {
                        BarMark(x: x, y: .value("Havi átlag", a.value), width: .ratio(0.6))
                            .foregroundStyle(a.color)
                            .cornerRadius(4)
                            .opacity(on ? 1 : 0.6)
                            .annotation(position: .top, spacing: 3, overflowResolution: .init(x: .fit, y: .disabled)) {
                                if on || everyValue {
                                    Text(a.value.hu2).font(.caption2.weight(on ? .semibold : .regular).monospacedDigit())
                                        .foregroundStyle(on ? .primary : second).fixedSize()
                                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                                }
                            }
                            .accessibilityLabel(s.title)
                            .accessibilityValue(s.spoken)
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
        .chartXScale(domain: slots.map(\.title))
        .chartYScale(domain: averages ? 0...5.8 : 0...Double(axis.top))  // the averages' room for a 5,00's number
        .chartYAxis {
            if averages {
                AxisMarks(position: .trailing, values: large ? [1.0, 3, 5] : [1.0, 2, 3, 4, 5]) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.35))
                    AxisValueLabel().foregroundStyle(second)
                }
            } else {
                AxisMarks(position: .trailing, values: axis.ticks.map(Double.init)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(.secondary.opacity(0.35))
                    AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))).foregroundStyle(second)
                }
            }
        }
        .chartXAxis {
            // every month keeps its slot; a label only where it fits (decided here: a category axis shows them all)
            let capacity = StatsLogic.labelCapacity(width: plot.width, large: large)
            AxisMarks { v in
                AxisValueLabel {
                    if let k = v.as(String.self), let i = slots.firstIndex(where: { $0.title == k }), StatsLogic.labelled(i, count: slots.count, capacity: capacity) {
                        Text(StatsLogic.slotLabel(slots[i].range)).fontWeight(i == selected ? .semibold : .regular).foregroundStyle(second)
                    }
                }
            }
        }
        // a finger dragging across (leftwards: rightwards is iOS's swipe back), or a tap on a month
        .chartXSelection(value: $touching)
        .onChange(of: touching) { _, t in if let t, let i = slots.firstIndex(where: { $0.title == t }) { selected = i } }
        // a light tick as a dragging finger crosses into another month (not on a tap or the arrows)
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
        .id(scheme)  // as the averages' chart: its axis keeps the colours of the appearance it was made in
        .accessibilityIdentifier("monthsChart")
    }
}

/// The picked month's title between previous and next: a tap, or VoiceOver's swipe up and down.
private struct MonthHeader: View {
    let slots: [MonthSlot]
    @Binding var selected: Int

    var body: some View {
        let s = slots[selected]
        HStack {
            Button { selected = max(selected - 1, 0) } label: { Image(systemName: "chevron.left") }
                .disabled(selected == 0)
                .accessibilityLabel("Előző hónap")
                .accessibilityIdentifier("previousMonth")
            VStack(spacing: 2) {
                Text(StatsLogic.monthName(s.range)).font(.headline).lineLimit(1).minimumScaleFactor(0.6)
                if let part = StatsLogic.monthPart(s.range) { Text(part).font(.subheadline).foregroundStyle(.second) }  // only part of it
            }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Kiválasztott hónap: " + [StatsLogic.monthName(s.range), StatsLogic.monthPart(s.range)].compactMap { $0 }.joined(separator: ", "))
                .accessibilityValue(s.spoken)
                .accessibilityAdjustableAction { d in
                    switch d {
                    case .increment: if selected < slots.count - 1 { selected += 1 }
                    case .decrement: if selected > 0 { selected -= 1 }
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("monthTitle")
            Button { selected = min(selected + 1, slots.count - 1) } label: { Image(systemName: "chevron.right") }
                .disabled(selected == slots.count - 1)
                .accessibilityLabel("Következő hónap")
                .accessibilityIdentifier("nextMonth")
        }
        .buttonStyle(.borderless)
        .font(.headline)
        .background { ListPlace(month: selected) }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // the line from the row's edge, not the title's
    }
}

/// Holds the list where it is as another month brings other rows. Near its end iOS's list guesses its rows' heights anew
/// then, takes itself for shorter than it is and moves up by hundreds of points: the arrows jumped away from the finger.
private struct ListPlace: UIViewRepresentable {
    let month: Int

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        guard let list = sequence(first: view, next: \.superview).lazy.compactMap({ $0 as? UIScrollView }).first else { return }
        let y = list.contentOffset.y
        Task {
            list.layoutIfNeeded()
            let place = min(y, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
            if list.contentOffset.y < place, !list.isTracking { list.contentOffset.y = place }
        }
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
        .foregroundStyle(.second)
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
        let page = store.gradesPage, grades = page.grades, running = page.running
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let change = StatsLogic.overallChange(grades, running: running, in: r)
        let months = StatsLogic.months(grades, in: r, average: { StatsLogic.overall(running, atEndOf: $0) }, minBefore: StatsLogic.minOverallBefore)
        let classes = page.classes

        ThemeList {
            PeriodSection(period: $period)
            StaleRow(note: store.gradesNote, id: "gradeStatsStale")
            Section {
                AverageHeader(title: "Összesített átlag", value: StatsLogic.overall(running, atEndOf: r.last))
                PeriodChart(points: StatsLogic.chartPoints(running, r), empty: StatsLogic.emptyNote(grades, in: r))
            } footer: { Note { HiddenNote() } }

            Section("Átlagváltozás") {
                ChangeRow(title: "Összesített átlag", change: change)
                NavigationLink("Tantárgyanként", value: StatsRoute.subjects(period)).accessibilityIdentifier("statsAllSubjects")
            }

            MonthsSection(months: months, scope: grades)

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
            } header: { GroupGap() }
        }
        .navigationTitle("Statisztikák")
        .navigationBarTitleDisplayMode(.inline)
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
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The largest text's month names and axis numbers take room from the bars: they get it on top.
    private var chartHeight: CGFloat { typeSize.isAccessibilitySize ? 250 : 160 }

    var body: some View {
        let slots = months.enumerated().map { i, m in
            MonthSlot(id: i, range: m.range,
                      bars: [5, 4, 3, 2, 1].compactMap { n in m.distribution[n] > 0 ? (Double(m.distribution[n]), Color.grade(n), gradeNames[n]) : nil },
                      average: m.own.map { ($0, Color.grade(store.rounding.grade($0))) },
                      spoken: (m.grades.isEmpty ? (StatsLogic.emptyNote(scope, in: m.range, month: true) ?? "")
                        : "\(m.grades.count) jegy, a hónap átlaga \(m.own.map(\.hu2) ?? "–")")
                        + (m.average.map { ", \(subject == nil ? "összesített átlag" : "tantárgyi átlag") a végén \($0.hu2)" } ?? ""),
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
                MonthSlotChart(slots: slots, averages: mode == 1, selected: selected).frame(height: chartHeight)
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
        // the month's own average, and the one of everything up to its end (spoken: until when)
        let m = month, average = subject == nil ? "Összesített átlag" : "Tantárgyi átlag"
        if m.grades.isEmpty {
            Text(StatsLogic.emptyNote(scope, in: m.range, month: true) ?? "").foregroundStyle(.second).accessibilityIdentifier("monthEmpty")
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        } else {
            LabeledContent("Havi átlag", value: m.own.map(\.hu2) ?? "–")
        }
        // the cumulative one is there even when the month's own average has nothing (a 0% grade can move it)
        if let a = m.average {
            LabeledContent(average, value: a.hu2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(average) \(m.isWhole ? "a hónap végén" : m.range.last.until(month: "MMM")): \(a.hu2)")
                .accessibilityIdentifier("monthAverage")
        }
        if let c = m.change { LabeledContent("\(average) változása", value: c.signedHu2) }
        if !m.grades.isEmpty {
            NavigationLink(value: StatsRoute.grades(title: m.title.capitalizedFirst + (subject.map { " · \($0.name)" } ?? ""),
                                                    pick: .init(kind: .counted, range: m.range, subjectID: subject?.id))) {
                // the bars in words
                ValueRow(title: "Jegyek száma", subtitle: StatsLogic.breakdown(m.distribution), value: "\(m.grades.count)")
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

        ThemeList {
            StaleRow(note: store.gradesNote, id: "gradeStatsStale")
            Section {
                Picker("Rendezés", selection: $sort) {
                    ForEach(StatsLogic.Sort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .wholeSegments()
                .accessibilityIdentifier("statsSort")
                // the averages are today's: no period to pick for them
                if sort != .average {
                    PeriodPicker(period: $period)
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("statsPeriod")
                }
            } footer: { Note {
                switch sort {
                case .average:
                    Text(rows.contains { $0.classAverage != nil } ? "Jelenlegi átlagok. A vonal a \(StatsLogic.classAverageName(current: current))." : "Jelenlegi átlagok.")
                case .count: Text("\(r.text) jegyei.")
                case .improvement, .decline:
                    if let from = rows.lazy.compactMap(\.change.from).first { Text("Változás \(from.hu("MMMd")) óta.") }
                }
            } }
            Section {
                if let note = StatsLogic.directionNote(rows, sort) {
                    Text(note).foregroundStyle(.second).accessibilityIdentifier("directionNote")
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
                } footer: { Note {
                    Text("Az összevetéshez az időszak előtt legalább 3, és benne legalább 1 súlyozott évközi jegy kell.")
                } }
            }
        }
        .halfTitle("Tantárgyak")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ComparisonRow: View {
    let row: StatsLogic.SubjectRow
    let sort: StatsLogic.Sort
    let scale: Double
    let most: Int
    let rounding: Rounding
    /// Whether the class averages are this sync's.
    let current: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.half) private var half

    var body: some View {
        // under the name where beside it there is no room for a whole word
        let under = typeSize.isAccessibilitySize || half?.narrow == true
        let layout = under ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(row.subject.name).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                bar.frame(width: under ? nil : 96, height: 8).frame(maxWidth: under ? .infinity : nil)
                Text(value).font(.body.monospacedDigit()).foregroundStyle(.second).frame(minWidth: 46, alignment: .trailing)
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
                case .count:
                    Capsule().fill(.secondary).frame(width: w * Double(row.count) / Double(most))
                case .improvement, .decline:
                    let d = row.change.delta ?? 0, f = w / 2 * min(1, abs(d) / scale)
                    Capsule().fill(.secondary).frame(width: f).offset(x: d >= 0 ? w / 2 : w / 2 - f)
                }
            }
            // the marks reach past the bar without making it as high as they are
            .overlay(alignment: .leading) {
                switch sort {
                case .average:
                    if let c = row.classAverage {
                        Rectangle().fill(.primary.opacity(0.6)).frame(width: 2, height: 14).offset(x: w * min(1, max(0, (c - 1) / 4)) - 1)
                    }
                case .count: EmptyView()
                case .improvement, .decline: Rectangle().fill(.secondary.opacity(0.6)).frame(width: 1, height: 14).offset(x: w / 2)
                }
            }
        }
    }
}

struct ClassComparisonView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let current = StatsLogic.classAveragesCurrent(store.data)
        ThemeList {
            if let c = store.gradesPage.classes {
                Section {
                    LabeledContent("Átlagod ezekből", value: c.mine.hu2)
                    LabeledContent(StatsLogic.classAverageName(current: current).capitalizedFirst, value: c.theirs.hu2)
                    LabeledContent("Különbség", value: c.difference.signedHu2).accessibilityIdentifier("classDifference")
                } footer: { Note {
                    // one set of subjects for both: yours and the class's average in each
                    Text(c.rows.count < c.subjects ? "\(c.scope), amelyeknek van osztályátlaga. Az összesített átlagod minden tantárgyadból számol."
                         : "\(c.scope).")
                } }
                Section {
                    ForEach(c.rows, id: \.subject.id) { r in
                        NavigationLink(value: r.subject) {
                            ValueRow(title: r.subject.name, subtitle: "\(r.mine.hu2) · osztály \(r.theirs.hu2)", value: StatsLogic.shownDifference(r.mine, r.theirs).signedHu2)
                        }
                        .accessibilityIdentifier("classRow")
                    }
                } header: { SectionTitle("Tantárgyanként") } footer: { Note {
                    Text(current ? "Az osztályátlag a legutóbbi frissítés szerinti érték; korábbi értékei nem ismertek." : StatsLogic.classAveragesNote)
                        .accessibilityIdentifier("classNote")
                } }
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
            StaleRow(note: store.gradesNote, id: "gradeStatsStale")
            ValueRow(title: "Változás",
                     subtitle: StatsLogic.subjectChangeNote(change, in: r),
                     value: change.delta.map(\.signedHu2) ?? "–")
                .accessibilityIdentifier("subjectChange")
            if let c = store.data.classAverages?[subject.id], let a = grades.average {
                // the class average itself is in the page's summary; an earlier sync's is said here too
                ValueRow(title: "Osztályátlaghoz képest",
                         subtitle: StatsLogic.classAveragesCurrent(store.data) ? nil : "a korábban letöltött osztályátlaggal számolva",
                         value: StatsLogic.shownDifference(a, c).signedHu2)
                    .accessibilityIdentifier("subjectClass")
            }
            if let next = StatsLogic.nextGrade(grades, rounding: store.rounding) {
                // the target itself; a distance only where the shown average would hide it
                ValueRow(title: next.title, subtitle: next.justBelow ? "Az átlagod még épp a határ alatt van." : nil, value: next.threshold.hu2)
                    .accessibilityIdentifier("subjectNextGrade")
            }
            NavigationLink("Részletek", value: StatsRoute.subject(subject)).accessibilityIdentifier("subjectStatsDetails")
        } header: {
            SectionTitle("Statisztika")
        } footer: { Note { HiddenNote(subject: subject) } }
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
        ThemeList {
            PeriodSection(period: $period)
            StaleRow(note: store.gradesNote, id: "gradeStatsStale")
            Section {
                AverageHeader(title: "Tantárgyi átlag", value: average(r.last))
                PeriodChart(points: StatsLogic.chartPoints(grades.runningAverage, r), empty: StatsLogic.emptyNote(grades, in: r))
            } footer: { Note { HiddenNote(subject: subject) } }
            Section("Átlagváltozás") { ChangeRow(title: "Tantárgyi átlag", change: StatsLogic.subjectChange(grades, all: all, in: r)) }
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
        ThemeList {
            PeriodSection(period: $period)
            StaleRow(note: store.gradesNote, id: "gradeStatsStale")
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
                Text(note).foregroundStyle(.second).accessibilityIdentifier("distributionEmpty")
            }
            ForEach([5, 4, 3, 2, 1].filter { d[$0] > 0 }, id: \.self) { n in
                NavigationLink(value: StatsRoute.grades(title: "\(gradeNames[n]) jegyek" + suffix, pick: pick(.grade(n)))) {
                    CountRow(label: { GradeBadge(text: "\(n)", grade: n, size: 30) }, count: d[n], of: most, color: Color.grade(n))
                }
                .accessibilityLabel("\(gradeNames[n]): \(d[n])")
                .accessibilityIdentifier("distributionRow")
            }
        } header: { SectionTitle("Jegyek megoszlása") } footer: { Note { Text("\(range.text) · \(counted.count) súlyozott évközi jegy") } }  // the statistics' own scope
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
            Text("\(count)").monospacedDigit().foregroundStyle(.second).frame(minWidth: 32, alignment: .trailing)
        }
    }
}

/// The grades behind a count, as the data is now.
struct StatsGradeList: View {
    let title: String
    let pick: StatsLogic.GradePick
    @Environment(AppStore.self) private var store

    var body: some View {
        let grades = GradesLogic.newestFirst(StatsLogic.grades(store.visibleGrades, pick))
        ThemeList {
            ForEach(grades) { g in NavigationLink(value: g) { GradeRow(grade: g) }.plainRowLink().accessibilityIdentifier("statsGradeRow") }
        }
        .overlay { if grades.isEmpty { ContentUnavailableView("Nincs ilyen jegy", systemImage: "star") } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Absences

/// A subject's missed lessons in the period, its lateness under the name: beside it, it left the name a few letters.
struct AbsenceSubjectRow: View {
    let name: String
    let stats: AbsenceStats

    var body: some View {
        ValueRow(title: name, subtitle: stats.lateLine, value: stats.missed > 0 ? "\(stats.missed) óra" : nil)
    }
}

struct AbsenceStatsView: View {
    @State private var period = StatsPeriod.year
    @Environment(AppStore.self) private var store

    var body: some View {
        let r = StatsLogic.range(period, lastDay: store.statsLastDay)
        let subjects = StatsLogic.absenceSubjects(store.data.absences, in: r)
        ThemeList {
            PeriodSection(period: $period)
            StaleRow(note: store.staleNote("absences", isEmpty: store.data.absences.isEmpty), id: "absencesStale")
            AbsenceMonthsSection(months: StatsLogic.absenceMonths(store.data.absences, in: r))
            Section("Tantárgyanként") {
                if subjects.isEmpty { Text("Ebben az időszakban nincs hiányzás.").foregroundStyle(.second) }
                ForEach(subjects, id: \.subject.id) { s in
                    NavigationLink(value: StatsRoute.absenceList(title: s.subject.name, pick: .init(kind: .all, range: r, subjectID: s.subject.id))) {
                        AbsenceSubjectRow(name: s.subject.name, stats: s.stats)
                    }
                    .accessibilityIdentifier("absenceSubjectRow")
                }
            }
        }
        .fullTitle("Hiányzások statisztikája")
    }
}

/// Missed lessons by month and state; lateness apart: each row opens exactly its own entries.
private struct AbsenceMonthsSection: View {
    let months: [StatsLogic.AbsenceMonth]
    @State private var picked: Date?
    private let states: [Absence.State] = [.excused, .unexcused, .pending]

    var body: some View {
        let slots = months.enumerated().map { i, m in
            MonthSlot(id: i, range: m.range,
                      bars: states.compactMap { k in m.stats.count(k) > 0 ? (Double(m.stats.count(k)), k.color, k.name) : nil },
                      marker: m.stats.missed == 0 && m.stats.lates > 0,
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
                    Text("Ebben a hónapban nincs hiányzás.").foregroundStyle(.second)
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
                        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }  // from the dot, like the others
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
            SectionTitle("Mulasztott órák havonta")
        } footer: { Note {
            Text("A késések percben, a mulasztott óráktól külön.")
        } }
    }
}

/// The absences behind a count, as the data is now.
struct AbsenceList: View {
    let title: String
    let pick: StatsLogic.AbsencePick
    @Environment(AppStore.self) private var store

    var body: some View {
        let items = StatsLogic.absences(store.data.absences, pick).sorted { ($0.date, $1.lessonNumber ?? 0) > ($1.date, $0.lessonNumber ?? 0) }
        ThemeList {
            ForEach(items) { a in NavigationLink(value: a) { AbsenceRow(absence: a, showsDate: true) }.accessibilityIdentifier("statsAbsenceRow") }
        }
        .overlay { if items.isEmpty { ContentUnavailableView("Nincs ilyen hiányzás", systemImage: "checkmark.seal") } }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension AbsenceStats {
    /// "5 perc", "legalább 5 perc", "ismeretlen időtartam"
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
