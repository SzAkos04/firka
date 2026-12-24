import Foundation

/// Which week and day the timetable shows.
/// `lessonDays`: the (start of) days that have real lessons, not just school-calendar events.
enum TimetableNav {
    /// The days with real lessons, for `lessonDays`.
    static func lessonDays(_ lessons: [Lesson]) -> Set<Date> {
        Set(lessons.filter { !$0.isEvent }.map { $0.start.startOfDay })
    }

    /// Monday–Friday of `week`, plus a weekend day when it has lessons, or when it's `keep` (the selected day: a linked
    /// Saturday stays in the strip even with no lesson known on it).
    static func days(week: Date, lessonDays: Set<Date>, keep: Date? = nil) -> [Date] {
        (0..<7).map { week.adding(days: $0) }.filter { $0 < week.adding(days: 5) || lessonDays.contains($0) || $0 == keep }
    }

    /// The title over the days shown: "dec. 21–25.", "dec. 28. – jan. 1.".
    static func weekTitle(_ first: Date, _ last: Date) -> String {
        let days = DayRange(start: first, last: last)
        return first.startOfMonth == last.startOfMonth ? StatsLogic.monthTitle(days) : days.text
    }
    /// Its room at the default text size: fixed, so the arrows don't move from week to week, and enough for one line (AUD-023).
    static let titleWidth = 156.0

    /// Stepping back into a week picks its last known school day before the week has loaded: once it has, that is the
    /// week's real last day (a working Saturday). `asked`: where the step landed; a day picked since stays.
    static func landing(asked: (week: Date, day: Date)?, week: Date, day: Date, lessonDays: Set<Date>) -> Date {
        guard let asked, asked.week == week, asked.day == day else { return day }
        return days(week: week, lessonDays: lessonDays).last ?? day
    }

    /// The day the strip keeps a column for (`days`' `keep`): the selected day, unless it is the free weekend day "Ma"
    /// leads to before a known-empty week (a break), chosen automatically: then the strip stays Monday–Friday with
    /// nothing selected (#106). A day `picked` on purpose (a link, a tap, the month view) always keeps its column, the
    /// same date too (#36/#53/#113).
    static func kept(day: Date, today: Date, lessonDays: Set<Date>, synced: Set<Date>, picked: Bool) -> Date? {
        !picked && isFreeWeekend(day, lessonDays) && day == openingDay(today: today, lessonDays: lessonDays, synced: synced) ? nil : day
    }

    /// Coming back to the app, the timetable opens again by the day's rules (the evening move) only while it still shows
    /// the day it chose itself, not one chosen on purpose, even the same date (#113a).
    static func reopensAutomatically(day: Date, autoSelected: Date?, picked: Bool) -> Bool { !picked && day == autoSelected }

    /// The last day (a Sunday) of the loaded weeks in a row from `week` on; nil when `week` itself isn't loaded.
    /// Nothing past a gap: a later week loaded on its own says nothing about the one before it.
    static func loadedUntil(week: Date, loaded: Set<Date>) -> Date? {
        guard loaded.contains(week) else { return nil }
        var w = week
        while loaded.contains(w.adding(days: 7)) { w = w.adding(days: 7) }
        return w.adding(days: 6)
    }

    /// What is known past a free time (#117): the next lesson to go to, or only how far the timetable is downloaded. The
    /// end of the downloaded weeks is never the end of a break: past it nothing is known.
    enum Ahead: Equatable {
        /// The next lesson's start (not a cancelled one: nothing to go to; not only hidden ones).
        case lesson(Date)
        /// Lessons ahead, all hidden by the student: not a break.
        case onlyHidden
        /// No lesson in the downloaded weeks in a row, which end on this day (a Sunday); later weeks unknown.
        case unknown(Date)
        /// The same while the week right after them is being looked at (`Search.running`), or after it failed (`.failed`).
        case searching(Date), failed(Date)
    }
    /// Looking past the downloaded weeks for the next lesson (AppStore.searchAhead), with the week it is downloading or
    /// that failed: only what is known up to that week is said as searching or failed (#122), never another week's end.
    enum Search: Equatable { case running(Date), failed(Date), done }

