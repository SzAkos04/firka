import Foundation

/// What the screens show; the views only lay it out.
extension Lesson {
    /// In progress at `now` (a cancelled one never is).
    func isOn(at now: Date) -> Bool { start <= now && end > now && !cancelled }

    /// The test announced for this lesson: KRÉTA's link, or (when it's missing) one on the same day in the same
    /// subject, for this lesson number if the test has one.
    func announcedTest(in tests: [AnnouncedTest]) -> AnnouncedTest? {
        if let uid = testID, let t = tests.first(where: { $0.id == uid }) { return t }
        guard let subject = subject?.id else { return nil }
        return tests.first {
            $0.subject.id == subject && $0.date.startOfDay == start.startOfDay
                && ($0.lessonNumber == nil || $0.lessonNumber == number)
        }
    }

    /// Cancelled or substituted, in words (not only by strikethrough and colour).
    var status: String? { cancelled ? "Elmarad" : substitute != nil ? "Helyettesítés" : nil }
    /// What VoiceOver reads for a lesson row: subject, state, time, room.
    var spoken: String {
        [title, status, "\(start.time)–\(end.time)", room.map { "terem: \($0)" }].compactMap { $0 }.joined(separator: ", ")
    }
}

enum HomeLogic {
    /// A day's tests: in the row of the shown lesson they belong to, the rest (no such lesson shown) listed apart.
    static func dayTests(_ tests: [AnnouncedTest], lessons: [Lesson], day: Date) -> (inLesson: [String: AnnouncedTest], rest: [AnnouncedTest]) {
        let today = tests.filter { $0.date.startOfDay == day }
        let inLesson = Dictionary(lessons.compactMap { l in l.announcedTest(in: today).map { (l.id, $0) } }) { a, _ in a }
        let used = Set(inLesson.values.map(\.id))
        return (inLesson, today.filter { !used.contains($0.id) })
    }

    /// Home's now: the timeline's; in debug builds FIRKA_HOME_NOW (UI tests), fixed, which the finishedTest demo uses too.
    static func now(_ timeline: Date) -> Date {
        #if DEBUG
        if let s = ProcessInfo.processInfo.environment["FIRKA_HOME_NOW"], let d = ISO8601DateFormatter().date(from: s) { return d }
        #endif
        return timeline
    }

