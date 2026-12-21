import Foundation

// Package 3 (design D): the statistics as pure functions. Callers pass `store.visibleGrades`, so a grade still hidden
// as a surprise is in no count, chart, difference, ranking or list. Days are Budapest's (Calendar.hu).

enum StatsPeriod: String, CaseIterable, Identifiable, Hashable {
    case days30, months3, year
    var id: Self { self }
    var title: String {
        switch self {
        case .days30: "30 nap"
        case .months3: "3 hónap"
        case .year: "Tanév"
        }
    }
}

/// Whole days: from `start`'s midnight through the end of `last`'s day.
struct DayRange: Hashable {
    var start: Date
    var last: Date
    /// The midnight after `last` (exclusive).
    var end: Date { last.adding(days: 1) }
    func contains(_ d: Date) -> Bool { d >= start && d < end }
    /// "márc. 18. – ápr. 16."
    var text: String { "\(start.hu("MMMd")) – \(last.hu("MMMd"))" }
}

enum StatsLogic {
    // MARK: Periods

    /// The last day the statistics cover: the last sync's (never past what's downloaded).
    static func lastDay(updated: Date) -> Date { updated.startOfDay }
    /// The data is from an earlier day than today.
    static func isStale(updated: Date, now: Date) -> Bool { updated.startOfDay < now.startOfDay }

    /// 1 September of the school year `day` is in.
    static func schoolYearStart(_ day: Date) -> Date {
        let c = Calendar.hu.dateComponents([.year, .month], from: day)
        return Calendar.hu.date(from: DateComponents(year: c.month! >= 9 ? c.year! : c.year! - 1, month: 9, day: 1))!
    }

    /// The period ending with `lastDay`, never before its school year. Three months back are calendar months: 31 May
    /// starts on 1 March (28 February + 1 day), not a day count.
    static func range(_ p: StatsPeriod, lastDay: Date) -> DayRange {
        let last = lastDay.startOfDay, year = schoolYearStart(last)
        let start = switch p {
        case .days30: last.adding(days: -29)
        case .months3: Calendar.hu.date(byAdding: .month, value: -3, to: last)!.startOfDay.adding(days: 1)
        case .year: year
        }
        return DayRange(start: max(start, year), last: last)
    }

    /// The calendar months `r` touches, each cut to the part inside `r`.
    static func months(of r: DayRange) -> [DayRange] {
        var out: [DayRange] = [], start = r.start
        while start < r.end {
            let month = Calendar.hu.dateInterval(of: .month, for: start)!
            let last = min(month.end.adding(days: -1).startOfDay, r.last)
            out.append(DayRange(start: start, last: last))
            start = month.end
        }
        return out
    }

    /// "március" for a whole month, "márc. 18–31." for part of one.
    static func monthTitle(_ r: DayRange) -> String {
        let month = Calendar.hu.dateInterval(of: .month, for: r.start)!
        if r.start == month.start && r.end == month.end { return r.start.hu("LLLL") }
        let day = { (d: Date) in Calendar.hu.component(.day, from: d) }
        return r.start == r.last ? "\(r.start.hu("MMM")) \(day(r.start))." : "\(r.start.hu("MMM")) \(day(r.start))–\(day(r.last))."
    }

    /// A month's label under the charts ("szept."): each month one equal slot, its label centred under it.
    static func slotLabel(_ r: DayRange) -> String { r.start.hu("LLL") }

    /// How many month labels fit across `width` points: about 34 pt each, 80 at the largest text sizes (measured).
    static func labelCapacity(width: Double, large: Bool) -> Int { width > 0 ? max(1, Int(width / (large ? 80 : 34))) : (large ? 3 : 7) }

    /// Every how many months a label is shown so that they fit; the newest month always labelled.
    static func labelStride(count: Int, capacity: Int) -> Int {
        count <= capacity ? 1 : Int((Double(count) / Double(max(1, capacity))).rounded(.up))
    }
    static func labelled(_ index: Int, count: Int, capacity: Int) -> Bool { (count - 1 - index) % labelStride(count: count, capacity: capacity) == 0 }

    /// The month slot under `x`: `count` equal slots across `plot`; nil outside it.
    static func slot(at x: Double, in plot: ClosedRange<Double>, count: Int) -> Int? {
        guard count > 0, plot.upperBound > plot.lowerBound, plot.contains(x) else { return nil }
        return min(count - 1, Int((x - plot.lowerBound) / (plot.upperBound - plot.lowerBound) * Double(count)))
    }