    /// What is known from `after` on, from the lessons of the weeks downloaded in a row from its week (nil when that week
    /// isn't): school-calendar events aren't lessons, a missing week ends what is known.
    static func ahead(after: Date, lessons: [Lesson], loaded: Set<Date>, isHidden: (Lesson) -> Bool, search: Search? = nil) -> Ahead? {
        guard let end = loadedUntil(week: after.startOfWeek, loaded: loaded) else { return nil }
        let toGo = lessons.filter { !$0.isEvent && !$0.cancelled && $0.end > after && $0.start < end.adding(days: 1) }
        if let next = toGo.filter({ !isHidden($0) }).map(\.start).min() { return .lesson(next) }
        if !toGo.isEmpty { return .onlyHidden }
        let gap = end.adding(days: 1)
        return switch search {
        case .running(gap)?: .searching(end)
        case .failed(gap)?: .failed(end)
        default: .unknown(end)
        }
    }

    /// Whether a free time may say what is ahead: known weeks that end before today (a past week before a gap) say
    /// nothing about what comes now.
    static func saysAhead(_ ahead: Ahead, today: Date) -> Bool {
        switch ahead {
        case .unknown(let end), .searching(let end), .failed(let end): end >= today
        case .lesson, .onlyHidden: true
        }
    }

    /// How many weeks past this and next week the search downloads at most: a break, never a whole summer.
    static let searchWeeks = 4

    /// The week to download next looking for the next lesson (#117): only when this and next week are downloaded with
    /// none ahead, the one right after what is known, at most `searchWeeks` past next week. nil: nothing to look for.
    static func weekToSearch(now: Date, ahead: Ahead?) -> Date? {
        guard case .unknown(let end)? = ahead else { return nil }
        let week = end.adding(days: 1), first = now.startOfWeek.adding(days: 14)
        return week >= first && week < first.adding(days: 7 * searchWeeks) ? week : nil
    }

    /// Órarend's clock, the instant (#201): from midnight, today's finished lessons would still count as ahead and the
    /// search past a break wouldn't start. UI tests: FIRKA_TIMETABLE_ENTRY_NOW.
    static func entryClock(_ env: [String: String], now: Date) -> Date {
        #if DEBUG
        if let s = env["FIRKA_TIMETABLE_ENTRY_NOW"], let d = ISO8601DateFormatter().date(from: s) { return d }
        #endif
        return now
    }

    /// "január 4., hétfő".
    static func dayText(_ day: Date) -> String { "\(day.hu("MMMMd")), \(day.hu("EEEE"))" }

    /// "december 27-ig".
    static func untilText(_ day: Date) -> String { day.until(month: "MMMM") }

    /// The week whose strip shows `day`; a free weekend day goes with the coming week.
    static func week(showing day: Date, lessonDays: Set<Date>) -> Date {
        isFreeWeekend(day, lessonDays) ? day.startOfWeek.adding(days: 7) : day.startOfWeek
    }

    /// Where the timetable opens and "Ma" jumps: today, or on a free weekend the next Monday.
    /// - synced: weeks known to be downloaded. A free weekend before a coming week known to be lesson-free (a break)
    ///   has no next school day to show: it stays on the day itself.
    static func openingDay(today: Date, lessonDays: Set<Date>, synced: Set<Date> = []) -> Date {
        guard isFreeWeekend(today, lessonDays) else { return today }
        let monday = today.startOfWeek.adding(days: 7)
        let knownFree = synced.contains(monday) && !lessonDays.contains { $0 >= monday && $0 < monday.adding(days: 7) }
        return knownFree ? today : monday
    }

