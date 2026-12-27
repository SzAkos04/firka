import Foundation

// The year recap: what it shows, page by page. BUILD_PLAN.md says who fills what.

/// Everything the story tells, counted once when it opens (RecapFacts.swift).
struct YearRecap: Equatable {
    struct Score: Equatable { var subject: Subject; var average: Double; var fives: Int }
    struct Streak: Equatable { var length: Int; var from: Date; var to: Date }
    /// `line`: the running average it climbed on, from its lowest point to the end.
    struct Comeback: Equatable { var subject: Subject; var from: Double; var to: Double; var line: [Double] }
    /// `weekday`: 1 = Sunday … 7 = Saturday. `month`: its first day.
    /// `week`: the fives of each day, Monday first.
    struct Rhythm: Equatable { var weekday: Int; var weekdayFives: Int; var month: Date; var monthGrades: Int; var week: [Int] = [] }
    /// The averages of the big tests and of the small grades.
    struct Pressure: Equatable { var big: Double; var small: Double }
    /// Subjects above and below the class average; `best`: the one with the largest `lead`.
    struct Duel: Equatable {
        /// `lead`: above the class average, or below it.
        struct Row: Equatable { var subject: Subject; var lead: Double }
        var won: Int; var lost: Int; var best: Subject; var lead: Double
        var rows: [Row] = []
    }
    /// `unknownLates`: of `lates`, those whose minutes KRÉTA doesn't say.
    struct Missed: Equatable { var lessons = 0; var unexcused = 0; var lates = 0; var lateMinutes = 0; var unknownLates = 0 }
    /// A final grade as the report card shows it; `level` nil: a text one. `half`: the half-year grade. `words`: a text one in full,
    /// `shown` may be its abbreviation.
    struct Final: Equatable { var subject: Subject; var shown: String; var level: Int?; var half: Int?; var words: String? }

    var firstName: String
    /// "2026/27"
    var schoolYear: String
    var gradeCount: Int
    /// Mid-year evaluations that no average counts: in words, a percentage, without a weight.
    var otherCount = 0
    /// How many 1-es, …, 5-ös.
    var counts: [Int]
    var homeworkCount: Int
    var testCount: Int
    /// As Jegyek shows it (`overallAverage`).
    var average: Double?
    /// At most five, best first; none with an average under 2, or failed at the end.
    var top: [Score]
    /// The lowest average; nil when all are the same.
    var nemesis: Score?
    var streak: Streak?
    var comeback: Comeback?
    var rhythm: Rhythm?
    var pressure: Pressure?
    var duel: Duel?
    var missed = Missed()
    /// false: the absences never downloaded, or there were none before a sync that couldn't get them, so `missed`'s zeros say nothing.
    var missedKnown = true
    /// The grades run from the autumn to the end of the year: not someone who changed school or finished in April.
    var fullYear = true
    var reportCard: [Final]
    /// A subject with counted grades has no final one: the card isn't the whole year's.
    var unfinished = false
    var reportAverage: Double?
}

/// The story's pages, in order; `YearRecap.pages` leaves out those without enough data.
enum RecapPage: String, CaseIterable, Identifiable {
    case intro, numbers, guess, top, streak, comeback, rhythm, pressure, duel, missed, nemesis, reportCard, persona, summary
    var id: String { rawValue }
    /// Waits for the student: the clock stops until it is answered.
    var asks: Bool { self == .guess || self == .persona }
}

/// Whether the recap can be opened. `unrevealed`: surprise grades still wait, and it would give them away.
enum RecapEntry: Equatable { case none, unrevealed(Int), ready }

/// `waiting`: before its turn; `playing`: animate in; `still`: the final picture at once (sharing, Reduce Motion, tests).
enum RecapMotion { case waiting, playing, still }

#if DEBUG
extension YearRecap {
    /// Made up, with data for every page: the pages are drawn with it before anything is counted.
    static let sample: YearRecap = {
        let names = ["digitális kultúra", "testnevelés", "angol nyelv", "magyar nyelv és irodalom", "matematika", "biológia", "német nyelv",
                     "történelem", "fizika", "kémia"]
        let s = names.enumerated().map { Subject(id: "r\($0)", raw: $1, order: $0) }
        let day = { (y: Int, m: Int, d: Int) in Calendar.hu.date(from: DateComponents(year: y, month: m, day: d))! }
        let finals = [(5, 5), (5, 5), (5, 4), (4, 4), (4, 3), (4, 4), (4, 4), (3, 4), (3, 3), (2, 3)]
        return YearRecap(
            firstName: "László", schoolYear: "2026/27", gradeCount: 164, counts: [3, 14, 31, 58, 58], homeworkCount: 87, testCount: 41,
            average: 4.06,
            top: zip(s, [(4.86, 12), (4.8, 10), (4.62, 11), (4.31, 9), (4.18, 8)]).map { Score(subject: $0, average: $1.0, fives: $1.1) },
            nemesis: Score(subject: s[9], average: 2.43, fives: 0),
            streak: Streak(length: 9, from: day(2026, 11, 3), to: day(2026, 11, 19)),
            comeback: Comeback(subject: s[4], from: 2.67, to: 4.18, line: [2.67, 2.75, 3.0, 2.92, 3.21, 3.48, 3.6, 3.82, 3.79, 4.02, 4.18]),
            rhythm: Rhythm(weekday: 5, weekdayFives: 17, month: day(2027, 5, 1), monthGrades: 29, week: [9, 12, 11, 17, 9, 0, 0]),
            pressure: Pressure(big: 4.21, small: 3.94),
            duel: Duel(won: 7, lost: 3, best: s[4], lead: 0.56,
                       rows: zip(s, [0.41, 0.2, 0.33, 0.12, 0.56, -0.08, 0.27, 0.05, -0.21, -0.34]).map { .init(subject: $0, lead: $1) }),
            missed: Missed(lessons: 43, unexcused: 2, lates: 9, lateMinutes: 74),
            reportCard: zip(s, finals).map { Final(subject: $0, shown: "\($1.0)", level: $1.0, half: $1.1) }, reportAverage: 3.9)
    }()
}
#endif
