import Foundation

/// Which week and day the timetable shows.
/// `lessonDays`: the (start of) days that have real lessons, not just school-calendar events.
enum TimetableNav {
    /// The days with real lessons, for `lessonDays`.
    static func lessonDays(_ lessons: [Lesson]) -> Set<Date> {
        Set(lessons.filter { !$0.isEvent }.map { $0.start.startOfDay })
    }

    /// Monday–Friday of `week`, plus a weekend day when it has lessons.
    static func days(week: Date, lessonDays: Set<Date>) -> [Date] {
        (0..<7).map { week.adding(days: $0) }.filter { $0 < week.adding(days: 5) || lessonDays.contains($0) }
    }

    /// The week whose strip shows `day`; a free weekend day goes with the coming week.
    static func week(showing day: Date, lessonDays: Set<Date>) -> Date {
        isFreeWeekend(day, lessonDays) ? day.startOfWeek.adding(days: 7) : day.startOfWeek
    }

    /// Where the timetable opens and "Ma" jumps: today, or on a free weekend the next Monday.
    static func openingDay(today: Date, lessonDays: Set<Date>) -> Date {
        isFreeWeekend(today, lessonDays) ? today.startOfWeek.adding(days: 7) : today
    }

    /// After today's last lesson ends (a cancelled one's too), open on the next school day. A day without lessons is
    /// over only if its week loaded; a week that failed stays on today.
    static func entryDay(now: Date, lessons: [Lesson], synced: Set<Date>) -> Date {
        let today = now.startOfDay
        let real = lessons.filter { !$0.isEvent && $0.start < $0.end }
        let days = lessonDays(real)  // a cancelled lesson's day too, as the strip and "Ma" count it: its card shows
        let lastEnd = real.filter { $0.start.startOfDay == today }.map(\.end).max()
        if lastEnd.map({ $0 <= now }) ?? synced.contains(today.startOfWeek) {
            return days.filter { $0 > today }.min() ?? openingDay(today: today.adding(days: 1), lessonDays: days)
        }
        return openingDay(today: today, lessonDays: days)
    }

    /// Why it opened on `shown` instead of today (a free weekend or weekday); nil for today or the usual evening move.
    static func entryNote(now: Date, shown: Date, lessons: [Lesson]) -> String? {
        let today = now.startOfDay
        guard shown != today, !lessons.contains(where: { !$0.isEvent && $0.start < $0.end && $0.start.startOfDay == today }) else { return nil }
        return Calendar.hu.isDateInWeekend(today) ? "Hétvége van: a következő tanítási nap órái" : "Ma nincs órád: a következő tanítási nap órái"
    }

    /// `weeks` weeks forward or back: Monday is selected, or on the week "Ma" leads to, that day.
    static func move(week: Date, by weeks: Int, today: Date, lessonDays: Set<Date>) -> (week: Date, day: Date) {
        let w = week.adding(days: 7 * weeks)
        let opening = openingDay(today: today, lessonDays: lessonDays)
        return (w, opening.startOfWeek == w ? opening : w)
    }

    /// Whether `day` is where "Ma" leads, so the button has nothing to do.
    static func isAtToday(day: Date, today: Date, lessonDays: Set<Date>) -> Bool {
        day == openingDay(today: today, lessonDays: lessonDays)
    }

    /// One school day forward or back, crossing weeks (back lands on a week's last school day, working Saturdays too).
    /// From a day outside the strip: forward is the strip's first day, back the previous week.
    static func step(day: Date, week: Date, lessonDays: Set<Date>, by dir: Int) -> (week: Date, day: Date) {
        let days = days(week: week, lessonDays: lessonDays)
        let j = (days.firstIndex(of: day) ?? (dir > 0 ? -1 : 0)) + dir
        if days.indices.contains(j) { return (week, days[j]) }
        let w = week.adding(days: 7 * dir)
        return (w, dir > 0 ? w : Self.days(week: w, lessonDays: lessonDays).last!)
    }

    /// The days of the month starting at `month`.
    static func monthDays(_ month: Date) -> [Date] {
        let n = Calendar.hu.range(of: .day, in: .month, for: month)!.count
        return (0..<n).map { month.adding(days: $0) }
    }

    /// Empty cells before the 1st in a Monday-first grid.
    static func leadingBlanks(month: Date) -> Int { (Calendar.hu.component(.weekday, from: month) + 5) % 7 }

    /// On a free weekend the timetable shows the next school day: says so, so "Ma" leading there isn't a surprise.
    static func weekendNote(today: Date, shown: Date, lessonDays: Set<Date>) -> String? {
        guard isFreeWeekend(today, lessonDays), shown == openingDay(today: today, lessonDays: lessonDays) else { return nil }
        return "Hétvége van: a következő tanítási nap órái"
    }

    private static func isFreeWeekend(_ day: Date, _ lessonDays: Set<Date>) -> Bool {
        Calendar.hu.isDateInWeekend(day) && !lessonDays.contains(day)
    }
}

/// The lessons a timetable screen shows for what it asked (a week, or a month's weeks), and whether it's loading.
@MainActor @Observable final class TimetableLoad {
    private(set) var lessons: [Lesson] = []
    private(set) var loading = false
    private var latest = 0

