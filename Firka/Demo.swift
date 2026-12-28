#if DEBUG
import SwiftUI

extension AppStore {
    // Dev hooks, set via `SIMCTL_CHILD_<name>=… xcrun simctl launch`:
    //   FIRKA_FORCE_REFRESH=1  pretend the access token expired (tests token renewal)
    //   FIRKA_HIDE_NEWEST=N    re-hide the N newest grades (tests surprise grades)
    //   FIRKA_DEMO=1           start over in demo mode (UI tests)
    //   FIRKA_DEMO=noClassAverages  the same without class averages (a school that hides them)
    //   FIRKA_DEMO=reportCard       the same with half-year grades (the report card)
    //   FIRKA_DEMO=neptun           a university's data instead (credits, exams)
    //   FIRKA_DEMO=loggedOut        no demo: the login screen, everything cleared
    //   FIRKA_DEMO=offline          the demo with nothing reachable; next week's download failed in the last sync
    //   FIRKA_DEMO=offlineFirst     logged in, nothing reachable, nothing ever loaded
    //   FIRKA_DEMO=freeDays         the demo with this week's Monday all cancelled, its Friday free and a working
    //                               Saturday whose only lesson (09:00–10:00) is cancelled
    //   FIRKA_DEMO=noMessages       the demo with every message source loaded and empty
    //   FIRKA_DEMO=manyMessages     the demo with 40 more notices ("Értesítés 1"…): a mailbox longer than the screen
    //   FIRKA_DEMO=partialMessages  the demo whose notices (Faliújság) never loaded
    //   FIRKA_DEMO=slowWeeks        only this week synced; every other week answers after 3 s (see SlowDemo), last week
    //                               with a working Saturday
    //   FIRKA_DEMO=slowFirst        nothing yet, the first sync answers after 1.5 s with the demo's data
    //   FIRKA_DEMO=schoolBreak      a break on FIRKA_HOME_NOW's weekend: lessons that week, the next week empty; later
    //                               weeks download after 1 s (BreakDemo): one more empty, then lessons again
    //   FIRKA_DEMO=finishedTest     the demo with today's test in a maths lesson 10:45–11:30 (FIRKA_HOME_NOW's day)
    //   FIRKA_HOME_NOW=<ISO 8601>   Home's clock, fixed
    //   FIRKA_DEMO=stats            Nagy László's 2026/27 year to 16 April 2027 (Snapshot.statsDemo), two grades to reveal
    //   FIRKA_DEMO=yearEnd          the same year on 18 June 2027 with its final grades (Snapshot.yearEndDemo), all revealed
    //   FIRKA_RECAP=<page>          the year recap instead of the app, opened at that page (YearRecap.sample)
    //   FIRKA_RECAP_STILL=1         the recap without autoplay or animation
    //   FIRKA_DEMO=statsDecember    the statistics' QA case on 20 December 2026 (Snapshot.statsDecemberDemo)
    //   FIRKA_DEMO=december, manyMonths  22 December 2026 (Snapshot.decemberDemo); breakGap: a week inside its break
    //                                failed, the retry has it; shortSeptember: four grades in four days; gradeSyncs: syncs
    //                                that fail and come in turn (GradeSyncsDemo)
    //   FIRKA_DEMO=reauth           the demo with its login expired (the re-login screen)
    //   FIRKA_DEMO=staleLists       the last sync failed for tests, homework and the inbox (cached), absences never loaded
    //   FIRKA_DEMO=accounts         two accounts with logins of their own that reach nothing: Nagy László's, Kiss Eszter's
    //                               parked; accountsExpired: Eszter's login has expired
    //   FIRKA_HOME_SECTIONS=a,b     only these Home sections shown (HomeSection ids)
    //   FIRKA_HIDE_ALL=1            every lesson hidden, as by the user
    //   FIRKA_LATE_UNKNOWN=1        one more lateness, to excuse, without its minutes
    //   FIRKA_FAIL_KEYCHAIN_DELETE=1  the Keychain refuses deletions (a failed logout)
    //   FIRKA_SIZE=375x667          the window as large as that phone's screen, with its insets (DemoStart.applySize)
    //   FIRKA_THEME=<raw value>     that theme (AppTheme), chosen
    //   FIRKA_MOTION=<folder>       records what the screen does (MotionRecorder)
    //   FIRKA_HOME_TICKS=<seconds since 1970>  FIRKA_HOME_NOW was at that moment, and a minute has passed with every second since
    //   FIRKA_ANIMATIONS=1          with iOS's animations, which the demo is without (testMotion)
    //   FIRKA_STILL=1               without a demo: no animations and no flings, as in one
    /// The demo and the other flags that need the finished store, at the end of its `init`.
    func applyDemo(_ env: [String: String]) {
        if let t = env["FIRKA_THEME"].flatMap(AppTheme.init) { Personalization.shared.theme = t }
        if env["FIRKA_STILL"] != nil {
            UIView.setAnimationsEnabled(false)
            _ = UIScrollView.withoutFling
        }
        if let demo = env["FIRKA_DEMO"], demo != "loggedOut" {
            startDemo(university: demo == "neptun")
            switch demo {
            case "noClassAverages":
                data.classAverages = nil
                data.save()
            case "noMessages":
                data.messageList = []
                data.save()
            case "manyMessages":
                data.messageList += (1...40).map { i in
                    Message(id: "n9\(i)", title: "Értesítés \(i)", author: "Igazgatóság", date: Date().adding(days: -10 - i), html: "<p>Kedves Tanulók!</p>", unread: false)
                }
                data.save()
            case "partialMessages":
                data.messageList.removeAll { $0.source == "n" }
                data.messageSources.remove("n")
                data.save()
            case "freeDays":
                data = .freeDaysDemo(data, monday: Date().startOfWeek)
                data.save()
            case "schoolBreak":
                let now = HomeLogic.now(Date())
                data = .schoolBreakDemo(data, now: now)
                provider = BreakDemo(breakWeek: data.lessons, monday: now.startOfWeek)
                data.save()
            case "finishedTest":
                data = .finishedTestDemo(data, now: HomeLogic.now(Date()))
                data.save()
            case "offline":
                provider = OfflineDemo()
                data.syncedWeeks = [Date().startOfWeek]
                data.save()
            case "slowWeeks":
                let monday = Date().startOfWeek
                data.lessons.removeAll { $0.start >= monday.adding(days: 7) }
                provider = SlowDemo(thisWeek: data.lessons.filter { $0.start >= monday })
                data.syncedWeeks = [monday]
                data.save()
            case "slowFirst":
                provider = SlowDemo(thisWeek: [], delay: .seconds(1.5), first: data)
                data = Snapshot()
                data.save()
            case "offlineFirst":
                provider = OfflineDemo()
                data = Snapshot()
                data.save()
            case "reportCard":
                let half = data.grades.prefix(3).map { g in
                    var h = g
                    h.id += "-half"
                    h.kind = .halfYear
                    h.kindText = "Félévi jegy"
                    h.weight = nil
                    return h
                }
                data.grades += half
                seenGrades?.formUnion(half.map(\.id))
                data.save()
            case "stats", "statsDecember", "yearEnd":
                let lessons = data.lessons
                data = demo == "stats" ? .statsDemo : demo == "yearEnd" ? .yearEndDemo : .statsDecemberDemo
                data.lessons = lessons
                data.syncedWeeks = [Date().startOfWeek, Date().startOfWeek.adding(days: 7)]
                data.save()
                seenGrades = Set(data.grades.map(\.id)).subtracting(demo == "yearEnd" ? [] : ["h1", "h2"])  // the newest two still to reveal
            case "december", "manyMonths", "breakGap", "shortSeptember", "gradeSyncs":
                data = .decemberDemo(manyMonths: demo == "manyMonths")
                if demo == "breakGap" {
                    provider = GapDemo()
                    data.syncedWeeks = GapDemo.weeks.subtracting([GapDemo.failed])
                    data.updated = Date()  // no sync of its own at launch
                }
                if demo == "gradeSyncs" {
                    provider = GradeSyncsDemo()
                    data.updated = Date()  // no sync of its own at launch
                }
                if demo == "shortSeptember" {  // one grade a day, 10–13 September: four long dates close together
                    data.grades = data.grades.prefix(4).enumerated().map { i, g in
                        var g = g
                        g.date = Calendar.hu.date(from: DateComponents(year: 2026, month: 9, day: 10 + i, hour: i == 3 ? 16 : 0))!
                        g.subject = data.grades[0].subject
                        return g
                    }
                }
                data.save()
                seenGrades = Set(data.grades.map(\.id))
            case "staleLists":
                // the last sync failed for these: tests, homework and the inbox kept from before, absences never loaded
                data.failed = ["tests", "homework", "messages.p", "absences"]
                data.loadedKinds = ["tests", "homework"]
                data.absences = []
                data.save()
            case "reauth":
                provider = OfflineDemo(failure: KretaError.reauth)
                data.updated = Date()  // no sync of its own at launch
                needsReauth = true
            case "accounts", "accountsExpired":
                startAccounts(expired: demo == "accountsExpired")
            default: break
            }
        }
        if let shown = env["FIRKA_HOME_SECTIONS"] {
            let on = Set(shown.split(separator: ",").compactMap { HomeSection(rawValue: String($0)) })
            Personalization.shared.home.hidden = Set(HomeSection.allCases).subtracting(on)
        }
        if env["FIRKA_LATE_UNKNOWN"] != nil, let s = data.absences.first?.subject {  // a lateness KRÉTA gave no minutes for
            data.absences.append(Absence(id: "late-unknown", subject: s, date: data.updated?.startOfDay ?? Date().startOfDay, lessonNumber: 4,
                                         late: true, lateMinutes: nil, state: .pending))
            data.save()
        }
        if env["FIRKA_HIDE_ALL"] != nil {  // every lesson hidden, as by the user
            HiddenLessons.shared.rules = Set(data.lessons.filter { !$0.isEvent }.map { HideRule(.subject, for: $0) }).sorted { $0.subject < $1.subject }
        }
        if env["FIRKA_FAIL_KEYCHAIN_DELETE"] != nil { TestFault.keychainDeletes = true }  // after the demo's own clean-up
        if let n = env["FIRKA_HIDE_NEWEST"].flatMap(Int.init) {
            seenGrades = Set(data.grades.sorted { $0.date < $1.date }.dropLast(n).map(\.id))
        }
    }

