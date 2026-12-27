import Foundation

// Counting the year. A number another screen shows too is counted by that screen's own function.

extension YearRecap {
    /// nil: there is no recap (a university account, no final grades). `visible`: the revealed grades only. `syncFailed`: the last
    /// sync as a whole, so nothing in `data` is of it.
    static func make(_ data: Snapshot, visible: [Grade], syncFailed: Bool = false) -> YearRecap? {
        // one order whatever the data's, so ties always fall the same way
        let grades = visible.sorted(by: Grade.inTime)
        guard !data.university, let final = grades.first(where: { $0.kind == .yearEnd }) else { return nil }
        let year = yearStart(final)
        let counted = grades.filter(StatsLogic.eligible)
        // the finals kept over a failed download into the next school year: what came without them is that year's
        let nextYear = data.failed.contains("grades") && data.updated.map(StatsLogic.schoolYearStart) != year
        let absences = nextYear ? [] : data.absences.filter { StatsLogic.schoolYearStart($0.date) == year }
        // the subjects with a counted grade, in KRÉTA's order; each with the average Jegyek shows for it
        let subjects = GradesLogic.subjects(grades).filter { $0.grades.contains(where: StatsLogic.eligible) }
        let scores = subjects.map { s in
            Score(subject: s.subject, average: s.grades.average!, fives: s.grades.filter { StatsLogic.eligible($0) && $0.classicNumber == 5 }.count)
        }
        // KRÉTA shortens some results in words to a dash, which says nothing
        let short = { (g: Grade) in g.shortText.flatMap { $0.contains { !" -–—".contains($0) } ? $0.meaningful : nil } }
        let finals = grades.reportCard(Rounding()).compactMap { row in
            row.end.map { end in
                Final(subject: row.subject, shown: end.level == nil ? short(end) ?? end.text?.meaningful ?? "–" : end.display, level: end.level,
                      half: row.half?.level, words: end.level == nil ? end.text?.meaningful : nil)
            }
        }
        let levels = finals.compactMap(\.level), failed = Set(finals.filter(\.failed).map(\.subject.id))

        return YearRecap(
            firstName: HomeLogic.firstName(data.studentName),
            schoolYear: schoolYear(final),
            gradeCount: counted.count,
            otherCount: grades.filter(\.isMidYear).count - counted.count,
            counts: Array(StatsLogic.distribution(counted).dropFirst()),
            homeworkCount: data.homework.filter { StatsLogic.schoolYearStart($0.given) == year }.count,
            testCount: data.tests.filter { StatsLogic.schoolYearStart($0.date) == year }.count,
            average: grades.overallAverage,
            top: Array(scores.enumerated().filter { $0.element.average.hundredths >= 200 && !failed.contains($0.element.subject.id) }.sorted { ($1.element.average, $0.offset) < ($0.element.average, $1.offset) }.map(\.element).prefix(5)),
            nemesis: scores.count >= 3 && Set(scores.map(\.average.hundredths)).count > 1 ? scores.min { $0.average < $1.average } : nil,
            streak: streak(counted),
            comeback: comeback(subjects),
            rhythm: rhythm(counted),
            pressure: pressure(counted),
            duel: !nextYear && StatsLogic.classAveragesCurrent(data) ? duel(subjects.flatMap(\.grades), classAverages: data.classAverages) : nil,
            missed: missed(absences),
            // an empty answer not believed yet; an empty list from before a sync that couldn't get them; only another year's
            missedKnown: data.loadedHistory.contains("absences") && data.knownIDs?["absences"] == nil
                && (!absences.isEmpty || data.absences.isEmpty && !nextYear && !syncFailed && !data.failed.contains("absences")),
            fullYear: fullYear(counted),
            reportCard: finals,
            // one with only words or a half-year grade so far waits for its final too
            unfinished: grades.contains { g in (g.isMidYear || g.kind == .halfYear) && !g.subject.isConduct && !finals.contains { $0.subject.id == g.subject.id } },
            reportAverage: levels.isEmpty ? nil : Double(levels.reduce(0, +)) / Double(levels.count))
    }