    /// Only the newest load lands: an older one answering late would show a stale list, or an empty one as a free day.
    /// - stillShown: whether what was asked is still on screen when the answer comes.
    /// - Returns: the lessons when they landed, nil when they didn't.
    @discardableResult func load(_ fetch: () async -> [Lesson], stillShown: () -> Bool) async -> [Lesson]? {
        latest += 1
        let ticket = latest
        loading = true
        let w = await fetch()
        guard ticket == latest else { return nil }  // a newer load's spinner and list are its own
        loading = false
        // cancelled, or its date no longer on screen: the list stays as it was
        guard !Task.isCancelled, stillShown() else { return nil }
        lessons = w
        return w
    }
}

/// The month view's weeks, each shown as soon as it answers: what the cache has at once, a fast week without waiting
/// for a slow one. Only the newest load lands, and only while its month (and account) is still on screen.
@MainActor @Observable final class MonthLoad {
    private(set) var byWeek: [Date: [Lesson]] = [:]
    private(set) var pending: Set<Date> = []
    private var month: Date?
    private var latest = 0
    private var running: (month: Date, asOf: Date?)?
    private var joined: [CheckedContinuation<Void, Never>] = []

    var lessons: [Lesson] { byWeek.values.flatMap { $0 } }
    var loading: Bool { !pending.isEmpty }
    func isLoading(week: Date) -> Bool { pending.contains(week) }

    /// - seed: the week's lessons at hand without a download (the store's cache); shown until its answer.
    /// - fetch: the week through the store (cached, downloaded, or its cache when the download failed).
    func load(month: Date, asOf: Date? = nil, weeks: [Date], seed: (Date) -> [Lesson], fetch: @escaping @Sendable (Date) async -> [Lesson],
              stillShown: @escaping () -> Bool) async {
        // the same month on the same data is already loading (a pull to refresh and its sync's own reload): wait for it
        if let r = running, r.month == month, r.asOf == asOf { return await withCheckedContinuation { joined.append($0) } }
        latest += 1
        let ticket = latest
        running = (month, asOf)
        if month != self.month { byWeek = [:]; self.month = month }  // another month: none of the last one's weeks
        for w in weeks where byWeek[w] == nil { byWeek[w] = seed(w) }  // a reload keeps what shows
        pending = Set(weeks)
        await withTaskGroup(of: (Date, [Lesson]).self) { group in
            for w in weeks { group.addTask { (w, await fetch(w)) } }
            for await (w, lessons) in group where ticket == latest && !Task.isCancelled && stillShown() {
                byWeek[w] = lessons
                pending.remove(w)
            }
        }
        guard ticket == latest else { return }  // a newer load ends the waits
        pending = []  // cancelled or no longer shown: no spinner left behind
        running = nil
        joined.forEach { $0.resume() }
        joined = []
    }
}

/// The day timeline: each lesson placed by its real start and end on the school's clock, overlapping ones side by
/// side, and the free time between lessons.
enum DayGrid {
    /// Minutes since the day's 0:00 in Budapest.
    struct Block: Equatable { let lesson: Lesson; let from: Int; let to: Int; let lane: Int; let lanes: Int }
    struct Free: Equatable { let from: Int; let to: Int }
    struct Layout: Equatable {
        var blocks: [Block] = []
        var free: [Free] = []
        /// From the first lesson's whole hour to the last one's end (no empty hour after it).
        var span: ClosedRange<Int> { (blocks.map(\.from).min() ?? 0) / 60 * 60...max(blocks.map(\.to).max() ?? 0, (blocks.map(\.from).min() ?? 0) / 60 * 60) }
    }
    /// A block's least length in minutes: an end at or before its start (bad data) or a very short lesson still shows.
    static let shortest = 10
    /// A gap this long between lessons is free time; a shorter one is a break.
    static let minFree = 30

    /// Minutes since 0:00 on the school's clock.
    static func minute(_ d: Date) -> Int { let c = Calendar.hu.dateComponents([.hour, .minute], from: d); return c.hour! * 60 + c.minute! }
    /// "45 p", "1 ó", "2 ó 15 p".
    static func length(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return [h > 0 ? "\(h) ó" : nil, m > 0 || h == 0 ? "\(m) p" : nil].compactMap { $0 }.joined(separator: " ")
    }

    static func layout(_ lessons: [Lesson]) -> Layout {
        let timed = lessons.map { l in
            let from = minute(l.start)
            let end = l.end.startOfDay > l.start.startOfDay ? 24 * 60 : minute(l.end)  // past midnight: the day's end
            return (l, from, max(end, min(from + shortest, 24 * 60)))
        }
        .sorted { ($0.1, -$0.2, $0.0.id) < ($1.1, -$1.2, $1.0.id) }  // in time order; starting together, the longer first

        var out = Layout(), run: [(Lesson, Int, Int, Int)] = [], laneEnds: [Int] = [], runEnd = 0
        func close() {
            out.blocks += run.map { Block(lesson: $0.0, from: $0.1, to: $0.2, lane: $0.3, lanes: laneEnds.count) }
            run = []; laneEnds = []
        }
        for (l, from, to) in timed {
            if !run.isEmpty && from >= runEnd {
                close()
                if from - runEnd >= minFree { out.free.append(Free(from: runEnd, to: from)) }
            }
            let lane = laneEnds.firstIndex { $0 <= from } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(to) } else { laneEnds[lane] = to }
            run.append((l, from, to, lane))
            runEnd = max(run.count == 1 ? to : runEnd, to)
        }
        close()
        return out
    }
}