    /// Through the app's own change of account, so the list and the switch are the real ones.
    private func startAccounts(expired: Bool) {
        let login = { (user: String, access: String) in
            Login.kreta(Token(loginID: UUID(), iss: "demo", username: user, accessToken: access, refreshToken: user, idToken: "", expiry: .distantFuture))
        }
        let laszlo = data
        _ = change(to: login("eszter", expired ? Login.demoExpired : Login.demo), keep: false)
        let id = data.ownerID
        data = .demo
        (data.ownerID, data.studentName, data.schoolName) = (id, "Kiss Eszter", "Minta Általános Iskola")
        data.syncedWeeks = laszlo.syncedWeeks
        if expired { data.updated = Date().addingTimeInterval(-3600) }  // so that it syncs when it comes
        data.save()
        seenGrades = Set(data.grades.map(\.id))
        _ = change(to: login("laszlo", Login.demo), keep: true)
        let own = data.ownerID
        data = laszlo
        data.ownerID = own
        data.save()
        seenGrades = Set(data.grades.sorted { $0.date < $1.date }.dropLast(3).map(\.id))
        Tutorial.finish()  // these aren't the demo's own account, which never sees it
    }

    func startDemo(university: Bool = false) {
        UserDefaults.standard.set(true, forKey: Pref.demo)
        Outbox.shared.reset()
        DemoMail.shared = DemoMail()
        data = university ? .universityDemo : .demo
        let monday = Date().startOfWeek
        data.syncedWeeks = [monday, monday.adding(days: 7)]
        data.save()
        // leave the 3 newest grades as surprises
        seenGrades = Set(data.grades.sorted { $0.date < $1.date }.dropLast(3).map(\.id))
        loggedIn = true
    }
}

// Fake data for trying the app without a KRÉTA account (debug builds only).
extension Snapshot {
    /// FIRKA_DEMO=freeDays: `monday`'s week with Monday all cancelled, Friday a holiday and a working Saturday whose only
    /// lesson (09:00–10:00) is cancelled.
    static func freeDaysDemo(_ s: Snapshot, monday: Date) -> Snapshot {
        var s = s
        let friday = monday.adding(days: 4)
        s.lessons = s.lessons.filter { $0.start.startOfDay != friday }.map { l in
            var l = l
            if l.start.startOfDay == monday { l.cancelled = true; l.stateText = "Elmaradt" }
            return l
        }
        let nine = Calendar.hu.date(bySettingHour: 9, minute: 0, second: 0, of: monday.adding(days: 5))!
        s.lessons.append(Lesson(id: "sat", start: nine, end: nine.addingTimeInterval(3600), name: "fizika", number: 1,
                                cancelled: true, stateText: "Elmaradt"))
        s.lessons.append(Lesson(id: "holiday", kind: .event, start: friday, end: friday, name: "Ünnepnap (Nem órarendi nap) (Péntek)"))
        return s
    }

    /// FIRKA_DEMO=finishedTest: on `now`'s school day a maths lesson 10:45–11:30 (room F9) with an oral test in it, and
    /// another 11:40–12:25. Fixed times, so with Home's clock at 11:45 (FIRKA_HOME_NOW, the UI test) the test is over
    /// (gone from Home, still in Órarend and the test list) and Home lists today.
    static func finishedTestDemo(_ s: Snapshot, now: Date) -> Snapshot {
        var s = s
        let at = { (h: Int, m: Int) in Calendar.hu.date(bySettingHour: h, minute: m, second: 0, of: now)! }
        let maths = Subject(id: "s0", raw: "matematika", order: 0)
        s.lessons.append(Lesson(id: "finished", start: at(10, 45), end: at(11, 30), subject: maths, name: maths.raw, number: 9,
                                teacher: "Kovács Anna", room: "F9", stateText: "Naplózott", testID: "tf"))
        s.lessons.append(Lesson(id: "running", start: at(11, 40), end: at(12, 25), subject: maths, name: maths.raw, number: 10,
                                teacher: "Kovács Anna", room: "F10", stateText: "Naplózott"))
        s.tests.append(AnnouncedTest(id: "tf", date: now.startOfDay, announced: now.adding(days: -2), subject: maths, lessonNumber: 9,
                                     topic: "5-ös tétel", mode: "Szóbeli felelet", teacher: "Kovács Anna"))
        return s
    }

    /// FIRKA_DEMO=schoolBreak: a school break as on `now` (FIRKA_HOME_NOW, the UI tests' Saturday 19 December 2026): the
    /// demo's Monday–Friday lessons moved to `now`'s week, that week and the next one downloaded (the next one empty),
    /// nothing known after; no test or homework ahead.
    static func schoolBreakDemo(_ s: Snapshot, now: Date) -> Snapshot {
        var s = s
        let week = now.startOfWeek, demoWeek = Date().startOfWeek
        let days = Calendar.hu.dateComponents([.day], from: demoWeek, to: week).day!
        let moved = { (d: Date) in Calendar.hu.date(byAdding: .day, value: days, to: d)! }
        s.lessons = s.lessons.filter { $0.start < demoWeek.adding(days: 5) && !$0.isEvent }.map { l in
            var l = l
            (l.start, l.end) = (moved(l.start), moved(l.end))
            l.testID = nil
            return l
        }
        s.tests.removeAll { $0.date >= week }
        s.homework.removeAll { $0.due >= week }
        s.syncedWeeks = [week, week.adding(days: 7)]
        s.updated = now  // else the real this and next week, once downloaded, are kept as the sync's own: at the new year the break's end is one of them
        return s
    }

