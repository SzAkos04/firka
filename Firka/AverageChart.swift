import SwiftUI
import Charts

struct AverageChart: View {
    let points: [(date: Date, value: Double)]
    var classAverage: Double?
    /// All of it, axis and legend included, at ordinary text sizes.
    var height: CGFloat = 150
    /// Single grades, for a theme that shows them (`ChartLook.grades`).
    var grades: [(date: Date, grade: Int)] = []
    @Environment(AppStore.self) private var store
    @State private var selected: Date?
    @State private var readoutSize = CGSize.zero
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    /// Set where the chart stands on a colour of its own.
    @Environment(\.chartInk) private var groundInk
    /// Under the line, for the dates (accessibility sizes).
    @ScaledMetric(relativeTo: .caption) private var axisRoom = 20.0

    /// At accessibility text sizes the labels keep their size and fewer of them fit.
    nonisolated static func yLabels(large: Bool) -> [Double] { large ? [1, 3, 5] : [1, 2, 3, 4, 5] }
    nonisolated static func xLabelCount(large: Bool) -> Int { large ? 2 : 4 }
    /// A day on the chart, its marks' and its readout's alike.
    nonisolated static func xLabel(_ d: Date) -> String { d.hu("MMMd") }
    /// The marked days, at most `count`: Budapest's midnights (Charts' own marks are the phone's, hours off the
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

    /// Which of the dates centred at `xs` (`widths` wide, moved inside `width`) are written: all, or every second, third…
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

    /// Its top edge, inside the plot and away from the line: under a high point, over a low one, so no room has to be
    /// kept free above the chart while nothing is picked.
    nonisolated static func readoutY(value: Double, height: CGFloat, plot: CGRect) -> CGFloat {
        value >= 3 ? plot.maxY - height - 4 : plot.minY + 4
    }

    var body: some View {
        if typeSize.isAccessibilitySize {
            // in a fixed height the grown readout, dates and legend would leave the line 1 pt: the line keeps its own
            // height, they get theirs on top of it, and the legend wraps in its own place under the chart
            VStack(alignment: .leading, spacing: 8) {
                if points.count < 2 { chart } else {
                    chart.frame(height: 180 + axisRoom * 1.4)
                    legend
                }
            }
        } else {
            chart
                .safeAreaInset(edge: .bottom, spacing: 4) { if points.count >= 2 { legend } }
                .frame(height: height)
        }
    }