    /// After today's last lesson ends (a cancelled one's too), open on the next school day. A day without lessons is
    /// over only if its week loaded; a week that failed stays on today.
    static func entryDay(now: Date, lessons: [Lesson], synced: Set<Date>) -> Date {
        let today = now.startOfDay
        let real = lessons.filter { !$0.isEvent && $0.start < $0.end }
        let days = lessonDays(real)  // a cancelled lesson's day too, as the strip and "Ma" count it: its card shows
        let lastEnd = real.filter { $0.start.startOfDay == today }.map(\.end).max()
        if lastEnd.map({ $0 <= now }) ?? synced.contains(today.startOfWeek) {
            if let next = days.filter({ $0 > today }).min() { return next }
            let next = openingDay(today: today.adding(days: 1), lessonDays: days, synced: synced)
            // a day known to be free isn't the next school day: with no lesson ahead in the loaded weeks, stay
            if synced.contains(next.startOfWeek) { return openingDay(today: today, lessonDays: days, synced: synced) }
            return next
        }
        return openingDay(today: today, lessonDays: days, synced: synced)
    }

    /// Why it opened on `shown` instead of today (a free weekend or weekday); nil for today or the usual evening move.
    static func entryNote(now: Date, shown: Date, lessons: [Lesson]) -> String? {
        let today = now.startOfDay
        guard shown != today, !lessons.contains(where: { !$0.isEvent && $0.start < $0.end && $0.start.startOfDay == today }) else { return nil }
        // #175 the week it's on says which: a working Sunday is this week's, not the next one
        return Calendar.hu.isDateInWeekend(today) && shown.startOfWeek != today.startOfWeek
            ? "Hétvége van, ezért a jövő hetet látod." : "Ma nincs órád, ezért a következő órákat látod."
    }

    /// `weeks` weeks forward or back: Monday is selected, or on the week "Ma" leads to, that day.
    static func move(week: Date, by weeks: Int, today: Date, lessonDays: Set<Date>, synced: Set<Date> = []) -> (week: Date, day: Date) {
        let w = week.adding(days: 7 * weeks)
        let opening = openingDay(today: today, lessonDays: lessonDays, synced: synced)
        return (w, opening.startOfWeek == w ? opening : w)
    }

    /// Whether `day` is where "Ma" leads, so the button has nothing to do.
    static func isAtToday(day: Date, today: Date, lessonDays: Set<Date>, synced: Set<Date> = []) -> Bool {
        day == openingDay(today: today, lessonDays: lessonDays, synced: synced)
    }

    /// The sideways week has no day to pick: "Ma" has nothing to do on the week it leads to.
    static func isAtToday(week: Date, today: Date, lessonDays: Set<Date>, synced: Set<Date> = []) -> Bool {
        week == openingDay(today: today, lessonDays: lessonDays, synced: synced).startOfWeek
    }

    /// The sideways week's pages: a year either side of today and of `anchor` (the week it opened on, or was last
    /// re-centred on), every week between them, so the week shown always has a page to either side.
    static func weekPages(anchor: Date, today: Date) -> [Date] {
        let a = anchor.startOfWeek, t = today.startOfWeek
        let first = min(a, t).adding(days: -364), last = max(a, t).adding(days: 364)
        return Array(sequence(first: first) { $0 < last ? $0.adding(days: 7) : nil })
    }
    /// The anchor for `week`: kept while `week` has a page either side, else `week` itself (it reached an edge, or came
    /// from far away: a notification, the month view).
    static func anchor(week: Date, anchor: Date, today: Date) -> Date {
        let pages = weekPages(anchor: anchor, today: today)
        guard let i = pages.firstIndex(of: week), i > 0, i < pages.count - 1 else { return week }
        return anchor
    }