    static var demo: Snapshot {
        let names = ["matematika", "magyar nyelv és irodalom", "történelem", "angol nyelv", "fizika", "biológia", "informatika", "testnevelés"]
        let subjects = names.enumerated().map { i, n in Subject(id: "s\(i)", raw: n, order: i) }
        let teachers = ["Kovács Anna", "Nagy Péter", "Szabó Éva", "Tóth Gábor", "Horváth Zsuzsa", "Varga Béla", "Kiss Dóra", "Molnár Ádám"]
        let now = Date()
        let week = now.startOfWeek

        var lessons: [Lesson] = []
        for d in 0..<14 where d % 7 < 5 {
            let day = week.adding(days: d)
            for n in 1...6 {
                let s = subjects[(d * 3 + n) % subjects.count]
                let start = Calendar.hu.date(bySettingHour: 8, minute: 0, second: 0, of: day)!.addingTimeInterval(Double(n - 1) * 55 * 60)
                let cancelled = d == 2 && n == 5
                lessons.append(Lesson(id: "l\(d)-\(n)", start: start, end: start.addingTimeInterval(45 * 60), subject: s, name: s.raw,
                                      number: n, teacher: teachers[Int(s.id.dropFirst())!],
                                      substitute: d == 1 && n == 3 ? "Fekete Lili" : nil, room: "\(100 + n * 7)", topic: "Gyakorlás",
                                      cancelled: cancelled, stateText: cancelled ? "Elmaradt" : "Naplózott",
                                      testID: d == 3 && n == 2 ? "t0" : nil, homeworkID: d == 4 && n == 1 ? "h0" : nil))
            }
        }

        let values = [5, 4, 5, 3, 4, 5, 2, 4, 5, 5, 4, 3, 5, 4, 4, 5, 3, 5, 4, 5, 1, 4, 5, 4, 3, 5, 5, 4, 2, 5, 4, 5]
        var grades = values.enumerated().map { i, v in
            let date = now.adding(days: -(values.count - i) * 2)
            return Grade(id: "g\(i)", date: date, recorded: date, subject: subjects[i % subjects.count], kind: .midYear, value: .grade,
                         number: v, weight: i % 4 == 0 ? 200 : 100, topic: ["Témazáró", "Felelet", "Házi dolgozat", "Röpdolgozat"][i % 4],
                         mode: i % 4 == 1 ? "Szóbeli" : "Írásbeli", teacher: teachers[i % teachers.count], kindText: "Évközi jegy")
        }
        grades.append(Grade(id: "gs", date: now.adding(days: -3), recorded: now.adding(days: -3), subject: subjects[7], kind: .midYear,
                            value: .text, text: "Kiválóan teljesített", shortText: "Kiváló", teacher: teachers[7], kindText: "Évközi jegy"))

        let absence = { (id: String, s: Int, days: Int, n: Int, late: Int?, state: Absence.State, by: Int) in
            Absence(id: id, subject: subjects[s], date: now.adding(days: -days), lessonStart: now.adding(days: -days),
                    lessonEnd: now.adding(days: -days), lessonNumber: n, late: late != nil, lateMinutes: late, state: state,
                    excuse: state == .excused ? "Orvosi igazolás" : nil, recordedBy: teachers[by])
        }
        let messages = [
            Message(id: "n0", title: "Szalagavatópróba", author: "Igazgatóság", date: now.adding(days: -1),
                    html: "<p>Pénteken 14:00-tól próba a tornateremben.</p>"),
            Message(id: "f0", title: "Dicséret", author: teachers[4], date: now.adding(days: -6), html: "Kiemelkedő teljesítmény a fizikaversenyen."),
            Message(id: "p1", title: "Szülői értekezlet", author: teachers[0], authorRole: "osztályfőnök", date: now.adding(days: -2),
                    html: "<p>Csütörtökön 17 órakor szülői értekezlet lesz.</p>", unread: true),
        ]

        return Snapshot(
            studentName: "Nagy László", schoolName: "Demó Gimnázium",
            grades: grades, lessons: lessons,
            absences: [absence("a0", 0, 8, 1, nil, .excused, 0), absence("a1", 1, 8, 2, nil, .excused, 0), absence("a2", 3, 2, 1, 7, .pending, 3)],
            homework: [Homework(id: "h0", subject: subjects[0], teacher: teachers[0],
                                html: "<p>Tankönyv <b>42. oldal</b> 3–7. feladat.</p><ul><li>a) rész</li><li>b) rész</li></ul>",
                                given: now.adding(days: -1), due: week.adding(days: 4)),
                       Homework(id: "h1", subject: subjects[1], teacher: teachers[1], html: "<p>Olvasónapló a 3. fejezetig.</p>",
                                given: now.adding(days: -3), due: week.adding(days: 3), done: true)],
            tests: [AnnouncedTest(id: "t0", date: week.adding(days: 3), announced: now.adding(days: -5), subject: subjects[2],
                                  lessonNumber: 2, topic: "Az Árpád-kor", mode: "Írásbeli témazáró", teacher: teachers[2])],
            messageList: messages.sorted { $0.date > $1.date }, messageSources: ["n", "f", "p"],
            // every subject but PE: a subject without one happens in real data too
            classAverages: Dictionary(uniqueKeysWithValues: zip(subjects.dropLast().map(\.id), [3.92, 4.21, 3.85, 3.6, 3.4, 4.05, 3.75])),
            updated: now)
    }