    /// The school year the final grades are of; nil without any.
    static func year(_ data: Snapshot) -> String? {
        data.grades.filter { $0.kind == .yearEnd }.min { $0.date < $1.date }.map(schoolYear)
    }

    /// Of the first final grade. No year ends in its autumn: one entered from September on is the old year's.
    private static func yearStart(_ final: Grade) -> Date {
        let start = StatsLogic.schoolYearStart(final.date)
        return Calendar.hu.component(.month, from: final.date) >= 9 ? Calendar.hu.date(byAdding: .year, value: -1, to: start)! : start
    }

    private static func schoolYear(_ final: Grade) -> String { schoolYear(yearStart(final)) }

    /// "2026/27"
    static func schoolYear(_ day: Date) -> String {
        let y = Calendar.hu.component(.year, from: StatsLogic.schoolYearStart(day))
        return "\(y)/" + String(format: "%02d", (y + 1) % 100)
    }

    /// The longest run of fives, the earlier of two as long; `counted`: in time order.
    private static func streak(_ counted: [Grade]) -> Streak? {
        var best: Streak?, run: [Grade] = []
        for g in counted {
            if g.classicNumber == 5 { run.append(g) } else { run = [] }
            if run.count >= 3, run.count > best?.length ?? 0 { best = Streak(length: run.count, from: run[0].date, to: g.date) }
        }
        return best
    }

    /// The largest rise from a subject's lowest running average, once 3 grades are in, to its last one.
    private static func comeback(_ subjects: [GradesLogic.SubjectGrades]) -> Comeback? {
        var best: Comeback?
        for s in subjects {
            let grades = s.grades.filter(StatsLogic.eligible)
            guard grades.count >= 5 else { continue }
            let line = grades.runningAverage.filter { $0.date >= grades[2].date }.map(\.value)
            guard let low = line.indices.min(by: { line[$0] < line[$1] }), let last = line.last else { continue }
            let rise = last - line[low]
            // the limit as shown, to the hundredth (3,3 − 3 is a hair under 0,3); a later subject has to beat the best
            guard rise.hundredths >= 30, rise > best.map({ $0.to - $0.from + 1e-9 }) ?? 0 else { continue }
            best = Comeback(subject: s.subject, from: line[low], to: last, line: Array(line[low...]))
        }
        return best
    }

    private static func rhythm(_ counted: [Grade]) -> Rhythm? {
        let fives = counted.filter { $0.classicNumber == 5 }
        guard fives.count >= 10, let day = most(fives, { Calendar.hu.component(.weekday, from: $0.date) }),
              let month = most(counted, { $0.date.startOfMonth }) else { return nil }
        let days = Dictionary(grouping: fives) { Calendar.hu.component(.weekday, from: $0.date) }
        return Rhythm(weekday: day.key, weekdayFives: day.count, month: month.key, monthGrades: month.count, week: [2, 3, 4, 5, 6, 7, 1].map { days[$0]?.count ?? 0 })
    }

    /// The most frequent `key`; of equals the one that came first (`grades`: in time order).
    private static func most<Key: Hashable>(_ grades: [Grade], _ key: (Grade) -> Key) -> (key: Key, count: Int)? {
        Dictionary(grouping: grades, by: key).max { ($0.value.count, $1.value[0].date) < ($1.value.count, $0.value[0].date) }
            .map { ($0.key, $0.value.count) }
    }

