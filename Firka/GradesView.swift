import SwiftUI

struct GradesView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var mode = 0
    @State private var path = NavigationPath()
    @State private var recap: YearRecap?
    /// Set by firka://grades/recent: show Legutóbbiak, over whatever was open, scrolled to the list.
    @Binding var showRecent: Bool
    /// Set by a notification's link: the list, over whatever was open.
    @Binding var showList: Bool

    /// The average's own row, in two halves.
    private static let whole = "whole"

    var body: some View {
        let page = store.shownGradesPage, grades = page.grades, subjects = page.subjects, classes = page.classes
        let hasTermGrades = page.hasTermGrades

        // Plakát's poster is the page's top: the new grades come under it
        let posterFirst = theme == .plakat
        let average = store.shown.grades.isEmpty ? PosterTop(title: 29) : .average(page.average.map(store.rounding.grade), title: 29)
        let top = {
            // the same average as the badge's (the mean of the subject averages), not all grades pooled
            AverageTop(average: page.average, title: $0, note: GradesLogic.basis(grades), size: 56, facts: facts(grades, classes),
                       classAverage: classes?.theirs, counted: grades, subjects: subjects, points: page.running)
        }

        HalvesView(path: $path, shown: Self.whole) { two in
            ScrollViewReader { proxy in
                ThemeList {
                    StaleRow(note: store.gradesNote, id: "gradesStale")
                    if two || !posterFirst { NewGradesSection { path.append($0) } }

                    // no grades at all: an empty summary would only sit under the overlay's message
                    if !store.shown.grades.isEmpty {
                        if two {
                            // the subjects at once under it; everything about it is beside them
                            Section {
                                Button { path = NavigationPath() } label: {
                                    HStack { AverageSummary(value: page.average, title: "Összesített átlag", note: GradesLogic.basis(grades), size: 42); Disclosure() }.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .opens(Self.whole)
                                .accessibilityIdentifier("wholeAverage")
                            }
                        } else {
                            top("Összesített átlag")
                        }
                    }
                    if !two, posterFirst { NewGradesSection { path.append($0) } }
                    if !store.shown.grades.isEmpty {
                        // its own section: the subjects' card keeps its rounded top corners, no separator above it
                        Section {
                            Picker("Nézet", selection: $mode) {
                                Text("Tantárgyak").tag(0)
                                Text("Legutóbbiak").tag(1)
                                if hasTermGrades { Text("Bizonyítvány").tag(2) }
                            }
                            .pickerStyle(.segmented)
                            .unredacted()  // its words are known
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 0, leading: theme.style.edge, bottom: 0, trailing: theme.style.edge))
                        }
                        .listSectionSpacing(theme.style.bare ? 0 : theme.style.rowHeight == nil ? 14 : 6)  // a least height leaves room round the picker
                        .id("views")

                        if mode == 0 {
                            ForEach(subjects) { s in
                                NavigationLink(value: s.subject) {
                                    SubjectAverageRow(subject: s.subject, grades: s.grades, classAverage: store.shown.classAverages?[s.subject.id])
                                }
                                .plainRowLink()
                                .opens(s.subject)
                            }
                        } else if mode == 1 {
                            RecentGradeRows(grades: grades)
                        } else if hasTermGrades {
                            RecapCard(onHome: false, now: HomeLogic.now(Date()), recap: $recap)
                            ReportCardSection(grades: grades)
                        }
                    }
                }
                .skeleton(store.firstSync, grey: true)
                .environment(\.posterTop, two ? PosterTop(title: 29) : average)  // one poster on the screen: what is open has it
                // hidden grades aren't "no grades": their rows to flip are in the list
                .listState("grades", isEmpty: store.data.grades.isEmpty, empty: "Még nincs jegyed", image: "star")
                .recapCover($recap)
                .toolbarTitleDisplayMode(two || theme.style.inlineTitle ? .inlineLarge : .automatic)
                .navigationTitle("Jegyek")
                .toolbar {
                    // the statistics, once a grade counts in them
                    if !store.firstSync, grades.contains(where: StatsLogic.eligible) {
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink(value: StatsRoute.overview) { Image(systemName: "chart.bar.xaxis") }
                                .accessibilityLabel("Statisztikák")
                                .accessibilityIdentifier("statsButton")
                        }
                    }
                }
                .onChange(of: hasTermGrades, initial: true) { _, has in if !has && mode == 2 { mode = 0 } }
                .refreshable { await store.pulled() }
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
                    Task {  // after the list has its rows
                        proxy.scrollTo("views", anchor: .top)
                        // again once a page left open over it has gone: under one the list doesn't scroll
                        try? await Task.sleep(for: .milliseconds(400))
                        proxy.scrollTo("views", anchor: .top)
                    }
                }
            }
        } other: {
            if store.shown.grades.isEmpty { NothingPicked() } else {
                ThemeList {
                    top("Átlag")
                    if !store.firstSync, grades.contains(where: StatsLogic.eligible) {
                        Section { NavigationLink("Statisztikák", value: StatsRoute.overview) } header: { GroupGap() }
                    }
                }
                .contentMargins(.top, 8, for: .scrollContent)
                .skeleton(store.firstSync, grey: true)
                .fullTitle("Összesített átlag")
                .environment(\.posterTop, average)
            }
        }
    }

    private func facts(_ grades: [Grade], _ classes: StatsLogic.ClassComparison?) -> [AverageTopContent.Fact] {
        var out: [AverageTopContent.Fact] = []
        if let r = grades.reportCardAverage(store.rounding) { out.append(.init(kind: .expected, title: "Várható bizonyítvány", value: r.hu2, id: "gradesExpected")) }
        if let c = classes {
            // an earlier sync's, when this one couldn't download them; its subjects when not all yours
            out.append(.init(kind: .classAverage, title: StatsLogic.classAverageTitle(current: StatsLogic.classAveragesCurrent(store.data)),
                             detail: c.rows.count < c.subjects ? c.scope : nil, value: c.theirs.hu2, id: "gradesClassAverage"))
        }
        return out
    }
}

