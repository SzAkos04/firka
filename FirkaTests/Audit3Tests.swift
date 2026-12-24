import Foundation
import Testing
@testable import Firka

// Whole-app QA #153–#179: each confirmed logic defect, reproduced before its fix.

private func pg(_ i: Int, _ n: Int?, _ w: Int?, subject: String = "mat", kind: Grade.Kind = .midYear, value: Grade.Value = .grade,
                on day: Date = budapest(2026, 10, 1)) -> Grade {
    let d = day.adding(days: i)
    return Grade(id: "\(subject)\(i)\(kind)", date: d, recorded: d, subject: Subject(id: subject, raw: subject), kind: kind, value: value,
                 number: n, weight: w)
}

@Suite("Audit 3: pure logic")
@MainActor struct Audit3LogicTests {
    @Test("#153 an average exactly on a boundary is on it, whatever the order or the weights")
    func boundaryAverages() {
        let r = Rounding()
        for w in [50, 80, 100, 150, 200, 300] {
            for o in [[5, 5, 4, 4], [4, 4, 5, 5], [5, 4, 5, 4], [4, 5, 5, 4]] {
                let gs = o.enumerated().map { pg($0, $1, w) }, label = Comment(rawValue: "\(o) @\(w)%")
                #expect(gs.average == 4.5, label)
                #expect(r.grade(gs.average ?? 0) == 5, label)
                #expect(gs.runningAverage.last?.value == 4.5, label)
                #expect(gs.overallRunning.last?.value == 4.5, label)
                #expect(gs.overallAverage == 4.5, label)
                #expect(gs.reportCard(r).first?.expected == 5, label)
                #expect(gs.reportCardAverage(r) == 5, label)
                #expect(StatsLogic.nextGrade(gs, rounding: r) == nil, label)
                #expect(StatsLogic.ownAverage(gs) == 4.5, label)
            }
        }
        // mixed weights, and a 0% grade, which counts nothing
        let mixed = [pg(0, 5, 80), pg(1, 4, 80), pg(2, 5, 150), pg(3, 4, 150), pg(4, 1, 0)]
        #expect(mixed.average == 4.5 && r.grade(mixed.average ?? 0) == 5)
        #expect([pg(0, 4, 80), pg(1, 4, 80)].average(adding: [WhatIf(5, weight: 80), WhatIf(5, weight: 80)]) == 4.5, "what if")
        // a custom boundary of 3,60: 4,4,4,3,3 at 80% is exactly on it
        #expect(Rounding(t: [0.5, 0.5, 0.6, 0.5]).grade([4, 4, 4, 3, 3].enumerated().map { pg($0, $1, 80) }.average ?? 0) == 4)
        // below and above; below, though shown as the boundary
        let below = [pg(0, 5, 199), pg(1, 4, 201)].average ?? 0
        #expect(r.grade(below) == 4 && below.hu2 == "4,50", "4,4975: shown 4,50, still a four")
        #expect(r.grade([pg(0, 5, 201), pg(1, 4, 199)].average ?? 0) == 5)
        // a reveal after an exact five: how many fives bring the five back
        let before = [5, 5, 4, 4].enumerated().map { pg($0, $1, 80) }
        #expect(pg(9, 1, 80).revealNote(previous: before, rounding: r)?.text.hasSuffix("6 ötössel újra 5-ös") == true,
                "\(String(describing: pg(9, 1, 80).revealNote(previous: before, rounding: r)?.text))")
    }

    @Test("#153a the overall on a boundary is on it, the badge's and the chart's last point alike, whatever the subjects' order")
    func overallBoundary() {
        let r = Rounding()
        for set in 0..<48 {
            var i = 0
            let subject = { (k: Int, ns: [Int]) in ns.map { n -> Grade in i += 1; return pg(i, n, 100, subject: "s\(set):\(k)") } }
            let all = subject(0, [5]) + subject(1, [5, 5, 5, 5, 5, 4]) + subject(2, [4, 4, 3])  // 5, 29/6, 11/3: exactly 4,5
            for grades in [all, all.reversed()] {
                #expect(grades.overallAverage == 4.5, "set \(set)")
                #expect(grades.overallRunning.last?.value == 4.5, "set \(set)")
                #expect(r.grade(grades.overallAverage ?? 0) == 5 && r.grade(grades.overallRunning.last?.value ?? 0) == 5)
            }
        }
        // just below: two subjects at 4,4975 stay a four on both paths
        let below = [pg(0, 5, 199), pg(1, 4, 201), pg(2, 5, 199, subject: "b"), pg(3, 4, 201, subject: "b")]
        #expect(r.grade(below.overallAverage ?? 0) == 4 && below.overallAverage == below.overallRunning.last?.value)
    }

    @Test("#157a cached tests shown in Mai órák are said to be from before, with the tests section hidden too")
    func staleTestsInToday() {
        #expect(HomeLogic.staleNote([.today], failed: ["tests"]) == "Nem sikerült frissíteni: számonkérések.")
        #expect(HomeLogic.staleNote([.today, .tests], failed: ["tests"]) == "Nem sikerült frissíteni: számonkérések.", "named once")
        #expect(HomeLogic.staleNote([.today], failed: ["tests"], testsInToday: false) == nil, "no row shows a test")
        #expect(HomeLogic.staleNote([.tests], failed: ["tests"], testsInToday: false) != nil, "the section itself still does")
        #expect(HomeLogic.staleNote([.grades, .now], failed: ["tests"]) == nil, "neither shows tests")
        #expect(HomeLogic.staleNote([.today, .tests], failed: []) == nil, "recovered")
    }

    @Test("#160a what an average rests on: a fallback is said as such, never \"0 jegy\"")
    func averageBasis() {
        let day = budapest(2026, 10, 1)
        #expect(GradesLogic.basis([pg(0, 4, 0)]) == "súly nélküli jegy alapján", "only a 0% grade")
        #expect(GradesLogic.basis([pg(0, 4, nil, kind: .halfYear)]) == "súly nélküli jegy alapján", "only a weightless half-year grade")
        let normal = (0..<5).map { pg($0, 5, 100) }
        #expect(GradesLogic.basis(normal) == "5 jegy alapján")
        #expect(GradesLogic.basis(normal + [pg(9, 4, 100, kind: .halfYear), pg(9, 4, 100, kind: .yearEnd)]) == "7 jegy alapján",
                "weighted term grades are in its average")
        #expect(GradesLogic.basis(normal + [pg(0, 2, 0, subject: "fiz"), pg(1, 3, nil, subject: "bio", kind: .halfYear)])
                == "5 súlyozott és 2 súly nélküli jegy alapján", "mixed subjects")
        #expect(GradesLogic.basis([pg(0, 90, nil, value: .percent, on: day)]) == nil && GradesLogic.basis([]) == nil, "no average")
        // the statistics keep their own scope: weighted mid-year grades only
        #expect(StatsLogic.eligible(normal + [pg(9, 4, 100, kind: .halfYear)], in: StatsLogic.range(.year, lastDay: day.adding(days: 30))).count == 5)
    }

    @Test("#162a a 100% half-year grade moved the average: not put down to a weightless one")
    func termGradeMoved() {
        let r = StatsLogic.range(.days30, lastDay: budapest(2027, 1, 20))
        let grades = (0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + [pg(0, 1, 100, kind: .halfYear, on: budapest(2027, 1, 15))]
        let change = StatsLogic.overallChange(grades, running: grades.overallRunning, in: r)
        #expect(change.delta.map(\.signedHu2) == "−0,67", "\(change)")
        #expect(change.note != "súly nélküli jegy miatt", "\(String(describing: change.note))")
        #expect(change.note == "félévi jegy miatt")
        let moved = { (new: [Grade]) in StatsLogic.overallChange((0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + new,
                                                                running: ((0..<5).map { pg($0, 5, 100, on: budapest(2026, 10, 1)) } + new).overallRunning, in: r) }
        let jan = budapest(2027, 1, 15)
        #expect(moved([pg(0, 1, 100, kind: .yearEnd, on: jan)]).note == "év végi jegy miatt")
        #expect(moved([pg(0, 2, 0, subject: "fiz", on: jan)]).note == "súly nélküli jegy miatt", "a 0% grade, its subject's fallback")
        #expect(moved([pg(0, 2, nil, subject: "fiz", on: jan)]).note == "súly nélküli jegy miatt", "no weight at all")
        let mixed = moved([pg(0, 1, 100, kind: .halfYear, on: jan), pg(1, 2, 0, subject: "fiz", on: jan)])
        #expect(mixed.delta != nil && mixed.note == nil, "a mix: the change, no single cause")
        #expect(moved([pg(0, 5, 100, kind: .halfYear, on: jan)]) == .noNewGrades, "no change")
        #expect(moved([]) == .noNewGrades && moved([]).reason == "Nincs új súlyozott évközi jegy.")
    }

    @Test("#155 one test, one place: KRÉTA's link wins over its lesson number; an unsure one is listed apart once")
    func oneTestOnePlace() {
        let day = budapest(2026, 11, 26), math = Subject(id: "s-matematika", raw: "matematika")
        let t = { (id: String, n: Int?) in AnnouncedTest(id: id, date: day, announced: day, subject: math, lessonNumber: n) }
        let second = lesson("2", day: day, from: 480, number: 2)
        var fourth = lesson("4", day: day, from: 600, number: 4)
        fourth.testID = "t"
        #expect(HomeLogic.rowTests([t("t", 2)], lessons: [second, fourth]).mapValues(\.id) == [fourth: "t"])
        let linked = HomeLogic.dayTests([t("t", 2)], lessons: [second, fourth], day: day)
        #expect(linked.inLesson.mapValues(\.id) == ["4": "t"] && linked.rest.isEmpty, "\(linked.inLesson.mapValues(\.id))")
        // no number, two maths lessons: neither row, listed apart
        let plain = lesson("4", day: day, from: 600, number: 4)
        let unsure = HomeLogic.dayTests([t("u", nil)], lessons: [second, plain], day: day)
        #expect(unsure.inLesson.isEmpty && unsure.rest.map(\.id) == ["u"], "\(unsure.inLesson.mapValues(\.id))")
        // two tests for one lesson: one in its row, the other apart, none lost
        let two = HomeLogic.dayTests([t("a", 2), t("b", 2)], lessons: [second], day: day)
        #expect(two.inLesson.count == 1 && two.rest.count == 1)
        // a test of a hidden lesson: not in another row, listed apart; the lesson page decides by the whole day too
        let hidden = lesson("h", day: day, from: 700, number: 4)
        let apart = HomeLogic.dayTests([t("h", 4)], lessons: [second, hidden], shown: [second], day: day)
        #expect(apart.inLesson.isEmpty && apart.rest.map(\.id) == ["h"])
        #expect(second.announcedTest(in: [t("t", 2)], lessons: [second, fourth]) == nil && fourth.announcedTest(in: [t("t", 2)], lessons: [second, fourth])?.id == "t")
        // another day's test is no row's
        let other = HomeLogic.dayTests([AnnouncedTest(id: "x", date: day.adding(days: 1), announced: day, subject: math, lessonNumber: 2)],
                                       lessons: [second], day: day)
        #expect(other.inLesson.isEmpty && other.rest.isEmpty)
    }

    @Test("#156 the tests list's Közelgő agrees with Home: a test whose lesson is over isn't upcoming")
    func testsListExpiry() {
        let day = budapest(2026, 11, 26), math = Subject(id: "s-matematika", raw: "matematika")
        let lessons = [lesson("4", day: day, from: 645, number: 4)]
        let tests = [AnnouncedTest(id: "t", date: day, announced: day, subject: math, lessonNumber: 4)]
        let now = day.addingTimeInterval(700 * 60)
        // red with the list's old rule (date only: still "upcoming"); now Home's, and the test stays reachable under Korábbi
        let s = HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: now)
        #expect(s.upcoming.map(\.id) == HomeLogic.upcomingTests(tests, lessons: lessons, verified: weeks(lessons), now: now).map(\.id))
        #expect(s.upcoming.isEmpty && s.past.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: lessons[0].end.addingTimeInterval(-60)).upcoming.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: lessons, verified: weeks(lessons), now: lessons[0].end).past.map(\.id) == ["t"], "at its end exactly")
        var cancelled = lessons[0]
        cancelled.cancelled = true
        #expect(HomeLogic.testSections(tests, lessons: [cancelled], verified: weeks([cancelled]), now: now).past.map(\.id) == ["t"], "a cancelled lesson's end, as Home")
        // no timetable for it: its whole day, to Budapest's midnight
        #expect(HomeLogic.testSections(tests, lessons: [], verified: weeks([]), now: day.addingTimeInterval(24 * 3600 - 60)).upcoming.map(\.id) == ["t"])
        #expect(HomeLogic.testSections(tests, lessons: [], verified: weeks([]), now: day.adding(days: 1)).past.map(\.id) == ["t"])
    }

    @Test("#159 no week downloaded: no calendar made or changed, and no \"naprakész\"")
    func calendarNothingVerified() {
        let cal = FakeCalendars(), defaults = UserDefaults(suiteName: "audit3-\(UUID())")!
        let monday = budapest(2026, 12, 7)
        let out = CalendarExport(backend: cal, defaults: defaults)
            .refresh((0..<4).map { CalendarExport.Week(start: monday.adding(days: 7 * $0), lessons: [], loaded: false) })
        #expect(cal.created == 0 && cal.applied == 0)
        #expect(out.error != nil && !out.text.contains("naprakész"), "\(out.text)")
    }

    @Test("#160 a 0% grade isn't one the weighted average is made of")
    func countedInAverage() {
        #expect([pg(0, 5, 100), pg(1, 2, 0)].countedInAverage == 1)
    }

    @Test("#161 the class's overall and the comparison use the same subjects")
    func classSubjects() {
        let grades = [pg(0, 5, 100), pg(1, 80, 100, subject: "fiz", value: .percent)]
        let classes = ["mat": 3.62, "fiz": 4.05]
        #expect(GradesLogic.classOverall(grades, averages: classes) == StatsLogic.classComparison(grades, classAverages: classes)?.theirs)
    }

    #if DEBUG
    @Test("#162 December's 30 days: no weighted grade, but the cumulative average moved, and the change says so")
    func cumulativeMoved() {
        let s = Snapshot.statsDecemberDemo, r = StatsLogic.range(.days30, lastDay: s.updated!)
        let change = StatsLogic.overallChange(s.grades, running: s.grades.overallRunning, in: r)
        #expect(change.delta.map(\.signedHu2) == "−0,35", "\(change)")
        #expect(change.note == "súly nélküli jegy miatt", "#162a the December case: its 0% physics 2, said so")
    }
    #endif

    @Test("#163 only half-year or year-end grades in the period: no mid-year evaluation, not none at all")
    func termOnlyPeriod() {
        let r = DayRange(start: budapest(2027, 1, 1), last: budapest(2027, 1, 31))
        let half = [pg(0, 4, nil, kind: .halfYear, on: budapest(2027, 1, 20))]
        #expect(StatsLogic.emptyNote(half, in: r) == "Ebben az időszakban nincs évközi értékelés.")
        #expect(StatsLogic.emptyNote([], in: r) == "Ebben az időszakban nincs értékelés.")
    }

    @Test("#169 #170 a lateness is told apart from missed lessons, an unknown duration as unknown")
    func lateness() {
        let day = budapest(2026, 12, 1), s = Subject(id: "kem", raw: "kémia")
        let late = Absence(id: "l", subject: s, date: day, late: true, lateMinutes: nil, state: .pending)
        #expect(AbsenceStats.summary(AbsenceStats([late])) != "Nincs hiányzásod", "an unknown lateness is still one")
        #expect(!late.stateLabel.contains("0 perc"), "\(late.stateLabel)")
        var known = late
        known.lateMinutes = 5
        #expect(AbsenceStats.summary(AbsenceStats([known])).contains("igazolandó késés"), "\(AbsenceStats.summary(AbsenceStats([known])))")
    }

    @Test("#175 a Saturday opening on a working Sunday says why, not \"the next week\"")
    func weekendNote() {
        let sat = budapest(2026, 12, 19), sun = budapest(2026, 12, 20)
        let lessons = [lesson("s", day: sun, from: 480)]
        #expect(TimetableNav.entryNote(now: sat.addingTimeInterval(9 * 3600), shown: sun, lessons: lessons)?.contains("jövő hetet") != true)
    }

    @Test("#177 a local notification opens what it's about")
    func notificationLinks() {
        let link = { (id: String) in Notifier.content(Notifier.Alert(id: id, title: "", lines: [])).userInfo["url"] as? String }
        #expect(["grades", "edited", "absences", "unexcused", "homework", "tests", "messages"].map(link)
                == ["firka://grades", "firka://grades", "firka://absences", "firka://absences", "firka://more/homework",
                    "firka://more/tests", "firka://more/messages"])
    }
}