    /// Hungarian order: family name first, so the first given name is the 2nd word.
    static func greeting(name: String, hour: Int) -> String {
        let parts = name.split(separator: " ").map(String.init)
        let first = parts.count >= 2 ? parts[1] : parts.first ?? ""
        let hello = (4..<9).contains(hour) ? "Jó reggelt" : (9..<18).contains(hour) ? "Szia" : "Jó estét"
        return first.isEmpty ? "Firka" : "\(hello), \(first)!"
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
    static func upcomingTests(_ tests: [AnnouncedTest], lessons: [Lesson], now: Date) -> [AnnouncedTest] {
        split(tests, today: now.startOfDay, date: \.date).upcoming.filter { t in lesson(of: t, in: lessons).map { $0.end > now } ?? true }
    }

    /// A test's lesson, only when certain: KRÉTA's link (on one lesson only; on several, none), else the day's only
    /// lesson of its subject (with its number, if it has one).
    static func lesson(of test: AnnouncedTest, in lessons: [Lesson]) -> Lesson? {
        let day = lessons.filter { !$0.isEvent && $0.start.startOfDay == test.date.startOfDay }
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

    /// A home section's preview: five, and whether a link to the whole list is needed (only with a sixth).
    static func preview<T>(_ items: [T], limit: Int = 5) -> ([T], Bool) { (Array(items.prefix(limit)), items.count > limit) }

    // MARK: Package 2 D3: the card says what is on and where next; the day's section says how many are left, until when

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
    /// to on the day (every lesson, or the last ones, cancelled, #132): `next` (`today(…).next`) on its own day. During a
    /// lesson the next is the first still to start, so overlapping entries never make it the last (#134). A timetable not
    /// confirmed today (#135): what is on and what comes, nothing it can't know ("utolsó óra", "lyukasóra").
    static func card(_ day: [Lesson], now: Date, next: Lesson? = nil, freshness: Freshness = .fresh) -> Card? {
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
        if !(cancelledBetween || numberMissing(previous.number, coming.number)) { return Card(kind: .gap, lesson: coming) }
        return Card(kind: sure ? .free : .before, lesson: coming)
    }

    /// A lesson number skipped between two lessons; numbers out of any school day's range (malformed data, #138) say nothing.
    static func numberMissing(_ previous: Int?, _ next: Int?) -> Bool {
        guard let p = previous, let n = next, (0...99).contains(p), (0...99).contains(n) else { return false }
        return n - p > 1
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
        let lead = first, trail = all.count - 1 - last
        let (start, end) = (all[first].start.time, all[first...last].filter { !$0.cancelled }.map(\.end).max()!.time)
        let leadWords = lead == 1 ? "az első" : "az első \(lead)", trailWords = trail == 1 ? "az utolsó" : "az utolsó \(trail)"
        var out: [DayChange] = []
        if lead > 0 && trail > 0 {
            out.append(DayChange(cancelled: true, text: "\(leadWords.capitalizedFirst) és \(trailWords) órád elmarad: \(start)-kor kezdesz, \(end)-kor végzel."))
        } else if lead > 0 {
            out.append(DayChange(cancelled: true, text: "\(leadWords.capitalizedFirst) órád elmarad, \(start)-kor kezdesz."))
        } else if trail > 0 {
            out.append(DayChange(cancelled: true, text: "\(trailWords.capitalizedFirst) órád elmarad, \(end)-kor végzel."))
        }
        out += all[first...last].filter(\.cancelled).map { DayChange(cancelled: true, text: "Elmarad: \($0.title), \($0.start.time)–\($0.end.time).") }
        out += all.filter { !$0.cancelled }.compactMap { l in
            l.substitute.map { DayChange(cancelled: false, text: "\($0.renamedTeacher) helyettesít: \(l.title), \(l.start.time).") }
        }
        return out
    }

    /// The lessons over (folded into one row on Home); never the one going on, nor a cancelled one: it didn't take place,
    /// and its row stays in the list with its status (#136).
    static func finished(_ day: [Lesson], now: Date) -> [Lesson] { day.filter { $0.end <= now && !$0.cancelled } }

    /// Home's free period (#108, #117): nil while a lesson to go to is ahead in the sync's timetable: the card shows it.
    /// A cancelled one isn't (the card never shows it as next, #123): it stays in the day list. Lessons all hidden by the
    /// user aren't a break: `.onlyHidden`. Otherwise what the timetable knows past it (`AppStore.ahead`, the same as
    /// Órarend's). School-calendar events aren't lessons.
    static func lessonFree(_ all: [Lesson], now: Date, isHidden: (Lesson) -> Bool, ahead: TimetableNav.Ahead?) -> TimetableNav.Ahead? {
        let soon = all.filter { !$0.isEvent && !$0.cancelled && $0.end > now }
        if soon.contains(where: { !isHidden($0) }) { return nil }
        return soon.isEmpty ? ahead : .onlyHidden
    }

    enum Freshness: Equatable { case fresh, neverLoaded, incomplete, stale(Date) }

    /// Whether the home screen's lessons can be trusted: a free day is only celebrated when the timetable is today's.
    static func freshness(updated: Date?, syncedWeeks: Set<Date>, error: String?, now: Date) -> Freshness {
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

    /// The home screen's homework: upcoming, without the ones marked solved.
    static func openHomework(_ items: [Homework], today: Date) -> [Homework] { split(items, today: today, date: \.due).upcoming.filter { $0.done != true } }

    /// Homework/tests: from today on soonest first, before today latest first.
    static func split<T>(_ items: [T], today: Date, date: (T) -> Date) -> (upcoming: [T], past: [T]) {
        (items.filter { date($0) >= today }.sorted { date($0) < date($1) },
         items.filter { date($0) < today }.sorted { date($0) > date($1) })
    }
}

/// Wording for a list whose last download failed (`Snapshot.failed`), so "Nincs…" never stands in for an error.
enum ListState {
    enum Status: Equatable { case loading, failed, loaded }
    /// A list's state: never loaded (the first sync still running, or failed) is not an empty list.
    static func status(_ kind: String, data: Snapshot, loading: Bool) -> Status {
        if data.updated == nil { return loading ? .loading : .failed }
        return data.failed.contains(kind) ? .failed : .loaded
    }
    static func emptyTitle(_ empty: String, failed: Bool) -> String { failed ? "Nem sikerült betölteni" : empty }
    static func staleNote(failed: Bool, isEmpty: Bool) -> String? {
        failed && !isEmpty ? "Nem sikerült frissíteni. A korábban letöltött adatok láthatók." : nil
    }
}

extension Absence {
    /// Lateness in minutes as the screens may count it: 0…a day, else unknown (nil), so no sum can overflow whatever
    /// a server or an old cache holds.
    static func validLateMinutes(_ m: Int?) -> Int? { m.flatMap { (0...24 * 60).contains($0) ? $0 : nil } }
}

/// The absences screen's filter.
enum AbsenceFilter: String, CaseIterable {
    case all = "Mind", unexcused = "Igazolatlan", pending = "Igazolandó", subjects = "Tantárgyak"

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

    /// Per subject: absences (lateness apart, in minutes), the most missed first, to keep an eye on the limits.
    static func bySubject(_ all: [Absence]) -> [(subject: Subject, absences: Int, lateMinutes: Int)] {
        Dictionary(grouping: all, by: \.subject.id).values.map { items in
            (items[0].subject, items.filter { !$0.late }.count, items.filter(\.late).reduce(0) { $0 + (Absence.validLateMinutes($1.lateMinutes) ?? 0) })
        }
        .sorted { ($0.absences, $1.subject.name) > ($1.absences, $0.subject.name) }
    }
}

/// The counters on top of the absences screen. Lateness isn't an absence; its minutes add up.
struct AbsenceStats: Equatable {
    var justified = 0, unjustified = 0, pending = 0, lateMinutes = 0

    /// Home's one line: "3 igazolt · 1 igazolatlan · 2 igazolandó · 15 perc késés", the empty kinds left out.
    static func summary(_ s: AbsenceStats) -> String {
        let parts = [s.justified > 0 ? "\(s.justified) igazolt" : nil, s.unjustified > 0 ? "\(s.unjustified) igazolatlan" : nil,
                     s.pending > 0 ? "\(s.pending) igazolandó" : nil, s.lateMinutes > 0 ? "\(s.lateMinutes) perc késés" : nil]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? "Nincs hiányzásod" : text
    }

    init(_ all: [Absence]) {
        for a in all {
            if a.late { lateMinutes += Absence.validLateMinutes(a.lateMinutes) ?? 0; continue }
            switch a.state {
            case .excused: justified += 1
            case .unexcused: unjustified += 1
            case .pending: pending += 1
            }
        }
    }
}

enum GradesLogic {
    /// Grades newest first: the Grades tab's "Legutóbbiak" (Home's "Összes jegy" opens it), a subject's list, Home's preview.
    static func newestFirst(_ grades: [Grade]) -> [Grade] { grades.sorted { $0.date > $1.date } }

    struct SubjectGrades: Identifiable {
        var subject: Subject
        var grades: [Grade]
        var id: String { subject.id }
    }

    /// Mean class average over the subjects you have grades in (KRÉTA also sends subjects you don't).
    static func classOverall(_ grades: [Grade], averages: [String: Double]?) -> Double? {
        let mine = Set(grades.map(\.subject.id))
        let all = (averages ?? [:]).filter { mine.contains($0.key) }.values
        return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
    }

    /// Grades by subject, in KRÉTA's subject order, then by name.
    static func subjects(_ grades: [Grade]) -> [SubjectGrades] {
        Dictionary(grouping: grades, by: \.subject.id).values
            .map { SubjectGrades(subject: $0[0].subject, grades: $0) }
            .sorted { ($0.subject.order ?? 0, $0.subject.raw) < ($1.subject.order ?? 0, $1.subject.raw) }
    }

    static func columnAverage(_ values: [Int?]) -> String {
        let v = values.compactMap { $0 }
        return v.isEmpty ? "–" : (Double(v.reduce(0, +)) / Double(v.count)).hu2
    }
}

extension Grade {
    /// "Törtek · Írásbeli röpdolgozat · 200%"; the weight only when it isn't 100% and isn't in the mode already.
    var details: String {
        let weight = self.weight.flatMap { $0 == 100 || mode?.contains("\($0)%") == true ? nil : "\($0)%" }
        return [topic, mode, weight].compactMap { $0 }.joined(separator: " · ")
    }
}
