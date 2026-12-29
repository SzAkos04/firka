import SwiftUI

// Shared between the app and the widget extension.

enum Shared {
    /// Where a tap on the widget or the Live Activity opens the app (AppTab).
    static let timetableLink = URL(string: "firka://timetable")!

    static func timetableLink(for day: Date) -> URL { timetableLink.appendingPathComponent(dayFormat.string(from: day)) }

    /// A school day as the app and the push server write it: yyyy-MM-dd in Budapest.
    /// Thread-safe for formatting and parsing.
    static let dayFormat = DateFormatter.school("yyyy-MM-dd")

    // "group.$(APP_ID)", set in Config/*-Info.plist and the entitlements.
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "FirkaAppGroup") as? String ?? ""

    static let containerURL: URL = {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) {
            return url
        }
        // No App Group (e.g. signing without it): the widget won't see data, the app still works.
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static var widgetFile: URL { containerURL.appendingPathComponent("widget.json") }
}

/// What the widget needs about a lesson; written by the app after every refresh.
struct WidgetLesson: Codable, Hashable {
    var subject: String
    var room: String?
    var start: Date
    var end: Date
    var number: Int?
    var cancelled: Bool
    var substituted: Bool
    /// The substitute teacher's name as the student renamed it, when known (older files: nil).
    var substitute: String? = nil
    /// The time before it, after the day's previous held lesson, is a free period on evidence (`FreePeriod`), worked
    /// out by the app with what only it knows (hidden lessons); nil: not one, or an older file.
    var freeBefore: Bool? = nil
    /// Not confirmed on its own day: its week is a cached copy the last sync couldn't download, or that sync was before
    /// the lesson's day (older files: nil).
    var unconfirmed: Bool? = nil
}

/// A free period ("lyukasóra") between two held lessons only on evidence, the same on Home, the widget and the Live
/// Activity: a cancelled lesson in the gap, or a skipped lesson number no hidden lesson stands in. Elapsed time,
/// missing data or a lesson the student hid prove nothing; times are the lessons' own, never a 45-minute guess.
enum FreePeriod {
    /// A lesson number skipped between two lessons; numbers out of any school day's range (malformed) say nothing.
    static func numberMissing(_ previous: Int?, _ next: Int?) -> Bool {
        guard let p = previous, let n = next, (0...99).contains(p), (0...99).contains(n) else { return false }
        return n - p > 1
    }

    static func isFree(previousNumber: Int?, nextNumber: Int?, cancelledBetween: Bool, hiddenBetween: Bool) -> Bool {
        cancelledBetween || (!hiddenBetween && numberMissing(previousNumber, nextNumber))
    }
}

/// The lessons for the widget and how far they're known, so "no more lessons" is only said when it's true.
struct WidgetData: Codable {
    var lessons: [WidgetLesson]
    var syncedWeeks: Set<Date>
    var updated: Date?
    /// Days whose every lesson the student hid (older files: nil): not "no lessons".
    var hiddenDays: Set<Date>? = nil

    /// - allHidden: today's lessons are all hidden; `next`: the next visible one, on a later day.
    enum Shown: Equatable { case lessons(current: WidgetLesson?, upcoming: [WidgetLesson]), allHidden(next: WidgetLesson?), noMore, unknown }

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    func encoded() -> Data? { try? Self.encoder.encode(self) }

    /// The shared file (an older build's lessons-only one too); missing or broken: nothing known.
    static func decode(_ data: Data?) -> WidgetData {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        if let data, let w = try? d.decode(WidgetData.self, from: data) { return w }
        return WidgetData(lessons: data.flatMap { try? d.decode([WidgetLesson].self, from: $0) } ?? [], syncedWeeks: [], updated: nil)
    }

    /// When the widget changes without the app running: at every lesson start and end, and at each midnight up to
    /// the last one ("Holnap" is today's lesson after it), the next midnight at least. The first 40.
    func entryTimes(after now: Date) -> [Date] {
        let changes = lessons.changeTimes(after: now)
        var midnights = [now.startOfDay.adding(days: 1)]
        while midnights.count < 40, let last = changes.last, let next = midnights.last?.adding(days: 1), next <= last { midnights.append(next) }
        return Array(Set(changes + midnights).sorted().prefix(40))
    }

    /// A known lesson always shows; none means "no more" only when this week and the next loaded today.
    func shown(at now: Date) -> Shown {
        let v = lessons.widgetView(at: now)
        let first = v.current ?? v.upcoming.first
        if hiddenDays?.contains(now.startOfDay) == true, first.map({ $0.start.startOfDay != now.startOfDay }) ?? true {
            return .allHidden(next: first)
        }
        if v.current != nil || !v.upcoming.isEmpty { return .lessons(current: v.current, upcoming: v.upcoming) }
        let week = now.startOfWeek
        let known = syncedWeeks.contains(week) && syncedWeeks.contains(week.adding(days: 7)) && (updated ?? .distantPast) >= now.startOfDay
        return known ? .noMore : .unknown
    }
}

