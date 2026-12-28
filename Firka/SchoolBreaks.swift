import SwiftUI

// School-calendar events as the timetable shows them. KRÉTA lists one event per day, named like "Téli szünet
// (Nem órarendi nap) (Kedd)"; the stored name stays as it came.

extension Lesson {
    /// A name's brackets without another inside, each with its words as they're compared, whatever their spaces and capitals.
    /// By hand: every event's name is asked again and again as the timetable is drawn, and a Regex takes five times as long.
    private static func notes(_ name: String) -> [(range: Range<String.Index>, words: String)] {
        var out: [(range: Range<String.Index>, words: String)] = [], open: String.Index?
        for i in name.indices {
            if name[i] == "(" { open = i } else if name[i] == ")", let from = open {
                out.append((from..<name.index(after: i), String(name[name.index(after: from)..<i]).spaced?.lowercased() ?? ""))
                open = nil
            }
        }
        return out
    }
    private func hasNote(_ note: String) -> Bool { Self.notes(name ?? "").contains { $0.words == note } }
    /// KRÉTA says the school works by the timetable that day (a working Saturday), or doesn't.
    var saysTeaching: Bool { isEvent && hasNote("órarendi nap") }
    var saysNoTeaching: Bool { isEvent && hasNote("nem órarendi nap") }

    /// The name without what the day's header says already: those notes and the day's own weekday (another weekday's name is
    /// news: whose timetable it is). Any other bracket is the event's own.
    var eventTitle: String {
        let raw = name ?? "", weekday = start.hu("EEEE")
        var clean = "", rest = raw.startIndex
        for note in Self.notes(raw) where [weekday, "órarendi nap", "nem órarendi nap"].contains(note.words) {
            clean += raw[rest..<note.range.lowerBound]
            rest = note.range.upperBound
        }
        clean += raw[rest...]
        return clean.spaced ?? raw.meaningful ?? "Esemény"
    }

    /// A school break's day: the event is called one ("Őszi szünet"), and KRÉTA doesn't say there is teaching.
    var isBreakDay: Bool { isEvent && !saysTeaching && eventTitle.lowercased().split { !$0.isLetter }.last == "szünet" }

    /// The days an event covers (KRÉTA's have one; at most a school year's worth).
    var eventDays: [Date] {
        let first = start.startOfDay, last = max(first, end.addingTimeInterval(-1).startOfDay)
        return Array(sequence(first: first) { $0 < last ? $0.adding(days: 1) : nil }.prefix(366))
    }
}

/// A school break: consecutive days with an event of exactly the same name. Between two of them a free weekend, or a day KRÉTA
/// calls non-teaching, belongs to it when its week is downloaded; an unknown day, a day with a lesson, a working Saturday or
/// another named break ends it.
struct SchoolBreak: Equatable {
    var title: String
    var start: Date, last: Date
    /// Whether the day before `start` and the one after `last` are known not to be its days: from a downloaded week that has
    /// lessons. The end of the downloaded weeks proves nothing.
    var startKnown: Bool, endKnown: Bool
    /// Every week it touches is downloaded: a failed week's cached copy shows its days, but proves nothing.
    var covered = true

    func contains(_ day: Date) -> Bool { day >= start && day <= last }

    /// "December 21. – január 3."; nil for a single day, or while either end or a week between them isn't known.
    var range: String? {
        startKnown && endKnown && covered && start < last ? "\(start.hu("MMMMd").capitalizedFirst) – \(last.hu("MMMMd"))" : nil
    }

    var symbol: String {
        let t = title.lowercased()
        return t.contains("téli") ? "snowflake" : t.contains("őszi") ? "leaf" : "sun.max"
    }

    /// A day's cards: each break it belongs to once, listed by KRÉTA that day or not (a weekend inside it, a later day of
    /// one long event), and the day's other events.
    static func day(_ day: Date, events: [Lesson], breaks: [SchoolBreak]) -> (breaks: [SchoolBreak], others: [Lesson]) {
        let its = breaks.filter { $0.contains(day) }
        return (its, events.filter { e in !(e.isBreakDay && its.contains { $0.title == e.eventTitle }) })
    }