    /// FIRKA_DEMO=stats (Package 3): Nagy László's made-up 2026/27 school year up to 16 April 2027, value for value the
    /// design prototype's (package3-stats-prototype.html): the same seeded generator, holidays, weights, absences.
    static var statsDemo: Snapshot {
        struct Mulberry32 {  // the prototype's random numbers, bit for bit
            var a: UInt32
            mutating func next() -> Double {
                a &+= 0x6D2B79F5
                var t = (a ^ (a >> 15)) &* (1 | a)
                t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
                return Double(t ^ (t >> 14)) / 4294967296
            }
        }
        let plan: [(id: String, name: String, p: Double, b1: Double, b2: Double, cls: Double?, teacher: String)] = [
            ("mag", "magyar nyelv és irodalom", 0.13, 4.2, 4.3, 3.95, "Szabó Katalin"), ("mat", "matematika", 0.15, 3.3, 4.3, 3.62, "Kovács Anna"),
            ("tor", "történelem", 0.09, 4.6, 3.7, 3.88, "Varga Péter"), ("ang", "angol nyelv", 0.12, 4.6, 4.6, 4.05, "Tóth Eszter"),
            ("nem", "német nyelv", 0.1, 3.9, 3.9, 3.70, "Horváth Judit"), ("fiz", "fizika", 0.08, 3.6, 3.5, 3.41, "Nagy Gábor"),
            ("kem", "kémia", 0.08, 3.5, 3.6, 3.30, "Kiss Márta"), ("bio", "biológia", 0.08, 4.0, 4.1, 3.76, "Molnár Zsuzsa"),
            ("dig", "digitális kultúra", 0.06, 4.8, 4.8, 4.35, "Balogh Tamás"), ("tes", "testnevelés", 0.06, 4.9, 4.9, nil, "Farkas Ádám")]
        let subjects = Dictionary(uniqueKeysWithValues: plan.enumerated().map { ($1.id, Subject(id: $1.id, raw: $1.name, order: $0)) })
        let teacher = Dictionary(uniqueKeysWithValues: plan.map { ($0.id, $0.teacher) })
        let day = { (y: Int, m: Int, d: Int) in Calendar.hu.date(from: DateComponents(year: y, month: m, day: d))! }
        let first = day(2026, 9, 1), last = day(2027, 4, 16), yearEnd = day(2027, 6, 18), half = day(2027, 1, 22)
        let holidays = [(day(2026, 10, 23), day(2026, 11, 1)), (day(2026, 12, 19), day(2027, 1, 3)), (day(2027, 3, 15), day(2027, 3, 15)),
                        (day(2027, 3, 25), day(2027, 4, 2))]
        let span = Double(Calendar.hu.dateComponents([.day], from: first, to: yearEnd).day!)
        var grades: [Grade] = [], seq = 0
        func add(_ s: String, _ date: Date, _ n: Int?, _ w: Int?, _ mode: String, id: String? = nil, kind: Grade.Kind = .midYear,
                 value: Grade.Value = .grade, text: String? = nil, short: String? = nil) {
            let at = date.addingTimeInterval(8 * 3600)
            grades.append(Grade(id: id ?? "g\(seq)", date: at, recorded: at, subject: subjects[s]!, kind: kind, value: value, number: n,
                                text: text, shortText: short, weight: w, mode: mode, teacher: teacher[s],
                                kindText: kind == .halfYear ? "Félévi jegy" : "Évközi jegy"))
            seq += 1
        }
        var r = Mulberry32(a: 20262027)
        var d = first
        while d <= last {
            let weekday = Calendar.hu.component(.weekday, from: d)
            if weekday != 1 && weekday != 7 && !holidays.contains(where: { d >= $0.0 && d <= $0.1 }) {
                let elapsed = Double(Calendar.hu.dateComponents([.day], from: first, to: d).day!)
                for s in plan {
                    let a = r.next(), b = r.next(), c = r.next(), x = r.next(), y = r.next()
                    guard a < s.p else { continue }
                    var f = min(1, max(0, (elapsed / span - 0.15) / 0.6))
                    f = f * f * (3 - 2 * f)
                    let n = max(1, min(5, Int((s.b1 + (s.b2 - s.b1) * f + (b + c - 1) * 1.1).rounded())))
                    var w = 100, mode = ["Röpdolgozat", "Szóbeli felelet", "Írásbeli feladat"][Int(y * 3)]
                    if x < 0.12 { (w, mode) = (200, "Témazáró dolgozat") } else if x < 0.22 { (w, mode) = (50, "Házi feladat") }
                    else if x < 0.25 { (w, mode) = (150, "Projektmunka") }
                    add(s.id, d, n, w, mode)
                }
            }
            d = d.adding(days: 1)
        }
        for (s, date, n, w, mode) in [("mat", day(2027, 1, 13), 3, 300, "Félévi dolgozat"), ("mag", day(2027, 1, 13), 4, 300, "Félévi dolgozat"),
                                      ("fiz", day(2026, 11, 19), 2, 0, "Gyakorló feladat"), ("mat", day(2027, 2, 10), 5, 200, "Témazáró dolgozat"),
                                      ("mat", day(2027, 2, 10), 4, 50, "Házi feladat")] { add(s, date, n, w, mode) }
        add("ang", day(2026, 10, 7), 86, nil, "Szódolgozat", value: .percent)
        add("ang", day(2027, 2, 24), 93, nil, "Szódolgozat", value: .percent)
        add("dig", day(2026, 12, 10), nil, nil, "Projektmunka", value: .text, text: "Kiválóan megfelelt", short: "KM")
        add("mat", day(2027, 4, 15), 5, 200, "Témazáró dolgozat", id: "h1")
        add("tor", day(2027, 4, 16), 3, 100, "Szóbeli felelet", id: "h2")
        for s in plan {  // the half-year grades: the first term's grades rounded, history's one lower
            let term = grades.filter { $0.subject.id == s.id && $0.isMidYear && $0.date < half }
            var sum = 0.0, weights = 0.0
            for g in term where g.countsInAverage { sum += Double(g.number!) * Double(g.weight!) / 100; weights += Double(g.weight!) / 100 }
            guard weights > 0 else { continue }
            var n = Rounding().grade(sum / weights)
            if s.id == "tor" { n = max(2, n - 1) }
            add(s.id, half, n, nil, "Félévi jegy", kind: .halfYear)
        }

        let timetable = [2: ["mag", "mat", "ang", "tor", "fiz", "tes"], 3: ["mat", "nem", "bio", "mag", "kem", "dig"],
                         4: ["ang", "mag", "mat", "tor", "tes", "nem"], 5: ["fiz", "mat", "kem", "bio", "ang", "mag"],
                         6: ["tor", "nem", "mag", "mat", "dig", "tes"]]
        let missed: [(Date, [Int]?, Absence.State, Int, String?)] = [
            (day(2026, 9, 23), [1], .excused, 5, "Szülői igazolás"), (day(2026, 10, 14), nil, .excused, 0, "Orvosi igazolás"),
            (day(2026, 11, 11), [3], .unexcused, 7, nil), (day(2026, 12, 3), nil, .excused, 0, "Szülői igazolás"),
            (day(2027, 1, 14), [1], .excused, 12, "Szülői igazolás"), (day(2027, 2, 17), nil, .excused, 0, "Orvosi igazolás"),
            (day(2027, 2, 18), nil, .excused, 0, "Orvosi igazolás"), (day(2027, 3, 10), [5], .unexcused, 0, nil),
            (day(2027, 4, 8), [5], .pending, 3, nil), (day(2027, 4, 13), [1, 2, 3], .pending, 0, nil)]
        let absences = missed.enumerated().flatMap { i, a in
            let lessons = timetable[Calendar.hu.component(.weekday, from: a.0)]!
            return (a.1 ?? Array(1...lessons.count)).map { n in
                let start = a.0.addingTimeInterval(Double(7 * 60 + 55 * n) * 60)
                return Absence(id: "a\(i)-\(n)", subject: subjects[lessons[n - 1]]!, date: a.0, lessonStart: start,
                               lessonEnd: start.addingTimeInterval(45 * 60), lessonNumber: n, late: a.3 > 0, lateMinutes: a.3 > 0 ? a.3 : nil,
                               state: a.2, excuse: a.2 == .excused ? a.4 : nil, recordedBy: teacher[lessons[n - 1]])
            }
        }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.schoolName = "Demó Gimnázium"
        s.grades = grades
        s.absences = absences
        s.classAverages = Dictionary(uniqueKeysWithValues: plan.compactMap { p in p.cls.map { (p.id, $0) } })
        s.updated = last.addingTimeInterval(14 * 3600)
        return s
    }

    /// FIRKA_DEMO=yearEnd: `statsDemo`'s year to its end: May's grades, then a final grade in every subject on 15 June 2027.
    static var yearEndDemo: Snapshot {
        var s = statsDemo
        let day = { (m: Int, d: Int) in Calendar.hu.date(from: DateComponents(year: 2027, month: m, day: d, hour: 9))! }
        for (i, subject) in GradesLogic.subjects(s.grades).enumerated() {
            guard let last = subject.grades.filter(\.isWeighted).max(by: { $0.date < $1.date }) else { continue }
            let may = [(4, 100), (5, 200)].enumerated().map { n, g in
                var new = last
                (new.id, new.date, new.recorded) = ("may\(i)-\(n)", day(5, 4 + i + 12 * n), day(5, 4 + i + 12 * n))
                (new.number, new.weight, new.mode) = (g.0, g.1, g.1 == 200 ? "Témazáró dolgozat" : "Röpdolgozat")
                return new
            }
            s.grades += may
            var final = last
            (final.id, final.date, final.recorded) = ("end\(i)", day(6, 15), day(6, 15))
            (final.kind, final.kindText, final.weight, final.mode) = (.yearEnd, "Év végi jegy", nil, nil)
            final.number = (subject.grades + may).filter(\.isMidYear).average.map(Rounding().grade)
            s.grades.append(final)
        }
        s.updated = day(6, 18)
        return s
    }

