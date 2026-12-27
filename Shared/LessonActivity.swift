import ActivityKit
import Foundation

/// Live Activity for the school day: today's lessons on the lock screen (and Dynamic Island).
struct LessonActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Today's lessons in order. The per-lesson progress bars run on their own from these dates.
        var lessons: [WidgetLesson]
        /// Index of the lesson in the headline: the one in progress, or the next one during a break.
        var focus: Int
        /// When this state was made; the start of the "until the next lesson" countdown.
        var since: Date
        /// The phone's light/dark mode when the app made this state: the lock screen gives the activity dark in both.
        var light: Bool
        /// Ended early by the app: iOS no longer updates it (nor reliably marks it stale), so it shows the self-filling day.
        var frozen: Bool? = nil

        var focused: WidgetLesson { lessons[focus] }
        var inLesson: Bool { focused.start <= since }
        /// After this the headline is out of date (the system then shows the activity as stale).
        var staleDate: Date { inLesson ? focused.end : focused.start }
    }

    var day: Date
    /// When it was started (iOS ends it 8 hours later); nil for one started by an older build.
    var started: Date? = nil
}

extension LessonActivityAttributes.ContentState {
    /// nil when no lesson is left today: then there is nothing to show.
    init?(lessons: [WidgetLesson], now: Date, light: Bool = false) {
        guard let h = lessons.headline(at: now) else { return nil }
        self.init(lessons: lessons, focus: h.index, since: now, light: light)
    }

    /// The held lesson after the headline one ("Utána"), nil if it's the last today.
    var next: WidgetLesson? { lessons.after(focus, at: since) }
    /// The day's last lesson, and the data can say so: not of a week the last sync couldn't download.
    var last: Bool { next == nil && focused.unconfirmed != true }
    /// Between two lessons (not before the first held one): the room to go to is what matters.
    var inBreak: Bool { !inLesson && lessons[..<focus].contains { !$0.cancelled } }
    /// A break that is a free period on evidence (`FreePeriod`, worked out by the app), as Home says it.
    var freePeriod: Bool { inBreak && focused.freeBefore == true }

    /// Over the headline lesson: what's on, else what the wait before it is.
    var label: String { inLesson ? (last ? "UTOLSÓ ÓRA" : "MOST") : freePeriod ? "LYUKASÓRA" : inBreak ? "SZÜNET" : "KÖVETKEZŐ" }

    var passive: Bool { frozen == true }

    /// What the lock screen and the Dynamic Island show: the day's self-filling bars whenever the headline could
    /// go out of date before the app can change it (handed over, `LessonLive.plan`) or iOS marks it so; only then
    /// nothing lesson-bound (no "MOST", room, number, countdown or "Utána") is left. Otherwise the lesson in progress,
    /// or the room to go to.
    enum Presentation: Equatable { case day, lesson, room }
    func presentation(isStale: Bool) -> Presentation { isStale || passive ? .day : inLesson ? .lesson : .room }

    /// Today's lessons that take place (for the passive view's span and count).
    var held: [WidgetLesson] { lessons.filter { !$0.cancelled } }
    /// "8:00 – 13:20 · 6 óra"; nil without a held lesson.
    var daySpan: String? {
        let held = held
        guard let first = held.first, let last = held.max(by: { $0.end < $1.end }) else { return nil }
        return "\(first.start.time) – \(last.end.time) · \(held.count) óra"
    }

    /// Same headline and lessons; `since` alone changing needs no update, unless the break before the headline lesson ended.
    func sameContent(as other: Self) -> Bool {
        lessons == other.lessons && focus == other.focus && inLesson == other.inLesson && light == other.light && passive == other.passive
    }
}

extension WidgetLesson {
    /// A name for a narrow column, the way students say it: "Matematika" → "Matek". Otherwise a name of up to
    /// 8 letters as it is (an own rename too), else its first word, else its start with a dot. An article or a number
    /// before it ("A munka világa", "1. idegen nyelv") says nothing by itself: left out.
    var shortSubject: String {
        let name = subject.replacing(/^(az?|[0-9ivx]+\.)\s+/.ignoresCase(), with: "").capitalizedFirst, lower = name.lowercased()
        if let known = Self.studentNames.first(where: { lower.hasPrefix($0.0) }) { return known.1 }
        if subject.count <= 8 { return subject }
        if let first = name.split(separator: " ").first, first.count <= 8 { return String(first) }
        return name.prefix(6) + "."
    }

    /// KRÉTA's subject names (start, lower case) and what they're called; longer starts first.
    private static let studentNames: [(String, String)] = [
        ("magyar nyelv és irodalom", "Magyar"), ("magyar nyelv", "Nyelvtan"), ("magyar irodalom", "Irodalom"),
        ("matematika", "Matek"), ("történelem", "Töri"), ("földrajz", "Föci"), ("biológia", "Biosz"),
        ("testnevelés", "Tesi"), ("informatika", "Infó"), ("ének", "Ének"), ("vizuális kultúra", "Rajz"),
        ("rajz", "Rajz"), ("osztályfőnöki", "Ofő"), ("digitális kultúra", "Digi"), ("természettudomány", "Termtud"),
        ("mozgókép", "Média"), ("hon- és népismeret", "Honism."), ("állampolgári", "Állampol."),
    ]
}