    /// A count axis with room above the highest bar: its top (even, at least 4) and the three ticks 0, half, top.
    static func countAxis(max: Int) -> (top: Int, ticks: [Int]) {
        let need = Double(max) * 1.15
        let top = [4, 6, 8, 10, 12, 16, 20, 24, 30, 40, 50, 60, 80, 100].first { Double($0) >= need } ?? Int((need / 50).rounded(.up)) * 50
        return (top, [0, top / 2, top])
    }

    /// "ápr. 16-ig"
    static func until(_ day: Date) -> String { "\(day.hu("MMM")) \(Calendar.hu.component(.day, from: day))-ig" }

    // MARK: Which grades count

    /// The grades the statistics count: mid-year 1–5 grades with a positive weight. Every count, distribution, monthly
    /// figure and own average, and the grade lists behind them, use this one rule.
    static func eligible(_ g: Grade) -> Bool { g.isMidYear && g.classicNumber != nil && (g.weight ?? 0) > 0 }
    static func eligible(_ grades: [Grade], in r: DayRange) -> [Grade] { grades.filter { eligible($0) && r.contains($0.date) } }
    /// Mid-year evaluations in `r` that no average counts (text, percentage, 0% or no weight).
    static func notCounted(_ grades: [Grade], in r: DayRange) -> [Grade] { grades.filter { $0.isMidYear && !eligible($0) && r.contains($0.date) } }

    /// Why a period has no own average, or nil when it has eligible grades: nothing at all, or only evaluations its
    /// weighted average leaves out (text, percentage, 0%).
    static func emptyNote(_ grades: [Grade], in r: DayRange, month: Bool = false) -> String? {
        if !eligible(grades, in: r).isEmpty { return nil }
        let here = month ? "Ebben a hónapban" : "Ebben az időszakban"
        // #148a the own (weighted) average has nothing; the cumulative one may still move (a 0% grade's fallback)
        if grades.contains(where: { $0.isMidYear && r.contains($0.date) }) { return "\(here) nincs az átlagba beszámító évközi jegy." }
        // #163 a half-year or year-end grade is an evaluation, not a mid-year one
        if grades.contains(where: { r.contains($0.date) }) { return "\(here) nincs évközi értékelés." }
        return "\(here) nincs értékelés."
    }

    // #147 A drill-down is a rule, not a list of ids: applied to the data as it is now, a corrected, deleted or new grade
    // (or absence) lands where it belongs.
    struct GradePick: Hashable {
        enum Kind: Hashable { case counted, grade(Int), weight(Int), notCounted }
        var kind: Kind
        var range: DayRange
        var subjectID: String?
    }

    static func grades(_ grades: [Grade], _ p: GradePick) -> [Grade] {
        let scope = grades.filter { p.subjectID == nil || $0.subject.id == p.subjectID }
        switch p.kind {
        case .counted: return eligible(scope, in: p.range)
        case .grade(let n): return eligible(scope, in: p.range).filter { $0.classicNumber == n }
        case .weight(let w): return eligible(scope, in: p.range).filter { $0.weight == w }
        case .notCounted: return notCounted(scope, in: p.range)
        }
    }

    struct AbsencePick: Hashable {
        enum Kind: Hashable { case all, missed(Absence.State), late }
        var kind: Kind
        var range: DayRange
        var subjectID: String?
    }

    static func absences(_ all: [Absence], _ p: AbsencePick) -> [Absence] {
        all.filter { a in
            guard p.range.contains(a.date), p.subjectID == nil || a.subject.id == p.subjectID else { return false }
            switch p.kind {
            case .all: return true
            case .missed(let s): return !a.late && a.state == s
            case .late: return a.late
            }
        }
    }

    // #146 Data a failed download left in place (Snapshot.failed): shown, but never as fresh.

    /// The absences' note when the last sync couldn't download them.
    static func absencesNote(_ s: Snapshot) -> String? {
        s.failed.contains("absences") ? ListState.staleNote(failed: true, isEmpty: s.absences.isEmpty) : nil
    }
    static func classAveragesCurrent(_ s: Snapshot) -> Bool { !s.failed.contains("classAverages") }
    /// "jelenlegi osztályátlag", or what it is when the last sync kept the earlier one.
    static func classAverageName(current: Bool) -> String { current ? "jelenlegi osztályátlag" : "korábban letöltött osztályátlag" }
    /// The title of Jegyek's and a subject's class average row (#146a).
    static func classAverageTitle(current: Bool) -> String { current ? "Osztályátlag" : "Korábban letöltött osztályátlag" }
    static let classAveragesNote = "Az osztályátlagot nem sikerült frissíteni; a korábban letöltött érték látszik."

