import Foundation
import Observation

/// A lesson the user hid because it isn't actually held (KRÉTA still lists it).
/// Not tied to KRÉTA's lesson id: a planned lesson's id changes once the teacher logs it.
struct HideRule: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case once     // this one occasion
        case weekly   // same weekday and lesson number every week
        case subject  // every lesson of the subject
    }

    var kind: Kind
    var subject: String   // KRÉTA's subject name, not a renamed one
    var day: String?      // once: yyyy-MM-dd
    var weekday: Int?     // weekly: 1 = Sunday … 7 = Saturday
    var slot: String?     // once/weekly: the lesson number, or the start time if there is none
    var id: Self { self }

    init(_ kind: Kind, for o: Lesson) {
        self.kind = kind
        subject = o.subjectKey
        switch kind {
        case .once: day = o.dayKey; slot = o.slotKey
        case .weekly: weekday = Calendar.hu.component(.weekday, from: o.start); slot = o.slotKey
        case .subject: break
        }
    }

    func matches(_ o: Lesson) -> Bool {
        guard !o.isEvent, o.subjectKey == subject else { return false }
        switch kind {
        case .once: return o.dayKey == day && o.slotKey == slot
        case .weekly: return Calendar.hu.component(.weekday, from: o.start) == weekday && o.slotKey == slot
        case .subject: return true
        }
    }
}

@Observable
final class HiddenLessons {
    // changed from the UI (main thread); the background task only reads it while the UI is away
    nonisolated(unsafe) static let shared = HiddenLessons()

    var rules: [HideRule] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Pref.hiddenLessons) } }

    private init() {
        rules = UserDefaults.standard.data(forKey: Pref.hiddenLessons).flatMap { try? JSONDecoder().decode([HideRule].self, from: $0) } ?? []
    }

    func isHidden(_ o: Lesson) -> Bool { rules.contains { $0.matches(o) } }
    /// The rule added (nil: it was hidden already), for undoing just that one.
    @discardableResult func hide(_ kind: HideRule.Kind, _ o: Lesson) -> HideRule? {
        guard !isHidden(o) else { return nil }
        let rule = HideRule(kind, for: o)
        rules.append(rule)
        undoable = rule
        return rule
    }
    /// Takes back only `rule`: an older rule for the same lesson stays.
    func undo(_ rule: HideRule?) {
        guard let rule else { return }
        rules.removeAll { $0 == rule }
        if undoable == rule { undoable = nil }
    }
    /// The rule just added, while the "Visszavonás" button offers it.
    var undoable: HideRule?
    /// Shows the lesson again by dropping every rule that hides it.
    func unhide(_ o: Lesson) { rules.removeAll { $0.matches(o) } }

    static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .school
        f.dateFormat = "HH:mm"
        return f
    }()
}

extension Lesson {
    var subjectKey: String { let n = subject?.raw ?? name ?? ""; return n.prefix(1).uppercased() + n.dropFirst() }
    var slotKey: String { number.map(String.init) ?? HiddenLessons.timeFormat.string(from: start) }
    var dayKey: String { Shared.dayFormat.string(from: start) }
}

extension HideRule {
    var summary: String {
        // a start time as everywhere else: "8:00"
        let slot = self.slot.map { Int($0) != nil ? "\($0). óra" : $0.hasPrefix("0") ? String($0.dropFirst()) : $0 } ?? ""
        switch kind {
        case .once:
            let d = day.flatMap { Shared.dayFormat.date(from: $0) }
            return "Csak \(d?.hu("MMMd") ?? day ?? "") · \(slot)"
        case .weekly:
            let names = ["vasárnap", "hétfő", "kedd", "szerda", "csütörtök", "péntek", "szombat"]
            return "Minden \(weekday.flatMap { (1...7).contains($0) ? names[$0 - 1] : nil } ?? "") · \(slot)"
        case .subject:
            return "A tantárgy összes órája"
        }
    }
}