    /// An event by name, with its sign.
    struct Reason: Equatable { var title: String, symbol: String }

    /// Why a day may be without lessons, for the whole week's column: what its cards say.
    static func reasons(_ date: Date, in lessons: [Lesson], breaks: [SchoolBreak]) -> [Reason] {
        let its = day(date, events: lessons.filter { $0.isEvent && $0.start.startOfDay == date }, breaks: breaks)
        return its.breaks.map { Reason(title: $0.title, symbol: $0.symbol) } + its.others.map { Reason(title: $0.eventTitle, symbol: eventSymbol) }
    }
    /// An event's that is no break.
    static let eventSymbol = "flag.fill"

    static func find(_ lessons: [Lesson], isLoaded: (Date) -> Bool) -> [SchoolBreak] {
        let events = lessons.filter(\.isEvent), school = TimetableNav.lessonDays(lessons)  // cancelled lessons' days too
        let held = TimetableNav.lessonDays(lessons.filter { !$0.cancelled }).union(events.filter(\.saysTeaching).flatMap(\.eventDays))
        let free = Set(events.filter(\.saysNoTeaching).flatMap(\.eventDays)), schoolWeeks = Set(school.map(\.startOfWeek))
        var days: [String: Set<Date>] = [:]
        for e in events where e.isBreakDay { days[e.eventTitle, default: []].formUnion(e.eventDays.filter { !held.contains($0) }) }
        let named = Set(days.values.joined())
        /// A day without an event of its own that may still be the break's; another break's day isn't.
        func bridges(_ d: Date) -> Bool {
            !school.contains(d) && !held.contains(d) && !named.contains(d) && isLoaded(d.startOfWeek) && (Calendar.hu.isDateInWeekend(d) || free.contains(d))
        }
        func bounded(_ day: Date, _ step: Int) -> Bool {
            var d = day.adding(days: step)
            while bridges(d) { d = d.adding(days: step) }
            return isLoaded(d.startOfWeek) && (schoolWeeks.contains(d.startOfWeek) || named.contains(d))
        }
        func covered(_ first: Date, _ last: Date) -> Bool {
            sequence(first: first.startOfWeek) { $0.adding(days: 7) }.prefix { $0 <= last }.allSatisfy(isLoaded)
        }
        return days.flatMap { title, set -> [SchoolBreak] in
            var runs: [(Date, Date)] = []
            for d in set.sorted() {
                if let run = runs.last {
                    var gap = run.1.adding(days: 1)
                    while gap < d, bridges(gap) { gap = gap.adding(days: 1) }
                    if gap >= d { runs[runs.count - 1].1 = d; continue }
                }
                runs.append((d, d))
            }
            return runs.map { SchoolBreak(title: title, start: $0.0, last: $0.1, startKnown: bounded($0.0, -1), endKnown: bounded($0.1, 1), covered: covered($0.0, $0.1)) }
        }
        .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }
}

extension AppStore {
    /// The breaks in the timetable known now; nothing is downloaded for them.
    var schoolBreaks: [SchoolBreak] { SchoolBreak.find(knownLessons, isLoaded: isLoaded(week:)) }
}

/// A day's breaks and events, in the week and the month alike.
struct DayEvents: View {
    let breaks: [SchoolBreak], others: [Lesson]

    var body: some View {
        ForEach(breaks, id: \.title) { EventRow(title: $0.title, its: $0) }
        ForEach(others) { EventRow(title: $0.eventTitle, its: nil) }
    }
}

/// An event: what it is, and a break's whole length when it's known.
private struct EventRow: View {
    let title: String
    let its: SchoolBreak?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: its?.symbol ?? SchoolBreak.eventSymbol).foregroundStyle(.purple).frame(minWidth: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let range = its?.range { Text(range.components(separatedBy: " – ").map(\.unbroken).joined(separator: " – ")).font(.subheadline).foregroundStyle(.second) }
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, its?.range].compactMap { $0 }.joined(separator: ", "))
        .accessibilityIdentifier("calendarEvent")
    }
}