extension WidgetLesson {
    /// "helyettes: Horváth Zsuzsa", without a name "helyettesítés"; nil when it isn't substituted.
    var substitution: String? { substituted ? substitute.map { "helyettes: \($0)" } ?? "helyettesítés" : nil }

    /// The sample day of iOS's widget gallery: a lesson on, the next one after it.
    static func sample(at now: Date) -> [WidgetLesson] {
        [WidgetLesson(subject: "Matematika", room: "112", start: now, end: now.addingTimeInterval(2700), number: 2, cancelled: false, substituted: false),
         WidgetLesson(subject: "Történelem", room: "204", start: now.addingTimeInterval(3300), end: now.addingTimeInterval(6000), number: 3, cancelled: false, substituted: false)]
    }
}

extension Array where Element == WidgetLesson {
    /// The lesson to headline at `now`: the one in progress, else the next one. Cancelled lessons are skipped.
    func headline(at now: Date) -> (index: Int, inProgress: Bool)? {
        guard let i = firstIndex(where: { !$0.cancelled && $0.end > now }) else { return nil }
        return (i, self[i].start <= now)
    }

    /// What the widget shows at `now`: the lesson in progress, and the rest of that day still to come.
    func widgetView(at now: Date) -> (current: WidgetLesson?, upcoming: [WidgetLesson]) {
        guard let h = headline(at: now) else { return (nil, []) }
        let first = self[h.index]
        // still to end, not still to start: an overlapping lesson already running stays listed
        let later = self[(h.index + 1)...].filter { !$0.cancelled && $0.end > now && $0.start.startOfDay == first.start.startOfDay }
        return h.inProgress ? (first, Array(later)) : (nil, [first] + later)
    }

    /// The held lesson after the one at `i` still to start at `now` ("Utána"), as Home's card has it: one starting
    /// before the other ends counts, one already running alongside it doesn't; cancelled ones are skipped.
    /// One starting with it isn't either: before school, P and Q both at 8:00, "Utána" is the one after both.
    func after(_ i: Int, at now: Date) -> WidgetLesson? {
        let from = Swift.max(now, self[i].start)
        return self[(i + 1)...].first { !$0.cancelled && $0.start > from }
    }

    /// Every future lesson start and end, sorted: when the widget and the Live Activity change.
    func changeTimes(after now: Date) -> [Date] {
        Set(flatMap { [$0.start, $0.end] }).filter { $0 > now }.sorted()
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// Light-mode / dark-mode pair.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }

    // "Firka-élénk": fresh green, lime, yellow, orange, coral with dark numbers.
    // [grade: (background light, dark, text light, dark)]
    private static let palette: [Int: (UInt32, UInt32, UInt32, UInt32)] = [
        5: (0x8FD07A, 0x387537, 0x113D0D, 0xD2F5C8),
        4: (0xC9E66E, 0x5E7420, 0x33450A, 0xEAF8B8),
        3: (0xF7D24F, 0x7A6418, 0x4A3800, 0xFFEBA0),
        2: (0xF7AA60, 0x7A4620, 0x5A2606, 0xFFD2AE),
        1: (0xF28A82, 0x7A302C, 0x5C0F0A, 0xFFC4BE),
    ]

    // Absence states as text: light mode needs darker green and orange than the system's, dark a
    // lighter red: they stand on every theme's ground.
    static let justified = Color(light: 0x17702F, dark: 0x30D158)
    static let unjustified = Color(light: 0xC4281C, dark: 0xFF6B60)
    static let pending = Color(light: 0xA84B00, dark: 0xFF9F0A)
    // Timetable changes as text: substituted orange, cancelled red.
    static let substituted = pending
    static let cancelled = unjustified

    /// A school break behind the month's days: the events' purple, faint enough for the numbers on it.
    static let breakBand = Color(light: 0xF1E3FA, dark: 0x3A2748)

    /// Firka green: the accent of most themes, and "better" in a grade's reveal in all of them.
    static let firkaGreen = Color(light: 0x3A7A0C, dark: 0xA7DC22)

    // The Live Activity's colours.
    static let liveAccent = firkaGreen
    /// The bars' empty part: the system's own is near black on the dark card.
    static let liveTrack = Color(light: 0xCCCCCC, dark: 0x444444)
    static func liveCard(light: Bool) -> Color { Color(hex: light ? 0xFFFFFF : 0x111111) }

    /// The main call to action, with white text in both modes: darker than the logo's green, on which white has 3 : 1.
    static let callToAction = Color(hex: 0x3A7A0C)

    /// Badge background for a 1–5 grade.
    static func grade(_ value: Int) -> Color {
        let p = palette[min(max(value, 1), 5)]!
        return Color(light: p.0, dark: p.1)
    }

    /// Text on top of `grade(_:)`, and the grade's "ink" color elsewhere (e.g. charts).
    static func onGrade(_ value: Int) -> Color {
        let p = palette[min(max(value, 1), 5)]!
        return Color(light: p.2, dark: p.3)
    }
}

extension TimeZone {
    /// The school's: days, weeks, times and date keys are Budapest's, whatever the phone's time zone.
    static let school: TimeZone = {
        #if DEBUG
        // README screenshots of the widget gallery only (FIRKA_SCREENSHOT_ZONE=<seconds from GMT>, in the environment or as
        // a launch argument): its fictional morning on the real clock, which the system's countdowns and bars run on.
        let key = "FIRKA_SCREENSHOT_ZONE"
        if let s = (ProcessInfo.processInfo.environment[key] ?? UserDefaults.standard.string(forKey: key)).flatMap(Int.init),
           let z = TimeZone(secondsFromGMT: s) { return z }
        #endif
        return TimeZone(identifier: "Europe/Budapest")!
    }()
}

extension DateFormatter {
    /// A fixed format on the school's clock.
    static func school(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .school
        f.dateFormat = format
        return f
    }
}

extension Locale {
    static let hu = Locale(identifier: "hu_HU")
}

extension Calendar {
    /// Hungarian calendar: weeks start on Monday, days are Budapest's (TimeZone.school).
    static let hu: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = .hu
        c.timeZone = .school
        c.firstWeekday = 2
        return c
    }()
}