/// Every grade given, newest first, each opening its detail.
private struct RecentGradeRows: View {
    let grades: [Grade]

    var body: some View {
        ForEach(GradesLogic.newestFirst(grades)) { g in
            NavigationLink(value: g) { GradeRow(grade: g) }.plainRowLink().opens(g).accessibilityIdentifier("recentGradeRow")
        }
    }
}

/// Home's "Összes jegy": a page over Home, as its other lists; Jegyek stays as it was left.
struct AllGradesList: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let grades = store.shownGrades
        ThemeList {
            StaleRow(note: store.staleNote("grades", isEmpty: grades.isEmpty, what: "jegyek"), id: "gradesStale")
            Section { RecentGradeRows(grades: grades) }
        }
        .skeleton(store.firstSync, grey: true)
        // it may be that only grades still to reveal are left: neither "no grades" nor a word about them
        .listState("grades", isEmpty: grades.isEmpty, empty: "Nincs megjeleníthető jegy", image: "star")
        .navigationTitle("Összes jegy")
        .refreshable { await store.pulled() }
    }
}

struct SubjectView: View {
    let subject: Subject
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var whatIf: [WhatIf] = []  // "mi lenne ha" grades
    @State private var weight = 100  // the weight the next one gets

    var body: some View {
        // from the store, so a refresh while the page is open shows up here too
        let grades = store.visibleGrades.filter { $0.subject.id == subject.id }
        let classAverage = store.data.classAverages?[subject.id]
        let sorted = GradesLogic.newestFirst(grades)
        ThemeList {
            if theme == .merleg { Merleg.SubjectTop(grades: grades, whatIf: $whatIf, weight: $weight) }
            AverageTop(average: grades.average, title: "Átlag", note: grades.teacher?.renamedTeacher, size: 64,
                       facts: facts(grades, classAverage: classAverage),
                       classAverage: classAverage, single: grades, points: grades.runningAverage, chartHeight: 160)

            if grades.contains(where: StatsLogic.eligible) { SubjectStatsSection(subject: subject, grades: grades) }

            if theme != .merleg { Section {
                Picker("Súly", selection: $weight) {
                    ForEach([50, 100, 200, 300], id: \.self) { Text("\($0)%") }
                }
                .pickerStyle(.segmented)
                WhatIfButtons { whatIf.append(WhatIf($0, weight: weight)) }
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
                            Text("\(a.hu2) →").font(.subheadline.monospacedDigit()).foregroundStyle(.second)
                                .fixedSize().accessibilityIdentifier("whatIfBefore")
                        }
                        AverageBadge(value: grades.average(adding: whatIf))
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    Button(role: .destructive) { whatIf = [] } label: { DestructiveLabel("Mind törlése") }
                }
            } header: { SectionTitle("Mi lenne, ha…") } footer: { Note {
                // only about the grades added here: never as if a recorded one could be deleted
                if !whatIf.isEmpty { Text("A hozzáadott jegyre koppintva törölheted.").accessibilityIdentifier("whatIfHint") }
            } } }

