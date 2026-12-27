import SwiftUI

// What is still loading, drawn as the theme's own rows and lessons without their words, in place of a spinner.

/// The shapes of a timetable not here yet.
enum Skeleton {
    /// School weeks are alike: the fullest known week's lessons, moved to `week`; none known: plain ones. Only to be drawn
    /// with `skeleton()`: they are no lessons of that week.
    static func week(_ week: Date, like known: [Lesson]) -> [Lesson] {
        let lessons = known.filter { !$0.isEvent && !Calendar.hu.isDateInWeekend($0.start) }
        let usual = Dictionary(grouping: lessons) { $0.start.startOfWeek }.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }
        guard let usual else { return (0..<5).flatMap { plain(week.adding(days: $0), count: 5) } }
        let days = Calendar.hu.dateComponents([.day], from: usual.key, to: week).day!
        return usual.value.map { l in
            Lesson(id: l.id, start: l.start.adding(days: days), end: l.end.adding(days: days), subject: l.subject, name: l.name, number: l.number, teacher: l.teacher, room: l.room)
        }
    }

    /// A day of it: never empty, so that it's seen to be loading.
    static func day(_ day: Date, like known: [Lesson]) -> [Lesson] {
        let usual = week(day.startOfWeek, like: known).filter { $0.start.startOfDay == day }.sorted { $0.start < $1.start }
        return usual.isEmpty ? plain(day, count: Calendar.hu.isDateInWeekend(day) ? 1 : 5) : usual
    }

    private static let names = ["Matematika", "Magyar nyelv és irodalom", "Történelem", "Angol nyelv", "Fizika", "Testnevelés", "Digitális kultúra", "Biológia"]
    private static let subjects = names.enumerated().map { Subject(id: "\($0)", raw: $1, order: $0) }

    private static func plain(_ day: Date, count: Int) -> [Lesson] {
        (0..<count).map { n in
            let start = Calendar.hu.date(bySettingHour: 8, minute: 0, second: 0, of: day)!.addingTimeInterval(Double(n) * 55 * 60)
            return Lesson(id: "\(day.timeIntervalSince1970)-\(n)", start: start, end: start.addingTimeInterval(45 * 60), subject: subjects[n % 8], number: n + 1,
                          teacher: "Kovács Anna", room: "112")
        }
    }

    /// The clock of `sample`: in its second lesson.
    static var now: Date { Calendar.hu.date(bySettingHour: 9, minute: 5, second: 0, of: Date())! }

    /// What the screens draw until the first sync is through, each with its own code, so that its skeleton has the shape of
    /// what comes. Nobody's data: only ever under `skeleton(_:)`, never saved, counted or read out.
    static var sample: Snapshot {
        let today = now.startOfDay, day = { (n: Int) in today.adding(days: n) }
        let grade = { (id: String, s: Subject, ago: Int, n: Int, credit: Double?) in
            Grade(id: id, date: day(-ago), recorded: day(-ago), subject: s, kind: .midYear, value: .grade, number: n, weight: 100, credit: credit,
                  topic: "Témazáró dolgozat", mode: "Írásbeli", kindText: "Évközi jegy")
        }
        var s = Snapshot()
        s.lessons = plain(today, count: 6)
        s.grades = subjects.enumerated().flatMap { i, subject in [4, 5, 3, 5, 4].enumerated().map { n, v in grade("\(i)-\(n)", subject, 8 * (4 - n) + i, v, nil) } }
        s.classAverages = Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, 3.9) })
        s.absences = (0..<8).map { Absence(id: "\($0)", subject: subjects[$0], date: day(-3 - $0 / 3 * 9), lessonNumber: $0 % 3 + 1, late: false, state: .excused, excuse: "Orvosi igazolás") }
        s.homework = (0..<5).map { Homework(id: "\($0)", subject: subjects[$0], html: "Munkafüzet 42. oldal, 3–7. feladat", given: day(-1), due: day($0 + 1)) }
        s.tests = (0..<5).map { AnnouncedTest(id: "\($0)", date: day(2 * $0 + 1), announced: day(-2), subject: subjects[$0], topic: "Összefoglalás", mode: "Írásbeli témazáró") }
        s.messageList = (0..<8).map { Message(id: "n\($0)", title: "Szülői értekezlet", author: "Kovács Anna", date: day(-$0), html: "Csütörtökön 17 órakor szülői értekezlet lesz.") }
        s.messageSources = ["n", "f", "p"]
        s.courses = subjects.prefix(6).enumerated().map { grade("c\($0)", $1, 0, 4, 5) }
        (s.syncedWeeks, s.updated) = ([today.startOfWeek, today.startOfWeek.adding(days: 7)], now)
        return s
    }

    static let recipients = (0..<10).map { Recipient(id: $0, name: $0 % 2 == 0 ? "Horváth Zsuzsanna" : "Kovács Anna", kind: CimzettTipus(azonosito: 0, kod: CimzettTipus.writable[0].kod)) }
}