extension Date {
    /// Formats with a Hungarian template, e.g. "MMMd" -> "nov. 21."
    func hu(_ template: String) -> String { HUFormat.formatter(template).string(from: self) }

    var time: String { hu("HH:mm") }
    /// H, K, Sz, Cs, P, Szo, V: the system's one letter is "Sz" for both Wednesday and Saturday.
    var dayLetter: String { Calendar.hu.component(.weekday, from: self) == 7 ? "Szo" : hu("EEEEE") }
    var startOfDay: Date { HourStarts.days.start(self) }
    var startOfWeek: Date { HourStarts.weeks.start(self) }
    var startOfMonth: Date { Calendar.hu.dateInterval(of: .month, for: self)!.start }
    func adding(days: Int) -> Date { Calendar.hu.date(byAdding: .day, value: days, to: self)! }
}

/// The start of the day and of the week, worked out once for every hour: a list asks for its lessons' over and over, and the
/// calendar needs 2 and 6 µs each time (four times that on an older phone). Budapest's days change on a whole hour of UTC, so
/// all of an hour is in one day and one week.
final class HourStarts: @unchecked Sendable {
    static let days = HourStarts { Calendar.hu.startOfDay(for: $0) }
    static let weeks = HourStarts { Calendar.hu.dateInterval(of: .weekOfYear, for: $0)!.start }

    /// The README's screenshots have a zone of their own (`TimeZone.school`), minutes off the hour.
    private static let wholeHours = TimeZone.school.secondsFromGMT(for: Date()) % 3600 == 0

    private let work: @Sendable (Date) -> Date
    private let lock = NSLock()
    private var known: [Int: Date] = [:]  // only under `lock`
    private init(_ work: @escaping @Sendable (Date) -> Date) { self.work = work }

    func start(_ d: Date) -> Date {
        let t = d.timeIntervalSince1970
        // from 1985 on (whole hours for sure) to 2100; anything else is the calendar's
        guard t > 473_385_600, t < 4_102_444_800, Self.wholeHours else { return work(d) }
        let hour = Int(t / 3600)
        lock.lock()
        defer { lock.unlock() }
        if let s = known[hour] { return s }
        if known.count > 20_000 { known.removeAll() }  // years of hours: never in a day's use
        let s = work(d)
        known[hour] = s
        return s
    }
}

/// One DateFormatter per template; creating them is slow and `hu` runs in every list row.
private enum HUFormat {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: DateFormatter] = [:]  // only under `lock`

    static func formatter(_ template: String) -> DateFormatter {
        lock.lock()
        defer { lock.unlock() }
        if let f = cache[template] { return f }
        let f = DateFormatter()
        f.locale = .hu
        f.timeZone = .school
        f.setLocalizedDateFormatFromTemplate(template)
        cache[template] = f
        return f
    }
}