extension Global {
    /// Sync and download integrity (#154, #158), against the fake KRÉTA and Neptun.
    @MainActor @Suite("Audit 3: app state", .serialized)
    final class Audit3AppState {
        private let keys = [Pref.demo, Pref.seenGrades, Pref.surpriseGrades, Pref.liveActivity, Pref.lastBackgroundRun, Pref.account]
        nonisolated(unsafe) private let savedPrefs: [String: Any]
        private let savedToken = Token.load()
        private let savedCache = try? Data(contentsOf: Snapshot.file)

        init() {
            savedPrefs = Dictionary(uniqueKeysWithValues: keys.compactMap { k in UserDefaults.standard.object(forKey: k).map { (k, $0) } })
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            UserDefaults.standard.set(false, forKey: Pref.liveActivity)
            Token.delete()
            Snapshot.delete()
        }

        deinit {
            Stub.stop()
            keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            for (k, v) in savedPrefs { UserDefaults.standard.set(v, forKey: k) }
            Token.delete()
            savedToken?.save()
            Snapshot.delete()
            try? savedCache?.write(to: Snapshot.file)
        }

        private func store(_ fake: FakeKreta) -> AppStore {
            testToken().save()
            Stub.start(fake.reply)
            return AppStore()
        }

        @Test("#154 an odd label keeps its grade; a repeat counts once; a conflict or an unreadable grade keeps the last good ones")
        func gradesIntegrity() async throws {
            var fake = FakeKreta()
            fake.grades = [gradeJSON("g1", 5, 100), gradeJSON("g2", 1, 100).replacingOccurrences(of: #""Tema":"Törtek""#, with: #""Tema":42"#)]
            let s = store(fake)
            await s.refresh()
            #expect(s.data.grades.map(\.id).sorted() == ["g1", "g2"] && s.data.grades.average == 3, "\(s.data.grades.map(\.id))")
            fake.grades = [gradeJSON("g1", 5, 100), gradeJSON("g1", 5, 100), gradeJSON("g2", 1, 100)]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.error == nil && s.data.grades.count == 2 && s.data.grades.average == 3, "an exact repeat once")
            for bad in [[gradeJSON("g1", 5, 100), gradeJSON("g1", 4, 100), gradeJSON("g2", 1, 100)],
                        [gradeJSON("g1", 5, 100), gradeJSON("g3", 4, 100).replacingOccurrences(of: #""SzamErtek":4"#, with: #""SzamErtek":"négy""#)]] {
                fake.grades = bad
                Stub.start(fake.reply)
                await s.refresh()
                #expect(s.error == nil && s.data.failed == ["grades"], "AUD-012 the grades alone, marked")
                #expect(s.data.grades.map(\.id).sorted() == ["g1", "g2"] && s.data.grades.average == 3, "the last good grades stay")
            }
            fake.grades = []
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.failed.isEmpty && s.data.grades.isEmpty, "a genuinely empty list")
        }

        @Test("#214 a message listed twice is one; two different ones under one id keep that source's last good ones, the others go on")
        func messagesIntegrity() async throws {
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(1, subject: "Első")]
            let s = store(fake)
            await s.refresh()
            fake.inbox = [inboxJSON(1, subject: "Első"), inboxJSON(2, subject: "Második"), inboxJSON(2, subject: "Második")]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.messageList.map(\.id).sorted() == ["p1", "p2"], "\(s.data.messageList.map(\.id))")
            fake.inbox = [inboxJSON(1, subject: "Első"), inboxJSON(2, subject: "Második"), inboxJSON(2, subject: "Más")]
            fake.grades.append(gradeJSON("g3", 4, 100))
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.messageList.map(\.title).sorted() == ["Első", "Második"] && s.data.failed.contains("messages.p"), "neither is picked")
            #expect(s.data.grades.count == 3 && s.error == nil)
        }

