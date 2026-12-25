import Foundation
import Observation

/// What the student marks on this phone and the school never sees: goals, homework ticked off, the recap already opened.
/// It belongs to the account, like the hidden lessons: another login or a logout clears it.
@Observable
final class OwnMarks {
    /// What a subject is aimed at: a grade by the student's own rounding limits, or an average.
    enum Goal: Codable, Equatable { case grade(Int), average(Double) }

    // changed from the UI (main thread); the background task doesn't use it
    nonisolated(unsafe) static let shared = OwnMarks()

    /// By `Subject.id`.
    var goals: [String: Goal] { didSet { Pref.setJSON(goals, Pref.goals) } }
    /// `Homework.id`s.
    var doneHomework: Set<String> { didSet { Pref.setJSON(doneHomework, Pref.doneHomework) } }
    /// The school year ("2026/27") whose recap was opened.
    var recapOpened: String? { didSet { Pref.setJSON(recapOpened, Pref.recapOpened) } }

    /// As saved; internal for the tests, the app uses `shared`.
    init() {
        goals = Pref.json([String: Goal].self, Pref.goals) ?? [:]
        doneHomework = Pref.json(Set<String>.self, Pref.doneHomework) ?? []
        recapOpened = Pref.json(String.self, Pref.recapOpened)
    }

    func clear() { (goals, doneHomework, recapOpened) = ([:], [], nil) }
}