/// A day's lesson rows still loading, in a list whose other rows are there.
struct SkeletonLessons: View {
    let day: Date
    let known: [Lesson]

    var body: some View {
        let lessons = Skeleton.day(day, like: known)
        ForEach(Array(lessons.enumerated()), id: \.offset) { i, l in
            LessonRow(lesson: l, rail: .init(l, next: i + 1 < lessons.count ? lessons[i + 1] : nil, now: day))
                .skeleton(spoken: i == 0)
                .rulerRow(full: true)
        }
    }
}

extension EnvironmentValues {
    /// The whole list is a skeleton: the wave runs over its rows, not over the ground behind them (`ThemedGround`).
    @Entry var skeletonList = false
}

extension View {
    /// Grey shapes for the words, and a wave of light over them. `spoken`: VoiceOver says once that it loads, not at each row.
    func skeleton(spoken: Bool = true) -> some View { modifier(Wave(on: true)).modifier(SkeletonLook(spoken: spoken)) }
    /// A row of a list whose others are there.
    @ViewBuilder func skeletonRow(_ on: Bool, spoken: Bool = true) -> some View { if on { skeleton(spoken: spoken) } else { self } }
    /// A screen's whole list, right on it: its bar and what it does stay. `grey`: where a colour would tell a result (a grade,
    /// an unexcused absence).
    @ViewBuilder func skeleton(_ on: Bool, grey: Bool = false) -> some View {
        if on {
            environment(\.skeletonList, true).redacted(reason: .placeholder).allowsHitTesting(false).accessibilityHidden(true).grayscale(grey ? 1 : 0)
                .overlay { Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityLabel("Betöltés…").accessibilityIdentifier("skeleton") }
        } else { self }
    }
}

private struct SkeletonLook: ViewModifier {
    let spoken: Bool

    func body(content: Content) -> some View {
        content
            .redacted(reason: .placeholder)
            .grayscale(1)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Betöltés…")
            .accessibilityIdentifier("skeleton")
            .accessibilityHidden(!spoken)
    }
}

/// A soft dim band running from the top left to the bottom right, over and over; none with Reduce Motion.
struct Wave: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.mask {
                // a light of its own for each size: one that grows while it runs (the phone turned, the page settling) would
                // grow with each wave, and hide what it doesn't reach
                GeometryReader { geo in Light().id(geo.size) }
                    .geometryGroup()  // nor is its place animated with it
                    .ignoresSafeArea()
            }
        } else {
            content
        }
    }

    private struct Light: View {
        @State private var moved = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.3), location: 0.5), .init(color: .black, location: 1)],
                           startPoint: moved ? UnitPoint(x: 1, y: 1) : UnitPoint(x: -0.6, y: -1), endPoint: moved ? UnitPoint(x: 1.6, y: 2) : UnitPoint(x: 0, y: 0))
                .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false), value: moved)
                .onAppear { moved = !reduceMotion }
        }
    }
}

extension AppStore {
    /// Nothing was ever downloaded, and the first sync is under way.
    var firstSync: Bool { data.updated == nil && loading }
    /// What the screens draw: the data, or until the first sync is through the sample under `skeleton(_:)`.
    var shown: Snapshot {
        guard firstSync else { return data }
        var s = Skeleton.sample
        s.university = data.university
        return s
    }
    var shownGrades: [Grade] { firstSync ? Skeleton.sample.grades : visibleGrades }
    var shownGradesPage: GradesPage {
        guard firstSync else { return gradesPage }
        let s = Skeleton.sample
        return GradesPage(s.grades, classAverages: s.classAverages)
    }
}