    /// 200% and up. Some teachers weigh an oral or a quiz so too: KRÉTA's own word for it, when there is one, goes before the weight.
    private static func isBigTest(_ g: Grade) -> Bool {
        // a multiple-choice test is no oral
        let said = { (s: String?) in (s ?? "").lowercased().replacingOccurrences(of: "feleletválaszt", with: "") }
        let mode = said(g.mode), topic = said(g.topic)
        return g.weight! >= 200 && !["röp", "szóbeli", "felelet", "házi", "projekt", "gyakorlati", "órai"].contains(where: mode.contains)
            // "Írásbeli" says little: then the topic may, in whole words (a test can be about "Háziállatok")
            && (mode.contains("témazáró") || !["röpdolgozat", "felelet", "házi feladat"].contains(where: topic.contains))
    }

    private static func pressure(_ counted: [Grade]) -> Pressure? {
        let big = counted.filter(isBigTest), small = counted.filter { $0.weight! <= 100 }
        guard big.count >= 3, small.count >= 3, let b = StatsLogic.ownAverage(big), let s = StatsLogic.ownAverage(small) else { return nil }
        return Pressure(big: b, small: s)
    }

    private static func duel(_ grades: [Grade], classAverages: [String: Double]?) -> Duel? {
        guard let c = StatsLogic.classComparison(grades, classAverages: classAverages), c.rows.count >= 3 else { return nil }
        // equal as shown (4,333… against 4,33) counts for neither, and is no lead
        let leads = c.rows.map { $0.mine.hundredths - $0.theirs.hundredths }, most = leads.max()!
        return Duel(won: leads.filter { $0 > 0 }.count, lost: leads.filter { $0 < 0 }.count, best: c.rows[leads.firstIndex(of: most)!].subject,
                    lead: most / 100, rows: zip(c.rows, leads).map { .init(subject: $0.subject, lead: $1 / 100) })
    }

    private static func missed(_ absences: [Absence]) -> Missed {
        let a = AbsenceStats(absences)
        return Missed(lessons: a.missed, unexcused: a.unjustified, lates: a.lates, lateMinutes: a.lateMinutes, unknownLates: a.unknownLates)
    }

    /// From September or October to May or June; `counted`: in time order.
    private static func fullYear(_ counted: [Grade]) -> Bool {
        guard let first = counted.first, let last = counted.last else { return false }
        let month = { (g: Grade) in Calendar.hu.component(.month, from: g.date) }
        return [9, 10].contains(month(first)) && [5, 6].contains(month(last))
    }

    /// The pages with enough data, in the story's order.
    var pages: [RecapPage] {
        RecapPage.allCases.filter {
            switch $0 {
            // nobody guesses at their 1s for fun
            case .guess: gradeCount >= 10 && !modes.contains(1)
            case .top: top.count >= 3
            case .streak: streak != nil
            case .comeback: comeback != nil
            case .rhythm: rhythm != nil
            case .pressure: pressure.map { max($0.big, $0.small).hundredths >= 200 } ?? false
            // the class better everywhere: nothing to tell anyone
            case .duel: duel.map { $0.won > 0 || $0.lost == 0 } ?? false
            case .nemesis: nemesis != nil
            case .missed: missedKnown
            case .intro, .numbers, .reportCard, .persona, .summary: true
            }
        }
    }
}

extension RecapEntry {
    /// `hidden`: the surprise grades still to reveal; `data.grades`: all of them. `opened`: the school year whose recap was
    /// opened already (`OwnMarks.recapOpened`): a final grade corrected later doesn't take that one away again.
    static func state(_ data: Snapshot, hidden: [Grade], now: Date, opened: String? = nil) -> RecapEntry {
        let finals = data.grades.filter { $0.kind == .yearEnd }
        guard !data.university, let newest = finals.map(\.recorded).max() else { return .none }
        // still coming in: a subject waits for its own, but not forever (one may never get it)
        let done = Set(finals.map(\.subject.id))
        if opened != YearRecap.year(data), now < newest.adding(days: 7), data.grades.contains(where: { StatsLogic.eligible($0) && !done.contains($0.subject.id) }) {
            return .none
        }
        return hidden.isEmpty ? .ready : .unrevealed(hidden.count)
    }
}