    /// A period's own average: its eligible grades' weighted mean, without the fallback; nil without any.
    static func ownAverage(_ grades: [Grade]) -> Double? {
        var mean = WeightedMean()
        for g in grades where eligible(g) { mean.add(g) }
        return mean.value
    }

    /// How many of each 1–5 (index 1…5).
    static func distribution(_ grades: [Grade]) -> [Int] {
        var d = [Int](repeating: 0, count: 6)
        for g in grades where eligible(g) { d[g.classicNumber!] += 1 }
        return d
    }

    /// Eligible grades by weight, the lightest first.
    static func weights(_ grades: [Grade]) -> [(weight: Int, count: Int)] {
        Dictionary(grouping: grades.filter(eligible), by: { $0.weight! }).map { ($0.key, $0.value.count) }.sorted { $0.weight < $1.weight }
    }

    // MARK: Averages over time

    /// The overall average (Jegyek's "Összesített átlag", its fallbacks included) as it stood at the end of `day`.
    static func overall(_ running: [(date: Date, value: Double)], atEndOf day: Date) -> Double? {
        let end = day.startOfDay.adding(days: 1)
        return running.last { $0.date < end }?.value
    }

    /// A period's chart: its own points, after the value it started from (on the range's first day), if there was one.
    static func chartPoints(_ running: [(date: Date, value: Double)], _ r: DayRange) -> [(date: Date, value: Double)] {
        let inside = running.filter { r.contains($0.date) }
        guard let first = inside.first, first.date > r.start, let before = running.last(where: { $0.date < r.start }) else { return inside }
        return [(r.start, before.value)] + inside
    }

    // MARK: Changes (design C's rules)

    enum Change: Equatable {
        /// Not a single eligible grade yet.
        case noData
        /// No eligible grade in the period.
        case noNewGrades
        /// Too little before the period (or in it) for a fair comparison.
        case insufficientHistory
        /// Less than ±0,05 as shown (`isMeaningful`).
        case unchanged(from: Date, before: Double, after: Double)
        case changed(from: Date, before: Double, after: Double)
        /// #162 No eligible (weighted mid-year) grade in the period, yet the cumulative average moved: a half-year or
        /// year-end grade, or a subject's fallback (a 0% or weightless grade). `cause`: what the period's grades show,
        /// nil when they don't say one thing (#162a).
        case notMidYear(from: Date, before: Double, after: Double, cause: String?)

        var delta: Double? {
            switch self {
            case let .unchanged(_, b, a), let .changed(_, b, a), let .notMidYear(_, b, a, _): a - b
            default: nil
            }
        }
        var from: Date? {
            switch self {
            case let .unchanged(f, _, _), let .changed(f, _, _), let .notMidYear(f, _, _, _): f
            default: nil
            }
        }
        /// Why there is no number, in Hungarian; nil when there is one.
        var reason: String? {
            switch self {
            case .noData: "Még nincs jegy."
            case .noNewGrades: "Nincs új súlyozott évközi jegy."
            case .insufficientHistory: "Kevés adat az összevetéshez."
            case .unchanged, .changed, .notMidYear: nil
            }
        }
        /// What moved the average, when it isn't new weighted grades.
        var note: String? { if case let .notMidYear(_, _, _, cause) = self { cause } else { nil } }
    }

    static let minOverallBefore = 5, minOverallNew = 3, minSubjectBefore = 3, minDays = 14

    /// #145 A change counts from ±0,05 as shown (to the hundredth), so a displayed "+0,05" is never "unchanged", whatever
    /// the binary fraction underneath (4,05 − 4 = 0,04999…).
    static func isMeaningful(_ delta: Double) -> Bool { abs((delta * 100).rounded()) >= 5 }

    /// Where a period's comparison starts: its first day. A period starting with the school year has nothing before it:
    /// it compares from the 1st of the month after the year's 5th eligible grade.
    static func comparisonStart(_ r: DayRange, grades: [Grade]) -> Date? {
        let year = schoolYearStart(r.last)
        guard r.start <= year else { return r.start }
        let e = grades.filter { eligible($0) && $0.date >= year }.sorted { $0.date < $1.date }
        guard e.count >= minOverallBefore else { return nil }
        return Calendar.hu.dateInterval(of: .month, for: e[minOverallBefore - 1].date)!.end
    }

