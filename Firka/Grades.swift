import Foundation


extension Grade {
    var isClassic: Bool { value == .grade }
    /// A classic grade's value when it is one (1–5); anything else from the server stays out of every average.
    var classicNumber: Int? { isClassic ? number.flatMap { (1...5).contains($0) ? $0 : nil } : nil }
    /// firka/KRÉTA rule: only weighted 1–5 grades count towards averages (a negative weight is no weight).
    var countsInAverage: Bool { (weight ?? -1) >= 0 && classicNumber != nil }
    /// The value a subject falls back on without counted grades (a weightless half-year grade, a 0% one), unless its
    /// weight is negative (malformed).
    var fallbackNumber: Int? { (weight ?? 0) >= 0 ? classicNumber : nil }
    var isMidYear: Bool { kind == .midYear }
    /// 1–5 for coloring; nil for text grades.
    var level: Int? {
        if isClassic { return classicNumber }
        if value == .percent, let n = number { return n >= 90 ? 5 : n >= 75 ? 4 : n >= 60 ? 3 : n >= 50 ? 2 : 1 }
        return nil
    }
}

extension Array where Element == Grade {
    /// Weighted average; falls back to the latest classic (e.g. half-year) grade, as firka does.
    var average: Double? {
        var sum = 0.0, weights = 0.0
        var fallback: Int?
        for g in self.sorted(by: { $0.date < $1.date }) {
            if let n = g.fallbackNumber { fallback = n }
            guard g.countsInAverage else { continue }
            let w = Double(g.weight!) / 100
            sum += Double(g.number!) * w
            weights += w
        }
        if weights > 0 { return sum / weights }
        return fallback.map(Double.init)
    }

    /// How many of these grades the average is made of ("N jegy alapján", "Jegyek száma").
    var countedInAverage: Int { filter(\.countsInAverage).count }

    /// The weighted average with some made-up 100% grades added ("mi lenne, ha…").
    func average(adding extra: [WhatIf]) -> Double? {
        guard !extra.isEmpty else { return average }
        var sum = extra.reduce(0.0) { $0 + Double($1.grade) * Double($1.weight) / 100 }, weights = extra.reduce(0.0) { $0 + Double($1.weight) / 100 }
        for g in self where g.countsInAverage {
            let w = Double(g.weight!) / 100
            sum += Double(g.number!) * w
            weights += w
        }
        return sum / weights
    }

    /// Mean of subject averages (firka's "összesített átlag").
    var overallAverage: Double? {
        let avgs = Dictionary(grouping: filter(\.isClassic), by: \.subject.id).values.compactMap(\.average)
        return avgs.isEmpty ? nil : avgs.reduce(0, +) / Double(avgs.count)
    }

    /// The overall average (as the badge counts it) after each moment a grade came, for the overall chart.
    /// One pass in time order, each subject's `average` kept up to date (weighted sum, or its latest grade as the
    /// fallback): the same as recounting every subject at each moment, without the O(n²) recount.
    var overallRunning: [(date: Date, value: Double)] {
        var subjects: [String: (sum: Double, weights: Double, fallback: Int?)] = [:]
        var out: [(date: Date, value: Double)] = []
        for g in filter(\.isClassic).sorted(by: { $0.date < $1.date }) {
            var s = subjects[g.subject.id] ?? (0, 0, nil)
            if let n = g.fallbackNumber { s.fallback = n }
            if g.countsInAverage {
                let w = Double(g.weight!) / 100
                s.sum += Double(g.number!) * w
                s.weights += w
            }
            subjects[g.subject.id] = s
            let avgs = subjects.values.compactMap { $0.weights > 0 ? $0.sum / $0.weights : $0.fallback.map(Double.init) }
            guard !avgs.isEmpty else { continue }
            if out.last?.date == g.date { out.removeLast() }  // one point per moment: after all of its grades
            out.append((g.date, avgs.reduce(0, +) / Double(avgs.count)))
        }
        return out
    }

    /// Whoever gave the newest grade: the subject's teacher now.
    var teacher: String? { self.max { $0.date < $1.date }?.teacher }