        @Test("a tapped notification finds the item a background refresh saved while the app was suspended")
        func linkToBackgroundNews() async throws {
            var old = Snapshot()
            old.studentName = "Nagy László"
            old.updated = Date().addingTimeInterval(-3600)
            old.messageSources = ["p"]
            #expect(old.save())
            var fake = FakeKreta()
            fake.inbox = [inboxJSON(7, subject: "Új")]
            let s = store(fake), link = URL(string: "firka://more/messages/p7")!
            #expect(s.linkedItem(link) == nil, "not downloaded yet")
            #expect(await Background.run(serverSends: { false }))
            #expect((s.linkedItem(link) as? Message)?.title == "Új")
            #expect(s.linkedItem(URL(string: "firka://more/messages/p404")!) == nil, "not this account's")
            s.logout()
            #expect(s.linkedItem(link) == nil, "logged out")
        }

        @Test("#154 #170 an unreadable absence keeps the cached ones, marked; an odd minute count is an unknown duration")
        func absencesIntegrity() async throws {
            let row = { (id: String, extra: String) in
                #"{"Uid":"\#(id)","Tantargy":\#(subjectJSON),"Datum":"2025-11-09T23:00:00Z","IgazolasAllapota":"Igazolt"\#(extra)}"#
            }
            var fake = FakeKreta()
            fake.absences = [row("a1", ""), row("a2", "")]
            let s = store(fake)
            await s.refresh()
            #expect(s.data.absences.count == 2 && s.data.failed.isEmpty)
            fake.absences = [row("a1", ""), #"{"Uid":"a3","Tantargy":\#(subjectJSON),"Datum":"tegnap","IgazolasAllapota":"Igazolt"}"#]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.failed.contains("absences") && s.data.absences.map(\.id).sorted() == ["a1", "a2"], "\(s.data.absences.map(\.id))")
            fake.absences = [row("a1", ""), row("l1", #","Tipus":{"Nev":"keses"},"KesesPercben":"öt""#)]
            Stub.start(fake.reply)
            await s.refresh()
            #expect(s.data.failed.isEmpty)
            let late = try #require(s.data.absences.first { $0.id == "l1" })
            #expect(late.late && late.lateMinutes == nil)
        }

        @Test("#158 a course whose result didn't download is marked, not shown as one without a result")
        func neptunUnverifiedResult() async throws {
            let uni = Institution(name: "Teszt Egyetem", web: URL(string: "https://uni.neptun.test/hallgatoi/")!,
                                  api: URL(string: "https://uni.neptun.test/hallgatoi/api/")!)
            let fake = FakeNeptun()
            Stub.start { r in r.url!.query?.contains("subjectId=s3") == true ? .init(status: 503, body: "") : fake.reply(r) }
            let p = NeptunProvider(session: NeptunSession(institution: uni, accessToken: neptunJWT("a", expires: Date().addingTimeInterval(600)), cookies: [:]))
            let s = try await p.fetch(old: nil)
            #expect(s.failed.contains("courseResults"), "\(s.failed)")
            #expect(s.courses.first { $0.subject.id == "s1" }?.number == 4)
        }
    }
}