    /// The overall average's change over the period: from the value before it to the value at its end.
    static func overallChange(_ grades: [Grade], running: [(date: Date, value: Double)], in r: DayRange) -> Change {
        let e = grades.filter(eligible)
        guard e.contains(where: { $0.date < r.end }) else { return .noData }
        guard e.contains(where: { r.contains($0.date) }) else {
            // the cumulative may still have moved through a fallback (#162): said as such, not as "nothing new"
            if let before = running.last(where: { $0.date < r.start })?.value, let after = overall(running, atEndOf: r.last),
               isMeaningful(after - before) {
                return .notMidYear(from: r.start, before: before, after: after, cause: movedBy(grades, in: r))
            }
            return .noNewGrades
        }
        guard let from = comparisonStart(r, grades: grades), from <= r.last.adding(days: -minDays),
              e.filter({ $0.date < from }).count >= minOverallBefore,
              e.filter({ $0.date >= from && $0.date < r.end }).count >= minOverallNew,
              let before = running.last(where: { $0.date < from })?.value, let after = overall(running, atEndOf: r.last)
        else { return .insufficientHistory }
        return isMeaningful(after - before) ? .changed(from: from, before: before, after: after) : .unchanged(from: from, before: before, after: after)
    }

    /// #162a What moved the overall without a weighted mid-year grade, as far as the period's 1–5 grades say: only
    /// term grades (their weight whatever it is), or only 0% / weightless ones; nil for a mix, or nothing to tell.
    static func movedBy(_ grades: [Grade], in r: DayRange) -> String? {
        let here = grades.filter { $0.classicNumber != nil && r.contains($0.date) }
        guard !here.isEmpty else { return nil }
        if here.allSatisfy({ $0.term == .half }) { return "félévi jegy miatt" }
        if here.allSatisfy({ $0.term == .end }) { return "év végi jegy miatt" }
        if here.allSatisfy({ $0.term != nil }) { return "félévi és év végi jegy miatt" }
        if here.allSatisfy({ ($0.weight ?? 0) <= 0 }) { return "súly nélküli jegy miatt" }
        return nil
    }

    /// One subject's change over the period; `all`: every visible grade (a school-year period's comparison start).
    static func subjectChange(_ subject: [Grade], all: [Grade], in r: DayRange) -> Change {
        let e = subject.filter(eligible)
        guard e.contains(where: { $0.date < r.end }) else { return .noData }
        guard e.contains(where: { r.contains($0.date) }) else { return .noNewGrades }
        guard let from = comparisonStart(r, grades: all), from <= r.last.adding(days: -minDays),
              e.filter({ $0.date < from }).count >= minSubjectBefore, e.contains(where: { $0.date >= from && $0.date < r.end }),
              let before = subject.filter({ $0.date < from }).average, let after = subject.filter({ $0.date < r.end }).average
        else { return .insufficientHistory }
        return isMeaningful(after - before) ? .changed(from: from, before: before, after: after) : .unchanged(from: from, before: before, after: after)
    }

    struct SubjectRow: Identifiable {
        var subject: Subject
        /// The subject's average now (its badge's value).
        var average: Double
        /// Eligible grades in the period.
        var count: Int
        var change: Change
        /// The current class average.
        var classAverage: Double?
        var id: String { subject.id }
    }

    /// Every subject with an average.
    static func subjectRows(_ grades: [Grade], classAverages: [String: Double]?, in r: DayRange) -> [SubjectRow] {
        GradesLogic.subjects(grades).compactMap { s in
            guard let a = s.grades.filter({ $0.date < r.end }).average else { return nil }
            return SubjectRow(subject: s.subject, average: a, count: eligible(s.grades, in: r).count,
                              change: subjectChange(s.grades, all: grades, in: r), classAverage: classAverages?[s.subject.id])
        }
    }

    /// The largest rise and fall among `rows`; equal ones (to the hundredth shown) all, at most 3.
    static func biggest(_ rows: [SubjectRow]) -> (up: [SubjectRow], down: [SubjectRow]) {
        let changed = rows.filter { if case .changed = $0.change { true } else { false } }
        let key = { (r: SubjectRow) in (r.change.delta! * 100).rounded() }
        let top = { (rows: [SubjectRow], best: Double?) in Array(rows.filter { best != nil && key($0) == best }.prefix(3)) }
        let up = changed.filter { $0.change.delta! > 0 }, down = changed.filter { $0.change.delta! < 0 }
        return (top(up, up.map(key).max()), top(down, down.map(key).min()))
    }