    /// FIRKA_DEMO=statsDecember: the owner's case on 20 December 2026, every value known. 3 hónap starts on
    /// 21 September (an empty first month); December has only evaluations no average counts; every change is a fall
    /// (Matematika 5,00 → 4,17, Történelem 4,00 → 3,75); a long name 0,00 → 3,00 against a class average of 4,16;
    /// November late only; December 2 lessons to excuse and a 5-minute lateness; absences and class averages failed in
    /// the last sync (their cached values shown).
    static var statsDecemberDemo: Snapshot {
        let names = [("mat", "matematika"), ("mozgo", "mozgóképkultúra és médiaismeret"), ("tor", "történelem"), ("tes", "testnevelés"),
                     ("ang", "angol nyelv"), ("fiz", "fizika")]
        let subjects = Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1.0, Subject(id: $1.0, raw: $1.1, order: $0)) })
        let day = { (m: Int, d: Int) in Calendar.hu.date(from: DateComponents(year: 2026, month: m, day: d, hour: 8))! }
        var n = 0
        let grade = { (s: String, m: Int, d: Int, v: Int?, w: Int?, value: Grade.Value, mode: String) -> Grade in
            n += 1
            return Grade(id: "d\(n)", date: day(m, d), recorded: day(m, d), subject: subjects[s]!, kind: .midYear, value: value, number: v,
                         weight: w, mode: mode, teacher: "Kovács Anna", kindText: "Évközi jegy")
        }
        let g = { (s: String, m: Int, d: Int, v: Int, w: Int) in grade(s, m, d, v, w, .grade, w == 200 ? "Témazáró dolgozat" : "Röpdolgozat") }
        var grades = [g("mat", 9, 2, 5, 100), g("mat", 9, 4, 5, 100), g("mat", 9, 7, 5, 100), g("mat", 10, 12, 4, 100), g("mat", 11, 16, 3, 200),
                      g("mozgo", 9, 3, 3, 100), g("mozgo", 9, 8, 3, 100), g("mozgo", 9, 10, 3, 100), g("mozgo", 10, 6, 3, 100),
                      g("tor", 9, 1, 4, 100), g("tor", 9, 9, 4, 100), g("tor", 9, 15, 4, 100), g("tor", 11, 3, 3, 100),
                      g("tes", 9, 2, 5, 100), g("tes", 9, 9, 5, 100), g("tes", 9, 16, 5, 100), g("tes", 10, 7, 5, 100),
                      g("ang", 10, 5, 4, 100), g("ang", 10, 20, 5, 100)]
        grades.append(grade("ang", 12, 10, 88, nil, .percent, "Szódolgozat"))
        grades.append(grade("fiz", 12, 15, 2, 0, .grade, "Gyakorló feladat"))
        let absence = { (id: String, m: Int, d: Int, lesson: Int, s: String, late: Int?, state: Absence.State) in
            Absence(id: id, subject: subjects[s]!, date: Calendar.hu.startOfDay(for: day(m, d)), lessonNumber: lesson, late: late != nil,
                    lateMinutes: late, state: state, excuse: state == .excused ? "Orvosi igazolás" : nil, recordedBy: "Kovács Anna")
        }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.schoolName = "Demó Gimnázium"
        s.grades = grades
        s.absences = [absence("o1", 10, 14, 1, "mat", nil, .excused), absence("o2", 10, 14, 2, "tor", nil, .excused),
                      absence("n1", 11, 18, 1, "ang", 3, .excused),
                      absence("d1", 12, 9, 2, "mat", nil, .pending), absence("d2", 12, 9, 3, "mozgo", nil, .pending),
                      absence("d3", 12, 11, 1, "tor", 5, .pending)]
        s.classAverages = ["mat": 3.62, "mozgo": 4.16, "tor": 3.88, "ang": 4.05]
        s.failed = ["absences", "classAverages"]
        s.updated = Calendar.hu.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))!
        return s
    }

    /// FIRKA_DEMO=december (Package 4.6): 22 December 2026, everything made up. Months at exactly 4,90, 4,40, 4,42 and 4,00;
    /// 6 excused and 2 pending lessons and a 5-minute lateness; two different messages with one title and date; lessons in
    /// numbered, coded and named rooms, a working Saturday (the 12th), and a winter break in KRÉTA's own words, weekdays only,
    /// with another event on one of its days. FIRKA_DEMO=manyMonths: the year to 20 June 2027 with months at exactly 1,00
    /// and 5,00 and an empty one.
    static func decemberDemo(manyMonths: Bool = false) -> Snapshot {
        let names = ["irodalom", "német nyelv", "matematika", "állampolgári ismeretek", "mozgóképkultúra és médiaismeret", "testnevelés"]
        let subjects = names.enumerated().map { Subject(id: "p\($0)", raw: $1, order: $0) }
        let teachers = ["Kovács Anna", "Horváth Ildikó Margit", "Nagy Péter", "Szabó Éva", "Tóth-Kerekes Zsuzsanna", "Varga Béla"]
        let rooms: [String?] = ["21", "7", "204", "F9", "Fizika labor", "Tornaterem"]
        let day = { (y: Int, m: Int, d: Int) in Calendar.hu.date(from: DateComponents(year: y, month: m, day: d))! }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.schoolName = "Demó Gimnázium"

        let months: [(Int, Int, [Int])] = manyMonths
            ? [(2026, 9, [5, 5, 5]), (2026, 10, [1, 1]), (2026, 11, [5, 5, 4, 4, 4]), (2026, 12, [2, 2, 3]), (2027, 1, [3, 3, 4]), (2027, 2, []),
               (2027, 3, [1]), (2027, 4, [5, 4]), (2027, 5, [4, 4, 3, 5]), (2027, 6, [5])]
            : [(2026, 9, [5, 5, 5, 5, 5, 5, 5, 5, 5, 4]), (2026, 10, [5, 5, 4, 4, 4]), (2026, 11, [5, 5, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4]), (2026, 12, [5, 4, 5, 1, 4, 5])]
        s.grades = months.flatMap { y, m, values in
            values.enumerated().map { i, v in
                let at = day(y, m, 2 + i).addingTimeInterval(8 * 3600)
                return Grade(id: "m\(m)-\(i)", date: at, recorded: at, subject: subjects[i % 5], kind: .midYear, value: .grade, number: v, weight: 100,
                             topic: "Röpdolgozat", mode: "Írásbeli", teacher: teachers[i % 5], kindText: "Évközi jegy")
            }
        }
        s.classAverages = [subjects[0].id: 4.1, subjects[2].id: 3.7]

        let absence = { (id: String, m: Int, d: Int, n: Int?, subject: Int, late: Int?, state: Absence.State) in
            Absence(id: id, subject: subjects[subject], date: day(2026, m, d), lessonNumber: n, late: late != nil, lateMinutes: late, state: state,
                    excuse: state == .excused ? "Szülői igazolás" : nil, recordedBy: teachers[subject])
        }
        s.absences = (1...6).map { absence("a\($0)", 10, 14, $0, $0 - 1, nil, .excused) }
            + [absence("b1", 12, 11, 3, 3, 5, .pending), absence("b2", 12, 11, 4, 1, nil, .pending), absence("b3", 12, 11, 5, 4, nil, .pending)]

        for week in 0..<8 {  // 30 November to 22 January, without the break
            for d in 0..<5 {
                let date = day(2026, 11, 30).adding(days: 7 * week + d)
                guard date < day(2026, 12, 21) || date > day(2027, 1, 3) else { continue }
                for n in 1...6 {
                    let i = (d + n) % 6, start = date.addingTimeInterval(Double(8 * 60 + (n - 1) * 55) * 60)
                    s.lessons.append(Lesson(id: "d\(week)-\(d)-\(n)", start: start, end: start.addingTimeInterval(45 * 60), subject: subjects[i], name: names[i], number: n,
                                            teacher: teachers[i], substitute: week == 2 && d == 1 && n == 3 ? "Fekete Lili" : nil, room: rooms[i],
                                            cancelled: week == 2 && d == 1 && n == 5, testID: week == 2 && d == 2 && n == 2 ? "q1" : nil))
                }
            }
        }
        for n in 1...3 {
            let start = day(2026, 12, 12).addingTimeInterval(Double(8 * 60 + (n - 1) * 55) * 60)
            s.lessons.append(Lesson(id: "sat\(n)", start: start, end: start.addingTimeInterval(45 * 60), subject: subjects[n], name: names[n], number: n, teacher: teachers[n], room: rooms[n]))
        }
        let event = { (id: String, date: Date, name: String) in Lesson(id: id, kind: .event, start: date, end: date, name: name) }
        for i in 0..<14 {
            let d = day(2026, 12, 21).adding(days: i)
            if !Calendar.hu.isDateInWeekend(d) { s.lessons.append(event("w\(i)", d, "Téli szünet (Nem órarendi nap) (\(d.hu("EEEE").capitalizedFirst))")) }
        }
        s.lessons.append(event("e1", day(2026, 12, 24), "Szenteste (Nem órarendi nap) (Csütörtök)"))
        s.lessons.append(event("e2", day(2026, 12, 12), "Áthelyezett munkanap (Órarendi nap) (Szombat)"))
        s.lessons.append(event("e3", day(2026, 12, 18), "Karácsonyi műsor (díszterem)"))
        s.syncedWeeks = [day(2026, 12, 21), day(2026, 12, 28)]
        s.tests = [AnnouncedTest(id: "q1", date: day(2026, 12, 16), announced: day(2026, 12, 9), subject: subjects[(2 + 2) % 6], lessonNumber: 2, topic: "Filmnyelv",
                                 mode: "Írásbeli témazáró", teacher: teachers[4])]

        let message = { (id: String, title: String, by: String, d: Int, text: String, unread: Bool) in
            Message(id: id, title: title, author: by, date: day(2026, 12, d).addingTimeInterval(9 * 3600), html: "<p>\(text)</p>", unread: unread)
        }
        s.messageList = [message("p1", "Téli sportnap", "Varga Béla", 21, "Kedves Szülők és Diákok! Tájékoztatom Önöket, hogy", true),
                         message("n1", "Téli sportnap", "Igazgatóság", 21, "Kedves Szülők és Diákok! Tájékoztatom Önöket, hogy", false),
                         message("p2", "Az Állampolgári ismeretek és a Mozgóképkultúra tantárgy projektjeinek leadása", "Tóth-Kerekes Zsuzsanna", 18, "Kedves Diákok!", false),
                         message("p3", "Szülői értekezlet", "Kovács Anna", 15, "Kedves Szülők!", false), message("n2", "Könyvtár", "Igazgatóság", 10, "Nyitva", false)]
        s.messageSources = ["n", "f", "p"]
        s.starredMessageIDs = ["p2"]
        s.updated = (manyMonths ? day(2027, 6, 20) : day(2026, 12, 22)).addingTimeInterval(12 * 3600)
        return s
    }

    /// A made-up university term in Neptun's shape (FIRKA_DEMO=neptun): courses with credits, classes, exams.
    static var universityDemo: Snapshot {
        let now = Date(), week = now.startOfWeek
        let courses: [(String, String, Int, Int?)] = [("Analízis 1", "BMETE90AX00", 6, 4), ("A programozás alapjai 1", "BMEVIEEAA00", 7, 5),
                                                       ("Fizika 1", "BMETE13AX01", 4, nil), ("Bevezetés a számításelméletbe 1", "BMEVISZAA00", 4, 2),
                                                       ("Digitális technika 1", "BMEVIMIAA00", 5, nil), ("Testnevelés", "BMEGT70BS1B", 0, nil)]
        let grades = courses.enumerated().map { i, c in
            Grade(id: "t2/s\(i)", date: now.adding(days: -10 + i), recorded: now.adding(days: -10 + i), subject: Subject(id: "s\(i)", raw: c.0),
                  kind: .other, value: .grade, number: c.3, text: c.3.map { ["", "Elégtelen", "Elégséges", "Közepes", "Jó", "Jeles"][$0] },
                  credit: Double(c.2), mode: c.1, kindText: "2026/27/1")
        }
        var lessons: [Lesson] = []
        for d in 0..<14 where d % 7 < 5 {
            for (k, c) in courses.prefix(4).enumerated() where (d + k) % 2 == 0 {
                let start = Calendar.hu.date(bySettingHour: 8 + 2 * k, minute: 15, second: 0, of: week.adding(days: d))!
                lessons.append(Lesson(id: "c\(d)-\(k)", start: start, end: start.addingTimeInterval(105 * 60),
                                      subject: Subject(id: "s\(k)", raw: c.0), name: c.0, room: ["K.287", "IB.025", "F29", "QBF13"][k]))
            }
        }
        let exam = { (i: Int, days: Int, result: Int?) in
            let start = Calendar.hu.date(bySettingHour: 9, minute: 0, second: 0, of: now.startOfDay.adding(days: days))!
            return Exam(id: "e\(i)", subject: Subject(id: "s\(i)", raw: courses[i].0), start: start, end: start.addingTimeInterval(3 * 3600),
                        room: "K.287", kind: "Írásbeli vizsga", registered: true, result: result, resultText: result.map { ["", "Elégtelen", "Elégséges", "Közepes", "Jó", "Jeles"][$0] })
        }
        var s = Snapshot()
        s.studentName = "Nagy László"
        s.schoolName = "Demó Egyetem"
        s.university = true
        s.courses = grades
        s.grades = grades.filter { $0.number != nil }
        s.lessons = lessons
        s.semesters = [Semester(id: "t2", name: "2026/27/1", current: true), Semester(id: "t1", name: "2025/26/2", current: false)]
        s.exams = [exam(0, -6, 4), exam(2, 12, nil), exam(4, 19, nil)]
        s.messageList = [Message(id: "m1", title: "Megnyílt a vizsgajelentkezés", author: "Tanulmányi Osztály", date: now.adding(days: -1),
                                 html: "<p>A vizsgaidőszak vizsgáira mostantól jelentkezhetsz a Neptunban.</p>", unread: true),
                         Message(id: "m2", title: "Órarendváltozás", author: "Kar", date: now.adding(days: -3),
                                 html: "<p>A csütörtöki gyakorlat a K.287-ben lesz.</p>")]
        s.messageSources = ["m"]
        s.updated = now
        return s
    }
}

