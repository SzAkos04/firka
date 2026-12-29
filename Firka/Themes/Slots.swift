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
    /// "10:35-ig"
    var until: String
    /// The minutes to the next lesson's start; nil during one, and before another day's.
    var bell: Int?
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
        until = "\(l.end.time)-ig"
        then = card.then.map { After(subject: $0.title, place: [$0.start.time, $0.room?.knownRoom].compactMap { $0 }.joined(separator: " · ")) }
        if [.before, .gap, .free].contains(card.kind) { bell = HomeLogic.minutesLeft(until: l.start, now: now) }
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
    /// It has ended.
    var over = false
    /// In a day's list on Órarend: how long it is and the break after it, to draw time to scale.
    var rail: Rail?
    var cancelled: Bool, substituted: Bool

    struct Rail: Equatable {
        /// Of the lesson: its minutes, and those over by now (0 before it).
        var minutes: Int, passed: Int
        /// To the next lesson, nil for the day's last; and those over.
        var pause: Int?, pausePassed = 0

        init(_ l: Lesson, next: Lesson?, now: Date) {
            func whole(_ a: Date, _ b: Date) -> Int { Int((b.timeIntervalSince(a) / 60).rounded(.down)) }
            minutes = max(whole(l.start, l.end), 0)
            passed = min(max(whole(l.start, now), 0), minutes)
            // one that starts before this one ends leaves no break
            pause = next.map { max(whole(l.end, $0.start), 0) }
            pausePassed = min(max(whole(l.end, now), 0), pause ?? 0)
        }

        /// A break's own row, between the lessons listed: from the last one over to the one it lasts until, past a cancelled one.
        static func rest(in shown: [Lesson], until next: Lesson, now: Date) -> Rail? { shown.last { $0.end <= now }.map { Rail($0, next: next, now: now) } }
    }

    struct Mark: Identifiable { var id: String; var color: Color }
    var nameColor: Color { cancelled ? .cancelled : substituted ? .substituted : .primary }
}

/// A day in the week strip.
struct DayContent {
    var letter: String, number: String
    /// "Kedd"
    var name: String
    var selected: Bool, today: Bool, hasTest: Bool
    /// Its lessons, for a theme that shows how many there are (`load`); nil where it has no room for them.
    var load: [Block]?
}

/// An average or a grade in its colour. `grade` nil: neutral. `size`: about how high, before the text size.
struct BadgeContent {
    /// `hidden`: a new grade not revealed yet, "?".
    enum Kind { case grade, average, hidden }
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

/// The top of Jegyek and of a subject's page, as sections of its list: an average with everything about it.
struct AverageTopContent {
    /// "Várható jegy" 4; the class average with its number of subjects under it.
    struct Fact: Identifiable {
        enum Kind { case expected, counted, classAverage }
        var kind: Kind
        var title: String
        var detail: String?
        var value: String
        /// Its accessibility identifier.
        var id: String
    }

    var summary: SummaryContent
    var average: Double?, classAverage: Double?
    var facts: [Fact]
    /// Jegyek's; empty on a subject's page.
    var counts: [CountContent]
    var points: [(date: Date, value: Double)]
    /// Jegyek's subjects that have an average, for a theme that sets them against each other.
    var subjects: [SubjectWeight] = []
    /// A subject's grades one by one, for a chart that shows them; empty on Jegyek.
    var grades: [(date: Date, grade: Int)]
    var chartHeight: CGFloat

    func fact(_ kind: Fact.Kind) -> Fact? { facts.first { $0.kind == kind } }
}

extension AverageTopContent {
    struct SubjectWeight: Equatable { var name: String, average: Double, grade: Int }
}

/// How many of a grade there are.
struct CountContent: Identifiable {
    var grade: Int, name: String, count: Int
    var id: Int { grade }
}

/// The lesson after the card's, and where to put it to open it.
struct NextLesson {
    let lesson: Lesson
    let open: () -> Void
}

extension EnvironmentValues {
    /// nil where nothing opens (the pictures of the card).
    @Entry var nextLesson: NextLesson?
}

/// "Utána …" at the foot of the lesson card: a tap there opens that lesson, one anywhere else on the card its own.
struct OpensNext: ViewModifier {
    @Environment(\.nextLesson) private var next

