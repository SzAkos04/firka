import SwiftUI

// A subject's goal ("Cél"): which grades reach it.

extension Array where Element == Grade {
    /// How many grades of this value and weight bring the subject's average to `target`: 0 when it is reached, nil when
    /// that grade never does it or more than 20 would be needed. Only counted grades count, not a fallback average.
    func needed(_ grade: Int, weight: Int, toReach target: Double) -> Int? {
        var mean = WeightedMean()
        for g in self where g.countsInAverage { mean.add(g) }
        for count in 0...20 {
            if let v = mean.value, v >= target { return count }
            mean.add(grade, weight: weight)
        }
        return nil
    }

    /// Each grade that reaches `target` and how many of it, the best first; reached already, the first count is 0.
    func ways(weight: Int, toReach target: Double) -> [(grade: Int, count: Int)] {
        (1...5).reversed().compactMap { n in needed(n, weight: weight, toReach: target).map { (n, $0) } }
    }
}

extension OwnMarks.Goal {
    /// The average to reach: a grade's is the lowest that rounds to it by the student's limits.
    func target(_ r: Rounding) -> Double {
        switch self {
        case .grade(let n): r.threshold(Swift.min(Swift.max(n, 2), 5) - 1)
        case .average(let a): a
        }
    }

    /// The next better grade than the current one.
    static func suggested(for grades: [Grade], rounding r: Rounding) -> Self {
        .grade(grades.average.map { Swift.min(r.grade($0) + 1, 5) } ?? 5)
    }

    /// The same aim as an average: up to the next 0,05, within 1,50…5,00.
    func asAverage(_ r: Rounding) -> Self {
        let hundredths = Int((target(r) * 100).rounded())
        return .average(Double(Swift.min(Swift.max((hundredths + 4) / 5 * 5, 150), 500)) / 100)
    }

    /// The grade the aim rounds to, 2…5.
    func asGrade(_ r: Rounding) -> Self { .grade(Swift.min(Swift.max(r.grade(target(r)), 2), 5)) }
}

/// The subject page's "Cél": the goal and the grades that reach it, at the weight picked in "Mi lenne, ha…".
struct GoalSection: View {
    let subject: Subject
    let grades: [Grade]  // the subject's revealed ones: a surprise grade isn't given away
    let weight: Int
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let r = store.rounding
        let goal = OwnMarks.shared.goals[subject.id]
        let ways = goal.map { grades.ways(weight: weight, toReach: $0.target(r)) } ?? []
        let reached = ways.first?.count == 0
        Section {
            if let goal {
                Picker("A cél fajtája", selection: Binding(get: { if case .grade = goal { true } else { false } },
                                                           set: { set($0 ? goal.asGrade(r) : goal.asAverage(r)) })) {
                    Text("Jegy").tag(true)
                    Text("Átlag").tag(false)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("goalKind")
                stepper(goal, r)
                if reached {
                    Text("Megvan a célod, tartsd meg!").accessibilityIdentifier("goalReached")
                } else if ways.isEmpty {
                    Text("Ez 20 jegyen belül egyik jeggyel sem érhető el.").accessibilityIdentifier("goalImpossible")
                } else {
                    ForEach(ways, id: \.grade) { w in
                        Text("Még \(w.count) db \(gradeNames[w.grade].unbroken) kell hozzá").monospacedDigit()  // "5-ös" stays on one line
                            .accessibilityLabel("Még \(w.count) db \(gradeNames[w.grade]) kell hozzá").accessibilityIdentifier("goalRow")
                    }
                }
                Button(role: .destructive) { set(nil) } label: { DestructiveLabel("Cél törlése") }.accessibilityIdentifier("goalRemove")
            } else {
                Button("Cél kitűzése") { set(.suggested(for: grades, rounding: r)) }
                    .accentAction()
                    .accessibilityIdentifier("goalSet")
            }
        } header: {
            SectionTitle("Cél")
        } footer: { Note {
            if goal != nil, !reached, ways.count > 1 || weight != 100 {
                VStack(alignment: .leading) {
                    if ways.count > 1 { Text("Bármelyik sor elég hozzá.") }
                    if weight != 100 { Text("\(weight)%-os jegyekkel számolva.").accessibilityIdentifier("goalWeight") }
                }
            }
        } }
    }

    /// Saved at once; nil removes it.
    private func set(_ goal: OwnMarks.Goal?) { OwnMarks.shared.goals[subject.id] = goal }

    /// The goal in words, its − and + beside it; at accessibility sizes under it, so the number isn't cut.
    @ViewBuilder
    private func stepper(_ goal: OwnMarks.Goal, _ r: Rounding) -> some View {
        let (title, note, number, range, step): (String, String?, Int, ClosedRange<Int>, Int) = switch goal {
        case .grade(let n): ("Célod: \(gradeNames[min(max(n, 2), 5)])", "\(goal.target(r).hu2) átlagtól", n, 2...5, 1)
        case .average(let a): ("Célod: \(a.hu2)", nil, Int((a * 100).rounded()), 150...500, 5)
        }
        let value = Binding(get: { number }, set: { set(note == nil ? .average(Double($0) / 100) : .grade($0)) })
        let label = VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            if let note { Text(note).font(.subheadline).foregroundStyle(.second) }
        }
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                label
                Stepper(title, value: value, in: range, step: step).labelsHidden().accessibilityIdentifier("goalStepper")
            }
        } else {
            Stepper(value: value, in: range, step: step) { label }.accessibilityIdentifier("goalStepper")
        }
    }
}