            if !store.data.university { GoalSection(subject: subject, grades: grades, weight: weight) }

            Section("Jegyek") {
                ForEach(sorted) { g in NavigationLink(value: g) { GradeRow(grade: g) }.plainRowLink() }
            }
        }
        .contentMargins(.top, 8, for: .scrollContent)  // the card right under the bar
        .fullTitle(subject.name)
        .environment(\.posterTop, PosterTop.average(grades.average.map(store.rounding.grade)))
    }

    private func facts(_ grades: [Grade], classAverage: Double?) -> [AverageTopContent.Fact] {
        var out: [AverageTopContent.Fact] = []
        if let a = grades.average { out.append(.init(kind: .expected, title: "Várható jegy", value: "\(store.rounding.grade(a))", id: "subjectExpectedGrade")) }
        if grades.countedInAverage == 0, grades.average != nil {
            out.append(.init(kind: .counted, title: "Az átlag alapja", value: "súly nélküli jegy", id: "subjectCounted"))  // its 0% or half-year grade, not "0"
        } else {
            out.append(.init(kind: .counted, title: "Átlagba számító jegyek", value: "\(grades.countedInAverage)", id: "subjectCounted"))  // a 0% one isn't
        }
        if let c = classAverage {
            out.append(.init(kind: .classAverage, title: StatsLogic.classAverageTitle(current: StatsLogic.classAveragesCurrent(store.data)), value: c.hu2, id: "subjectClassAverage"))
        }
        return out
    }
}

/// "Mi lenne, ha…": the five grades to add.
struct WhatIfButtons: View {
    var size: CGFloat = 36
    let add: (Int) -> Void

    var body: some View {
        HStack {
            ForEach(1...5, id: \.self) { n in
                Button { add(n) } label: { GradeBadge(text: "\(n)", grade: n, size: size) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("whatIf\(n)")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)  // larger, the 1 and the 5 are off the card's edges
    }
}

/// Jegyek's subject row: your average, the name and the last grades, the class average.
struct SubjectAverageRow: View {
    let subject: Subject
    let grades: [Grade]
    let classAverage: Double?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.theme) private var theme

    var body: some View {
        if typeSize.isAccessibilitySize {
            // side by side they don't fit (the badge was cut to ",00", the name to "Mat…"): one under the other, read
            // in the same order
            VStack(alignment: .leading, spacing: 8) {
                AverageBadge(value: grades.average, size: 42)
                Text(subject.name)
                GradeStrip(grades: grades)
                if let c = classAverage {
                    HStack { Text("osztály"); Text(c.hu2).monospacedDigit() }.font(.caption).foregroundStyle(.second)
                }
            }
        } else {
            HStack(spacing: 12) {
                AverageBadge(value: grades.average, size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text(subject.name).rowName()
                    GradeStrip(grades: grades)
                }
                .padding(.vertical, theme.style.rowInsets == nil ? 0 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)  // a Spacer would take half of the name's room
                if let c = classAverage {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("osztály")
                        Text(c.hu2).monospacedDigit()
                    }
                    .font(theme == .plakat ? .footnote.weight(.semibold) : .caption)
                    .foregroundStyle(.second)
                    .fixedSize()
                }
            }
        }
    }
}

/// The top of Jegyek and of a subject's page: its average, facts, counts and chart, laid out by the theme.
private struct AverageTop: View {
    let average: Double?
    let title: String
    let note: String?
    let size: CGFloat
    let facts: [AverageTopContent.Fact]
    let classAverage: Double?
    /// Jegyek: the grades to count, one by one.
    var counted: [Grade] = []
    /// Jegyek's subjects.
    var subjects: [GradesLogic.SubjectGrades] = []
    /// A subject's page: its grades, for a chart that shows them.
    var single: [Grade] = []
    let points: [(date: Date, value: Double)]
    var chartHeight: CGFloat = 150
    @Environment(AppStore.self) private var store

    var body: some View {
        let weighted = counted.filter(\.isWeighted)  // the grades "N jegy alapján" counts
        AverageTopSlot(content: AverageTopContent(
            summary: .init(badge: .init(text: average?.hu2 ?? "–", grade: average.map(store.rounding.grade), size: size, kind: .average), title: title, note: note),
            average: average, classAverage: classAverage, facts: facts,
            counts: counted.isEmpty ? [] : (1...5).map { n in .init(grade: n, name: gradeNames[n], count: weighted.filter { $0.number == n }.count) },
            points: points, subjects: subjects.compactMap { s in s.grades.average.map { .init(name: s.subject.name, average: $0, grade: store.rounding.grade($0)) } },
            grades: single.filter(\.isWeighted).compactMap { g in g.level.map { (g.date, $0) } }.sorted { $0.0 < $1.0 }, chartHeight: chartHeight))
    }
}

