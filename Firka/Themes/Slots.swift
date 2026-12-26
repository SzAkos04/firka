import SwiftUI

// The parts each theme draws in its own way. The shared view (NowCard, LessonRow, …) works out what is shown and what
// VoiceOver says; the theme gets that and only draws. Kockás füzet, Plakát and Negyvenöt draw Kihegyezve's until they have
// their own: replace the call in the theme's file.

/// What the lesson card says (`HomeLogic.Card`), for every theme alike.
struct NowContent: Equatable {
    struct After: Equatable { var subject: String; var place: String }

    var title: String
    var subject: String
    /// "121-es terem"; nil when it isn't known.
    var room: String?
    /// Only the number, to set it large while it leads (before a lesson): nil for a word.
    var shortRoom: String?
    var substitute: String?
    /// During the lesson: its minutes, those over, and those left.
    var minutes: Int?, passed: Int?, minutesLeft: Int?
    var start: String
    /// "10:35-kor vége"
    var end: String
    /// Before a lesson: when it is, in place of the minutes.
    var line: String?
    var then: After?

    init(_ card: HomeLogic.Card, now: Date) {
        let l = card.lesson, known = l.room?.knownRoom
        title = Self.title(card, now: now)
        subject = l.title
        room = known.map { $0.roomLabel }
        shortRoom = known.flatMap { $0.count <= 4 && $0.contains(where: \.isNumber) ? $0 : nil }
        substitute = l.substitute.map { "Helyettesít: \($0.renamedTeacher)" }
        start = l.start.time
        end = "\(l.end.time)-kor vége"
        then = card.then.map { After(subject: $0.title, place: [$0.start.time, $0.room?.knownRoom].compactMap { $0 }.joined(separator: " · ")) }
        switch card.kind {
        case .lesson, .last:
            let all = Int((l.end.timeIntervalSince(l.start) / 60).rounded()), left = HomeLogic.minutesLeft(until: l.end, now: now)
            (minutes, minutesLeft, passed) = (all, left, min(max(all - left, 0), all))
        case .before: line = "\(l.span) · \(HomeLogic.duration(until: l.start, now: now)) múlva"
        case .gap, .free: line = l.span
        case .nextDay:
            let tomorrow = l.start.startOfDay == now.startOfDay.adding(days: 1)
            line = "\(tomorrow ? "Holnap" : l.start.hu("MMMd").capitalizedFirst) · \(l.span)"
        }
    }

    private static func title(_ card: HomeLogic.Card, now: Date) -> String {
        let start = card.lesson.start
        return switch card.kind {
        case .before: "Következő óra"
        case .lesson: "Most"
        case .last: "Most, utolsó óra"
        case .gap: "Szünet, még \(HomeLogic.duration(until: start, now: now))"
        case .free: "Lyukasóra, még \(HomeLogic.duration(until: start, now: now))"
        case .nextDay: "Következő óra, \(start.hu("EEEE"))"
        }
    }
}

/// What a lesson's row shows.
struct LessonContent {
    var number: Int?
    var name: String
    var details: String
    var start: String, end: String
    /// The test announced for it, a line of its own.
    var test: String?
    /// Symbols beside the times: a test not loaded, homework.
    var marks: [Mark]
    /// On now.
    var active: Bool
    var cancelled: Bool, substituted: Bool

    struct Mark: Identifiable { var id: String; var color: Color }
    var nameColor: Color { cancelled ? .cancelled : substituted ? .substituted : .primary }
}

/// A day in the week strip.
struct DayContent {
    var letter: String, number: String
    var selected: Bool, today: Bool, hasTest: Bool
}

/// An average or a grade in its colour. `grade` nil: neutral. `size`: about how high, before the text size.
struct BadgeContent {
    enum Kind { case grade, average }
    var text: String
    var grade: Int?
    var size: CGFloat
    var kind: Kind
}

/// The average at the top of a card.
struct SummaryContent {
    var badge: BadgeContent
    var title: String
    var note: String?
}

/// How many of a grade there are.
struct CountContent: Identifiable {
    var grade: Int, name: String, count: Int
    var id: Int { grade }
}

struct NowCardSlot: View {
    let content: NowContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.NowCard(c: content)
        case .kockas: Kockas.NowCard(c: content)
        case .plakat: Plakat.NowCard(c: content)
        case .negyvenot: Negyvenot.NowCard(c: content)
        }
    }
}

struct LessonRowSlot: View {
    let content: LessonContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.LessonRow(c: content)
        case .kockas: Kockas.LessonRow(c: content)
        case .plakat: Plakat.LessonRow(c: content)
        case .negyvenot: Negyvenot.LessonRow(c: content)
        }
    }
}

struct DaySlot: View {
    let content: DayContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Day(c: content)
        case .kockas: Kockas.Day(c: content)
        case .plakat: Plakat.Day(c: content)
        case .negyvenot: Negyvenot.Day(c: content)
        }
    }
}

struct BadgeSlot: View {
    let content: BadgeContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Badge(c: content)
        case .kockas: Kockas.Badge(c: content)
        case .plakat: Plakat.Badge(c: content)
        case .negyvenot: Negyvenot.Badge(c: content)
        }
    }
}

struct SummarySlot: View {
    let content: SummaryContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Summary(c: content)
        case .kockas: Kockas.Summary(c: content)
        case .plakat: Plakat.Summary(c: content)
        case .negyvenot: Negyvenot.Summary(c: content)
        }
    }
}

struct CountsSlot: View {
    let counts: [CountContent]
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Counts(counts: counts)
        case .kockas: Kockas.Counts(counts: counts)
        case .plakat: Plakat.Counts(counts: counts)
        case .negyvenot: Negyvenot.Counts(counts: counts)
        }
    }
}