    /// Running weighted average after each grade, for charts.
    var runningAverage: [(date: Date, value: Double)] {
        var sum = 0.0, w = 0.0
        var out: [(date: Date, value: Double)] = []
        for g in sorted(by: { $0.date < $1.date }) where g.countsInAverage {
            let weight = Double(g.weight!) / 100
            sum += Double(g.number!) * weight
            w += weight
            guard w > 0 else { continue }  // 0% weighted grades alone have no average
            if out.last?.date == g.date { out.removeLast() }  // one point per moment: the average after all of them
            out.append((g.date, sum / w))
        }
        return out
    }
}

/// firka's rounding thresholds: an average below `n + t[n-1]` rounds to n (n = 1…4), otherwise 5.
struct Rounding: Equatable {
    var t: [Double] = [0.5, 0.5, 0.5, 0.5]

    func grade(_ v: Double) -> Int {
        for n in 1...4 where v < Double(n) + t[n - 1] { return n }
        return 5
    }

    static func load() -> Rounding {
        Rounding(t: (1...4).map { UserDefaults.standard.object(forKey: Pref.rounding($0)) as? Double ?? 0.5 })
    }

    func save() {
        for (i, v) in t.enumerated() { UserDefaults.standard.set(v, forKey: Pref.rounding(i + 1)) }
    }
}

extension Array where Element == Grade {
    /// Mean of the subject averages rounded to whole grades: the expected report-card average.
    func reportCardAverage(_ r: Rounding) -> Double? {
        let grades = Dictionary(grouping: filter(\.isClassic), by: \.subject.id).values.compactMap(\.average).map(r.grade)
        return grades.isEmpty ? nil : Double(grades.reduce(0, +)) / Double(grades.count)
    }
}

extension Double {
    /// "4,39"
    var hu2: String { formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "hu_HU"))) }
}

/// A "Mi lenne, ha…" grade and its weight in percent.
struct WhatIf: Hashable {
    var grade: Int
    var weight = 100
    init(_ grade: Int, weight: Int = 100) { self.grade = grade; self.weight = weight }
}

/// The line shown under a surprise grade once it's revealed: what it did to the subject average.
struct RevealNote: Equatable {
    var text: String
    var good: Bool  // 4–5: shown in the accent color with a sparkle; otherwise neutral
}

extension Grade {
    /// `previous`: the subject's grades already visible before this one.
    func revealNote(previous: [Grade], rounding r: Rounding) -> RevealNote? {
        if value == .percent, let n = number {
            // percentages: their own plain mean in the subject, apart from the 1–5 average
            let before = previous.filter { $0.value == .percent }.compactMap(\.number)
            let good = (level ?? 0) >= 4
            guard !before.isEmpty else { return RevealNote(text: "Eredmény: \(n)%", good: good) }
            // in Double, clamped: an odd value from the server mustn't trap on Int overflow
            let pct = { (xs: [Int]) in Int(min(max((xs.reduce(0.0) { $0 + Double($1) } / Double(xs.count)).rounded(), -1e15), 1e15)) }
            return RevealNote(text: "Átlag \(pct(before))% → \(pct(before + [n]))%", good: good)
        }
        guard countsInAverage, let n = number else {
            if level == nil, let s = text { return RevealNote(text: s, good: false) }  // text grade
            return nil  // e.g. half-year grade without weight
        }
        let after = previous + [self]
        let counted = after.filter(\.countsInAverage)
        if n == 5, counted.count > 1, counted.allSatisfy({ $0.number == 5 }) {
            return RevealNote(text: "Hibátlan maradt: \(counted.count)/\(counted.count) ötös", good: true)
        }
        guard let a = after.average else { return nil }
        guard let b = previous.average else { return RevealNote(text: "Átlag: \(a.hu2)", good: n >= 4) }

        if n >= 4 {
            if a > b + 0.005 { return RevealNote(text: "Átlag \(b.hu2) → \(a.hu2) ▲", good: true) }
            if abs(a - b) <= 0.005 { return RevealNote(text: "Átlag \(a.hu2), tartod a szintet", good: true) }
            return RevealNote(text: "Átlag \(b.hu2) → \(a.hu2)", good: true)
        }

        // Low grade: no fuss, just how many 100% fives bring the expected grade back.
        var text = "Átlag \(b.hu2) → \(a.hu2)"
        let was = r.grade(b)
        if r.grade(a) < was, was >= 2 {
            let target = Double(was - 1) + r.t[was - 2]
            var sum = counted.reduce(0.0) { $0 + Double($1.number!) * Double($1.weight!) / 100 }
            var weight = counted.reduce(0.0) { $0 + Double($1.weight!) / 100 }
            for k in 1...10 {
                sum += 5; weight += 1
                if sum / weight >= target {
                    text += " · \(k) ötössel újra \(was)-\(["es", "es", "as", "es", "ös"][was - 1])"
                    break
                }
            }
        }
        return RevealNote(text: text, good: false)
    }
}