    /// The class average's dashed line, named. Its number is in the summary's row above, and in the line for VoiceOver.
    @ViewBuilder private var legend: some View {
        if classAverage != nil {
            HStack(spacing: 5) {
                Path { p in p.move(to: CGPoint(x: 0, y: 4)); p.addLine(to: CGPoint(x: 16, y: 4)) }
                    .stroke(quiet, style: theme.style.chart.average).frame(width: 16, height: 8)
                Text(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(store.data)).capitalizedFirst)
            }
            .font(.caption2).foregroundStyle(quiet)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("classLine")
        }
    }

    /// Numbers, dates and the class average's line.
    private var quiet: Color { groundInk ?? theme.style.second }

    @ViewBuilder private var chart: some View {
        // dragging along the chart: the point nearest the finger
        let picked = selected.flatMap { s in points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }
        if points.count < 2 {
            Text("A grafikonhoz legalább két különböző napon kapott jegy szükséges.").font(.caption).foregroundStyle(quiet)
        } else {
            // coloured by its value at the student's own thresholds: one section per grade, cut where the curve crosses
            let curve = GradeCurve.sample(points.map { .init(x: $0.date.timeIntervalSinceReferenceDate, y: $0.value) })
            let runs = GradeCurve.runs(curve, rounding: store.rounding)
            let look = theme.style.chart, ink = groundInk ?? look.ink
            let core = look.core && grades.isEmpty
            let large = typeSize.isAccessibilitySize
            let ticks = Self.xTicks(from: points.first!.date, to: points.last!.date, count: Self.xLabelCount(large: large))
            Chart {
                if look.halo > 0 {
                    ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                        ForEach(Array(run.points.enumerated()), id: \.offset) { _, p in
                            LineMark(x: .value("Dátum", Date(timeIntervalSinceReferenceDate: p.x)), y: .value("Átlag", p.y), series: .value("Szakasz", "halo\(i)"))
                                .interpolationMethod(.linear)
                                .foregroundStyle(Color.grade(run.grade).opacity(0.75))
                                .lineStyle(StrokeStyle(lineWidth: look.halo, lineCap: .round, lineJoin: .round))
                                .accessibilityHidden(true)
                        }
                    }
                }
                if look.grades {
                    ForEach(grades.indices, id: \.self) { i in
                        PointMark(x: .value("Dátum", grades[i].date), y: .value("Átlag", Double(grades[i].grade)))
                            .symbol {
                                RoundedRectangle(cornerRadius: 3).fill(Color.grade(grades[i].grade))
                                    .strokeBorder(Color.onGrade(grades[i].grade), lineWidth: 1.3).frame(width: 11, height: 11)
                            }
                            .accessibilityHidden(true)  // each is a row of the page's Jegyek
                    }
                }
                ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                    ForEach(Array(run.points.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Dátum", Date(timeIntervalSinceReferenceDate: p.x)), y: .value("Átlag", p.y),
                                 series: .value("Szakasz", "\(i)"))
                            .interpolationMethod(.linear)  // the curve is already monotone and dense
                            .foregroundStyle(ink ?? Color.onGrade(run.grade))
                            .lineStyle(StrokeStyle(lineWidth: core ? 7 : look.line, lineCap: .round, lineJoin: .round))
                            .accessibilityHidden(true)  // drawn between the averages, not one of them
                    }
                }
                if core {
                    ForEach(Array(runs.enumerated()), id: \.offset) { i, run in
                        ForEach(Array(run.points.enumerated()), id: \.offset) { _, p in
                            LineMark(x: .value("Dátum", Date(timeIntervalSinceReferenceDate: p.x)), y: .value("Átlag", p.y), series: .value("Szakasz", "core\(i)"))
                                .interpolationMethod(.linear)
                                .foregroundStyle(Color.grade(run.grade))
                                .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                                .accessibilityHidden(true)
                        }
                    }
                }
                if let last = points.last, let grade = runs.last?.grade {
                    PointMark(x: .value("Dátum", last.date), y: .value("Átlag", last.value))
                        .symbol {
                            if look.ring {
                                Circle().fill(groundInk == nil ? theme.style.card : Color.grade(grade)).strokeBorder(ink ?? Color.onGrade(grade), lineWidth: 5).frame(width: 23, height: 23)
                            } else {
                                Circle().fill(ink ?? Color.onGrade(grade)).frame(width: 11, height: 11).padding(3).background(groundInk == nil && look.halo == 0 ? theme.style.rows : .clear, in: Circle())
                            }
                        }
                        .accessibilityHidden(true)  // the point below says it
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
                    // today's class average: a reference line, not its history
                    // named under the chart, so nothing covers the curve
                    RuleMark(y: .value("Osztályátlag", classAverage))
                        .foregroundStyle(quiet)
                        .lineStyle(look.average)
                        .accessibilityLabel(StatsLogic.classAverageName(current: StatsLogic.classAveragesCurrent(store.data)).capitalizedFirst)
                        .accessibilityValue(classAverage.hu2)
                }
            }
            .chartBackground { proxy in
                // the fill under the curve in each section's colour, blended only around a crossing, fading down
                GeometryReader { geo in
                    if let plot = proxy.plotFrame.map({ geo[$0] }) {
                        ChartPaper(look: look).frame(width: plot.width, height: plot.height).offset(x: plot.minX, y: plot.minY)
                    }
                    if look.fill, let plot = proxy.plotFrame.map({ geo[$0] }), let base = proxy.position(forY: 1.0) {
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
                    // UI tests (FIRKA_CHART_PLOT): the plot's own frame, without the axes
                    if ProcessInfo.processInfo.environment["FIRKA_CHART_PLOT"] != nil, let plot = proxy.plotFrame.map({ geo[$0] }) {
                        Color.clear.frame(width: plot.width, height: plot.height).accessibilityElement()
                            .accessibilityLabel(ticks.compactMap { proxy.position(forX: $0) }.map { String(format: "%.1f", $0) }.joined(separator: " "))
                            .accessibilityIdentifier("chartPlot")
                            .offset(x: plot.minX, y: plot.minY).allowsHitTesting(false)
                    }
                    #endif
                    // the dates, each centred under its own grid line (Charts starts a date's label at the line); one at
                    // the chart's edge moves in as far as it must. The axis keeps their room.
                    if let plot = proxy.plotFrame.map({ geo[$0] }) {
                        let marks = ticks.compactMap { d in proxy.position(forX: d).map { (text: Self.xLabel(d), x: plot.minX + $0) } }
                        ForEach(Self.labelled(at: marks.map(\.x), widths: marks.map { $0.text.width(.caption2, typeSize) }, in: geo.size.width), id: \.self) { i in
                            AxisDate(text: marks[i].text, x: marks[i].x, width: geo.size.width, color: quiet)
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
            .chartXScale(range: .plotDimension(endPadding: theme.style.chart.ring ? 17 : 9))  // the last average's dot, clear of the axis' numbers
            .chartYAxis {
                AxisMarks(values: Self.yLabels(large: typeSize.isAccessibilitySize)) { _ in
                    if look.squares == nil { AxisGridLine().foregroundStyle(groundInk?.opacity(0.2) ?? Color(.separator)) }
                    AxisValueLabel().foregroundStyle(quiet)
                }
            }
            .chartXAxis {
                AxisMarks(values: ticks) { mark in
                    if look.squares == nil, look.ruler == nil, groundInk == nil { AxisGridLine() }
                    AxisValueLabel { if let d = mark.as(Date.self) { Text(Self.xLabel(d)).padding(.top, large ? axisRoom * 0.4 : 0).hidden() } }
                }
            }
            .id(scheme)  // Charts keeps the axis' colours of the appearance it was made in: near invisible after a switch
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("averageChart")
        }
    }
}

/// Behind a chart's plot: the theme's squared paper, or its ruler along the bottom.
private struct ChartPaper: View {
    let look: ChartLook

    var body: some View {
        Canvas { ctx, size in
            if let c = look.squares {
                let step = size.height / 12  // three squares to a grade
                var p = Path()
                for x in stride(from: 0, through: size.width, by: step) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)) }
                for i in 0...12 { p.move(to: CGPoint(x: 0, y: CGFloat(i) * step)); p.addLine(to: CGPoint(x: size.width, y: CGFloat(i) * step)) }
                ctx.stroke(p, with: .color(c), lineWidth: 1)
            }
            if let c = look.ruler {
                var p = Path()
                for (i, x) in stride(from: 0, through: size.width, by: 3.2).enumerated() {
                    p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x, y: size.height - (i % 7 == 0 ? 8 : 4)))
                }
                ctx.stroke(p, with: .color(c), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A date under the chart, its middle at `x`, inside `width`.
private struct AxisDate: View {
    let text: String
    let x: CGFloat, width: CGFloat
    let color: Color
    @State private var own: CGFloat = 0

    var body: some View {
        Text(text).font(.caption2).foregroundStyle(color).fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { own = $0 }
            .offset(x: min(max(0, x - own / 2), max(0, width - own)))
            .allowsHitTesting(false)
            .accessibilityHidden(!Self.tested)  // the points say their own days
            .accessibilityIdentifier("chartDate")
    }

    #if DEBUG
    private static var tested: Bool { ProcessInfo.processInfo.environment["FIRKA_CHART_PLOT"] != nil }
    #else
    private static let tested = false
    #endif
}

/// The average chart coloured by its value, at the student's own rounding thresholds (`Rounding.grade`): the curve
/// computed here (monotone, as Charts' `.monotone`: never past its neighbouring averages), cut exactly where it crosses
/// a threshold into one section per grade. The view draws the sections; their colours are exact between data points too.
enum GradeCurve {
    struct Point: Equatable { var x: Double; var y: Double }
    struct Run: Equatable { var grade: Int; var points: [Point] }
    /// A colour stop of the fill (location 0…1 across the curve's width).
    struct Stop: Equatable { var location: Double; var grade: Int }

    /// Monotone cubic interpolation (Fritsch–Carlson) through `points` (sorted by x), `per` steps between two of them.
    static func sample(_ points: [Point], per: Int = 12) -> [Point] {
        guard points.count > 1 else { return points }
        let n = points.count
        let d = (0..<n - 1).map { (points[$0 + 1].y - points[$0].y) / (points[$0 + 1].x - points[$0].x) }
        var m = [d[0]] + (1..<n - 1).map { d[$0 - 1] * d[$0] <= 0 ? 0 : (d[$0 - 1] + d[$0]) / 2 } + [d[n - 2]]
        for i in 0..<n - 1 {
            if d[i] == 0 { (m[i], m[i + 1]) = (0, 0); continue }
            let a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b
            if s > 9 { let k = 3 / s.squareRoot(); (m[i], m[i + 1]) = (k * a * d[i], k * b * d[i]) }
        }
        var out: [Point] = []
        for i in 0..<n - 1 {
            let (p, q) = (points[i], points[i + 1]), h = q.x - p.x
            for j in 0..<per {
                let u = Double(j) / Double(per), u2 = u * u, u3 = u2 * u
                let y = (2 * u3 - 3 * u2 + 1) * p.y + (u3 - 2 * u2 + u) * h * m[i] + (-2 * u3 + 3 * u2) * q.y + (u3 - u2) * h * m[i + 1]
                // within its two data points, as the maths says (a flat stretch stays exactly on its value)
                out.append(Point(x: p.x + u * h, y: j == 0 ? p.y : min(max(y, min(p.y, q.y)), max(p.y, q.y))))
            }
        }
        return out + [points[n - 1]]
    }

    /// The curve in sections of one grade each; a section ends on the threshold it crosses, where the next one starts.
    static func runs(_ curve: [Point], rounding: Rounding) -> [Run] {
        guard let first = curve.first else { return [] }
        var runs = [Run(grade: rounding.grade(first.y), points: [first])]
        for (a, b) in zip(curve, curve.dropFirst()) {
            var from = a
            while true {  // one step may cross several thresholds
                let g = runs[runs.count - 1].grade, to = rounding.grade(b.y)
                if to == g || b.y == from.y { break }
                let next = to > g ? g + 1 : g - 1
                let level = rounding.threshold(max(g, next) - 1)  // the threshold of the higher of the two
                let cut = Point(x: from.x + (level - from.y) / (b.y - from.y) * (b.x - from.x), y: level)
                runs[runs.count - 1].points.append(cut)
                runs.append(Run(grade: next, points: [cut]))
                from = cut
            }
            runs[runs.count - 1].points.append(b)
        }
        return runs
    }

    /// The fill's colours: each section's own, blended over `soft` (a share of the width) on either side of a
    /// crossing, so the area changes gently while the line stays exact.
    static func fillStops(_ runs: [Run], soft: Double) -> [Stop] {
        guard let x0 = runs.first?.points.first?.x, let x1 = runs.last?.points.last?.x, x1 > x0 else {
            return runs.first.map { [Stop(location: 0, grade: $0.grade), Stop(location: 1, grade: $0.grade)] } ?? []
        }
        var stops = [Stop(location: 0, grade: runs[0].grade)]
        for (a, b) in zip(runs, runs.dropFirst()) {
            let at = (b.points[0].x - x0) / (x1 - x0), low = stops.last!.location
            stops.append(Stop(location: max(at - soft, low), grade: a.grade))
            stops.append(Stop(location: min(at + soft, 1), grade: b.grade))
        }
        return stops + [Stop(location: 1, grade: runs[runs.count - 1].grade)]
    }
}

#if DEBUG
/// UI tests: the chart point to pick, "first", "middle" or "last": FIRKA_CHART_PICK at launch, then buttons in the
/// chart's navigation bar (only with FIRKA_CHART_PICK set), so a test changes it without relaunching.
@MainActor @Observable final class ChartPick {
    static var shared = ChartPick()  // a new one for a demo started over (DemoStart)
    var at = ProcessInfo.processInfo.environment["FIRKA_CHART_PICK"]
    let on = ProcessInfo.processInfo.environment["FIRKA_CHART_PICK"] != nil
}
#endif