    /// What the overview says instead of a biggest change.
    static func changesNote(_ rows: [SubjectRow]) -> String? {
        let top = biggest(rows)
        if !top.up.isEmpty || !top.down.isEmpty { return nil }
        if rows.contains(where: { $0.change.delta != nil }) { return "Nincs érdemi változás ebben az időszakban." }
        if !rows.isEmpty && rows.allSatisfy({ $0.change == .noNewGrades }) { return "Ebben az időszakban nincs új súlyozott évközi jegy." }
        return "Kevés adat az összevetéshez."
    }

    /// A Javuló / Romló list with nothing in it: no such change, or nothing to compare.
    static func directionNote(_ rows: [SubjectRow], _ sort: Sort) -> String? {
        guard sort == .improvement || sort == .decline, sorted(rows, by: sort).ranked.isEmpty else { return nil }
        guard rows.contains(where: { $0.change.delta != nil }) else { return "Kevés adat az összevetéshez." }
        return sort == .improvement ? "Ebben az időszakban nem volt jelentős javulás." : "Ebben az időszakban nem volt jelentős romlás."
    }

    enum Sort: String, CaseIterable, Identifiable {
        case average, improvement, decline, count
        var id: Self { self }
        var title: String {
            switch self {
            case .average: "Átlag"
            case .improvement: "Javuló"
            case .decline: "Romló"
            case .count: "Jegyszám"
            }
        }
    }

    /// #142 Átlag and Jegyszám: every subject in order. Javuló / Romló: only meaningful changes that way, the largest
    /// first; `unranked`: the subjects without a comparison (an unchanged one or one going the other way is in neither).
    static func sorted(_ rows: [SubjectRow], by sort: Sort) -> (ranked: [SubjectRow], unranked: [SubjectRow]) {
        let name = { (r: SubjectRow) in r.subject.name }
        switch sort {
        case .average: return (rows.sorted { ($0.average, name($1)) > ($1.average, name($0)) }, [])
        case .count: return (rows.sorted { ($0.count, name($1)) > ($1.count, name($0)) }, [])
        case .improvement, .decline:
            let up = sort == .improvement
            let ranked = rows.filter { if case .changed = $0.change { ($0.change.delta! > 0) == up } else { false } }
            return (ranked.sorted { up ? ($0.change.delta!, name($1)) > ($1.change.delta!, name($0)) : ($0.change.delta!, name($0)) < ($1.change.delta!, name($1)) },
                    rows.filter { $0.change.delta == nil }.sorted { name($0) < name($1) })
        }
    }

    // MARK: Months

    struct Month: Identifiable {
        var range: DayRange
        /// Its eligible grades, oldest first.
        var grades: [Grade]
        var distribution: [Int]
        var own: Double?
        /// The (overall or subject) average at the end of `range`.
        var average: Double?
        /// How that average moved during `range`; nil without enough eligible grades before it or without any grade in it.
        var change: Double?
        var id: Date { range.start }
        var title: String { StatsLogic.monthTitle(range) }
        var isWhole: Bool { Calendar.hu.dateInterval(of: .month, for: range.start)!.end == range.end }
    }

    /// The period's months. `scope`: the grades counted (all, or one subject's); `average(day)`: the matching average at
    /// the end of `day`; `minBefore`: eligible grades needed before a month for its change.
    static func months(_ scope: [Grade], in r: DayRange, average: (Date) -> Double?, minBefore: Int) -> [Month] {
        let e = scope.filter(eligible).sorted { $0.date < $1.date }
        return months(of: r).map { m in
            let inside = e.filter { m.contains($0.date) }, now = average(m.last)
            let before = e.filter { $0.date < m.start }.count >= minBefore ? average(m.start.adding(days: -1)) : nil
            // #148a the average at the end moves with any grade in the month (a 0% one through the fallback too)
            let touched = scope.contains { m.contains($0.date) }
            return Month(range: m, grades: inside, distribution: distribution(inside), own: ownAverage(inside), average: now,
                         change: touched ? now.flatMap { n in before.map { n - $0 } } : nil)
        }
    }

    /// The highest and lowest own averages among months with at least 5 grades, when there are 3 such months and they
    /// differ; equal ones (to the hundredth shown) all.
    static func extremes(_ months: [Month]) -> (best: [Month], worst: [Month])? {
        let ok = months.filter { $0.grades.count >= 5 && $0.own != nil }
        guard ok.count >= 3 else { return nil }
        let key = { (m: Month) in (m.own! * 100).rounded() }
        let hi = ok.map(key).max()!, lo = ok.map(key).min()!
        guard hi > lo else { return nil }
        return (ok.filter { key($0) == hi }, ok.filter { key($0) == lo })
    }