extension Login {
    /// A demo account's access token (FIRKA_DEMO=accounts): never sent anywhere.
    static let demo = "firka-demo", demoExpired = "firka-demo-expired"

    var demoProvider: SchoolProvider? {
        guard case .kreta(let t) = self else { return nil }
        return t.accessToken == Self.demo ? DemoMail.shared : t.accessToken == Self.demoExpired ? OfflineDemo(failure: KretaError.reauth) : nil
    }
}

/// FIRKA_DEMO=slowWeeks: only this week is synced; every other week answers after `delay`, with this week's lessons
/// moved to it (UI tests of what shows while a week loads).
final class SlowDemo: SchoolProvider {
    let thisWeek: [Lesson], delay: Duration
    /// What the first sync brings (slowFirst); nil: a sync changes nothing.
    let first: Snapshot?
    init(thisWeek: [Lesson], delay: Duration = .seconds(3), first: Snapshot? = nil) { (self.thisWeek, self.delay, self.first) = (thisWeek, delay, first) }
    func fetch(old: Snapshot?) async throws -> Snapshot { try await Task.sleep(for: delay); return first ?? old ?? Snapshot() }
    func week(_ start: Date) async throws -> [Lesson] {
        try await Task.sleep(for: delay)
        let weeks = Calendar.hu.dateComponents([.weekOfYear], from: Date().startOfWeek, to: start).weekOfYear ?? 0
        let moved = thisWeek.map { l in
            var m = l
            m.id += "-w\(weeks)"
            m.start = l.start.adding(days: 7 * weeks)
            m.end = l.end.adding(days: 7 * weeks)
            return m
        }
        // last week had a working Saturday: known only once its download answers
        guard weeks == -1, var saturday = moved.first(where: { $0.start.startOfDay == start }) else { return moved }
        saturday.id += "-szombat"
        saturday.start = saturday.start.adding(days: 5)
        saturday.end = saturday.end.adding(days: 5)
        return moved + [saturday]
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { Data() }
}

/// FIRKA_DEMO=schoolBreak: the weeks past the synced two download for real, after `delay`. The week after the
/// empty one is empty too, then school starts again with the break week's lessons; earlier weeks are empty.
final class BreakDemo: SchoolProvider {
    let breakWeek: [Lesson], monday: Date, delay: Duration
    init(breakWeek: [Lesson], monday: Date, delay: Duration = .seconds(1)) { (self.breakWeek, self.monday, self.delay) = (breakWeek, monday, delay) }
    /// No sync of its own: its data is dated `now`, days old, so one would start with the app and end the search for the next lesson.
    func fetch(old: Snapshot?) async throws -> Snapshot { throw CancellationError() }
    func week(_ start: Date) async throws -> [Lesson] {
        try await Task.sleep(for: delay)
        let n = Calendar.hu.dateComponents([.weekOfYear], from: monday, to: start).weekOfYear ?? 0
        guard n >= 3 else { return [] }
        return breakWeek.map { l in
            var m = l
            m.id += "-w\(n)"
            (m.start, m.end) = (l.start.adding(days: 7 * n), l.end.adding(days: 7 * n))
            return m
        }
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { Data() }
}

/// FIRKA_DEMO=breakGap: decemberDemo whose week of 28 December failed in the last sync and fails again on its own (its
/// cached copy stays); the retry's sync has it.
final class GapDemo: SchoolProvider {
    static let failed = Calendar.hu.date(from: DateComponents(year: 2026, month: 12, day: 28))!
    static let weeks = Set((-4...3).map { failed.adding(days: 7 * $0) })
    func fetch(old: Snapshot?) async throws -> Snapshot { var s = old ?? Snapshot(); s.syncedWeeks = Self.weeks; s.updated = Date(); return s }
    func week(_ start: Date) async throws -> [Lesson] {
        if start == Self.failed { throw URLError(.notConnectedToInternet) }
        return []
    }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { Data() }
}

/// FIRKA_DEMO=gradeSyncs: decemberDemo whose syncs in turn fail; come without everything but the grades; fail;
/// come whole; come with only the two newest grades (still to reveal with FIRKA_HIDE_NEWEST=2).
final class GradeSyncsDemo: SchoolProvider, @unchecked Sendable {
    private var syncs = 0
    func fetch(old: Snapshot?) async throws -> Snapshot {
        syncs += 1
        var s = old ?? Snapshot()
        s.updated = Date()
        s.failed = []
        switch syncs {
        case 1, 3: throw URLError(.notConnectedToInternet)
        case 2: (s.failed, s.syncedWeeks) = (["tests", "homework", "absences", "classAverages", "messages.n", "messages.f", "messages.p"], [])
        case 4: break
        default: s.grades = Array(GradesLogic.newestFirst(s.grades).prefix(2))
        }
        return s
    }
    func week(_ start: Date) async throws -> [Lesson] { throw URLError(.notConnectedToInternet) }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { Data() }
}

/// The demo's side of writing messages: sending contacts nothing, the message only shows under Elküldött until the demo
/// starts over.
final class DemoMail: SchoolProvider, @unchecked Sendable {
    nonisolated(unsafe) static var shared = DemoMail()
    private var sent: [Message] = []
    func recipients() async throws -> [Recipient] {
        let teacher = CimzettTipus(azonosito: 1, kod: "TANAR"), head = CimzettTipus(azonosito: 2, kod: "IGAZGATOSAG")
        return ["Horváth Zsuzsa", "Kovács Anna", "Nagy Péter", "Szabó Éva"].enumerated().map { Recipient(id: $0 + 1, name: $1, kind: teacher) }
            + [Recipient(id: 9, name: "Varga Béla", kind: head)]
    }
    func sentMessages() async throws -> [Message] { sent }
    func send(_ draft: MessageDraft, from student: String, account: String?) async throws {
        sent.insert(Message(id: "p-sent\(sent.count)", title: draft.subject, author: student, date: Date(), html: draft.text), at: 0)
    }
    func fetch(old: Snapshot?) async throws -> Snapshot { old ?? Snapshot() }
    func week(_ start: Date) async throws -> [Lesson] { [] }
    func fullMessage(_ id: String) async throws -> String? { nil }
    func download(_ a: Attachment) async throws -> Data { Data() }
}

/// FIRKA_DEMO=offline: every download fails as without internet (UI tests of failed and retried loads).
/// FIRKA_DEMO=reauth: as with an expired login.
final class OfflineDemo: SchoolProvider {
    let failure: Error
    init(failure: Error = URLError(.notConnectedToInternet)) { self.failure = failure }
    func fetch(old: Snapshot?) async throws -> Snapshot { throw failure }
    func week(_ start: Date) async throws -> [Lesson] { throw failure }
    func fullMessage(_ id: String) async throws -> String? { throw failure }
    func download(_ a: Attachment) async throws -> Data { throw failure }
}

/// FIRKA_SERVER=<state> (with FIRKA_PUSH_SERVER): the owner's push server as Settings sees it, without a network (UI tests):
/// ok, old (from before the pause), partial, undelivered, expired, stale, loggedOut, other (another account), installation
/// (another one's settings), busy (refuses the first pause), down.
final class DemoServer: @unchecked Sendable {
    @MainActor static func restart() { shared = ProcessInfo.processInfo.environment["FIRKA_SERVER"].map(DemoServer.init) }
    nonisolated(unsafe) private(set) static var shared = ProcessInfo.processInfo.environment["FIRKA_SERVER"].map(DemoServer.init)
    static let account = ServerPush.Prefs.Account(iss: "demo", user: "demo")
    private var state: String, paused = false
    private init(_ state: String) { self.state = state }