    func body(content: Content) -> some View {
        Group {
            if let next {
                Button(action: next.open) { content.padding(.vertical, 14).contentShape(Rectangle()) }  // as high as a finger
                    .buttonStyle(.plain)
                    .padding(.vertical, -14)
            } else {
                content
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nowCardThen")
    }
}

/// Behind the lists of a page, under the bars too.
struct GroundSlot: View {
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Ground()
        case .kockas: Kockas.Ground()
        case .plakat: Plakat.Ground()
        case .negyvenot: Negyvenot.Ground()
        case .merleg: Merleg.Ground()
        }
    }
}

extension EnvironmentValues {
    /// How much of a page iOS's bars take at its right (iPhone Duo: closed, or open on its side).
    @Entry var sideBar: CGFloat = 0
}

extension View {
    /// The theme's ground, to the screen's edges.
    func themedGround() -> some View {
        background { GeometryReader { page in GroundSlot().environment(\.sideBar, page.safeAreaInsets.trailing).ignoresSafeArea() } }
    }
}

/// Behind a list's row (its `listRowBackground`).
struct CardSlot: View {
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Card()
        case .kockas: Kockas.Card()
        case .plakat: Plakat.Card()
        case .negyvenot: Negyvenot.Card()
        case .merleg: Merleg.Card()
        }
    }
}

/// Behind the lesson card's row.
struct NowGroundSlot: View {
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.NowGround()
        case .kockas: Kockas.NowGround()
        case .plakat: Plakat.NowGround()
        case .negyvenot: Negyvenot.NowGround()
        case .merleg: Merleg.NowGround()
        }
    }
}

/// Behind the week's title and its days, up to the top of the screen.
struct StripGroundSlot: View {
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.StripGround()
        case .kockas: Kockas.StripGround()
        case .plakat: Plakat.StripGround()
        case .negyvenot: Negyvenot.StripGround()
        case .merleg: Merleg.StripGround()
        }
    }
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
        case .merleg: Merleg.NowCard(c: content)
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
        case .merleg: Merleg.LessonRow(c: content)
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
        case .merleg: Merleg.Day(c: content)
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
        case .merleg: Merleg.Badge(c: content)
        }
    }
}

struct AverageTopSlot: View {
    let content: AverageTopContent
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.AverageTop(c: content)
        case .kockas: Kockas.AverageTop(c: content)
        case .plakat: Plakat.AverageTop(c: content)
        case .negyvenot: Negyvenot.AverageTop(c: content)
        case .merleg: Merleg.AverageTop(c: content)
        }
    }
}

/// A settings row's symbol and name.
struct RowLabel: View {
    let title: String, symbol: String
    init(_ title: String, systemImage: String) { (self.title, symbol) = (title, systemImage) }
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme {
        case .kihegyezve: Kihegyezve.Setting(title: title, symbol: symbol)
        case .kockas: Kockas.Setting(title: title, symbol: symbol)
        case .plakat: Plakat.Setting(title: title, symbol: symbol)
        case .negyvenot: Negyvenot.Setting(title: title, symbol: symbol)
        case .merleg: Merleg.Setting(title: title, symbol: symbol)
        }
    }
}

/// A settings row's name: at the accessibility text sizes as large as its longest word has room for, so that none is broken.
/// `font`: the theme's, inside, as it follows the size tried (a list may hand a link's text one that doesn't).
struct RowTitle<Name: View>: View {
    let text: String
    @ViewBuilder let font: (Text) -> Name
    init(_ text: String, @ViewBuilder font: @escaping (Text) -> Name) { (self.text, self.font) = (text, font) }
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if type.isAccessibilitySize {
            let words = text.split(separator: " ").map(String.init)
            ViewThatFits(in: .horizontal) {
                ForEach(DynamicTypeSize.allCases.filter { $0 <= type }.reversed(), id: \.self) { size in
                    LongestWord {
                        font(Text(text))
                        ForEach(words.indices, id: \.self) { font(Text(words[$0])).hidden() }
                    }
                    .dynamicTypeSize(size)
                }
            }
        } else {
            font(Text(text))
        }
    }

    /// The first view, over the whole width; where it is free to choose, it asks for that of the widest of the others.
    private struct LongestWord: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let words = subviews.dropFirst().map { $0.sizeThatFits(.unspecified).width }
            let width = proposal.width.map { $0 == .infinity ? subviews[0].sizeThatFits(.unspecified).width : $0 } ?? (words.max() ?? 0).rounded(.up) + 1
            return CGSize(width: width, height: subviews[0].sizeThatFits(.init(width: width, height: nil)).height)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for s in subviews { s.place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil)) }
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
        case .merleg: Merleg.Summary(c: content)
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
        case .merleg: Merleg.Counts(counts: counts)
        }
    }
}