    // MARK: Subject extras

    struct NextGrade: Equatable {
        var grade: Int
        var threshold: Double
        /// #168 The average shows as the boundary (4,4975 as 4,50) but is below it: said, so the two don't seem to clash.
        var justBelow = false
        /// "A négyes határa", "Az ötös határa"
        var title: String { "\(grade == 5 ? "Az" : "A") \(["", "egyes", "kettes", "hármas", "négyes", "ötös"][grade]) határa" }
    }

    /// The next grade up at the student's own rounding, from the subject's weighted average (none on a fallback).
    static func nextGrade(_ subject: [Grade], rounding r: Rounding) -> NextGrade? {
        guard subject.contains(where: { $0.countsInAverage && ($0.weight ?? 0) > 0 }), let a = subject.average else { return nil }
        let g = r.grade(a)
        guard g < 5 else { return nil }
        let t = r.threshold(g)
        return NextGrade(grade: g + 1, threshold: t, justBelow: a.hu2 == t.hu2)
    }

    /// #164 A month's grades in words, the best first, only the ones there: "3 ötös · 2 négyes · 1 egyes".
    static func breakdown(_ distribution: [Int]) -> String {
        [5, 4, 3, 2, 1].filter { distribution[$0] > 0 }
            .map { "\(distribution[$0]) \(["", "egyes", "kettes", "hármas", "négyes", "ötös"][$0])" }.joined(separator: " · ")
    }

    struct ClassComparison {
        var rows: [(subject: Subject, mine: Double, theirs: Double)]
        var mine: Double, theirs: Double
        var difference: Double { mine - theirs }
        /// Subjects with an average of the student's: more than `rows` when some have no class average.
        var subjects: Int
        /// #161 What it's made of, where it's shown: "9 közös tantárgy alapján".
        var scope: String { "\(rows.count) közös tantárgy alapján" }
    }

    /// The student's and the class's averages over the same subjects: those with both.
    static func classComparison(_ grades: [Grade], classAverages: [String: Double]?) -> ClassComparison? {
        guard let classAverages else { return nil }
        let mine = GradesLogic.subjects(grades).compactMap { s in s.grades.average.map { (s.subject, $0) } }
        let rows = mine.compactMap { s, a in classAverages[s.id].map { (subject: s, mine: a, theirs: $0) } }
        guard !rows.isEmpty else { return nil }
        let avg = { (v: [Double]) in v.reduce(0, +) / Double(v.count) }
        return ClassComparison(rows: rows.sorted { ($0.mine - $0.theirs) > ($1.mine - $1.theirs) },
                               mine: avg(rows.map(\.mine)), theirs: avg(rows.map(\.theirs)), subjects: mine.count)
    }

    // MARK: Absences

    struct AbsenceMonth: Identifiable {
        var range: DayRange
        var items: [Absence]
        var stats: AbsenceStats
        var id: Date { range.start }
        var title: String { StatsLogic.monthTitle(range) }
        var missed: Int { stats.justified + stats.unjustified + stats.pending }
    }

    static func absenceMonths(_ all: [Absence], in r: DayRange) -> [AbsenceMonth] {
        months(of: r).map { m in
            let items = all.filter { m.contains($0.date) }
            return AbsenceMonth(range: m, items: items, stats: AbsenceStats(items))
        }
    }

    /// Missed lessons and lateness by subject in `r`, the most missed first.
    static func absenceSubjects(_ all: [Absence], in r: DayRange) -> [(subject: Subject, stats: AbsenceStats, items: [Absence])] {
        Dictionary(grouping: all.filter { r.contains($0.date) }, by: \.subject.id).values
            .map { ($0[0].subject, AbsenceStats($0), $0) }
            .sorted { a, b in
                let x = a.stats.justified + a.stats.unjustified + a.stats.pending, y = b.stats.justified + b.stats.unjustified + b.stats.pending
                return (x, a.stats.lateMinutes, b.subject.name) > (y, b.stats.lateMinutes, a.subject.name)
            }
    }
}

extension Double {
    /// A signed difference: "+0,40", "−0,21" (a minus sign), "0,00".
    var signedHu2: String {
        let r = (self * 100).rounded() / 100
        return r == 0 ? "0,00" : (r > 0 ? "+" : "−") + abs(r).hu2
    }
}