    /// One shown day forward or back, crossing weeks (back lands on a week's last shown day, working Saturdays too), by
    /// the strip's own rule. From a day outside the strip (the break's
    /// free weekend, #106): the shown day after it or before it, else the next or previous week.
    static func step(day: Date, week: Date, lessonDays: Set<Date>, by dir: Int) -> (week: Date, day: Date) {
        let days = days(week: week, lessonDays: lessonDays)
        let j = days.firstIndex(of: day).map { $0 + dir } ?? (dir > 0 ? days.firstIndex { $0 > day } ?? days.count : (days.lastIndex { $0 < day } ?? -1))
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
    static func weekendNote(today: Date, shown: Date, lessonDays: Set<Date>, synced: Set<Date> = []) -> String? {
        guard isFreeWeekend(today, lessonDays), shown != today, shown == openingDay(today: today, lessonDays: lessonDays, synced: synced) else { return nil }
        return "Hétvége van, ezért a jövő hetet látod."
    }

    /// "munkanap" on a weekend day: only with real lessons on it (a cancelled one counts, a school-calendar event alone
    /// doesn't, and hiding a lesson in Firka doesn't change the school's timetable); never a free day (#116).
    static func isWorkingWeekend(_ day: Date, lessonDays: Set<Date>) -> Bool {
        Calendar.hu.isDateInWeekend(day) && lessonDays.contains(day)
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

/// The sideways week's days: each lesson placed by its real start and end on the school's clock, overlapping ones side
/// by side.
enum DayGrid {
    /// Minutes since the day's 0:00 in Budapest.
    /// `run`: which group of lessons sharing time it belongs to (they share `lanes`).
    struct Block: Equatable { let lesson: Lesson; let from: Int; let to: Int; let lane: Int; let lanes: Int; var run = 0 }
    struct Layout: Equatable {
        var blocks: [Block] = []
        /// From the first lesson's whole hour to the last one's end (no empty hour after it).
        var span: ClosedRange<Int> { (blocks.map(\.from).min() ?? 0) / 60 * 60...max(blocks.map(\.to).max() ?? 0, (blocks.map(\.from).min() ?? 0) / 60 * 60) }
        /// The lesson's group: every lesson sharing time with it, chained through the others (what a tap lists).
        func group(of id: String) -> [Block] {
            guard let run = blocks.first(where: { $0.lesson.id == id })?.run else { return [] }
            return blocks.filter { $0.run == run }
        }
    }
    /// A block's least length in minutes: an end at or before its start (bad data) or a very short lesson still shows.
    static let shortest = 10

    /// Minutes since 0:00 on the school's clock.
    static func minute(_ d: Date) -> Int { let c = Calendar.hu.dateComponents([.hour, .minute], from: d); return c.hour! * 60 + c.minute! }

    /// The least points per hour: a 45-minute lesson keeps its subject and room; a longer day scrolls.
    static let leastPerHour = 56.0

    /// Points per hour so `span` fills `height`, but at least `least` (then the grid scrolls).
    static func perHour(height: Double, span: ClosedRange<Int>, least: Double) -> Double {
        span.count > 1 ? max(least, height / (Double(span.upperBound - span.lowerBound) / 60)) : least
    }
    /// Where `minute` is on a grid starting at `top`.
    static func offset(_ minute: Int, top: Int, perHour: Double) -> Double { Double(minute - top) / 60 * perHour }

    static func layout(_ lessons: [Lesson]) -> Layout {
        let timed = lessons.map { l in
            let from = minute(l.start)
            let end = l.end.startOfDay > l.start.startOfDay ? 24 * 60 : minute(l.end)  // past midnight: the day's end
            return (l, from, max(end, min(from + shortest, 24 * 60)))
        }
        .sorted { ($0.1, -$0.2, $0.0.id) < ($1.1, -$1.2, $1.0.id) }  // in time order; starting together, the longer first

        var out = Layout(), run: [(Lesson, Int, Int, Int)] = [], laneEnds: [Int] = [], runEnd = 0
        func close() {
            let id = out.blocks.last.map { $0.run + 1 } ?? 0
            out.blocks += run.map { Block(lesson: $0.0, from: $0.1, to: $0.2, lane: $0.3, lanes: laneEnds.count, run: id) }
            run = []; laneEnds = []
        }
        for (l, from, to) in timed {
            if !run.isEmpty && from >= runEnd { close() }
            let lane = laneEnds.firstIndex { $0 <= from } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(to) } else { laneEnds[lane] = to }
            run.append((l, from, to, lane))
            runEnd = max(run.count == 1 ? to : runEnd, to)
        }
        close()
        return out
    }
}
