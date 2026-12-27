import Foundation
import Observation

/// What the student marks on this phone and the school never sees: goals, homework ticked off, the recap already opened.
/// It belongs to the account, like the hidden lessons: it's parked and comes back with it, a logout clears it.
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

    /// Another account's settings are in place (Accounts).
    func reload() {
        let now = OwnMarks()
        if now.goals != goals { goals = now.goals }
        if now.doneHomework != doneHomework { doneHomework = now.doneHomework }
        if now.recapOpened != recapOpened { recapOpened = now.recapOpened }
    }

    func clear() { (goals, doneHomework, recapOpened) = ([:], [], nil) }

    /// What a done homework says: KRÉTA's own "Megoldva", which can't be taken back, else the student's tick; nil: open.
    func homeworkState(_ hw: Homework) -> String? { hw.done == true ? "Megoldva" : doneHomework.contains(hw.id) ? "Kész" : nil }
    func isDone(_ hw: Homework) -> Bool { homeworkState(hw) != nil }
    func toggleHomework(_ id: String) { doneHomework.formSymmetricDifference([id]) }

    /// After a sync: a tick goes with its homework, unless the list didn't download or came back empty, which proves nothing:
    /// a tick too many does no harm, a lost one is the student's.
    func dropOldTicks(after data: Snapshot) {
        guard !data.failed.contains("homework"), !data.homework.isEmpty else { return }
        let kept = doneHomework.intersection(data.homework.map(\.id))
        if kept != doneHomework { doneHomework = kept }
    }
}