// MARK: - Report card (félévi / év végi jegyek)

enum Term { case half, end }

struct ReportRow: Identifiable {
    var subject: Subject
    var half: Grade?
    var end: Grade?
    /// Expected grade for the next term without a grade yet, from the current mid-year average.
    var expected: Int?
    var id: String { subject.id }
}

extension Grade {
    var term: Term? {
        switch kind {
        case .halfYear: .half
        case .yearEnd: .end
        default: nil
        }
    }
}

extension Array where Element == Grade {
    /// One row per subject. `upcoming` is the term still without grades (first the half-year, then the year end).
    func reportCard(_ r: Rounding) -> (rows: [ReportRow], upcoming: Term?) {
        let upcoming: Term? = !contains { $0.term == .half } ? .half : !contains { $0.term == .end } ? .end : nil
        let rows = Dictionary(grouping: self, by: \.subject.id).values.map { g in
            let latest = { (t: Term) in g.filter { $0.term == t }.max { $0.date < $1.date } }
            let row = ReportRow(subject: g[0].subject, half: latest(.half), end: latest(.end))
            let missing = upcoming == .half ? row.half == nil : upcoming == .end ? row.end == nil : false
            let avg = g.filter(\.isMidYear).average
            return ReportRow(subject: row.subject, half: row.half, end: row.end,
                             expected: missing ? avg.map(r.grade) : nil)
        }
        .sorted { ($0.subject.order ?? 0, $0.subject.raw) < ($1.subject.order ?? 0, $1.subject.raw) }
        return (rows, upcoming)
    }
}

// MARK: - University (Neptun): credits instead of weights

/// A term's averages as Hungarian universities count them (51/2007. Korm. rendelet):
/// súlyozott tanulmányi átlag, kreditindex, korrigált kreditindex.
struct CreditAverages: Equatable {
    var taken = 0.0, completed = 0.0, gradedCredits = 0.0
    var average: Double?
    var creditIndex = 0.0
    var correctedCreditIndex = 0.0
    var incomplete = false
    /// Credits of courses with no result yet: the indexes count only what's in so far.
    var awaiting = 0.0

    /// One grade per subject of the term, with its credits; no grade yet counts as taken, not completed.
    /// Completed: Neptun's `passed`, else a grade of 2+; a passed text result (Aláírva) completes its credits outside
    /// the average. A course without credits is left out and marks the summary `incomplete` (BME's rules UNVERIFIED).
    init(_ grades: [Grade]) {
        var points = 0.0
        for g in grades {
            guard let credit = g.credit else { incomplete = true; continue }
            taken += credit
            if g.number == nil, g.text == nil, g.passed == nil { awaiting += credit }
            guard g.passed ?? ((g.number ?? 0) >= 2) else { continue }
            completed += credit
            if let n = g.number, n >= 2 { points += credit * Double(n); gradedCredits += credit }
        }
        average = gradedCredits > 0 ? points / gradedCredits : nil
        creditIndex = points / 30
        correctedCreditIndex = taken > 0 ? creditIndex * completed / taken : 0
    }
}

extension Double {
    /// Credits as Hungarian text: "3", "2,5".
    var creditText: String { formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "hu_HU"))) }
}

/// #127 The average chart coloured by its value, at the student's own rounding thresholds (`Rounding.grade`): the curve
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
                // within its two data points, as the maths says (a flat stretch stays exactly on its value, #133)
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
                let level = Double(max(g, next) - 1) + rounding.t[max(g, next) - 2]  // the threshold of the higher of the two
                let cut = Point(x: from.x + (level - from.y) / (b.y - from.y) * (b.x - from.x), y: level)
                runs[runs.count - 1].points.append(cut)
                runs.append(Run(grade: next, points: [cut]))
                from = cut
            }
            runs[runs.count - 1].points.append(b)
        }
        return runs
    }

    /// The fill's colours (design C): each section's own, blended over `soft` (a share of the width) on either side of a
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