    func status() throws -> ServerPush.Status {
        if state == "down" { throw URLError(.cannotConnectToHost) }
        let ok = ["ok", "old", "busy", "installation", "other"].contains(state), f = ISO8601DateFormatter()
        f.formatOptions.insert(.withFractionalSeconds)
        var json: [String: Any] = ["loggedIn": state != "loggedOut", "healthy": ok && !paused, "generation": 0, "lastOk": f.string(from: Date().addingTimeInterval(-240))]
        if state != "loggedOut" { json["account"] = ["iss": "demo", "user": state == "other" ? "more" : "demo"] }
        if state != "old" { json.merge(["features": ["pause"], "paused": paused, "state": paused ? "paused" : ok ? "ok" : state]) { $1 } }
        return try JSONDecoder().decode(ServerPush.Status.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func take(_ p: ServerPush.Prefs) throws {
        switch state {
        case "down": throw URLError(.cannotConnectToHost)
        case "installation": throw KretaError.http(412)
        case "other", "loggedOut": throw KretaError.http(409)
        case "busy" where p.paused == true: state = "ok"; throw KretaError.http(500)
        default: paused = p.paused == true
        }
    }
}

/// UI tests: firka://debug/start?FIRKA_DEMO=… starts the demo over in the running app, with that environment, as a launch
/// would. XCTest's own work makes a launch 5 s, this a fraction of one.
@MainActor enum DemoStart {
    static func environment(_ url: URL) -> [String: String]? {
        guard url.scheme == "firka", url.host() == "debug", url.path() == "/start",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let env = Dictionary(items.compactMap { i in i.value.map { (i.name, $0) } }) { $1 }.filter { $0.key.hasPrefix("FIRKA_") }
        return env["FIRKA_DEMO"] == nil ? nil : env
    }

    /// Launch arguments ("-key", "value", …) as UserDefaults reads them: a value is a property list, "<real>0.5</real>" or plain text.
    static func arguments(_ list: [String]) -> [String: Any] {
        Dictionary(stride(from: 0, to: list.count - 1, by: 2).map { i in
            (String(list[i].dropFirst()), (try? PropertyListSerialization.propertyList(from: Data(list[i + 1].utf8), format: nil)) ?? list[i + 1])
        }) { $1 }
    }

    static func dropSettings() {
        for key in ProcessInfo.processInfo.environment.keys where key.hasPrefix("FIRKA_") { unsetenv(key) }
    }

    /// FIRKA_ARGUMENTS=<one per line>: the launch arguments, in their own defaults domain.
    static func prepare(_ env: [String: String]) {
        dropSettings()
        for (key, value) in env { setenv(key, value, 1) }
        AppStore.dropRunningWork()
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments(env["FIRKA_ARGUMENTS"]?.components(separatedBy: "\n") ?? []), forName: UserDefaults.argumentDomain)
        TestFault.keychainDeletes = false
        NotificationTaps.shared.link = nil
        ChartPick.shared = ChartPick()
        DemoServer.restart()
        applyTextSize()
    }

    /// FIRKA_TEXT_SIZE=<UIContentSizeCategory>: the text size, as iOS's own setting reaches a running app; without it the phone's.
    static func applyTextSize() {
        let size = ProcessInfo.processInfo.environment["FIRKA_TEXT_SIZE"].map(UIContentSizeCategory.init(rawValue:))
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if let size { scene.traitOverrides.preferredContentSizeCategory = size } else { scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self) }
        }
    }

