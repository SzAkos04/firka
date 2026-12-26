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
    /// What the finger picked. Not read here: only its line and label are drawn again as it moves, not the whole chart, which an
    /// older phone can't do sixty times a second.
    @State var pick = Pick()
    /// The whole chart's, its numbers included.
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.theme) private var theme
    /// Set where the chart stands on a colour of its own.
    @Environment(\.chartInk) private var groundInk
    /// Under the line, for the dates (accessibility sizes).
    @ScaledMetric(relativeTo: .caption) private var axisRoom = 20.0

    @Observable final class Pick {
        var date: Date?
        /// The point nearest the finger.
        func nearest(_ points: [(date: Date, value: Double)]) -> (date: Date, value: Double)? {
            date.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } }
        }
    }
    #if DEBUG
    /// Tests: how often a chart and a label were drawn.
    static var drawn = 0, labelled = 0
    #endif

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

    /// The dates under the plot.
    private func dates(_ scale: PlotScale, ticks: [Date]) -> some View {
        GeometryReader { geo in
            let plot = CGRect(origin: .zero, size: geo.size), large = typeSize.isAccessibilitySize
            // the dates, each centred under its own grid line (Charts starts a date's label at the line); one at the chart's
            // edge, past the plot's, moves in as far as it must. The axis keeps their room.
            let marks = ticks.map { (text: Self.xLabel($0), x: scale.x($0, plot.width)) }, width = max(width, plot.width)
            ForEach(Self.labelled(at: marks.map(\.x), widths: marks.map { $0.text.width(.caption2, typeSize) }, in: width), id: \.self) { i in
                AxisDate(text: marks[i].text, x: marks[i].x, width: width, color: quiet)
                    // at the large sizes below the y axis' 1, which reaches under the line's bottom
                    .offset(y: plot.maxY + (large ? axisRoom * 0.5 : 5))
            }
        }
    }

    /// Numbers, dates and the class average's line.
    private var quiet: Color { groundInk ?? theme.style.second }

    @ViewBuilder private var chart: some View {
        #if DEBUG
        let _ = Self.drawn += 1
        #endif
        if points.count < 2 {
            Text("A grafikonhoz legalább két különböző napon kapott jegy szükséges.").font(.caption).foregroundStyle(quiet)
        } else {
            // coloured by its value at the student's own thresholds: one section per grade, cut where the curve crosses
            let curve = GradeCurve.sample(points.map { .init(x: $0.date.timeIntervalSinceReferenceDate, y: $0.value) }, per: GradeCurve.steps(points.count))
            let runs = GradeCurve.runs(curve, rounding: store.rounding)
            let look = theme.style.chart, ink = groundInk ?? look.ink
            let core = look.core && grades.isEmpty
            let large = typeSize.isAccessibilitySize
            let scale = PlotScale(from: points.first!.date, to: points.last!.date, pad: look.ring ? 17 : 9)
            let ticks = Self.xTicks(from: points.first!.date, to: points.last!.date, count: Self.xLabelCount(large: large))
            Chart {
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
                // what VoiceOver reads: the averages themselves, by their day
                ForEach(points.indices, id: \.self) { i in
                    PointMark(x: .value("Dátum", points[i].date), y: .value("Átlag", points[i].value))
                        .foregroundStyle(.clear)
                        .accessibilityLabel(Self.xLabel(points[i].date))
                        .accessibilityValue(points[i].value.hu2)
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
            // all of it within the plot, by its size alone: anything that asks where the plot is on the screen is worked out
            // again with every step of a scroll
            .chartPlotStyle { plot in
                plot
                    .background {
                        ZStack {
                            ChartPaper(look: look)
                            if look.fill { CurveFill(curve: curve, stops: GradeCurve.fillStops(runs, soft: 0.015), scale: scale) }
                        }
                    }
                    .overlay { PickedLine(points: points, pick: pick, scale: scale) }
                    .overlay {
                        CurveLine(runs: runs, scale: scale, look: look, ink: ink, core: core, dot: look.ring && groundInk == nil ? theme.style.card : nil,
                                  halo: groundInk == nil && look.halo == 0 ? theme.style.rows : nil)
                            .allowsHitTesting(false).accessibilityHidden(true)  // the averages' own points say it
                    }
                    .overlay { dates(scale, ticks: ticks) }
                    .overlay { PickedLabel(points: points, pick: pick, scale: scale) }
            }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            .modifier(Picking(pick: pick))
            #if DEBUG
            .chartOverlay { proxy in
                // UI tests (FIRKA_CHART_PLOT): the plot's own frame, without the axes, and where Charts itself puts the dates
                if ProcessInfo.processInfo.environment["FIRKA_CHART_PLOT"] != nil {
                    GeometryReader { geo in
                        if let plot = proxy.plotFrame.map({ geo[$0] }) {
                            Color.clear.accessibilityElement()
                                .accessibilityLabel(ticks.compactMap { proxy.position(forX: $0) }.map { String(format: "%.1f", $0) }.joined(separator: " "))
                                .accessibilityIdentifier("chartPlot")
                                .frame(width: plot.width, height: plot.height).offset(x: plot.minX, y: plot.minY)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                // UI tests (FIRKA_CHART_RUNS): the sections drawn, "grade@start" with the start as a share of the width
                if ProcessInfo.processInfo.environment["FIRKA_CHART_RUNS"] != nil, let x0 = curve.first?.x, let x1 = curve.last?.x {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement()
                        .accessibilityLabel(runs.map { "\($0.grade)@" + String(format: "%.3f", ($0.points[0].x - x0) / (x1 - x0)) }.joined(separator: " "))
                        .accessibilityIdentifier("chartRuns")
                }
            }
            #endif
            #if DEBUG
            .onChange(of: ChartPick.shared.at, initial: true) { _, at in
                // UI tests: a point picked without a finger (lifting one clears it), to look at the readout
                if let p = at == "first" ? points.first : at == "middle" ? points[points.count / 2] : at == "last" ? points.last : nil {
                    pick.date = p.date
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
            .chartXScale(domain: points.first!.date...points.last!.date, range: .plotDimension(endPadding: scale.pad))  // the last average's dot, clear of the axis' numbers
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

/// The finger along the chart. A modifier of its own: `chartXSelection` reads what is picked at once, and whoever calls it is
/// drawn again with it.
private struct Picking: ViewModifier {
    @Bindable var pick: AverageChart.Pick
    func body(content: Content) -> some View { content.chartXSelection(value: $pick.date) }
}

/// Through the picked point, under the curve.
private struct PickedLine: View {
    let points: [(date: Date, value: Double)], pick: AverageChart.Pick, scale: PlotScale

    var body: some View {
        GeometryReader { geo in
            if let p = pick.nearest(points) {
                let x = scale.x(p.date, geo.size.width)
                Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: geo.size.height)) }.stroke(.secondary.opacity(0.5), lineWidth: 2)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The picked point in words. Not a Charts annotation: its material rendered black or grey-violet, and UI tests can't see its views.
private struct PickedLabel: View {
    let points: [(date: Date, value: Double)], pick: AverageChart.Pick, scale: PlotScale
    @State private var size = CGSize.zero

    var body: some View {
        GeometryReader { geo in
            if let p = pick.nearest(points) {
                #if DEBUG
                let _ = AverageChart.labelled += 1
                #endif
                let plot = CGRect(origin: .zero, size: geo.size)
                Text("\(AverageChart.xLabel(p.date)): \(p.value.hu2)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color(.systemBackground), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 0.5))
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(x: AverageChart.readoutX(point: scale.x(p.date, plot.width), width: size.width, plot: plot),
                            y: AverageChart.readoutY(value: p.value, height: size.height, plot: plot))
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("chartReadout")
            }
        }
    }
}

/// Where a day and an average are on the plot: the chart's own axes (`chartXScale`, `chartYScale`).
struct PlotScale: Equatable {
    let from: Date, to: Date
    /// Free at the plot's end.
    let pad: CGFloat

    func x(_ d: Date, _ width: CGFloat) -> CGFloat { x(d.timeIntervalSinceReferenceDate, width) }
    func x(_ t: Double, _ width: CGFloat) -> CGFloat {
        let all = to.timeIntervalSince(from)
        return all > 0 ? (t - from.timeIntervalSinceReferenceDate) / all * (width - pad) : 0
    }
    func y(_ value: Double, _ height: CGFloat) -> CGFloat { (5 - value) / 4 * height }
    func point(_ p: GradeCurve.Point, _ size: CGSize) -> CGPoint { CGPoint(x: x(p.x, size.width), y: y(p.y, size.height)) }
}

/// The averages' curve, one line for each grade it is at, and a dot on the last one. Drawn at once: as marks of the chart, a
/// year's thousand short pieces took longer than the rest of Jegyek, at every visit.
private struct CurveLine: View {
    let runs: [GradeCurve.Run], scale: PlotScale
    let look: ChartLook, ink: Color?, core: Bool
    /// In the ring; nil: the grade's colour. Round the plain dot; nil: nothing.
    let dot: Color?, halo: Color?
    /// A wide stroke, and the dot, reach over the plot's edge.
    private static let edge: CGFloat = 12

    var body: some View {
        Canvas { ctx, size in
            ctx.translateBy(x: Self.edge, y: Self.edge)
            let plot = CGSize(width: size.width - 2 * Self.edge, height: size.height - 2 * Self.edge)
            let lines = runs.map { r in (r.grade, Path { $0.addLines(r.points.map { scale.point($0, plot) }) }) }
            func draw(_ width: CGFloat, _ color: (Int) -> Color) {
                for (grade, line) in lines { ctx.stroke(line, with: .color(color(grade)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)) }
            }
            if look.halo > 0 { draw(look.halo) { Color.grade($0).opacity(0.75) } }
            draw(core ? 7 : look.line) { ink ?? Color.onGrade($0) }
            if core { draw(3.5) { Color.grade($0) } }

            guard let last = runs.last, let end = last.points.last.map({ scale.point($0, plot) }) else { return }
            func circle(_ d: CGFloat) -> Path { Path(ellipseIn: CGRect(x: end.x - d / 2, y: end.y - d / 2, width: d, height: d)) }
            let line = ink ?? Color.onGrade(last.grade)
            if look.ring {
                ctx.fill(circle(23), with: .color(dot ?? .grade(last.grade)))
                ctx.stroke(circle(18), with: .color(line), lineWidth: 5)
            } else {
                if let halo { ctx.fill(circle(17), with: .color(halo)) }
                ctx.fill(circle(11), with: .color(line))
            }
        }
        .padding(-Self.edge)
    }
}

/// Under the curve in each section's colour, blended only around a crossing, fading down.
private struct CurveFill: View {
    let curve: [GradeCurve.Point], stops: [GradeCurve.Stop], scale: PlotScale

    var body: some View {
        Canvas { ctx, size in
            let at = curve.map { scale.point($0, size) }
            guard let first = at.first, let last = at.last else { return }
            let area = Path { p in
                p.move(to: CGPoint(x: first.x, y: size.height))
                at.forEach { p.addLine(to: $0) }
                p.addLine(to: CGPoint(x: last.x, y: size.height))
                p.closeSubpath()
            }
            ctx.clipToLayer { $0.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [.black, .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))) }
            ctx.fill(area, with: .linearGradient(Gradient(stops: stops.map { .init(color: .grade($0.grade), location: $0.location) }),
                                                 startPoint: CGPoint(x: first.x, y: 0), endPoint: CGPoint(x: last.x, y: 0)))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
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

    /// Steps between two of `n` points: a line of about two points' length each on a phone's width, and no more than 12.
    static func steps(_ n: Int) -> Int { min(max(180 / max(n - 1, 1), 2), 12) }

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
