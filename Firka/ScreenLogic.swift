import Foundation

/// What the screens show; the views only lay it out.
extension Lesson {
    /// In progress at `now` (a cancelled one never is).
    func isOn(at now: Date) -> Bool { start <= now && end > now && !cancelled }

    /// The test announced for this lesson, by the one rule every screen uses (`HomeLogic.lesson(of:in:)`);
    /// `lessons`: the timetable around it, its hidden lessons too.
    func announcedTest(in tests: [AnnouncedTest], lessons: [Lesson]) -> AnnouncedTest? {
        // by occurrence: another day's lesson may have this id, and a sync may have changed this one under an open page
        let day = lessons.contains { $0.occurrence == occurrence } ? lessons : lessons + [self]
        return tests.first { HomeLogic.lesson(of: $0, in: day)?.occurrence == occurrence }
    }

    /// This lesson as its week has it now (a page stays open over a sync): the same one, else that day's with its id, else,
    /// as a planned lesson gets a new id once logged, the only one of its subject at its time.
    func latest(in week: [Lesson]) -> Lesson {
        if let same = week.first(where: { $0.occurrence == occurrence })
            ?? week.first(where: { $0.id == id && $0.start.startOfDay == start.startOfDay }) { return same }
        guard let subjectID = subject?.id.meaningful else { return self }
        let there = week.filter { $0.start == start && $0.subject?.id.meaningful == subjectID }
        return there.count == 1 ? there[0] : self
    }
    /// The school system's word for its state; a coming lesson's is only its placeholder ("Nem naplózott"), so none.
    func shownState(at now: Date) -> String? { start <= now || cancelled ? stateText : nil }
    /// Cancelled or substituted, in words (not only by strikethrough and colour).
    var status: String? { cancelled ? "Elmarad" : substitute != nil ? "Helyettesítés" : nil }
    /// Its row's second line: who and where; a substitute's name with its word, so that both fit one line.
    var rowDetails: String {
        let place = room?.knownRoom.map { $0.roomLabel }.map { $0.count > 16 ? $0 : $0.unbroken }  // "7-es terem", not a bare "7"
        if let sub = substitute { return [cancelled ? status : nil, "Helyettes: \(sub.renamedTeacher)", place].compactMap { $0 }.joined(separator: " · ") }
        return [status, teacher?.renamedTeacher.meaningful, place].compactMap { $0 }.joined(separator: " · ")  // a missing one leaves no gap
    }
    /// "8:55–9:40"
    var span: String { "\(start.time)–\(end.time)" }
    static let testCancelled = "az óra elmarad"
    /// When its test is: a cancelled lesson's may still be on.
    var testTime: String { cancelled ? Self.testCancelled : span }
    /// What VoiceOver reads for a lesson row: subject, state, time, room.
    var spoken: String {
        [title, status, span, room?.knownRoom.map { "terem: \($0)" }].compactMap { $0 }.joined(separator: ", ")
    }
    /// The same for its row, with the test the row shows; a hidden one shown again says so, not only by fading.
    func spokenRow(hidden: Bool, test: AnnouncedTest?) -> String {
        [spoken, hidden ? "elrejtve" : nil, test?.line].compactMap { $0 }.joined(separator: ", ")
    }
    /// Its marks in words: homework, and a test (`test`) nothing else says.
    func spokenMarks(test: Bool) -> String {
        [test ? "számonkérés" : nil, homeworkID != nil ? "házi feladat" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

enum HomeLogic {
    /// A day's tests: each in the row of its lesson when that is certain (`lesson(of:in:)`, against the whole day, its
    /// hidden lessons too) and shown; the rest listed apart, each once: an unsure one, one whose lesson is hidden,
    /// a second one for the same lesson. `shown`: the rows on screen (nil: all of `lessons`).
    static func dayTests(_ tests: [AnnouncedTest], lessons: [Lesson], shown: [Lesson]? = nil, day: Date) -> (inLesson: [String: AnnouncedTest], rest: [AnnouncedTest]) {
        let visible = Set((shown ?? lessons).map(\.id))
        var inLesson: [String: AnnouncedTest] = [:], rest: [AnnouncedTest] = []
        for t in tests where t.date.startOfDay == day {
            if let l = lesson(of: t, in: lessons), visible.contains(l.id), inLesson[l.id] == nil { inLesson[l.id] = t } else { rest.append(t) }
        }
        return (inLesson, rest)
    }

    /// How often Home redraws, in seconds; in debug builds FIRKA_HOME_REDRAW (UI tests), not to wait out half a minute.
    static var redraw: Double {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_HOME_REDRAW"].flatMap(Double.init) { return s }
        #endif
        return 30
    }

    /// Home's now: the timeline's; in debug builds FIRKA_HOME_NOW (UI tests), fixed, which the finishedTest demo uses too.
    static func now(_ timeline: Date) -> Date {
        #if DEBUG
        if let d = TestClock.at("FIRKA_HOME_NOW") {
            let since = getenv("FIRKA_HOME_TICKS").flatMap { Double(String(cString: $0)) }.map { Date().timeIntervalSince1970 - $0 } ?? 0
            return d + (since * 60).rounded(.down)
        }
        #endif
        return timeline
    }

    /// Hungarian order: family name first, so the first given name is the 2nd word; "Dr.", "ifj." or an initial ("Kovács B. Anna") is none.
    static func firstName(_ name: String) -> String {
        let parts = name.split(whereSeparator: \.isWhitespace).filter { !$0.hasSuffix(".") }.map(String.init)
        return parts.count >= 2 ? parts[1] : parts.first ?? ""
    }

    /// - fits: whether the bar has the width for it: the morning's and the evening's greeting leave a longer name no room.
    static func greeting(name: String, hour: Int, fits: (String) -> Bool = { _ in true }) -> String {
        let first = firstName(name)
        let hello = (4..<9).contains(hour) ? "Jó reggelt" : (9..<18).contains(hour) ? "Szia" : "Jó estét"
        let text = "\(hello), \(first)!"
        return first.isEmpty ? "Firka" : fits(text) ? text : "Szia, \(first)!"
    }

    /// The lesson in progress, the next one, and today's remaining lessons, else the next school day's (none when
    /// that isn't loaded).
    static func today(_ all: [Lesson], now: Date, isHidden: (Lesson) -> Bool) -> (current: Lesson?, next: Lesson?, day: Date, lessons: [Lesson]) {
        let lessons = all.filter { !$0.isEvent && !isHidden($0) }.sorted { $0.start < $1.start }
        let current = lessons.first { $0.isOn(at: now) }
        let next = lessons.first { $0.start > now && !$0.cancelled }
        guard let day = lessons.first(where: { $0.end > now })?.start.startOfDay else { return (current, next, now.startOfDay, []) }
        return (current, next, day, lessons.filter { $0.start.startOfDay == day })
    }

    /// Home's upcoming tests: from today on, without the ones whose lesson has ended (KRÉTA's times). `lessons` is the
    /// whole timetable, ended and hidden lessons too; a test whose lesson isn't certain stays for its whole day.
    static func upcomingTests(_ tests: [AnnouncedTest], lessons: [Lesson], verified: Set<Date>, now: Date) -> [AnnouncedTest] {
        testSections(tests, lessons: lessons, verified: verified, now: now).upcoming
    }

    /// Számonkérések' Közelgő and Korábbi, by Home's rule: a test is over when its certain lesson has ended,
    /// else at the end of its day. Korábbi the latest first.
    static func testSections(_ tests: [AnnouncedTest], lessons: [Lesson], verified: Set<Date>, now: Date) -> (upcoming: [AnnouncedTest], past: [AnnouncedTest]) {
        let (upcoming, past) = split(tests, today: now.startOfDay, date: \.date)
        // only a trusted lesson's end ends a test; without one it stays its whole Budapest day
        let over = upcoming.filter { t in confirmedLesson(of: t, in: lessons, verified: verified).map { $0.end <= now } ?? false }
        let ended = Set(over.map(\.id))
        return (upcoming.filter { !ended.contains($0.id) }, over.sorted { $0.date > $1.date } + past)
    }

    /// A test's lesson, only when certain: KRÉTA's link (on one lesson only; on several, none), else the day's only
    /// lesson of its subject (with its number, if it has one).
    static func lesson(of test: AnnouncedTest, in lessons: [Lesson]) -> Lesson? {
        let from = test.date.startOfDay, to = from.adding(days: 1)  // once, not a calendar lookup per lesson
        let day = lessons.filter { !$0.isEvent && $0.start >= from && $0.start < to }
        let linked = day.filter { $0.testID == test.id }
        if !linked.isEmpty { return linked.count == 1 ? linked[0] : nil }
        let same = day.filter { $0.subject?.id == test.subject.id && (test.lessonNumber == nil || $0.number == test.lessonNumber) }
        return same.count == 1 ? same[0] : nil
    }

    /// Home's lesson rows: each test in the row of its lesson only when that is certain (`lesson(of:in:)`, as its
    /// expiry); an unsure one stays in the tests section alone. `lessons` is the whole timetable.
    static func rowTests(_ tests: [AnnouncedTest], lessons: [Lesson]) -> [Lesson: AnnouncedTest] {
        Dictionary(tests.compactMap { t in lesson(of: t, in: lessons).map { ($0, t) } }) { a, _ in a }
    }

    /// The lessons with a test, by KRÉTA's link or by `rowTests`.
    static func testLessons(_ tests: [AnnouncedTest], lessons: [Lesson]) -> Set<Lesson.Occurrence> {
        Set(lessons.filter { $0.testID != nil }.map(\.occurrence) + rowTests(tests, lessons: lessons).keys.map(\.occurrence))
    }

    /// "Ma", "Holnap", "Tegnap", a weekday of the coming week ("Csütörtök"), else the date ("Febr. 3."): Budapest's days.
    static func dayText(_ d: Date, now: Date) -> String {
        let days = Calendar.hu.dateComponents([.day], from: now.startOfDay, to: d.startOfDay).day ?? 0
        switch days {
        case 0: return "Ma"
        case 1: return "Holnap"
        case -1: return "Tegnap"
        case 2...6: return d.hu("EEEE").capitalizedFirst
        default: return d.hu("MMMd").capitalizedFirst
        }
    }

    /// When a test is: its lesson's number and time only when that lesson is certain and current
    /// (`confirmedLesson`): "Holnap, 2. óra · 8:55–9:40"; a cancelled lesson says so without a time (the test itself may
    /// still be on); otherwise the day, with KRÉTA's own lesson number for the test if it gave one.
    /// `lessons`: the known timetable, hidden lessons too.
    static func testWhen(_ t: AnnouncedTest, lessons: [Lesson], verified: Set<Date>, now: Date) -> String {
        let day = dayText(t.date, now: now)
        guard let l = confirmedLesson(of: t, in: lessons, verified: verified) else { return day + (t.lessonNumber.map { ", \($0). óra" } ?? "") }
        let n = l.number.map { ", \($0). óra" } ?? ""
        return day + n + " · " + l.testTime
    }

    /// A test's lesson to say when it is: certain (`lesson(of:in:)`) and of a week downloaded since the last sync
    /// (`verified`, the store's `trustedWeeks`), not a failed week's cached copy nor yesterday's sync. Its
    /// time, room and end (a test's expiry) come only from it; Home's placing of tests keeps `lesson(of:in:)`.
    static func confirmedLesson(of t: AnnouncedTest, in lessons: [Lesson], verified: Set<Date>) -> Lesson? {
        guard let l = lesson(of: t, in: lessons), verified.contains(l.start.startOfWeek) else { return nil }
        return l
    }

    /// One downloaded part of the account and how current it is (the status details).
    struct Source: Equatable {
        enum State: Equatable { case fresh, partial, cached, missing }
        var name: String
        var state: State
    }

    /// Each part as Home's details tell it: this sync's, an earlier one's (a failed download, or the whole sync
    /// failing), or never downloaded: never "cached" for what never came, never "fresh" for what failed.
    static func sources(_ data: Snapshot, syncFailed: Bool, freshness: Freshness, now: Date) -> [Source] {
        let loaded = data.loadedHistory
        func list(_ name: String, _ kind: String) -> Source {
            let had = loaded.contains(kind)
            if data.failed.contains(kind) || syncFailed { return Source(name: name, state: had ? .cached : .missing) }
            return Source(name: name, state: .fresh)
        }
        let anyMessages = !data.messageSources.isEmpty
        // KRÉTA's three mailboxes: some failing while others came is part current
        let failedSources = data.failed.filter { $0.hasPrefix("messages.") }
        let messages: Source.State = syncFailed || failedSources.isSuperset(of: ["messages.n", "messages.f", "messages.p"]) ? (anyMessages ? .cached : .missing)
            : failedSources.isEmpty ? .fresh : .partial
        // a week this sync failed: its earlier copy where there is one, never "from before" for what never came
        let timetable: Source.State
        switch freshness {
        case .neverLoaded: timetable = .missing
        case .fresh: timetable = syncFailed ? .cached : .fresh
        case .stale: timetable = .cached
        case .incomplete:
            let week = now.startOfWeek, failedWeeks = Set([week, week.adding(days: 7)]).subtracting(data.syncedWeeks)
            timetable = data.lessons.contains { failedWeeks.contains($0.start.startOfWeek) } ? .cached : failedWeeks.count < 2 ? .partial : .missing
        }
        guard data.updated != nil else { return ["Órarend", "Jegyek", "Számonkérések", "Házi feladatok", "Üzenetek", "Hiányzások"].map { Source(name: $0, state: .missing) } }
        return [Source(name: "Órarend", state: timetable), list("Jegyek", "grades"),
                list("Számonkérések", "tests"), list("Házi feladatok", "homework"),
                Source(name: "Üzenetek", state: messages),
                list("Hiányzások", "absences")]
    }

    /// The shown lists the last sync couldn't refresh, so what they show (or don't) is from before:
    /// "Nem sikerült frissíteni: számonkérések, házi feladatok."; nil when there's none. Each list named once.
    /// - testsInToday: Mai órák marks lessons with their tests, so the tests show there too; false only when
    ///   none of its rows has one.
    static func staleNote(_ sections: [HomeSection], failed: Set<String>, testsInToday: Bool = true) -> String? {
        let lists: [(shown: Bool, failed: Bool, name: String)] = [
            (sections.contains(.tests) || sections.contains(.today) && testsInToday, failed.contains("tests"), "számonkérések"),
            (sections.contains(.homework), failed.contains("homework"), "házi feladatok"),
            (sections.contains(.grades) || sections.contains(.surprise), failed.contains("grades"), "jegyek"),
            (sections.contains(.messages), failed.contains { $0.hasPrefix("messages.") }, "üzenetek"),
            (sections.contains(.absences), failed.contains("absences"), "hiányzások"),
        ]
        let stale = lists.filter { $0.shown && $0.failed }.map(\.name)
        return stale.isEmpty ? nil : "Nem sikerült frissíteni: \(stale.joined(separator: ", "))."
    }

    /// Whether Absences shows its counters: with records (an earlier download's too), or for a list that is really empty;
    /// never zeros above "couldn't be loaded".
    static func absenceCounters(_ data: Snapshot, syncFailed: Bool) -> Bool {
        data.updated != nil && (!data.absences.isEmpty || (data.loadedHistory.contains("absences") && !syncFailed && !data.failed.contains("absences")))
    }

    /// Home in two halves (iPhone Duo's inner display): the lesson and the day, and beside them the rest, in the student's order. With
    /// only one of the two, half of what is shown on each side.
    static func halves(_ sections: [HomeSection]) -> (left: [HomeSection], right: [HomeSection]) {
        let day = sections.filter { $0 == .now || $0 == .today }, rest = sections.filter { !day.contains($0) }
        if !day.isEmpty && !rest.isEmpty { return (day, rest) }
        let half = (sections.count + 1) / 2
        return (Array(sections.prefix(half)), Array(sections.dropFirst(half)))
    }

    /// A home section's preview: five, and whether a link to the whole list is needed (only with a sixth).
    static func preview<T>(_ items: [T], limit: Int = 5) -> ([T], Bool) { (Array(items.prefix(limit)), items.count > limit) }

    // MARK: The card says what is on and where next; the day's section says how many are left, until when

    /// Home's card. `lesson`: the one going on, or the one coming; `then`: during a lesson, the next one.
    struct Card: Equatable {
        enum Kind: Equatable { case before, lesson, last, gap, free, nextDay }
        var kind: Kind
        var lesson: Lesson
        var then: Lesson? = nil
    }

    /// From the day Home shows (`today(…).lessons`: today's, or once they're over the next school day's), its visible
    /// lessons. Cancelled ones are nothing to go to. Between two lessons a free period ("lyukasóra") only with evidence: a
    /// cancelled lesson in the gap, or a lesson number missing; otherwise a break, whatever its length. Nothing left to go
    /// to on the day (every lesson, or the last ones, cancelled): `next` (`today(…).next`) on its own day. During a
    /// lesson the next is the first still to start, so overlapping entries never make it the last. A timetable not
    /// confirmed today: what is on and what comes, nothing it can't know ("utolsó óra", "lyukasóra").
    /// - hidden: the day's lessons the student hid: a gap they stand in isn't a free period on its own (`FreePeriod`).
    static func card(_ day: [Lesson], now: Date, next: Lesson? = nil, freshness: Freshness = .fresh, hidden: [Lesson] = []) -> Card? {
        let all = day.filter { !$0.isEvent }.sorted { $0.start < $1.start }, toGo = all.filter { !$0.cancelled }
        let nextDay = next.map { Card(kind: .nextDay, lesson: $0) }
        guard let first = toGo.first else { return nextDay }
        if first.start.startOfDay != now.startOfDay { return Card(kind: .nextDay, lesson: first) }
        let sure = freshness == .fresh
        if let current = toGo.first(where: { $0.isOn(at: now) }) {
            let then = toGo.first { $0.start > now }
            return Card(kind: then == nil && sure ? .last : .lesson, lesson: current, then: then)
        }
        guard let coming = toGo.first(where: { $0.start > now }) else { return nextDay }
        guard let previous = toGo.last(where: { $0.end <= now }) else { return Card(kind: .before, lesson: coming) }
        let cancelledBetween = all.contains { $0.cancelled && $0.start >= previous.end && $0.end <= coming.start }
        let free = FreePeriod.isFree(previousNumber: previous.number, nextNumber: coming.number, cancelledBetween: cancelledBetween,
                                     hiddenBetween: hidden.contains { $0.start < coming.start && $0.end > previous.end })
        if !free { return Card(kind: .gap, lesson: coming) }
        return Card(kind: sure ? .free : .before, lesson: coming)
    }

    /// Órarend's row in today's list: the break running at `now`, which is Home's card when it stands between two lessons
    /// (a free period by the same evidence); nil in a lesson, before the first, after the last, and when the card can't say.
    /// `day`: today's lessons, the hidden ones too.
    static func pause(_ day: [Lesson], now: Date, freshness: Freshness = .fresh, isHidden: (Lesson) -> Bool = { _ in false }) -> Card? {
        let card = card(day.filter { !isHidden($0) }, now: now, freshness: freshness, hidden: day.filter { !$0.isEvent && isHidden($0) })
        return card.flatMap { $0.kind == .gap || $0.kind == .free ? $0 : nil }
    }

    /// The day's section header: how many lessons are still to come (the whole day's before it starts) and when the last
    /// one ends. nil when none is left to come (the last lesson: the card says so).
    struct DaySummary: Equatable { var count: Int; var end: Date; var whole: Bool }
    static func daySummary(_ day: [Lesson], now: Date) -> DaySummary? {
        let toGo = day.filter { !$0.isEvent && !$0.cancelled }.sorted { $0.start < $1.start }
        guard let first = toGo.first, let end = toGo.map(\.end).max() else { return nil }
        let whole = first.start > now
        let count = whole ? toGo.count : toGo.filter { $0.start > now }.count
        return count == 0 ? nil : DaySummary(count: count, end: end, whole: whole)
    }

    /// The day's changes in words, only what its lessons say: a later start, an earlier end, a cancelled lesson between,
    /// a substitute (not of a cancelled lesson).
    struct DayChange: Equatable { var cancelled: Bool; var text: String }
    static func dayChanges(_ day: [Lesson]) -> [DayChange] {
        let all = day.filter { !$0.isEvent }.sorted { $0.start < $1.start }
        guard !all.isEmpty else { return [] }
        guard let first = all.firstIndex(where: { !$0.cancelled }), let last = all.lastIndex(where: { !$0.cancelled }) else {
            return [DayChange(cancelled: true, text: "Minden órád elmarad.")]
        }
        // by time, not by place in the list: one cancelled in a held lesson's slot (replaced, two groups) is neither
        let held = (start: all[first].start, end: all[first...last].filter { !$0.cancelled }.map(\.end).max()!)
        let leading = { (l: Lesson) in l.cancelled && l.end <= held.start }, trailing = { (l: Lesson) in l.cancelled && l.start >= held.end }
        let lead = all.count(where: leading), trail = all.count(where: trailing)
        let (start, end) = (held.start.time, held.end.time)
        let leadWords = lead == 1 ? "az első" : "az első \(lead)", trailWords = trail == 1 ? "az utolsó" : "az utolsó \(trail)"
        var out: [DayChange] = []
        if lead > 0 && trail > 0 {
            out.append(DayChange(cancelled: true, text: "\(leadWords.capitalizedFirst) és \(trailWords) órád elmarad: \(start)-kor kezdesz, \(end)-kor végzel."))
        } else if lead > 0 {
            out.append(DayChange(cancelled: true, text: "\(leadWords.capitalizedFirst) órád elmarad, \(start)-kor kezdesz."))
        } else if trail > 0 {
            out.append(DayChange(cancelled: true, text: "\(trailWords.capitalizedFirst) órád elmarad, \(end)-kor végzel."))
        }
        out += all.filter { $0.cancelled && !leading($0) && !trailing($0) }.map { DayChange(cancelled: true, text: "Elmarad: \($0.title), \($0.span).") }
        out += all.filter { !$0.cancelled }.compactMap { l in
            l.substitute.map { DayChange(cancelled: false, text: "\($0.renamedTeacher) helyettesít: \(l.title), \(l.start.time).") }
        }
        return out
    }

    /// The lessons over (folded into one row on Home); never the one going on, nor a cancelled one: it didn't take place,
    /// and its row stays in the list with its status.
    static func finished(_ day: [Lesson], now: Date) -> [Lesson] { day.filter { $0.end <= now && !$0.cancelled } }

    /// Home's free period: nil while a lesson to go to is ahead in the sync's timetable: the card shows it.
    /// A cancelled one isn't (the card never shows it as next): it stays in the day list. Lessons all hidden by the
    /// user aren't a break: `.onlyHidden`. Otherwise what the timetable knows past it (`AppStore.ahead`, the same as
    /// Órarend's). School-calendar events aren't lessons.
    static func lessonFree(_ all: [Lesson], now: Date, isHidden: (Lesson) -> Bool, ahead: TimetableNav.Ahead?) -> TimetableNav.Ahead? {
        let soon = all.filter { !$0.isEvent && !$0.cancelled && $0.end > now }
        if soon.contains(where: { !isHidden($0) }) { return nil }
        return soon.isEmpty ? ahead : .onlyHidden
    }

    enum Freshness: Equatable { case fresh, neverLoaded, incomplete, stale(Date) }

    /// Whether the home screen's lessons can be trusted: a free day is only celebrated when the timetable is today's.
    static func freshness(updated: Date?, syncedWeeks: Set<Date>, now: Date) -> Freshness {
        guard let updated else { return .neverLoaded }
        let week = now.startOfWeek
        guard syncedWeeks.contains(week), syncedWeeks.contains(week.adding(days: 7)) else { return .incomplete }
        return updated < now.startOfDay ? .stale(updated) : .fresh
    }

    /// "Még N perc" on the lesson card.
    static func minutesLeft(until end: Date, now: Date) -> Int { Int((end.timeIntervalSince(now) / 60).rounded(.up)) }

    /// "8 perc", "1 óra", "1 óra 15 perc" until `end` (minutes rounded up, as `minutesLeft`).
    static func duration(until end: Date, now: Date) -> String {
        let m = minutesLeft(until: end, now: now), (h, r) = (m / 60, m % 60)
        return h == 0 ? "\(m) perc" : r == 0 ? "\(h) óra" : "\(h) óra \(r) perc"
    }

    /// The home screen's homework: upcoming, without the done ones (`OwnMarks.isDone`).
    static func openHomework(_ items: [Homework], today: Date, isDone: (Homework) -> Bool) -> [Homework] {
        homeworkSections(items, today: today, isDone: isDone).open
    }

    /// The homework list: the upcoming ones still open, the upcoming done ones, and the past ones.
    static func homeworkSections(_ items: [Homework], today: Date, isDone: (Homework) -> Bool) -> (open: [Homework], done: [Homework], past: [Homework]) {
        let (upcoming, past) = split(items, today: today, date: \.due)
        return (upcoming.filter { !isDone($0) }, upcoming.filter(isDone), past)
    }

    /// Homework/tests: from today on soonest first, before today latest first.
    static func split<T>(_ items: [T], today: Date, date: (T) -> Date) -> (upcoming: [T], past: [T]) {
        (items.filter { date($0) >= today }.sorted { date($0) < date($1) },
         items.filter { date($0) < today }.sorted { date($0) > date($1) })
    }
}

/// Wording for a list whose last download failed, so "Nincs…" never stands in for an error.
enum ListState {
    enum Status: Equatable { case loading, failed, loaded }
    /// A list's state: never loaded (the first sync still running, or failed) is not an empty list. Failed: on its own
    /// (`Snapshot.failed`, which only a sync that came through sets), or with the whole sync.
    static func status(_ kind: String, data: Snapshot, loading: Bool, syncFailed: Bool) -> Status {
        if data.updated == nil { return loading ? .loading : .failed }
        return syncFailed || data.failed.contains(kind) ? .failed : .loaded
    }
    /// Beside "Nem sikerült betölteni": no guess at the cause.
    static let failedSymbol = "exclamationmark.icloud"
    static func emptyTitle(_ empty: String, failed: Bool) -> String { failed ? "Nem sikerült betölteni" : empty }
    static func staleNote(failed: Bool, isEmpty: Bool, what: String = "adatok") -> String? {
        failed && !isEmpty ? "Nem sikerült frissíteni. A korábban letöltött \(what) láthatók." : nil
    }
}

extension Absence {
    /// Lateness in minutes as the screens may count it: 0…a day, else unknown (nil), so no sum can overflow whatever
    /// a server or an old cache holds.
    static func validLateMinutes(_ m: Int?) -> Int? { m.flatMap { (0...24 * 60).contains($0) ? $0 : nil } }
}

extension Absence {
    /// A day's header: "December 11., péntek", another calendar year's "2025. december 11., csütörtök".
    static func dayHeader(_ day: Date, now: Date) -> String {
        let thisYear = Calendar.hu.isDate(day, equalTo: now, toGranularity: .year)
        return "\(day.hu(thisYear ? "MMMMd" : "yMMMMd").capitalizedFirst), \(day.hu("EEEE"))"
    }

    /// A row's second line: "3. óra · 5 perc késés"; only what is known, nil without any. `day`: in a list across days.
    func rowDetail(day: Bool = false) -> String? {
        [day ? date.hu("MMMd") : nil, lessonNumber.map { "\($0). óra" }, late ? lateText : nil, state == .excused ? excuse?.meaningful : nil]
            .compactMap { $0 }.joined(separator: " · ").capitalizedFirst.nilIfEmpty
    }
}

/// The absences screen's filter.
enum AbsenceFilter: String, CaseIterable {
    case all = "Mind", unexcused = "Igazolatlan", pending = "Igazolandó", subjects = "Tantárgyak"

    /// As the filter menu says it.
    var title: String {
        switch self {
        case .all: "Minden hiányzás"
        case .unexcused, .pending: rawValue
        case .subjects: "Tantárgyanként"
        }
    }

    var emptyText: String {
        switch self {
        case .unexcused: "Nincs igazolatlan hiányzásod"
        case .pending: "Nincs igazolandó hiányzásod"
        case .all, .subjects: "Nincs hiányzásod"
        }
    }

    func apply(_ all: [Absence]) -> [Absence] {
        switch self {
        case .unexcused: all.filter { $0.state == .unexcused }
        case .pending: all.filter { $0.state == .pending }
        case .all, .subjects: all
        }
    }
}

/// The counters on top of the absences screen: missed lessons by state. Lateness isn't an absence; its minutes add up,
/// and one without its minutes is of unknown length, never 0.
struct AbsenceStats: Equatable {
    var justified = 0, unjustified = 0, pending = 0, lateMinutes = 0
    /// Missed lessons in any state; lateness isn't one.
    var missed: Int { justified + unjustified + pending }
    /// How many times late (each with its minutes in `lateMinutes`, when known).
    var lates = 0
    /// Of `lates`, the ones without their minutes: `lateMinutes` is then only what's known.
    var unknownLates = 0
    /// The lateness still to excuse, apart from the missed lessons.
    var pendingLates = 0

    /// "5 perc", "legalább 5 perc", "ismeretlen időtartam".
    static func minutes(_ known: Int, unknown: Int, of count: Int) -> String {
        unknown == 0 ? "\(known) perc" : unknown == count ? "ismeretlen időtartam" : "legalább \(known) perc"
    }

    /// "3 késés (15 perc)"; nil without lateness.
    var lateLine: String? {
        lates == 0 ? nil : unknownLates == 0 ? "\(lateMinutes) perc késés" : "\(lates) késés, \(Self.minutes(lateMinutes, unknown: unknownLates, of: lates))"
    }
    /// The absences screen's lateness: how long in all ("5 perc", "legalább 5 perc", "ismeretlen időtartam"), and how
    /// many are to excuse; nil without lateness.
    var lateSummary: (length: String, pending: String?)? {
        lates == 0 ? nil : (Self.minutes(lateMinutes, unknown: unknownLates, of: lates), pendingLates == 0 ? nil : "\(pendingLates) igazolandó")
    }

    /// Home's one line: "3 igazolt óra · 2 igazolandó óra · 2 késés (15 perc)", the empty kinds left out.
    var summary: String {
        let length = Self.minutes(lateMinutes, unknown: unknownLates, of: lates)
        let late = lates == 0 ? nil : pendingLates == lates ? "\(lates) igazolandó késés (\(length))"
            : "\(lates) késés (\(length))" + (pendingLates > 0 ? ", ebből \(pendingLates) igazolandó" : "")
        let parts = [justified > 0 ? "\(justified) igazolt óra" : nil, unjustified > 0 ? "\(unjustified) igazolatlan óra" : nil,
                     pending > 0 ? "\(pending) igazolandó óra" : nil, late]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? "Nincs hiányzásod" : text
    }

    init(_ all: [Absence]) {
        for a in all {
            if a.late {
                let m = Absence.validLateMinutes(a.lateMinutes)
                lateMinutes += m ?? 0
                lates += 1
                if m == nil { unknownLates += 1 }
                if a.state == .pending { pendingLates += 1 }
                continue
            }
            switch a.state {
            case .excused: justified += 1
            case .unexcused: unjustified += 1
            case .pending: pending += 1
            }
        }
    }
}

enum GradesLogic {
    /// Grades newest first: the Grades tab's "Legutóbbiak", Home's "Összes jegy", a subject's list, Home's preview.
    static func newestFirst(_ grades: [Grade]) -> [Grade] { grades.sorted { $0.date > $1.date } }

    struct SubjectGrades: Identifiable {
        var subject: Subject
        var grades: [Grade]
        var id: String { subject.id }
    }

    /// What an average rests on: "24 jegy alapján"; a subject whose average is its weightless grade (a 0% or
    /// half-year one, the fallback) said as such, never "0 jegy": "súly nélküli jegy alapján", "19 súlyozott és 1 súly
    /// nélküli jegy alapján". nil without an average.
    static func basis(_ grades: [Grade]) -> String? {
        let subjects = Dictionary(grouping: grades.filter(\.isClassic), by: \.subject.id).values.filter { $0.average != nil }
        guard !subjects.isEmpty else { return nil }
        let weighted = grades.countedInAverage, fallbacks = subjects.filter { $0.countedInAverage == 0 }.count
        if fallbacks == 0 { return "\(weighted) jegy alapján" }
        let unweighted = fallbacks == 1 ? "súly nélküli jegy" : "\(fallbacks) súly nélküli jegy"
        return weighted == 0 ? "\(unweighted) alapján" : "\(weighted) súlyozott és \(fallbacks) súly nélküli jegy alapján"
    }

    /// Grades by subject, in KRÉTA's subject order, then by name.
    static func subjects(_ grades: [Grade]) -> [SubjectGrades] {
        Dictionary(grouping: grades, by: \.subject.id).values
            .map { SubjectGrades(subject: $0[0].subject, grades: $0) }
            .sorted { ($0.subject.order ?? 0, $0.subject.raw) < ($1.subject.order ?? 0, $1.subject.raw) }
    }

    /// A term's average on the report card, the expected grades included. While half-year grades are still to come, only
    /// some subjects have a year-end forecast: no average of those, it would stand beside every subject's.
    static func termAverage(_ rows: [ReportRow], _ term: Term) -> String {
        if term == .end, rows.contains(where: { $0.expected(.half) != nil }) { return "–" }
        return columnAverage(rows.map { (term == .half ? $0.half : $0.end)?.level ?? $0.expected(term) })
    }
    static func columnAverage(_ values: [Int?]) -> String {
        let v = values.compactMap { $0 }
        return v.isEmpty ? "–" : (Double(v.reduce(0, +)) / Double(v.count)).hu2
    }
}

extension Identifiable {
    /// This item as the last sync has it (a page stays open over one); as it was when it's gone.
    func latest(in now: [Self]) -> Self { now.first { $0.id == id } ?? self }
}

extension Absence {
    /// "3. óra · 9:50–10:35", as a test's lesson is written.
    var lessonText: String? {
        guard let start = lessonStart, let end = lessonEnd else { return nil }
        return [lessonNumber.map { "\($0). óra" }, "\(start.time)–\(end.time)"].compactMap { $0 }.joined(separator: " · ")
    }
}

extension Grade {
    /// KRÉTA's "Jeles(5)" with its space.
    var valueText: String? { text?.replacing(/(\p{L})\((\d)/) { "\($0.1) (\($0.2)" } }

    /// "200%": none at 100%, nor beside words that name it already.
    func weightNote(beside words: String?) -> String? {
        weight.flatMap { $0 == 100 || words?.contains("\($0)%") == true ? nil : "\($0)%" }
    }

    /// "Törtek · Írásbeli röpdolgozat · 200%"; the weight only when it isn't 100% and isn't in the mode already.
    var details: String {
        return [topic, mode, weightNote(beside: mode)].compactMap { $0 }.joined(separator: " · ")
    }
}

#if DEBUG
/// A clock of the UI tests, from the environment (which `DemoStart` changes): asked at every redraw, so each text is read once.
enum TestClock {
    nonisolated(unsafe) private static var read: [String: Date] = [:]  // the views', so the main thread's
    static func at(_ name: String) -> Date? {
        guard let c = getenv(name) else { return nil }
        let text = String(cString: c)
        if let d = read[text] { return d }
        let d = ISO8601DateFormatter().date(from: text)
        read[text] = d
        return d
    }
}
#endif