    /// FIRKA_SIZE=<width>x<height>: another phone's screen on this one, in its corner; a larger one drawn smaller. Without it the whole
    /// screen. Its insets as those phones have them: the status bar's alone under a home button, else the notch's or the island's.
    /// The iPhone Duo's inner display (669x951, 951x669) stays as given however the phone is held, regular in both directions.
    static func applySize() {
        _ = followsTurns
        let size = ProcessInfo.processInfo.environment["FIRKA_SIZE"].map { $0.split(separator: "x").compactMap { Double($0) } }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            guard let window = scene.windows.first(where: { $0.windowLevel == .normal && $0.rootViewController != nil }), let root = window.rootViewController else { continue }
            guard let size, size.count == 2 else {
                if window.bounds.size != scene.screen.bounds.size {
                    (window.transform, window.frame, root.additionalSafeAreaInsets) = (.identity, scene.screen.bounds, .zero)
                }
                window.traitOverrides.remove(UITraitHorizontalSizeClass.self)
                window.traitOverrides.remove(UITraitVerticalSizeClass.self)
                continue
            }
            let long = max(size[0], size[1]), short = min(size[0], size[1]), turned = scene.interfaceOrientation.isLandscape
            let inner = short > 500
            if inner { (window.traitOverrides.horizontalSizeClass, window.traitOverrides.verticalSizeClass) = (.regular, .regular) } else {
                window.traitOverrides.remove(UITraitHorizontalSizeClass.self)
                window.traitOverrides.remove(UITraitVerticalSizeClass.self)
            }
            let (w, h) = inner ? (size[0], size[1]) : turned ? (long, short) : (short, long), screen = scene.screen.bounds.size, scale = min(1, screen.width / w, screen.height / h)
            root.additionalSafeAreaInsets = .zero
            window.transform = CGAffineTransform(scaleX: scale, y: scale)
            window.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            window.center = CGPoint(x: w * scale / 2, y: h * scale / 2)
            window.layoutIfNeeded()
            let duo = inner || size == [466, 678], sideways = w > h, button = max(w, h) / min(w, h) < 1.9, own = window.safeAreaInsets
            let want: UIEdgeInsets = switch (sideways, button) {
            case _ where duo: inner && !sideways ? .init(top: 82, left: 0, bottom: 34, right: 0) : .init(top: 0, left: 0, bottom: 34, right: 84)  // iOS's bars at the side
            case (true, true): .zero
            case (true, false): .init(top: 0, left: 59, bottom: 21, right: 59)
            case (false, true): .init(top: 20, left: 0, bottom: 0, right: 0)
            case (false, false): .init(top: min(w, h) > 390 && min(w, h) != 414 ? 59 : 47, left: 0, bottom: 34, right: 0)
            }
            ThemeBars.apply(Personalization.shared.theme, DynamicTypeSize(window.traitCollection.preferredContentSizeCategory) ?? .large)  // its large titles go by the width
            root.additionalSafeAreaInsets = .init(top: want.top - own.top, left: want.left - own.left, bottom: want.bottom - own.bottom, right: want.right - own.right)
        }
    }

    /// firka://debug/size?669x951: folded or opened while it runs.
    static func resize(_ url: URL) -> Bool {
        guard url.host() == "debug", url.path() == "/size", let size = url.query() else { return false }
        setenv("FIRKA_SIZE", size, 1)
        applySize()
        return true
    }

    /// iOS gives the window the whole screen again as the phone turns.
    private static let followsTurns: Void = {
        NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard ProcessInfo.processInfo.environment["FIRKA_SIZE"] != nil else { return }
                for delay in [0.05, 0.3, 0.7] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { applySize() } }
            }
        }
    }()

    /// The new demo is on screen: a tapped notification reaches it (sooner, the old one's tabs would take it), and the test
    /// (another process) hears of it.
    static func finished() {
        applySize()
        NotificationTaps.shared.link = ProcessInfo.processInfo.environment["FIRKA_TAPPED_NOTIFICATION"].flatMap(URL.init(string:))
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("firka.demo.started" as CFString), nil, nil, true)
    }
}

extension UIScrollView {
    /// UI tests: a list stops where the finger lifts, or at its end when pulled past it; XCTest waits out every fling, 2 s a
    /// scroll. Not at its top (the pull to refresh) nor when it pages. UIKit's own method for the lift, in debug builds only; gone from an iOS,
    /// lists fling again and the tests' scrolls go too far.
    static let withoutFling: Void = {
        let lifted = NSSelectorFromString("_endPanNormal:")
        guard instancesRespond(to: lifted), let original = class_getMethodImplementation(UIScrollView.self, lifted) else { return }
        let stop: @convention(block) (UIScrollView, Bool) -> Void = { list, normal in
            let y = list.contentOffset.y, inset = list.adjustedContentInset
            let stops = y > -inset.top && !list.isPagingEnabled && list.contentSize.width <= list.bounds.width
            unsafeBitCast(original, to: (@convention(c) (UIView, Selector, Bool) -> Void).self)(list, lifted, normal && !stops)
            let end = max(-inset.top, list.contentSize.height + inset.bottom - list.bounds.height)
            if stops { list.setContentOffset(CGPoint(x: list.contentOffset.x, y: min(list.contentOffset.y, end)), animated: false) }
        }
        class_replaceMethod(UIScrollView.self, lifted, imp_implementationWithBlock(stop), "v@:B")
    }()
}
#endif