/// A subject's last 8 grades as small chips, oldest to newest; width shows weight (200% wide, 50% narrow). Where they don't
/// all fit beside the class average, the oldest ones are left out.
struct GradeStrip: View {
    let grades: [Grade]
    @Environment(\.theme) private var theme

    /// The chip's width shows the weight. A percentage doesn't fit that: it drops the "%" and takes the widest chip.
    static func chip(_ g: Grade) -> (text: String, width: CGFloat, font: CGFloat) {
        if g.value == .percent { return (g.display.replacingOccurrences(of: "%", with: ""), 24, 11) }
        let w = g.weight ?? 100
        return (g.display, w > 100 ? 24 : w < 100 ? 12 : 17, w < 100 ? 10 : 11)
    }

    var body: some View {
        let scale = theme.style.chipScale
        // eight larger ones don't fit a narrow phone
        if scale > 1 { ViewThatFits(in: .horizontal) { chips(scale); chips(1) } } else { chips(1) }
    }

    private func chips(_ scale: CGFloat) -> some View {
        // one drawing: as eight texts in each row they were most of the list's work while it scrolls
        let shown = Array(grades.filter { $0.level != nil }.sorted { $0.date < $1.date }.suffix(8)), chips = shown.map(Self.chip), gap: CGFloat = 3
        let style = theme.style
        let full = chips.reduce(0) { $0 + $1.width * scale } + gap * CGFloat(max(chips.count - 1, 0))
        return Canvas { ctx, size in
            var x: CGFloat = 0, over = full - size.width, from = 0
            while over > 0.5, from < chips.count - 1 { over -= chips[from].width * scale + gap; from += 1 }
            for (g, chip) in zip(shown, chips).dropFirst(from) {
                let box = CGRect(x: x, y: 0, width: chip.width * scale, height: size.height)
                ctx.fill(RoundedRectangle(cornerRadius: style.chipCorner).path(in: box), with: .color(.grade(g.level!)))
                let text = ctx.resolve(Text(chip.text).font(Font(style.face.ui(chip.font * scale, .bold))).foregroundStyle(Color.onGrade(g.level!)))
                ctx.draw(text, at: CGPoint(x: box.midX, y: box.midY))
                x = box.maxX + gap
            }
        }
        .frame(minWidth: 0, idealWidth: full, maxWidth: full)
        .frame(height: 17 * scale)
        .accessibilityElement()
        .accessibilityLabel(shown.map(\.display).joined(separator: ", "))
        .accessibilityHidden(shown.isEmpty)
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
                // two columns would leave the names no room: the values under each name, labelled
                ForEach(rows, content: stacked)
                stacked("Átlag") { Text(half) } end: { Text(end) }.font(.headline.monospacedDigit())
            } else {
                HStack {
                    Text("Tantárgy")
                    Spacer()
                    Text("Félév").frame(width: column)
                    Text("Év vége").frame(width: column)
                }
                .font(.caption)
                .foregroundStyle(.second)

                ForEach(rows) { row in
                    if row.inWords {  // a column would leave "Jól…" of it
                        stacked(row)
                    } else {
                        HStack {
                            Text(row.subject.name).lineLimit(2)
                            Spacer()
                            cell(row.half, expected: row.expected(.half)).frame(width: column)
                            cell(row.end, expected: row.expected(.end)).frame(width: column)
                        }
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
        } footer: { Note {
            if rows.contains(where: { $0.expected != nil }) {
                Text("A halvány, szaggatott keretes jegy a jelenlegi átlagod alapján várható jegy.")
            }
        } }
    }

    private func stacked(_ row: ReportRow) -> some View {
        stacked(row.subject.name) { cell(row.half, expected: row.expected(.half)) } end: { cell(row.end, expected: row.expected(.end)) }
    }

    private func stacked(_ name: String, @ViewBuilder half: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
            HStack(alignment: .firstTextBaseline) { Text("Félév").font(.caption).foregroundStyle(.second); Spacer(); half() }
            HStack(alignment: .firstTextBaseline) { Text("Év vége").font(.caption).foregroundStyle(.second); Spacer(); end() }
        }
    }

    @ViewBuilder
    private func cell(_ g: Grade?, expected: Int?) -> some View {
        if let words = g?.words {
            Text(words).font(.subheadline)
        } else if let g {
            GradeBadge(text: g.badge, grade: g.level, size: 34)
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
